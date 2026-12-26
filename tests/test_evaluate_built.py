from pathlib import Path
import gzip
import hashlib
import io
import os
import struct
import subprocess
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
EVALUATOR = ROOT / "scripts/evaluate-built.py"
KERNEL_SLOT = 2_097_152
ROOTFS1_SLOT = 9_437_184


def arm_elf():
    data = bytearray(52)
    data[:4] = b"\x7fELF"
    data[4] = 1
    data[5] = 1
    data[6] = 1
    struct.pack_into("<H", data, 16, 2)
    struct.pack_into("<H", data, 18, 40)
    return bytes(data)


def add_dir(archive, name, mode=0o755):
    info = tarfile.TarInfo(name)
    info.type = tarfile.DIRTYPE
    info.mode = mode
    info.mtime = 0
    archive.addfile(info)


def add_file(archive, name, data, mode=0o644):
    info = tarfile.TarInfo(name)
    info.size = len(data)
    info.mode = mode
    info.mtime = 0
    archive.addfile(info, io.BytesIO(data))


def write_sized(path, size):
    with path.open("wb") as handle:
        handle.seek(size - 1)
        handle.write(b"\0")


def write_sums(directory, names):
    lines = []
    for name in names:
        digest = hashlib.sha256((directory / name).read_bytes()).hexdigest()
        lines.append(f"{digest}  {name}\n")
    (directory / "SHA256SUMS").write_text("".join(lines), encoding="ascii")


