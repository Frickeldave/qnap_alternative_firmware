#!/usr/bin/env python3
import argparse
import posixpath
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path, PurePosixPath

KERNEL_SLOT = 2_097_152
ROOTFS1_SLOT = 9_437_184


class EvaluationError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise EvaluationError(message)


def run(command, cwd=None, timeout=60):
    return subprocess.run(
        [str(part) for part in command],
        cwd=cwd,
        text=True,
        errors="replace",
        capture_output=True,
        timeout=timeout,
    )


def normalize_member(name):
    while name.startswith("./"):
        name = name[2:]
    name = name.rstrip("/")
    if not name or name == ".":
        return ""
    path = PurePosixPath(name)
    require(not path.is_absolute(), f"Absoluter Archivpfad: {name}")
    require(".." not in path.parts, f"Pfad verlaesst das Archiv: {name}")
    return str(path)


def checked_members(archive):
    members = {}
    with tarfile.open(archive, "r:gz") as tar:
        for member in tar.getmembers():
            name = normalize_member(member.name)
            if not name:
                continue
            require(not member.isdev() and not member.isfifo(), f"Unerlaubter Archiv-Eintrag: {name}")
            if member.issym() or member.islnk():
                link = PurePosixPath(member.linkname)
                require(not link.is_absolute(), f"Absoluter Link in {name}: {member.linkname}")
                if member.issym():
                    resolved = posixpath.normpath(posixpath.join(posixpath.dirname(name), member.linkname))
                else:
                    resolved = posixpath.normpath(member.linkname)
                require(resolved != ".." and not resolved.startswith("../"), f"Link verlaesst das Rootfs: {name}")
            members[name] = member
    return members


def member_text(archive, members, name):
    require(name in members, f"Datei fehlt im Rootfs: {name}")
    member = members[name]
    require(member.isfile(), f"Kein regulaerer Datei-Eintrag: {name}")
    require(member.size <= 1_048_576, f"Datei fuer Textpruefung zu gross: {name}")
    handle = archive.extractfile(member)
    require(handle is not None, f"Datei nicht lesbar: {name}")
    return handle.read().decode("utf-8", errors="replace")


def parse_smb(text):
    sections = {}
    current = None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith(("#", ";")):
            continue
        if line.startswith("[") and line.endswith("]"):
            current = line[1:-1].lower()
            sections[current] = {}
        elif current is not None and "=" in line:
            key, value = line.split("=", 1)
            sections[current][key.strip().lower()] = value.strip()
    return sections


def expect_mode(members, name, mode, directory=False):
    require(name in members, f"Eintrag fehlt im Rootfs: {name}")
    member = members[name]
    if directory:
        require(member.isdir(), f"Verzeichnis erwartet: {name}")
    actual = member.mode & 0o7777
    require(actual == mode, f"{name}: Modus {actual:o} statt {mode:o}")


