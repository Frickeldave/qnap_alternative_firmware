from pathlib import Path
import hashlib
import os
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
BUILDER = ROOT / "build-ts410-micronas.sh"
KERNEL_SLOT = 2_097_152
ROOTFS1_SLOT = 9_437_184


class MicroNASTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tempdir = tempfile.TemporaryDirectory(prefix="ts410-micronas-tests-")
        cls.addClassCleanup(cls.tempdir.cleanup)
        cls.project = Path(cls.tempdir.name) / "project"
        for command in ("init", "check"):
            result = subprocess.run(
                ["bash", str(BUILDER), command, str(cls.project)],
                text=True,
                capture_output=True,
            )
            if result.returncode != 0:
                raise RuntimeError(
                    f"Builder {command} fehlgeschlagen:\n{result.stdout}\n{result.stderr}"
                )

    def run_packaging(self, kernel, dtb, initramfs):
        tempdir = tempfile.TemporaryDirectory(prefix="ts410-images-")
        self.addCleanup(tempdir.cleanup)
        images = Path(tempdir.name)
        (images / "zImage").write_bytes(kernel)
        (images / "kirkwood-ts410-6281.dtb").write_bytes(dtb)
        (images / "rootfs.cpio.gz").write_bytes(initramfs)
        result = subprocess.run(
            [
                "python3",
                str(self.project / "scripts/package-rescue-images.py"),
                str(images),
            ],
            text=True,
            capture_output=True,
        )
        return result, images

    def test_packaging_slots_padding_and_hashes(self):
        kernel = b"kernel"
        dtb = b"dtb"
        initramfs = b"initramfs"
        result, images = self.run_packaging(kernel, dtb, initramfs)
        self.assertEqual(result.returncode, 0, result.stderr)

        kernel_image = (images / "ts410-kernel-6281.bin").read_bytes()
        rootfs_image = (images / "ts410-rootfs1.bin").read_bytes()
        combined = kernel + dtb
        self.assertEqual(len(kernel_image), KERNEL_SLOT)
        self.assertEqual(len(rootfs_image), ROOTFS1_SLOT)
        self.assertEqual(kernel_image[:len(combined)], combined)
        self.assertEqual(kernel_image[len(combined):], bytes(KERNEL_SLOT - len(combined)))
        self.assertEqual(rootfs_image[:len(initramfs)], initramfs)
        self.assertEqual(rootfs_image[len(initramfs):], bytes(ROOTFS1_SLOT - len(initramfs)))

        sums = {}
        for line in (images / "SHA256SUMS").read_text(encoding="ascii").splitlines():
            digest, name = line.split("  ", 1)
            sums[name] = digest
        self.assertEqual(
            set(sums),
            {
                "zImage",
                "kirkwood-ts410-6281.dtb",
                "rootfs.cpio.gz",
                "ts410-kernel-6281.bin",
                "ts410-rootfs1.bin",
            },
        )
        for name, digest in sums.items():
            self.assertEqual(hashlib.sha256((images / name).read_bytes()).hexdigest(), digest)

    def test_packaging_rejects_oversize_kernel(self):
        result, _ = self.run_packaging(bytes(KERNEL_SLOT), b"dtb", b"initramfs")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("passen nicht", result.stderr)

    def test_packaging_rejects_oversize_initramfs(self):
        result, _ = self.run_packaging(b"kernel", b"dtb", bytes(ROOTFS1_SLOT + 1))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("passen nicht", result.stderr)

    def test_root_switch_is_guarded_by_qcontrol(self):
        init = (self.project / "overlay/rescue/init").read_text(encoding="utf-8")
        guard = 'if [ "$QCONTROL_OK" -eq 1 ]; then'
        self.assertIn(guard, init)
        self.assertLess(init.index(guard), init.index("ROOTDEV=$(blkid"))

    def test_switch_root_failure_has_recovery_path(self):
        init = (self.project / "overlay/rescue/init").read_text(encoding="utf-8")
        start = init.index("switch_root /newroot /sbin/init")
        end = init.index("# Bewusst keine automatische Installation")
        recovery = init[start:end]
        self.assertIn("umount /newroot", recovery)
        self.assertIn("start_qcontrol || true", recovery)
        self.assertIn("dropbear -E -R -s -g -p 22", recovery)

    def test_samba_config_restricts_protocols_and_users(self):
        config = (self.project / "overlay/system/etc/samba/smb.conf").read_text(encoding="utf-8")
        for expected in (
            "server min protocol = SMB2",
            "server max protocol = SMB3",
            "disable netbios = yes",
            "smb ports = 445",
            "map to guest = Never",
            "valid users = nas",
            "guest ok = no",
        ):
            self.assertIn(expected, config)

    def test_dropbear_disables_password_login(self):
        options = (self.project / "board/dropbear-options.h").read_text(encoding="utf-8")
        defaults = (self.project / "overlay/system/etc/default/dropbear").read_text(encoding="utf-8")
        self.assertIn("#define DROPBEAR_SVR_PASSWORD_AUTH 0", options)
        self.assertIn("#define DROPBEAR_SVR_PAM_AUTH 0", options)
        self.assertIn('DROPBEAR_ARGS="-E -s -g -p 22"', defaults)

    def test_syncthing_is_localhost_only_and_resource_limited(self):
        script = (self.project / "overlay/system/etc/init.d/S95syncthing").read_text(encoding="utf-8")
        for expected in (
            "--gui-address=127.0.0.1:8384",
            "GOMEMLIMIT=128MiB",
            "GOGC=50",
            "GOMAXPROCS=1",
            "-c nas:nas",
        ):
            self.assertIn(expected, script)

    def test_network_uses_persistent_dhcp_on_both_interfaces(self):
        script = (self.project / "overlay/system/etc/init.d/S40network").read_text(encoding="utf-8")
        commands = "\n".join(line for line in script.splitlines() if not line.strip().startswith("#"))
        self.assertIn("for iface in eth0 eth1", commands)
        self.assertIn('udhcpc -i "$iface" -n -s /etc/udhcpc.script', commands)
        self.assertNotIn(" -q ", commands)

    def test_smb_start_requires_data_mount(self):
        script = (self.project / "overlay/system/etc/init.d/S91smb").read_text(encoding="utf-8")
        self.assertIn("/proc/mounts", script)
        self.assertLess(script.index("exit 0"), script.index("smbd -D"))

    def extract_start_qcontrol(self):
        init = (self.project / "overlay/rescue/init").read_text(encoding="utf-8")
        match = re.search(r"(?ms)^start_qcontrol\(\) \{\n.*?^\}$", init)
        self.assertIsNotNone(match)
        return match.group(0)

    def run_qcontrol_scenario(self, fan_status, daemon_status, socket_status=0):
        tempdir = tempfile.TemporaryDirectory(prefix="ts410-qcontrol-", dir="/tmp")
        self.addCleanup(tempdir.cleanup)
        root = Path(tempdir.name)
        mock_bin = root / "bin"
        mock_bin.mkdir()
        run_dir = root / "run"
        qcontrol_dir = run_dir / "qcontrol"
        qcontrol_dir.mkdir(parents=True)
        log = root / "commands.log"
        log.touch()
        socket_path = qcontrol_dir / "control.sock"

        qcontrol = mock_bin / "qcontrol"
        qcontrol.write_text(
            """#!/bin/sh
printf '%s\\n' "$*" >> "$MOCK_LOG"
if [ "${1:-}" = "--direct" ] && [ "${2:-}" = "fanspeed" ]; then
    exit "${MOCK_FAN_STATUS:-0}"
fi
exit 0
""",
            encoding="utf-8",
        )
        qcontrol.chmod(0o755)

        start_stop_daemon = mock_bin / "start-stop-daemon"
        start_stop_daemon.write_text(
            """#!/usr/bin/env python3
import os
import socket
import sys

with open(os.environ["MOCK_LOG"], "a", encoding="utf-8") as handle:
    handle.write(" ".join(sys.argv[1:]) + "\\n")
status = int(os.environ.get("MOCK_DAEMON_STATUS", "0"))
if status:
    raise SystemExit(status)
args = sys.argv[1:]
pidfile = args[args.index("-p") + 1]
with open(pidfile, "w", encoding="ascii") as handle:
    handle.write(str(os.getppid()))
if int(os.environ.get("MOCK_SOCKET_STATUS", "0")) == 0:
    sock = socket.socket(socket.AF_UNIX)
    sock.bind(os.environ["MOCK_SOCKET"])
    sock.close()
""",
            encoding="utf-8",
        )
        start_stop_daemon.chmod(0o755)

        sleep = mock_bin / "sleep"
        sleep.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        sleep.chmod(0o755)

        function = self.extract_start_qcontrol()
        function = function.replace("/run/qcontrol", "@RUN_QCONTROL@")
        function = function.replace("/usr/sbin/qcontrol", "@QCONTROL_BIN@")
        self.assertIn("@RUN_QCONTROL@", function)
        self.assertIn("@QCONTROL_BIN@", function)
        function = function.replace("@RUN_QCONTROL@", str(run_dir / "qcontrol"))
        function = function.replace("@QCONTROL_BIN@", str(mock_bin / "qcontrol"))

        harness = root / "scenario.sh"
        harness.write_text(
            f"""#!/usr/bin/env bash
set -u
export PATH="{mock_bin}:$PATH"
export MOCK_LOG="{log}"
export MOCK_SOCKET="{socket_path}"
{function}
start_qcontrol
result=$?
printf 'RESULT=%s\\n' "$result"
printf 'QCONTROL_OK=%s\\n' "${{QCONTROL_OK:-unset}}"
exit 0
""",
            encoding="utf-8",
        )
        env = os.environ.copy()
        env["MOCK_FAN_STATUS"] = str(fan_status)
        env["MOCK_DAEMON_STATUS"] = str(daemon_status)
        env["MOCK_SOCKET_STATUS"] = str(socket_status)
        result = subprocess.run(
            ["bash", str(harness)],
            text=True,
            capture_output=True,
            env=env,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        metrics = {}
        for line in result.stdout.splitlines():
            if line.startswith(("RESULT=", "QCONTROL_OK=")):
                key, value = line.split("=", 1)
                metrics[key] = value
        status_path = run_dir / "qcontrol-status"
        status = status_path.read_text(encoding="utf-8") if status_path.exists() else ""
        return metrics, log.read_text(encoding="utf-8"), status

    def test_qcontrol_fan_failure_blocks_start(self):
        metrics, log, status = self.run_qcontrol_scenario(fan_status=1, daemon_status=0)
        self.assertEqual(metrics.get("RESULT"), "1")
        self.assertEqual(metrics.get("QCONTROL_OK"), "0")
        self.assertIn("Luefter konnte nicht", status)
        self.assertIn("--direct fanspeed full", log)

    def test_qcontrol_daemon_failure_blocks_start(self):
        metrics, _, status = self.run_qcontrol_scenario(fan_status=0, daemon_status=1)
        self.assertEqual(metrics.get("RESULT"), "1")
        self.assertEqual(metrics.get("QCONTROL_OK"), "0")
        self.assertIn("qcontrol-Dienst fehlt", status)

    def test_qcontrol_missing_socket_blocks_start(self):
        metrics, _, status = self.run_qcontrol_scenario(fan_status=0, daemon_status=0, socket_status=1)
        self.assertEqual(metrics.get("RESULT"), "1")
        self.assertEqual(metrics.get("QCONTROL_OK"), "0")
        self.assertIn("qcontrol-Dienst fehlt", status)

    def test_qcontrol_success_requires_pid_and_socket(self):
        metrics, log, status = self.run_qcontrol_scenario(fan_status=0, daemon_status=0)
        self.assertEqual(metrics.get("RESULT"), "0")
        self.assertEqual(metrics.get("QCONTROL_OK"), "1")
        self.assertIn("OK: qcontrol", status)
        self.assertIn("--direct fanspeed full", log)
        self.assertIn("-S -q -b -m", log)


if __name__ == "__main__":
    unittest.main()