class EvaluateBuiltTests(unittest.TestCase):
    def setUp(self):
        self.tempdir = tempfile.TemporaryDirectory(prefix="ts410-evaluator-test-")
        self.addCleanup(self.tempdir.cleanup)
        self.root = Path(self.tempdir.name)
        self.fake_bin = self.root / "fake-bin"
        self.fake_bin.mkdir()
        self.make_tools()

    def make_tools(self):
        tools = {
            "dtc": """#!/bin/sh
printf '%s\\n' '/memory {' '    reg = <0x00000000 0x10000000>;' '};' 'model = "QNAP TS-410 (88F6281)";'
""",
            "cpio": """#!/bin/sh
cat >/dev/null
printf '%s\\n' init etc/udhcpc.script usr/sbin/qcontrol usr/sbin/dropbear
""",
            "qemu-arm-static": """#!/bin/sh
if [ "${1:-}" = "-cpu" ] && [ "${2:-}" = "help" ]; then
    printf '%s\\n' arm926
    exit 0
fi
printf '%s\\n' "$*" >> "$QEMU_LOG"
case "$*" in
    *busybox*) printf '%s\\n' 'BusyBox fixture' ;;
    *dropbear*) printf '%s\\n' 'Dropbear fixture'; exit 1 ;;
    *smbd*) printf '%s\\n' 'Version fixture' ;;
    *syncthing*) printf '%s\\n' 'syncthing fixture' ;;
esac
""",
            "go": """#!/bin/sh
printf '%s\\n' 'build GOARM=5'
""",
        }
        for name, content in tools.items():
            path = self.fake_bin / name
            path.write_text(content, encoding="utf-8")
            path.chmod(0o755)

    def make_lab(self, private_key=False, smb_min="SMB2"):
        lab = self.root / "lab"
        rescue = lab / "output/rescue/images"
        system = lab / "output/system/images"
        board = lab / "board"
        rescue.mkdir(parents=True)
        system.mkdir(parents=True)
        board.mkdir()

        (rescue / "zImage").write_bytes(b"kernel")
        (rescue / "kirkwood-ts410-6281.dtb").write_bytes(b"dtb")
        (rescue / "rootfs.cpio.gz").write_bytes(gzip.compress(b"fixture"))
        write_sized(rescue / "ts410-kernel-6281.bin", KERNEL_SLOT)
        write_sized(rescue / "ts410-rootfs1.bin", ROOTFS1_SLOT)
        write_sums(rescue, [
            "zImage",
            "kirkwood-ts410-6281.dtb",
            "rootfs.cpio.gz",
            "ts410-kernel-6281.bin",
            "ts410-rootfs1.bin",
        ])

        rootfs = system / "rootfs.tar.gz"
        with tarfile.open(rootfs, "w:gz") as archive:
            for name, mode in (
                ("bin", 0o755),
                ("usr", 0o755),
                ("usr/bin", 0o755),
                ("usr/sbin", 0o755),
                ("etc", 0o755),
                ("etc/default", 0o755),
                ("etc/samba", 0o755),
                ("etc/init.d", 0o755),
                ("root", 0o700),
                ("root/.ssh", 0o700),
                ("home", 0o755),
                ("home/nas", 0o700),
                ("srv", 0o755),
                ("srv/data", 0o770),
                ("var", 0o755),
                ("var/lib", 0o755),
                ("var/lib/syncthing", 0o700),
                ("tmp", 0o1777),
            ):
                add_dir(archive, name, mode)
            add_file(archive, "bin/busybox", arm_elf(), 0o755)
            add_file(archive, "usr/sbin/dropbear", arm_elf(), 0o755)
            add_file(archive, "usr/sbin/smbd", arm_elf(), 0o755)
            add_file(archive, "usr/bin/syncthing", arm_elf(), 0o755)
            add_file(archive, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\nnas:x:1000:1000:NAS:/home/nas:/bin/false\n")
            add_file(archive, "etc/default/dropbear", b"DROPBEAR_ARGS=\"-E -s -g -p 22\"\n")
            smb = f"""[global]
server min protocol = {smb_min}
server max protocol = SMB3
disable netbios = yes
smb ports = 445
map to guest = Never
[data]
path = /srv/data
valid users = nas
guest ok = no
""".encode()
            add_file(archive, "etc/samba/smb.conf", smb)
            for name in ("S30qcontrol", "S40network", "S91smb"):
                add_file(archive, f"etc/init.d/{name}", b"#!/bin/sh\n", 0o755)
            syncthing = b"""#!/bin/sh
export GOMEMLIMIT=128MiB
export GOGC=50
export GOMAXPROCS=1
start-stop-daemon -c nas:nas --gui-address=127.0.0.1:8384
"""
            add_file(archive, "etc/init.d/S95syncthing", syncthing, 0o755)
            add_file(archive, "root/.ssh/authorized_keys", b"ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITest test\n", 0o600)
            if private_key:
                add_file(archive, "root/.ssh/id_ed25519", b"-----BEGIN OPENSSH PRIVATE KEY-----\n", 0o600)

        (system / "rootfs.ext4").write_bytes(b"ext4")
        (system / "zImage").write_bytes(b"kernel")
        (system / "kirkwood-ts410-6281.dtb").write_bytes(b"dtb")
        write_sums(system, ["rootfs.tar.gz", "rootfs.ext4", "zImage", "kirkwood-ts410-6281.dtb"])
        (board / "dropbear-options.h").write_text(
            "#define DROPBEAR_SVR_PASSWORD_AUTH 0\n#define DROPBEAR_SVR_PAM_AUTH 0\n",
            encoding="utf-8",
        )
        return lab

    def run_evaluator(self, lab, qemu=False):
        env = os.environ.copy()
        env["PATH"] = str(self.fake_bin) + os.pathsep + env["PATH"]
        env["QEMU_LOG"] = str(self.root / "qemu.log")
        command = ["python3", str(EVALUATOR), str(lab)]
        if qemu:
            command.append("--qemu")
        return subprocess.run(command, text=True, capture_output=True, env=env, timeout=60)

    def test_evaluator_accepts_fixture_with_qemu(self):
        lab = self.make_lab()
        result = self.run_evaluator(lab, qemu=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("[OK] Images", result.stdout)
        self.assertIn("[OK] Rootfs", result.stdout)
        self.assertIn("[OK] qemu-user: bin/busybox", result.stdout)
        self.assertIn("GOARM=5", result.stdout)

    def test_evaluator_rejects_private_key(self):
        lab = self.make_lab(private_key=True)
        result = self.run_evaluator(lab)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Privater Schluessel", result.stderr)

    def test_evaluator_rejects_weak_smb_protocol(self):
        lab = self.make_lab(smb_min="SMB1")
        result = self.run_evaluator(lab)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("min protocol", result.stderr)

    def test_evaluator_reports_missing_lab(self):
        result = self.run_evaluator(self.root / "missing")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Laborverzeichnis nicht gefunden", result.stderr)


if __name__ == "__main__":
    unittest.main()