def evaluate_rootfs(lab):
    archive_path = lab / "output/system/images/rootfs.tar.gz"
    require(archive_path.is_file(), f"Rootfs-Archiv fehlt: {archive_path}")
    members = checked_members(archive_path)
    required = [
        "bin/busybox",
        "usr/sbin/dropbear",
        "usr/sbin/smbd",
        "etc/passwd",
        "etc/default/dropbear",
        "etc/samba/smb.conf",
        "etc/init.d/S30qcontrol",
        "etc/init.d/S40network",
        "etc/init.d/S91smb",
        "etc/init.d/S95syncthing",
        "root/.ssh/authorized_keys",
    ]
    for name in required:
        require(name in members, f"Pflichtdatei fehlt im Rootfs: {name}")

    with tarfile.open(archive_path, "r:gz") as archive:
        for name, member in members.items():
            lower = name.lower()
            require(
                not any(token in lower for token in ("id_ed25519", "id_rsa", "id_dsa", "id_ecdsa", "host_key")),
                f"Privater Schluessel im Rootfs gefunden: {name}",
            )
            if member.isfile():
                require(not member.mode & 0o002, f"World-writable Datei: {name}")
                if member.size <= 65_536:
                    handle = archive.extractfile(member)
                    data = handle.read() if handle else b""
                    require(b"PRIVATE KEY-----" not in data, f"Privater Schluessel-Inhalt in {name}")

    expect_mode(members, "root/.ssh", 0o700, directory=True)
    expect_mode(members, "root/.ssh/authorized_keys", 0o600)
    expect_mode(members, "home/nas", 0o700, directory=True)
    expect_mode(members, "srv/data", 0o770, directory=True)
    expect_mode(members, "var/lib/syncthing", 0o700, directory=True)

    with tarfile.open(archive_path, "r:gz") as archive:
        authorized = member_text(archive, members, "root/.ssh/authorized_keys")
        lines = [line for line in authorized.splitlines() if line.strip()]
        require(len(lines) == 1, "authorized_keys muss genau einen Schluessel enthalten")
        require(re.match(r"^ssh-(ed25519|rsa) [A-Za-z0-9+/=]+", lines[0]) is not None, "Ungueltiger oeffentlicher SSH-Schluessel")

        passwd = member_text(archive, members, "etc/passwd")
        nas = next((line.split(":") for line in passwd.splitlines() if line.startswith("nas:")), None)
        require(nas is not None and len(nas) >= 7, "Benutzer nas fehlt in etc/passwd")
        require(nas[2] == "1000" and nas[3] == "1000", "nas muss UID/GID 1000 haben")
        require(nas[6] == "/bin/false", "nas muss /bin/false als Shell haben")

        smb = parse_smb(member_text(archive, members, "etc/samba/smb.conf"))
        require("global" in smb and "data" in smb, "Samba-Sektionen global/data fehlen")
        global_config = smb["global"]
        data_config = smb["data"]
        require(global_config.get("server min protocol", "").lower() == "smb2", "Samba min protocol ist nicht SMB2")
        require(global_config.get("server max protocol", "").lower() == "smb3", "Samba max protocol ist nicht SMB3")
        require(global_config.get("disable netbios", "").lower() in ("yes", "true", "1"), "NetBIOS ist nicht deaktiviert")
        require(global_config.get("smb ports") == "445", "Samba-Port ist nicht ausschliesslich 445")
        require(global_config.get("map to guest", "").lower() == "never", "Samba Guest-Mapping ist nicht Never")
        require(data_config.get("path") == "/srv/data", "Samba-Freigabe zeigt nicht auf /srv/data")
        require(data_config.get("valid users") == "nas", "Samba valid users ist nicht nas")
        require(data_config.get("guest ok", "").lower() == "no", "Samba guest ok ist nicht no")

        dropbear_defaults = member_text(archive, members, "etc/default/dropbear")
        require('"-E -s -g -p 22"' in dropbear_defaults, "Dropbear-Argumente entsprechen nicht dem Schluesselmodell")
        syncthing = member_text(archive, members, "etc/init.d/S95syncthing")
        require("--gui-address=127.0.0.1:8384" in syncthing, "Syncthing-GUI ist nicht auf localhost begrenzt")
        require("GOMEMLIMIT=128MiB" in syncthing and "GOGC=50" in syncthing, "Syncthing-Speicherlimits fehlen")
        require("GOMAXPROCS=1" in syncthing and "-c nas:nas" in syncthing, "Syncthing-Prozessbeschraenkungen fehlen")

    options = lab / "board/dropbear-options.h"
    require(options.is_file(), f"Dropbear-Optionsdatei fehlt: {options}")
    options_text = options.read_text(encoding="utf-8")
    require("#define DROPBEAR_SVR_PASSWORD_AUTH 0" in options_text, "Dropbear-Passwortauthentifizierung ist nicht deaktiviert")
    require("#define DROPBEAR_SVR_PAM_AUTH 0" in options_text, "Dropbear-PAM ist nicht deaktiviert")
    print("[OK] Rootfs: Pflichtdateien, Schluessel, Modi, Samba, Dropbear und Syncthing")
    print("[Hint] Syncthing-GUI-Authentifizierung muss in der laufenden Konfiguration gesondert geprueft werden")


def evaluate_images(lab):
    rescue = lab / "output/rescue/images"
    system = lab / "output/system/images"
    for directory in (rescue, system):
        sums = directory / "SHA256SUMS"
        require(sums.is_file(), f"SHA256SUMS fehlt: {sums}")
        result = run(["sha256sum", "-c", "SHA256SUMS"], cwd=directory, timeout=180)
        require(result.returncode == 0, f"Pruefsummenfehler in {directory}:\n{result.stdout}\n{result.stderr}")

    require((rescue / "ts410-kernel-6281.bin").stat().st_size == KERNEL_SLOT, "Kernel-Slot hat nicht 2 MiB")
    require((rescue / "ts410-rootfs1.bin").stat().st_size == ROOTFS1_SLOT, "Rootfs-Slot hat nicht 9 MiB")
    initramfs = rescue / "rootfs.cpio.gz"
    result = run(["gzip", "-t", initramfs])
    require(result.returncode == 0, f"Initramfs-gzip ist beschaedigt: {result.stderr}")

    gzip_process = subprocess.Popen(["gzip", "-dc", str(initramfs)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    cpio_process = subprocess.Popen(["cpio", "-it"], stdin=gzip_process.stdout, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    gzip_process.stdout.close()
    listing, cpio_error = cpio_process.communicate(timeout=60)
    gzip_error = gzip_process.stderr.read().decode("utf-8", errors="replace")
    gzip_status = gzip_process.wait()
    require(gzip_status == 0 and cpio_process.returncode == 0, f"Initramfs nicht lesbar: {gzip_error}\n{cpio_error}")
    names = {normalize_member(line) for line in listing.splitlines() if normalize_member(line)}
    for name in ("init", "etc/udhcpc.script", "usr/sbin/qcontrol", "usr/sbin/dropbear"):
        require(name in names, f"Datei fehlt im Rescue-Initramfs: {name}")
    require(not any("id_ed25519" in name or "id_rsa" in name or "host_key" in name for name in names), "Privater Schluessel im Initramfs")

    dtb = rescue / "kirkwood-ts410-6281.dtb"
    require(dtb.is_file() and dtb.stat().st_size > 0, "DTB fehlt oder ist leer")
    require(shutil.which("dtc") is not None, "dtc fehlt; device-tree-compiler installieren")
    result = run(["dtc", "-I", "dtb", "-O", "dts", dtb])
    require(result.returncode == 0, f"DTB nicht lesbar: {result.stderr}")
    require("QNAP TS-410 (88F6281)" in result.stdout, "DTB-Modellname ist nicht TS-410")
    require(re.search(r"memory\s*\{[^}]*0x10000000", result.stdout, re.S) is not None, "DTB deklariert nicht 256 MiB RAM")
    print("[OK] Images: SHA256, Slotgroessen, Initramfs und 256-MiB-DTB")


def check_arm_elf(path):
    with path.open("rb") as handle:
        data = handle.read(20)
    require(len(data) == 20 and data[:4] == b"\x7fELF", f"Kein ELF-Binary: {path}")
    require(data[4] == 1, f"Nicht 32-bit: {path}")
    require(data[5] in (1, 2), f"Unbekannte ELF-Byteorder: {path}")
    endian = "<" if data[5] == 1 else ">"
    machine = struct.unpack_from(endian + "H", data, 18)[0]
    require(machine == 40, f"ELF-Maschine ist nicht ARM: {path}")


def extract_rootfs(archive_path, destination):
    checked_members(archive_path)
    with tarfile.open(archive_path, "r:gz") as archive:
        try:
            archive.extractall(destination, filter="data")
        except TypeError:
            archive.extractall(destination)


def evaluate_qemu(lab):
    qemu = shutil.which("qemu-arm-static")
    require(qemu is not None, "qemu-arm-static fehlt; qemu-user-static installieren")
    archive_path = lab / "output/system/images/rootfs.tar.gz"
    with tempfile.TemporaryDirectory(prefix="ts410-rootfs-qemu-", dir="/tmp") as tempdir:
        root = Path(tempdir)
        extract_rootfs(archive_path, root)
        cpu_help = run([qemu, "-cpu", "help"])
        cpu_args = []
        if re.search(r"\barm926\b", cpu_help.stdout + cpu_help.stderr):
            cpu_args = ["-cpu", "arm926"]
            print("[OK] qemu-user verwendet CPU arm926")
        else:
            print("[Hint] qemu-user kennt arm926 nicht; Standard-CPU wird verwendet")

        def smoke(relative, arguments, codes, token):
            binary = root / relative
            require(binary.is_file(), f"Binary fuer qemu-user fehlt: {relative}")
            check_arm_elf(binary)
            result = run([qemu, *cpu_args, "-L", root, binary, *arguments], timeout=90)
            output = result.stdout + result.stderr
            require(result.returncode in codes, f"qemu-user fuer {relative} fehlgeschlagen:\n{output}")
            require(token.lower() in output.lower(), f"Unerwartete Ausgabe fuer {relative}:\n{output}")
            print(f"[OK] qemu-user: {relative} {' '.join(arguments)}")
            return binary

        smoke("bin/busybox", ["--help"], {0}, "busybox")
        smoke("usr/sbin/dropbear", ["-h"], {0, 1}, "dropbear")
        smoke("usr/sbin/smbd", ["--version"], {0}, "version")
        syncthing = root / "usr/bin/syncthing"
        if syncthing.exists():
            binary = smoke("usr/bin/syncthing", ["--version"], {0}, "syncthing")
            if shutil.which("go") is not None:
                result = run(["go", "version", "-m", binary])
                require(result.returncode == 0 and "GOARM=5" in result.stdout, "Syncthing-Binary bestaetigt GOARM=5 nicht")
                print("[OK] Syncthing-Binary bestaetigt GOARM=5")
            else:
                print("[Hint] Go fehlt; GOARM=5 wurde nicht unabhaengig nachgeprueft")


def main():
    parser = argparse.ArgumentParser(description="Evaluiert ein gebautes ts410-lab ohne NAS-Hardware")
    parser.add_argument("lab", type=Path, help="Pfad zum gebauten ts410-lab")
    parser.add_argument("--qemu", action="store_true", help="Zusaetzlich ARM-Userland-Binaries mit qemu-arm-static starten")
    args = parser.parse_args()
    lab = args.lab.resolve()
    try:
        require(lab.is_dir(), f"Laborverzeichnis nicht gefunden: {lab}")
        evaluate_images(lab)
        evaluate_rootfs(lab)
        if args.qemu:
            evaluate_qemu(lab)
    except (EvaluationError, OSError, subprocess.SubprocessError, tarfile.TarError) as error:
        print(f"FEHLER: {error}", file=sys.stderr)
        return 1
    print("Evaluation bestanden. Kein Kernel-Boot und kein Hardwaretest wurde durchgefuehrt.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
