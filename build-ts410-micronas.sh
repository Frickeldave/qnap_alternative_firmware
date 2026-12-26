#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# TS-410 MicroNAS Lab, experimenteller Buildroot-Generator.
# Erzeugt ausschliesslich Build-Eingaben und Images. Es werden keine
# Flash-, Partitionierungs- oder Formatierungsbefehle ausgefuehrt.
set -euo pipefail
umask 077

PROJECT_VERSION="0.3.0"
BUILDROOT_VERSION="2025.02.20"
BUILDROOT_SHA256="fa79fa606387b3d485a6cfd30eb2302b2cc30775ffb668f2a1269ff4c9674b6b"
# 6.12.117 ist in Buildroot 2025.02.20 mit SHA256 hinterlegt. Neuere
# Versionen nur nach gepruefter Hash-Ergaenzung verwenden, nicht Hashpruefung aus.
KERNEL_VERSION="6.12.117"
SYNCTHING_VERSION="v2.2.0"
SYNCTHING_SOURCE_SHA256="52c5d17cb293e491485f284f4148cb9d0379c68c087179d350ee7bbb993b5540"
KERNEL_SLOT_BYTES=2097152
ROOTFS1_SLOT_BYTES=9437184

usage() {
    cat <<'EOF'
TS-410 MicroNAS Lab - experimenteller Build-Generator

Aufruf:
  bash ./build-ts410-micronas.sh init PROJEKTVERZEICHNIS
  bash ./build-ts410-micronas.sh check PROJEKTVERZEICHNIS
  bash ./build-ts410-micronas.sh rescue PROJEKTVERZEICHNIS
  bash ./build-ts410-micronas.sh syncthing PROJEKTVERZEICHNIS
  bash ./build-ts410-micronas.sh system PROJEKTVERZEICHNIS
  bash ./build-ts410-micronas.sh all PROJEKTVERZEICHNIS

Beispiele:
  bash ./build-ts410-micronas.sh init ./ts410-lab
  bash ./build-ts410-micronas.sh check ./ts410-lab
  bash ./build-ts410-micronas.sh all ./ts410-lab
  WITH_SYNCTHING=1 bash ./build-ts410-micronas.sh all ./ts410-lab

Umgebungsvariablen:
  JOBS=4             Parallele Build-Jobs (Standard: 4)
  WITH_SYNCTHING=1   Syncthing v2.2.0 aus Quelltext fuer ARMv5 bauen

Wichtig:
  - Nur TS-410 mit 88F6281, nicht TS-410U und nicht TS-419P+.
  - "all" baut Rettungs-Initramfs und Festplatten-Rootfs.
  - Das Skript flasht und formatiert nichts. Die Installation ist ein
    separater, manueller und derzeit nicht hardwaregetesteter Schritt.
  - "check" prueft nur die erzeugten Texte und Skripte, nicht die Hardware.
  - Der optionale Syncthing-Eigenbau ist experimentell. Die offizielle
    linux-arm-Datei von Syncthing v2.2.0 wird bewusst nicht verwendet,
    weil das Projekt seine ARM-Pakete mit GOARM=6 baut.
EOF
}

die() {
    printf 'Fehler: %s\n' "$*" >&2
    exit 1
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "Benötigtes Programm fehlt: $1"
}

absolute_dir() {
    local path=$1
    mkdir -p "$path"
    (CDPATH='' cd -- "$path" && pwd)
}

write_qcontrol_package() {
    local ext=$1
    local pkg="$ext/package/ts410-qcontrol"
    mkdir -p "$pkg"

    cat > "$pkg/ts410-qcontrol.mk" <<'EOF'
TS410_QCONTROL_VERSION = 0.5.7
TS410_QCONTROL_SOURCE = qcontrol-$(TS410_QCONTROL_VERSION).tar.xz
TS410_QCONTROL_SITE = https://www.hellion.org.uk/qcontrol/releases/$(TS410_QCONTROL_VERSION)
TS410_QCONTROL_LICENSE = GPL-3.0+
TS410_QCONTROL_LICENSE_FILES = COPYING
TS410_QCONTROL_DEPENDENCIES = lua host-pkgconf

define TS410_QCONTROL_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(TARGET_CONFIGURE_OPTS) $(MAKE) -C $(@D) LUA_PC=lua qcontrol
endef

define TS410_QCONTROL_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/qcontrol $(TARGET_DIR)/usr/sbin/qcontrol
	$(INSTALL) -D -m 0644 $(@D)/examples/ts41x.lua $(TARGET_DIR)/etc/qcontrol.conf
endef

$(eval $(generic-package))
EOF

    cat > "$pkg/ts410-qcontrol.hash" <<'EOF'
# Upstream qcontrol 0.5.7 und Lizenzdatei.
sha256  75178363eaf67b0ad2089da666deebf3b76fd37aa4134b79ee3b8a83e7d7151b  qcontrol-0.5.7.tar.xz
sha256  8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903  COPYING
EOF

    cat > "$pkg/0001-support-current-lua.patch" <<'PATCH1'
qcontrol: select the Lua pkg-config module and use luaL_newstate

Keep the legacy module as the upstream default, and allow the Buildroot
recipe to select its Lua 5.4 pkg-config module. luaL_newstate replaced
the old lua_open convenience macro and remains compatible with Lua 5.1.

Upstream: local integration patch

--- a/Makefile
+++ b/Makefile
@@ -4,11 +4,12 @@
 CPPFLAGS += -DQCONTROL_VERSION=\"$(VERSION)\"
 
 PKG_CONFIG ?= pkg-config
+LUA_PC ?= lua5.1
 LDFLAGS  += -g
 
-CFLAGS       += $(shell $(PKG_CONFIG) --cflags lua5.1)
-LIBS_DYNAMIC += -lpthread $(shell $(PKG_CONFIG) --libs lua5.1)
-LIBS_STATIC  += -lpthread $(shell $(PKG_CONFIG) --variable=libdir lua5.1)/liblua5.1.a -lm -ldl
+CFLAGS       += $(shell $(PKG_CONFIG) --cflags $(LUA_PC))
+LIBS_DYNAMIC += -lpthread $(shell $(PKG_CONFIG) --libs $(LUA_PC))
+LIBS_STATIC  += -lpthread $(shell $(PKG_CONFIG) --static --libs $(LUA_PC))
 
 ifeq ($(shell $(PKG_CONFIG) --exists libsystemd-daemon 2>/dev/null && echo 1),1)
 CPPFLAGS_DYNAMIC += -DHAVE_SYSTEMD
--- a/qcontrol.c
+++ b/qcontrol.c
@@ -403,7 +403,11 @@
 {
 	int err;
 
-	lua = lua_open();
+	lua = luaL_newstate();
+	if (lua == NULL) {
+		print_log(LOG_ERR, "Could not allocate Lua state");
+		return -1;
+	}
 	atexit(pic_lua_close);
 	luaL_openlibs(lua);
 
PATCH1

    cat > "$pkg/0002-handle-first-ts41x-temperature-reading.patch" <<'PATCH2'
qcontrol: avoid passing a nil timestamp on the first TS-41x reading

Lua 5.4 rejects a nil second argument to os.difftime. First process
the existing first-sample guard, then compute the time difference.

Upstream: local compatibility patch

--- a/examples/ts41x.lua
+++ b/examples/ts41x.lua
@@ -160,12 +160,12 @@
 
 	local function should_log(  )
 		local delta_temp = math.abs(temp - last_temp_value)
-		local delta_time = os.difftime(now, last_temp_log)
 
 		-- Haven't previously logged, log now for the first time
 		if ( not last_temp_log ) then
 			return true
 		end
+		local delta_time = os.difftime(now, last_temp_log)
 		-- Temperature has changed by more than 5
 		if ( delta_temp >= 5 ) then
 			return true
PATCH2

    cat > "$pkg/0003-create-private-actuator-socket.patch" <<'PATCH3'
qcontrol: make the actuator socket owner-only from creation

Put the socket in a private runtime directory and take a daemon lock
before handling stale socket state. Apply umask(077) before the bind in
both modes and avoid unlinking a live daemon's socket on startup errors.

Upstream: local package hardening

--- a/qcontrol.c
+++ b/qcontrol.c
@@ -28,6 +28,8 @@
 #include <stdlib.h>
 #include <string.h>
 #include <syslog.h>
+#include <sys/file.h>
+#include <fcntl.h>
 #include <unistd.h>
 #include <getopt.h>
 #include <glob.h>
@@ -42,7 +44,15 @@
 
 #include "picmodule.h"
 
-#define PIC_SOCKET	"/var/run/qcontrol.sock"
+#ifndef QCONTROL_RUNTIME_DIR
+#define QCONTROL_RUNTIME_DIR "/run/qcontrol"
+#endif
+
+#define PIC_SOCKET QCONTROL_RUNTIME_DIR "/control.sock"
+#define PIC_LOCK QCONTROL_RUNTIME_DIR "/daemon.lock"
+
+_Static_assert(sizeof(PIC_SOCKET) <= sizeof(((struct sockaddr_un *) 0)->sun_path),
+               "qcontrol socket path is too long");
 #define MAX_NET_BUF	1000
 #define MALLOC_SIZE	100
 #define MAX_CMD_NAME	16
@@ -525,61 +535,93 @@
 	return err;
 }
 
-static int open_socket(void)
-{
-	int sock, err;
-	struct sockaddr_un name;
+static int lock_private_runtime(void)
+{
+	struct stat st;
+	int lock;
+
+	if (mkdir(QCONTROL_RUNTIME_DIR, 0700) < 0 && errno != EEXIST) {
+		print_log(LOG_ERR, "Cannot create qcontrol runtime directory: %s",
+		          strerror(errno));
+		return -1;
+	}
+	if (lstat(QCONTROL_RUNTIME_DIR, &st) < 0 ||
+	    !S_ISDIR(st.st_mode) || st.st_uid != geteuid() ||
+	    (st.st_mode & 07777) != 0700) {
+		print_log(LOG_ERR, "qcontrol runtime directory must be owned and mode 0700");
+		return -1;
+	}
+
+	lock = open(PIC_LOCK, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW |
+	             O_NONBLOCK, 0600);
+	if (lock < 0 || fstat(lock, &st) < 0 || !S_ISREG(st.st_mode) ||
+	    st.st_uid != geteuid() || (st.st_mode & 07777) != 0600) {
+		print_log(LOG_ERR, "Cannot open a private qcontrol daemon lock");
+		if (lock >= 0)
+			close(lock);
+		return -1;
+	}
+	if (flock(lock, LOCK_EX | LOCK_NB) < 0) {
+		print_log(LOG_ERR, "Cannot acquire qcontrol daemon lock: %s",
+		          strerror(errno));
+		close(lock);
+		return -1;
+	}
+	return lock;
+}
+
+static int open_socket(int *runtime_lock)
+{
+	int sock;
+	struct sockaddr_un name = { .sun_family = AF_UNIX };
+	struct stat st;
 
 #ifdef HAVE_SYSTEMD
-	int fds;
-	/* When qcontrol gets socket-activated by systemd, fds is > 0 to indicate
-	 * that a socket was inherited which we can just use, i.e. we don’t need to
-	 * create and listen() on a new socket on our own. */
-	fds = sd_listen_fds(0);
-	if (fds < 0) {
-		print_log(LOG_ERR, "Error in sd_listen_fds()");
-		return -1;
-	}
-	return SD_LISTEN_FDS_START;
+	int fds = sd_listen_fds(0);
+	if (fds < 0 || fds > 1) {
+		print_log(LOG_ERR, "Invalid number of socket activation descriptors");
+		return -1;
+	}
+	if (fds == 1)
+		return SD_LISTEN_FDS_START;
 #endif
+
+	*runtime_lock = lock_private_runtime();
+	if (*runtime_lock < 0)
+		return -1;
+
+	/* With the exclusive lock held, a socket here belongs to a stopped
+	 * daemon. Other file types are left untouched for the operator. */
+	if (lstat(PIC_SOCKET, &st) == 0) {
+		if (!S_ISSOCK(st.st_mode) || st.st_uid != geteuid() ||
+		    unlink(PIC_SOCKET) < 0) {
+			print_log(LOG_ERR, "Cannot remove stale qcontrol socket");
+			return -1;
+		}
+	} else if (errno != ENOENT) {
+		print_log(LOG_ERR, "Cannot inspect qcontrol socket: %s",
+		          strerror(errno));
+		return -1;
+	}
 
 	sock = socket(AF_UNIX, SOCK_STREAM, 0);
 	if (sock < 0) {
-		print_log(LOG_ERR, "Error creating socket: %s",
+		print_log(LOG_ERR, "Error creating socket: %s", strerror(errno));
+		return -1;
+	}
+	strcpy(name.sun_path, PIC_SOCKET);
+	if (bind(sock, (struct sockaddr *) &name, sizeof(name)) < 0) {
+		print_log(LOG_ERR, "Error binding private socket: %s",
 		          strerror(errno));
-		return -1;
-	}
-
-	name.sun_family = AF_UNIX;
-	strcpy(name.sun_path, PIC_SOCKET);
-	err = bind(sock, (struct sockaddr*) &name, sizeof(struct sockaddr_un));
-	if (err != 0) {
-		err = connect(sock, (struct sockaddr*)&name,
-		              sizeof(struct sockaddr_un));
-		if (err < 0) {
-			err = unlink(PIC_SOCKET);
-			if (err != 0)
-				print_log(LOG_ERR, "Error deleting socket: %s",
-				          strerror(errno));
-			err = bind(sock, (struct sockaddr*) &name,
-			           sizeof(struct sockaddr_un));
-			if (err != 0)
-				print_log(LOG_ERR, "Error creating socket: %s",
-				          strerror(errno));
-		} else {
-			print_log(LOG_ERR, "server already running");
-			close(sock);
-			return -1;
-		}
-	}
-
-	err = listen(sock, 10);
-	if (err < 0) {
-		print_log(LOG_ERR, "Error listening on socket: %s",
-		          strerror(errno));
-		return -1;
-	}
-
+		close(sock);
+		return -1;
+	}
+	if (listen(sock, 10) < 0) {
+		print_log(LOG_ERR, "Error listening on socket: %s", strerror(errno));
+		close(sock);
+		unlink(PIC_SOCKET);
+		return -1;
+	}
 	return sock;
 }
 
@@ -592,7 +634,13 @@
 	int maxlen = MALLOC_SIZE;
 	struct sockaddr_un remote;
 
-	int sock = open_socket();
+	int runtime_lock = -1;
+	int sock = open_socket(&runtime_lock);
+	if (sock < 0) {
+		if (runtime_lock >= 0)
+			close(runtime_lock);
+		return -1;
+	}
 
 	remotelen = sizeof(remote);
 	for (;;) {
@@ -654,7 +702,10 @@
 	}
 
 	close(sock);
-	unlink(PIC_SOCKET);
+	if (runtime_lock >= 0) {
+		unlink(PIC_SOCKET);
+		close(runtime_lock);
+	}
 
 	return 0;
 }
@@ -664,6 +715,8 @@
 	int err;
 	pid_t pid, sid;
 
+	/* Apply before mkdir/open/bind in both foreground and daemon mode. */
+	umask(077);
 	if (daemon_mode == true) {
 		g_use_syslog = true;
 
@@ -673,7 +726,6 @@
 		else if (pid > 0)
 			return 0;
 
-		umask(0);
 		sid = setsid();
 		if (sid < 0)
 			return -1;
--- a/systemd/qcontrold.socket
+++ b/systemd/qcontrold.socket
@@ -1,5 +1,7 @@
 [Socket]
-ListenStream=/run/qcontrol.sock
+ListenStream=/run/qcontrol/control.sock
+DirectoryMode=0700
+SocketMode=0600
 
 [Install]
 WantedBy=sockets.target
PATCH3

    cat > "$pkg/0004-request-full-speed-on-ts41x-overtemperature.patch" <<'PATCH4'
qcontrol: request full fan speed immediately on TS-41x overtemperature

Use the existing full-speed threshold above 65 degrees for every valid
sample. The previous profile started at high speed and moved only one
step per sample from lower states, even above that threshold. Preserve
the existing hysteresis when temperatures fall.

Upstream: local TS-41x policy correction

--- a/examples/ts41x.lua
+++ b/examples/ts41x.lua
@@ -209,14 +209,19 @@
 --    - - < 32 < - - - < 35 < - - - < 45 < - - - < 55 < - - -
 function temp( temp )
 	logtemp(temp)
+	if temp > 65 then
+		if last_fan_setting ~= "full" then
+			setfan(temp, "full")
+		end
+		return
+	end
+
 	if last_fan_setting == "full" then
 		if temp < 55 then
 			setfan(temp, "high")
 		end
 	elseif last_fan_setting == "high" then
-		if temp > 65 then
-			setfan(temp, "full")
-		elseif temp < 45 then
+		if temp < 45 then
 			setfan(temp, "medium")
 		end
 	elseif last_fan_setting == "medium" then
PATCH4
}

write_common_files() {
    local ext=$1

    cat > "$ext/external.desc" <<'EOF'
name: TS410_MICRONAS
desc: Experimentelles MicroNAS fuer QNAP TS-410 (88F6281)
EOF

    cat > "$ext/Config.in" <<'EOF'
config BR2_PACKAGE_TS410_QCONTROL
	bool "TS-410 qcontrol (Luefter, LEDs, Tasten)"
	depends on BR2_USE_MMU
	depends on BR2_TOOLCHAIN_HAS_THREADS
	depends on BR2_PACKAGE_LUA_5_4
	help
	  qcontrol 0.5.7 mit TS-41x-Profil, Lua 5.4 und lokalen
	  Kompatibilitaets-/Sicherheits-Patches aus Revival OS v1.90.
	  Der Dienst wird durch die Projekt-Init-Skripte gestartet.
EOF

    cat > "$ext/external.mk" <<'EOF'
include $(BR2_EXTERNAL_TS410_MICRONAS_PATH)/package/ts410-qcontrol/ts410-qcontrol.mk
EOF

    write_qcontrol_package "$ext"

    cat > "$ext/configs/users.tbl" <<'EOF'
# username uid group gid password home shell groups comment
# Feste IDs, damit persistente Dateirechte bei spaeteren Builds stabil bleiben.
nas 1000 nas 1000 ! /home/nas /bin/false - NAS-Datenbenutzer
EOF

    cat > "$ext/board/dropbear-options.h" <<'EOF'
/* Nur Schluessel-Authentifizierung; keine Legacy-Krypto. */
#define DROPBEAR_SVR_PASSWORD_AUTH 0
#define DROPBEAR_SVR_PAM_AUTH 0
#define DROPBEAR_SVR_LOCALTCPFWD 1
#define DROPBEAR_SVR_REMOTETCPFWD 0
#define DROPBEAR_SVR_AGENTFWD 0
EOF

    cat > "$ext/board/busybox.fragment" <<'EOF'
CONFIG_SWITCH_ROOT=y
CONFIG_BLKID=y
CONFIG_FEATURE_BLKID_TYPE=y
CONFIG_MODPROBE=y
CONFIG_INSMOD=y
CONFIG_LSMOD=y
CONFIG_IP=y
CONFIG_IFCONFIG=y
CONFIG_ROUTE=y
CONFIG_UDHCPC=y
CONFIG_START_STOP_DAEMON=y
CONFIG_SETSID=y
CONFIG_CTTYHACK=y
CONFIG_SU=y
CONFIG_FDISK=y
CONFIG_LSBLK=y
CONFIG_KILLALL=y
CONFIG_PIDOF=y
CONFIG_POWEROFF=y
CONFIG_REBOOT=y
CONFIG_SHA256SUM=y
CONFIG_TIMEOUT=y
CONFIG_ZCIP=y
CONFIG_STAT=y
CONFIG_FEATURE_STAT_FORMAT=y
CONFIG_FEATURE_MOUNT_FLAGS=y
CONFIG_FEATURE_MOUNT_FSTAB=y
CONFIG_FEATURE_MOUNT_LABEL=y
CONFIG_TAR=y
CONFIG_FEATURE_TAR_FROM=y
CONFIG_FEATURE_TAR_GZIP=y
CONFIG_GUNZIP=y
CONFIG_WGET=y
EOF

    # Die Hardware-Basis ist von Revival OS v1.90 abgeleitet. Unnoetige
    # Treiber und das ungepatchte CESA-Offloading sind fuer diesen Laborstand
    # deaktiviert; Software-Krypto bleibt verfuegbar.
    cat > "$ext/board/ts410/linux.fragment" <<'EOF'
# Abgeleitet von Revival OS v1.90, buildroot/board/ts419/linux.fragment.
# Revival OS: https://github.com/LoreXaI/Revival-OS
# Dortige Originaldatei: GPL-3.0-or-later. Siehe THIRD_PARTY_NOTICES.md.
# LZMA verkleinert zImage fuer das 2-MiB-Slot deutlich; dafuer ist das
# Hostprogramm lzma (meist aus xz-utils) und etwas laengere Bootzeit nötig.
CONFIG_KERNEL_LZMA=y
# CONFIG_KERNEL_GZIP is not set
# CONFIG_KERNEL_BZIP2 is not set
# CONFIG_KERNEL_XZ is not set
# CONFIG_KERNEL_LZO is not set
# CONFIG_KERNEL_LZ4 is not set
# CONFIG_KERNEL_ZSTD is not set
# CONFIG_HIGHMEM is not set
# CONFIG_PROFILING is not set
# CONFIG_KPROBES is not set
# CONFIG_CPU_FREQ is not set
# CONFIG_ARCH_ORION5X is not set
# CONFIG_MACH_RD88F5182_DT is not set
# CONFIG_MACH_LINKSTATION_MINI is not set
# CONFIG_MACH_D2NET_DT is not set
# CONFIG_MACH_MSS2_DT is not set
CONFIG_ARM_APPENDED_DTB=y
# Leer lassen: Das Packaging-Skript haengt genau einen DTB manuell an.
CONFIG_ARM_APPENDED_DTB_FILE=""
CONFIG_ARM_ATAG_DTB_COMPAT=y
CONFIG_BLK_DEV_INITRD=y
CONFIG_RD_GZIP=y
CONFIG_DEVTMPFS=y
CONFIG_DEVTMPFS_MOUNT=y
CONFIG_SERIAL_8250=y
CONFIG_SERIAL_8250_CONSOLE=y
CONFIG_SERIAL_OF_PLATFORM=y
CONFIG_SERIAL_8250_NR_UARTS=2
CONFIG_SERIAL_8250_RUNTIME_UARTS=2
CONFIG_EXT4_FS=y
CONFIG_EXT4_FS_POSIX_ACL=y
CONFIG_TMPFS=y
CONFIG_TMPFS_POSIX_ACL=y
CONFIG_INOTIFY_USER=y
CONFIG_FUTEX=y
CONFIG_EPOLL=y
CONFIG_NET=y
CONFIG_PACKET=y
CONFIG_UNIX=y
CONFIG_INET=y
CONFIG_NETDEVICES=y
CONFIG_SCSI=y
CONFIG_ATA=y
CONFIG_SATA_MV=y
CONFIG_SATA_PMP=y
CONFIG_BLK_DEV_SD=y
CONFIG_MV643XX_ETH=y
CONFIG_MARVELL_PHY=y
CONFIG_PCI=y
CONFIG_USB=y
CONFIG_USB_EHCI_HCD=y
CONFIG_USB_EHCI_HCD_ORION=y
CONFIG_USB_STORAGE=y
# FAT nur fuer den manuellen Image-Transfer mit einem USB-Stick.
CONFIG_FAT_FS=y
CONFIG_VFAT_FS=y
CONFIG_NLS=y
CONFIG_NLS_CODEPAGE_437=y
CONFIG_NLS_ISO8859_1=y
CONFIG_I2C=y
CONFIG_I2C_CHARDEV=y
CONFIG_I2C_MV64XXX=y
CONFIG_MTD=y
CONFIG_MTD_BLOCK=y
CONFIG_MTD_SPI_NOR=y
CONFIG_SPI=y
CONFIG_SPI_ORION=y
CONFIG_GPIOLIB=y
CONFIG_GPIO_MVEBU=y
# Das mitgelieferte qcontrol-TS41x-Profil nutzt diese legacy GPIO-Schnittstelle.
CONFIG_GPIO_SYSFS=y
CONFIG_INPUT=y
CONFIG_INPUT_EVDEV=y
CONFIG_KEYBOARD_GPIO=y
CONFIG_THERMAL=y
CONFIG_RTC_CLASS=y
CONFIG_RTC_DRV_S35390A=y
CONFIG_WATCHDOG=y
CONFIG_ORION_WATCHDOG=y
# CONFIG_WATCHDOG_NOWAYOUT is not set
CONFIG_POWER_RESET=y
CONFIG_POWER_RESET_QNAP=y
CONFIG_KIRKWOOD_THERMAL=y
CONFIG_PCI_MVEBU=y
# Groesse und Laborumfang: nicht benoetigte Subsysteme reduzieren.
# CONFIG_DEBUG_KERNEL is not set
# CONFIG_DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT is not set
# CONFIG_DEBUG_FS is not set
# CONFIG_DEBUG_USER is not set
# CONFIG_MAGIC_SYSRQ is not set
# CONFIG_BLK_DEV_SR is not set
# CONFIG_CHR_DEV_SG is not set
# CONFIG_EEPROM_AT24 is not set
# CONFIG_MTD_CFI is not set
# CONFIG_MTD_JEDECPROBE is not set
# CONFIG_MTD_PHYSMAP is not set
# CONFIG_MTD_M25P80 is not set
# CONFIG_MTD_RAW_NAND is not set
# CONFIG_MTD_NAND_ORION is not set
# CONFIG_SENSORS_ADT7475 is not set
# CONFIG_SENSORS_G762 is not set
# CONFIG_SENSORS_LM63 is not set
# CONFIG_SENSORS_LM75 is not set
# CONFIG_SENSORS_LM85 is not set
# CONFIG_NEW_LEDS is not set
# CONFIG_LEDS_CLASS is not set
# CONFIG_LEDS_GPIO is not set
# CONFIG_LEDS_TRIGGERS is not set
# CONFIG_RTC_DRV_RS5C372 is not set
# CONFIG_RTC_DRV_PCF8563 is not set
# CONFIG_RTC_DRV_MV is not set
# CONFIG_USB_PRINTER is not set
# CONFIG_LIBERTAS is not set
# CONFIG_MWL8K is not set
# CONFIG_SOUND is not set
# CONFIG_FB is not set
# CONFIG_WLAN is not set
# CONFIG_CFG80211 is not set
# CONFIG_MAC80211 is not set
# CONFIG_MMC is not set
# CONFIG_SATA_AHCI is not set
# CONFIG_R8169 is not set
# CONFIG_NET_DSA is not set
# CONFIG_USB_XHCI_HCD is not set
# CONFIG_JFFS2_FS is not set
# CONFIG_CRAMFS is not set
# CONFIG_NFS_FS is not set
# CONFIG_ROOT_NFS is not set
# CONFIG_NFSD is not set
# CONFIG_MD is not set
# CONFIG_MV_XOR is not set
# CONFIG_CRYPTO_DEV_MARVELL_CESA is not set
# CONFIG_CRYPTO_USER_API_HASH is not set
# CONFIG_CRYPTO_USER_API_SKCIPHER is not set
EOF

    cat > "$ext/scripts/package-rescue-images.py" <<'PY'
#!/usr/bin/env python3
"""Packt Kernel+DTB und Initramfs in die originalen TS-41x-Slotgroessen."""
from hashlib import sha256
from pathlib import Path
import sys

KERNEL_SLOT = 2_097_152
ROOTFS1_SLOT = 9_437_184

def padded(name: str, data: bytes, slot: int, images: Path) -> None:
    if len(data) > slot:
        raise SystemExit(
            f"{name}: {len(data)} Bytes passen nicht in {slot} Bytes. "
            "Kernel-Fragment reduzieren und neu bauen; nichts flashen."
        )
    target = images / name
    target.write_bytes(data.ljust(slot, b"\0"))
    check = target.read_bytes()
    assert len(check) == slot and check[:len(data)] == data


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("Aufruf: package-rescue-images.py IMAGES_DIR")
    images = Path(sys.argv[1]).resolve()
    kernel = (images / "zImage").read_bytes()
    dtb = (images / "kirkwood-ts410-6281.dtb").read_bytes()
    initramfs = (images / "rootfs.cpio.gz").read_bytes()

    # Wie bei flash-kernel/Debian: DTB an zImage anhaengen. Der Stock-Loader
    # und die tatsaechliche Bootargs-Verarbeitung muessen am Geraet geprueft werden.
    padded("ts410-kernel-6281.bin", kernel + dtb, KERNEL_SLOT, images)
    padded("ts410-rootfs1.bin", initramfs, ROOTFS1_SLOT, images)

    names = [
        "zImage",
        "kirkwood-ts410-6281.dtb",
        "rootfs.cpio.gz",
        "ts410-kernel-6281.bin",
        "ts410-rootfs1.bin",
    ]
    lines = []
    for name in names:
        data = (images / name).read_bytes()
        lines.append(f"{sha256(data).hexdigest()}  {name}\n")
        print(f"{name}: {len(data)} Bytes")
    (images / "SHA256SUMS").write_text("".join(lines), encoding="ascii")


if __name__ == "__main__":
    main()
PY

    cat > "$ext/scripts/package-system-images.py" <<'PY'
#!/usr/bin/env python3
"""Prueft und hasht das Festplatten-Rootfs, ohne es zu veroeffentlichen."""
from hashlib import sha256
from pathlib import Path
import sys


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("Aufruf: package-system-images.py IMAGES_DIR")
    images = Path(sys.argv[1]).resolve()
    names = ["rootfs.ext4", "rootfs.tar.gz", "zImage", "kirkwood-ts410-6281.dtb"]
    lines = []
    for name in names:
        path = images / name
        if not path.is_file():
            raise SystemExit(f"Fehlende Image-Datei: {path}")
        digest = sha256()
        with path.open("rb") as handle:
            for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                digest.update(chunk)
        lines.append(f"{digest.hexdigest()}  {name}\n")
        print(f"{name}: {path.stat().st_size} Bytes")
    (images / "SHA256SUMS").write_text("".join(lines), encoding="ascii")


if __name__ == "__main__":
    main()
PY

    cat > "$ext/scripts/post-build-rescue.sh" <<'EOF'
#!/bin/sh
set -eu
TARGET=$1
EXT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)

install -d -m 700 "$TARGET/root/.ssh"
install -m 600 "$EXT/keys/authorized_keys" "$TARGET/root/.ssh/authorized_keys"
rm -rf "$TARGET/etc/dropbear"
install -d -m 700 "$TARGET/etc/dropbear"
# qcontrol bettet Lua ein; die separate Interpreter-CLI wird nicht benötigt.
rm -f "$TARGET/usr/bin/lua" "$TARGET/usr/bin/luac" \
    "$TARGET/usr/bin/lua5.4" "$TARGET/usr/bin/luac5.4"
chmod 755 "$TARGET/init" "$TARGET/etc/udhcpc.script"
EOF

    cat > "$ext/scripts/post-build-system.sh" <<'EOF'
#!/bin/sh
set -eu
TARGET=$1
EXT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)

install -d -m 700 "$TARGET/root/.ssh"
install -m 600 "$EXT/keys/authorized_keys" "$TARGET/root/.ssh/authorized_keys"
rm -rf "$TARGET/etc/dropbear"
install -d -m 700 "$TARGET/etc/dropbear"
# qcontrol bettet Lua ein; die separate Interpreter-CLI wird nicht benötigt.
rm -f "$TARGET/usr/bin/lua" "$TARGET/usr/bin/luac" \
    "$TARGET/usr/bin/lua5.4" "$TARGET/usr/bin/luac5.4"
install -d -m 755 "$TARGET/home/nas" "$TARGET/srv/data"
install -d -m 700 "$TARGET/var/lib/syncthing" "$TARGET/var/lib/samba/private"
install -d -m 755 "$TARGET/var/lib/samba" "$TARGET/var/cache/samba" "$TARGET/var/log/samba"

if [ -f "$EXT/packages/syncthing" ]; then
    install -m 755 "$EXT/packages/syncthing" "$TARGET/usr/bin/syncthing"
else
    rm -f "$TARGET/usr/bin/syncthing"
fi
EOF

    cat > "$ext/scripts/post-fakeroot-system.sh" <<'EOF'
#!/bin/sh
set -eu
TARGET=$1
# Feste UID/GID aus configs/users.tbl.
chown -R 1000:1000 "$TARGET/home/nas" "$TARGET/var/lib/syncthing"
chown 1000:1000 "$TARGET/srv/data"
chmod 700 "$TARGET/home/nas" "$TARGET/var/lib/syncthing"
chmod 770 "$TARGET/srv/data"
EOF

    cat > "$ext/scripts/post-image-rescue.sh" <<'EOF'
#!/bin/sh
set -eu
IMAGES=$1
EXT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
python3 "$EXT/scripts/package-rescue-images.py" "$IMAGES"
EOF

    cat > "$ext/scripts/post-image-system.sh" <<'EOF'
#!/bin/sh
set -eu
IMAGES=$1
EXT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
python3 "$EXT/scripts/package-system-images.py" "$IMAGES"
EOF

    # Eigener TS-410-DTS: Die Mainline-Datei kirkwood-ts419-6281.dts
    # inkludiert kirkwood-ts219.dtsi mit 512 MiB. Das TS-410 hat laut
    # QNAP 256 MiB. Spaeteres Überschreiben desselben Knotens ersetzt reg.
    # Die zwei SATA-Controllerports bleiben unveraendert; vier Bays haengen
    # zusaetzlich von Port-Multiplier-Erkennung und Verkabelung ab.
    mkdir -p "$ext/board/ts410/dts/marvell"
    cat > "$ext/board/ts410/dts/marvell/kirkwood-ts410-6281.dts" <<'EOF'
// SPDX-License-Identifier: GPL-2.0
/*
 * QNAP TS-410 with Marvell 88F6281, experimental MicroNAS variant.
 *
 * Derived from mainline kirkwood-ts419-6281.dts and its includes.
 * The included kirkwood-ts219.dtsi declares 512 MiB; the TS-410 has
 * 256 MiB according to QNAP. Keep the original compatible strings so
 * existing Kirkwood/QNAP drivers match exactly as before.
 */

/dts-v1/;

#include "kirkwood.dtsi"
#include "kirkwood-6281.dtsi"
#include "kirkwood-ts219.dtsi"
#include "kirkwood-ts419.dtsi"

/ {
	model = "QNAP TS-410 (88F6281)";

	memory {
		device_type = "memory";
		reg = <0x00000000 0x10000000>;
	};
};

&ethphy0 { reg = <8>; };
&ethphy1 { reg = <0>; };
EOF

    write_defconfigs "$ext"
    write_rescue_overlay "$ext"
    write_system_overlay "$ext"
    write_notices "$ext"

    find "$ext/overlay" -type d -exec chmod 755 {} +
    find "$ext/overlay" -type f -exec chmod 644 {} +
    chmod 755 "$ext/overlay/rescue/init" "$ext/overlay/rescue/etc/udhcpc.script"
    chmod 755 "$ext/overlay/system/etc/udhcpc.script" \
        "$ext/overlay/system/etc/init.d/S30qcontrol" \
        "$ext/overlay/system/etc/init.d/S40network" \
        "$ext/overlay/system/etc/init.d/S91smb" \
        "$ext/overlay/system/etc/init.d/S95syncthing"
    chmod 755 "$ext/scripts/"*.sh "$ext/scripts/"*.py
}

write_defconfigs() {
    local ext=$1
    local common
    common='BR2_arm=y
BR2_arm926t=y
BR2_TOOLCHAIN_EXTERNAL=y
BR2_TOOLCHAIN_EXTERNAL_BOOTLIN=y
BR2_TOOLCHAIN_EXTERNAL_BOOTLIN_ARMV5_EABI_GLIBC_STABLE=y
BR2_REPRODUCIBLE=y
BR2_DOWNLOAD_FORCE_CHECK_HASHES=y
BR2_OPTIMIZE_S=y
BR2_TARGET_GENERIC_GETTY_PORT="ttyS0"
# BR2_TARGET_ENABLE_ROOT_LOGIN is not set
BR2_TARGET_GENERIC_PASSWD_SHA512=y
BR2_TARGET_GENERIC_REMOUNT_ROOTFS_RW=y
BR2_ROOTFS_DEVICE_CREATION_DYNAMIC_MDEV=y
BR2_LINUX_KERNEL=y
BR2_LINUX_KERNEL_CUSTOM_VERSION=y
BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="__KERNEL_VERSION__"
BR2_LINUX_KERNEL_DEFCONFIG="mvebu_v5"
BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/board/ts410/linux.fragment"
BR2_LINUX_KERNEL_DTS_SUPPORT=y
BR2_LINUX_KERNEL_CUSTOM_DTS_DIR="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/board/ts410/dts"
BR2_LINUX_KERNEL_ZIMAGE=y
# BR2_LINUX_KERNEL_INSTALL_TARGET is not set
BR2_PACKAGE_BUSYBOX_CONFIG_FRAGMENT_FILES="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/board/busybox.fragment"
BR2_PACKAGE_DROPBEAR=y
# BR2_PACKAGE_DROPBEAR_CLIENT is not set
BR2_PACKAGE_DROPBEAR_DISABLE_REVERSEDNS=y
# BR2_PACKAGE_DROPBEAR_LEGACY_CRYPTO is not set
# BR2_PACKAGE_DROPBEAR_SMALL is not set
BR2_PACKAGE_DROPBEAR_LOCALOPTIONS_FILE="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/board/dropbear-options.h"
BR2_PACKAGE_LUA=y
BR2_PACKAGE_LUA_5_4=y
BR2_PACKAGE_TS410_QCONTROL=y
BR2_PACKAGE_E2FSPROGS=y
BR2_PACKAGE_MTD=y
# BR2_PACKAGE_MTD_LSMTD is not set
# BR2_PACKAGE_MTD_MTD_DEBUG is not set
# BR2_PACKAGE_MTD_NANDTEST is not set
# BR2_PACKAGE_MTD_NANDWRITE is not set
# BR2_PACKAGE_MTD_UBIATTACH is not set
# BR2_PACKAGE_MTD_UBIDETACH is not set
# BR2_PACKAGE_MTD_UBIFORMAT is not set
# BR2_PACKAGE_MTD_UBIMKVOL is not set
# BR2_PACKAGE_MTD_UBINIZE is not set
# BR2_PACKAGE_MTD_UBIRENAME is not set
# BR2_PACKAGE_MTD_UBIRMVOL is not set
# BR2_PACKAGE_MTD_UBIRSVOL is not set
# BR2_PACKAGE_MTD_UBIUPDATEVOL is not set
'
    common=${common//__KERNEL_VERSION__/$KERNEL_VERSION}

    {
        printf '%s\n' "$common"
        cat <<'EOF'
BR2_TARGET_GENERIC_HOSTNAME="ts410-rescue"
BR2_INIT_NONE=y
BR2_PACKAGE_BUSYBOX=y
BR2_ROOTFS_OVERLAY="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/overlay/rescue"
BR2_ROOTFS_POST_BUILD_SCRIPT="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/scripts/post-build-rescue.sh"
BR2_ROOTFS_POST_IMAGE_SCRIPT="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/scripts/post-image-rescue.sh"
BR2_TARGET_ROOTFS_CPIO=y
BR2_TARGET_ROOTFS_CPIO_GZIP=y
# BR2_TARGET_ROOTFS_TAR is not set
EOF
    } > "$ext/configs/ts410_rescue_defconfig"

    {
        printf '%s\n' "$common"
        cat <<'EOF'
BR2_TARGET_GENERIC_HOSTNAME="ts410-micronas"
BR2_TARGET_GENERIC_ISSUE="TS-410 MicroNAS Lab - nur fuer autorisierte Tests"
BR2_INIT_BUSYBOX=y
# Netzwerk kommt aus overlay/system/etc/init.d/S40network (beide LAN-Ports).
BR2_ROOTFS_USERS_TABLES="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/configs/users.tbl"
BR2_ROOTFS_OVERLAY="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/overlay/system"
BR2_ROOTFS_POST_BUILD_SCRIPT="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/scripts/post-build-system.sh"
BR2_ROOTFS_POST_FAKEROOT_SCRIPT="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/scripts/post-fakeroot-system.sh"
BR2_ROOTFS_POST_IMAGE_SCRIPT="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/scripts/post-image-system.sh"
BR2_TARGET_ROOTFS_EXT2=y
BR2_TARGET_ROOTFS_EXT2_4=y
BR2_TARGET_ROOTFS_EXT2_SIZE="2G"
BR2_TARGET_ROOTFS_EXT2_INODES=0
BR2_TARGET_ROOTFS_EXT2_RESBLKS=1
BR2_TARGET_ROOTFS_EXT2_LABEL="TS410ROOT"
BR2_TARGET_ROOTFS_TAR=y
BR2_TARGET_ROOTFS_TAR_GZIP=y
BR2_PACKAGE_SAMBA4=y
# BR2_PACKAGE_SAMBA4_AD_DC is not set
# BR2_PACKAGE_SAMBA4_ADS is not set
# BR2_PACKAGE_SAMBA4_SMBTORTURE is not set
BR2_PACKAGE_RSYNC=y
BR2_PACKAGE_SMARTMONTOOLS=y
EOF
    } > "$ext/configs/ts410_system_defconfig"
}

write_rescue_overlay() {
    local ext=$1
    mkdir -p "$ext/overlay/rescue/etc" "$ext/overlay/rescue/root" "$ext/overlay/rescue/newroot"

    cat > "$ext/overlay/rescue/init" <<'EOF'
#!/bin/sh
# Rettungs-Init: flasht, partitioniert und formatiert nichts.
export PATH=/sbin:/bin:/usr/sbin:/usr/bin
mount -t proc proc /proc 2>/dev/null || true
mount -t sysfs sysfs /sys 2>/dev/null || true
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mkdir -p /run/qcontrol /tmp /root/.ssh /etc/dropbear /newroot /mnt /media
chmod 1777 /tmp
chmod 700 /root /root/.ssh /etc/dropbear /run/qcontrol
hostname ts410-rescue

for module in sata_mv sd_mod ext4 mv643xx_eth marvell mtdblock; do
    modprobe "$module" 2>/dev/null || true
done

start_qcontrol() {
    QCONTROL_OK=0
    QPID=""
    rm -f /run/qcontrol.pid
    if ! qcontrol --direct fanspeed full; then
        echo "FEHLER: Luefter konnte nicht auf voll gestellt werden. Kein Root-Umschalt." > /run/qcontrol-status
        qcontrol --direct statusled redon 2>/dev/null || true
        return 1
    fi

    # Foreground-Modus plus PID-Datei: kein ungepruefter Doppelstart.
    start-stop-daemon -S -q -b -m -p /run/qcontrol.pid \
        -x /usr/sbin/qcontrol -- -f
    sleep 1
    if [ -s /run/qcontrol.pid ]; then
        QPID=$(cat /run/qcontrol.pid 2>/dev/null || true)
    fi
    if [ -n "$QPID" ] && kill -0 "$QPID" 2>/dev/null && \
       [ -S /run/qcontrol/control.sock ]; then
        QCONTROL_OK=1
        echo "OK: qcontrol laeuft; Luefter zunaechst auf voll." > /run/qcontrol-status
        qcontrol statusled greenon 2>/dev/null || true
        qcontrol buzzer short 2>/dev/null || true
        return 0
    fi

    echo "FEHLER: qcontrol-Dienst fehlt; Luefter bleibt auf voll, kein Root-Umschalt." > /run/qcontrol-status
    qcontrol --direct statusled redon 2>/dev/null || true
    return 1
}

stop_qcontrol() {
    if [ -s /run/qcontrol.pid ]; then
        start-stop-daemon -K -q -p /run/qcontrol.pid 2>/dev/null || true
    fi
    rm -f /run/qcontrol.pid
}

start_qcontrol || true

ACTIVE_IFACE=""
for iface in eth0 eth1; do
    [ -d "/sys/class/net/$iface" ] || continue
    ip link set "$iface" up
    udhcpc -i "$iface" -n -q -s /etc/udhcpc.script \
        -p "/run/udhcpc.$iface.pid" 2>/dev/null || true
    if ip addr show dev "$iface" | grep -q 'inet '; then
        [ -n "$ACTIVE_IFACE" ] || ACTIVE_IFACE=$iface
    fi
done

if [ -z "$ACTIVE_IFACE" ]; then
    ACTIVE_IFACE=eth0
    ip link set eth0 up
    ip addr add 192.168.1.100/24 dev eth0 2>/dev/null || true
fi

# Hostschluessel liegen nur im RAM. Passwort-Login ist deaktiviert.
dropbear -E -R -s -g -p 22

printf '\nTS-410 MicroNAS Rescue\n'
printf 'Aktive Schnittstelle: %s\n' "$ACTIVE_IFACE"
ip -4 addr show
printf 'SSH: root@<IP>, nur mit dem projekt-eigenen Schluessel.\n'
printf 'Alles hier liegt im RAM; kein persistenter Rettungszustand.\n'
printf 'Luefterstatus: '
cat /run/qcontrol-status
printf '\n'

ROOTDEV=""
if [ "$QCONTROL_OK" -eq 1 ]; then
    ROOTDEV=$(blkid 2>/dev/null | \
        sed -n 's#^\(/dev/[^:]*\):.*LABEL="TS410ROOT".*#\1#p' | head -n 1)
else
    printf 'Root-Umschalt wegen fehlender Luefterkontrolle uebersprungen.\n'
fi

if [ -n "$ROOTDEV" ]; then
    printf 'Gefundene Systempartition: %s\n' "$ROOTDEV"
    if mount -o ro "$ROOTDEV" /newroot; then
        if [ -x /newroot/sbin/init ]; then
            MOUNTS_OK=1
            mkdir -p /newroot/proc /newroot/sys /newroot/dev
            mount -t proc proc /newroot/proc || MOUNTS_OK=0
            mount -t sysfs sysfs /newroot/sys || MOUNTS_OK=0
            mount -t devtmpfs devtmpfs /newroot/dev || MOUNTS_OK=0
            SWITCH_TRIED=0
            if [ "$MOUNTS_OK" -eq 1 ]; then
                SWITCH_TRIED=1
                stop_qcontrol
                killall dropbear 2>/dev/null || true
                printf 'Umschalten auf das Festplatten-System.\n'
                switch_root /newroot /sbin/init
                printf 'FEHLER: switch_root wurde abgebrochen. Rettung wird wiederhergestellt.\n'
            fi
            umount /newroot/proc /newroot/sys /newroot/dev 2>/dev/null || true
            umount /newroot 2>/dev/null || true
            if [ "$SWITCH_TRIED" -eq 1 ]; then
                start_qcontrol || true
                dropbear -E -R -s -g -p 22 2>/dev/null || true
            fi
        else
            umount /newroot 2>/dev/null || true
            printf 'Root gefunden, aber /sbin/init fehlt. Rettung bleibt aktiv.\n'
        fi
    else
        printf 'Root-Mount fehlgeschlagen. Rettung bleibt aktiv.\n'
    fi
elif [ "$QCONTROL_OK" -eq 1 ]; then
    printf 'Keine Partition mit Label TS410ROOT gefunden. Rettung bleibt aktiv.\n'
fi

# Bewusst keine automatische Installation. Bei fehlender serieller Konsole
# ist SSH der Zugangsweg; die Konsole bleibt nur ein zusaetzlicher Notzugang.
while true; do
    setsid cttyhack sh
    sleep 1
done
EOF

    cat > "$ext/overlay/rescue/etc/udhcpc.script" <<'EOF'
#!/bin/sh
case "${1:-}" in
    deconfig)
        ifconfig "$interface" 0.0.0.0 up 2>/dev/null || true
        ;;
    bound|renew)
        if [ -n "${subnet:-}" ]; then
            ifconfig "$interface" "$ip" netmask "$subnet" up
        else
            ifconfig "$interface" "$ip" up
        fi
        if [ -n "${router:-}" ]; then
            route del default 2>/dev/null || true
            for gateway in $router; do
                route add default gw "$gateway" dev "$interface" 2>/dev/null || true
                break
            done
        fi
        RESOLV=/etc/resolv.conf
        TMP="/tmp/resolv.conf.$interface.$$"
        touch "$RESOLV"
        grep -v "# $interface\$" "$RESOLV" > "$TMP" 2>/dev/null || true
        cat "$TMP" > "$RESOLV"
        rm -f "$TMP"
        if [ -n "${search:-}" ]; then
            echo "search $search # $interface" >> "$RESOLV"
        elif [ -n "${domain:-}" ]; then
            echo "search $domain # $interface" >> "$RESOLV"
        fi
        for server in ${dns:-}; do
            echo "nameserver $server # $interface" >> "$RESOLV"
        done
        ;;
esac
exit 0
EOF
}

write_system_overlay() {
    local ext=$1
    mkdir -p "$ext/overlay/system/etc/init.d" "$ext/overlay/system/etc/default" \
        "$ext/overlay/system/etc/samba" "$ext/overlay/system/etc/qcontrol.d"

    cat > "$ext/overlay/system/etc/fstab" <<'EOF'
proc /proc proc defaults 0 0
sysfs /sys sysfs defaults 0 0
devtmpfs /dev devtmpfs defaults 0 0
tmpfs /run tmpfs mode=0755,nosuid,nodev,size=32M 0 0
tmpfs /tmp tmpfs mode=1777,nosuid,nodev,size=64M 0 0
LABEL=TS410DATA /srv/data ext4 defaults,noatime 0 2
EOF

    cp "$ext/overlay/rescue/etc/udhcpc.script" "$ext/overlay/system/etc/udhcpc.script"

    cat > "$ext/overlay/system/etc/init.d/S30qcontrol" <<'EOF'
#!/bin/sh
PIDFILE=/run/qcontrol.pid
SOCKET=/run/qcontrol/control.sock

case "${1:-}" in
    start)
        if [ -s "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
            exit 0
        fi
        rm -f "$PIDFILE"
        mkdir -p /run/qcontrol
        chmod 700 /run/qcontrol
        if ! qcontrol --direct fanspeed full; then
            echo "qcontrol: Luefter konnte nicht auf voll gestellt werden." >&2
            echo "FEHLER: kein qcontrol; Luefterzustand unbekannt." > /run/qcontrol-status
            exit 1
        fi
        start-stop-daemon -S -q -b -m -p "$PIDFILE" \
            -x /usr/sbin/qcontrol -- -f
        sleep 1
        if [ -s "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null && \
           [ -S "$SOCKET" ]; then
            echo "OK: qcontrol laeuft; temperaturaabhaengige Lueftersteuerung aktiv." > /run/qcontrol-status
            exit 0
        fi
        echo "qcontrol: Dienst nicht gestartet; Luefter bleibt auf voll." >&2
        echo "FEHLER: qcontrol-Dienst fehlt; Luefter bleibt auf voll." > /run/qcontrol-status
        exit 1
        ;;
    stop)
        if [ -s "$PIDFILE" ]; then
            start-stop-daemon -K -q -p "$PIDFILE" 2>/dev/null || true
        fi
        rm -f "$PIDFILE"
        ;;
    restart)
        "$0" stop
        "$0" start
        ;;
    status)
        cat /run/qcontrol-status 2>/dev/null || true
        if [ -s "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
            echo "qcontrol laeuft mit PID $(cat "$PIDFILE")."
        else
            echo "qcontrol laeuft nicht."
            exit 1
        fi
        ;;
    *)
        echo "Aufruf: $0 {start|stop|restart|status}" >&2
        exit 1
        ;;
esac
EOF

    cat > "$ext/overlay/system/etc/init.d/S40network" <<'EOF'
#!/bin/sh
# DHCP auf beiden Ports; die Portnummerierung kann von QTS abweichen.
case "${1:-}" in
    start)
        for iface in eth0 eth1; do
            [ -d "/sys/class/net/$iface" ] || continue
            ip link set "$iface" up
            # Ohne -q bleibt udhcpc fuer die Lease-Verlaengerung aktiv und
            # daemonisiert sich nach dem ersten Lease selbst.
            udhcpc -i "$iface" -n -s /etc/udhcpc.script \
                -p "/run/udhcpc.$iface.pid" 2>/dev/null
        done
        ;;
    stop)
        for pidfile in /run/udhcpc.*.pid; do
            [ -f "$pidfile" ] || continue
            kill "$(cat "$pidfile")" 2>/dev/null || true
            rm -f "$pidfile"
        done
        ;;
    restart)
        "$0" stop
        "$0" start
        ;;
    *)
        echo "Aufruf: $0 {start|stop|restart}" >&2
        exit 1
        ;;
esac
EOF

    cat > "$ext/overlay/system/etc/default/dropbear" <<'EOF'
# Buildroots S50dropbear ergaenzt -R fuer persistente Hostschluessel.
DROPBEAR_ARGS="-E -s -g -p 22"
EOF

    cat > "$ext/overlay/system/etc/samba/smb.conf" <<'EOF'
[global]
   workgroup = WORKGROUP
   server string = TS-410 MicroNAS Lab
   security = user
   map to guest = Never
   passdb backend = tdbsam
   private dir = /var/lib/samba/private
   state directory = /var/lib/samba
   cache directory = /var/cache/samba
   server min protocol = SMB2
   server max protocol = SMB3
   disable netbios = yes
   smb ports = 445
   load printers = no
   disable spoolss = yes
   printing = bsd
   printcap name = /dev/null
   unix extensions = no
   log file = /var/log/samba/log.%m
   max log size = 1000

[data]
   path = /srv/data
   valid users = nas
   read only = no
   browseable = yes
   guest ok = no
   force user = nas
   force group = nas
   create mask = 0660
   directory mask = 0770
EOF

    cat > "$ext/overlay/system/etc/init.d/S91smb" <<'EOF'
#!/bin/sh
# Nur SMB2/SMB3 ueber TCP/445, kein NMB/NetBIOS-Dienst.
case "${1:-}" in
    start)
        if ! grep -q ' /srv/data ' /proc/mounts; then
            echo "SMB nicht gestartet: LABEL=TS410DATA ist nicht unter /srv/data gemountet."
            exit 0
        fi
        mkdir -p /var/log/samba /var/run/samba
        smbd -D
        ;;
    stop)
        killall smbd 2>/dev/null || true
        killall nmbd 2>/dev/null || true
        ;;
    restart)
        "$0" stop
        "$0" start
        ;;
    reload)
        killall -HUP smbd 2>/dev/null || true
        ;;
    *)
        echo "Aufruf: $0 {start|stop|restart|reload}" >&2
        exit 1
        ;;
esac
EOF

    cat > "$ext/overlay/system/etc/init.d/S95syncthing" <<'EOF'
#!/bin/sh
# Optionaler Dienst; ohne selbst gebautes Binary ist er ein No-op.
[ -x /usr/bin/syncthing ] || exit 0
PIDFILE=/run/syncthing.pid

case "${1:-}" in
    start)
        if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
            exit 0
        fi
        export HOME=/var/lib/syncthing
        export GOMEMLIMIT=128MiB
        export GOGC=50
        export GOMAXPROCS=1
        start-stop-daemon -S -q -b -m -p "$PIDFILE" -c nas:nas \
            -x /usr/bin/syncthing -- --home=/var/lib/syncthing serve \
            --gui-address=127.0.0.1:8384 \
            --no-browser --no-upgrade --no-restart \
            --log-file=/var/lib/syncthing/syncthing.log \
            --log-max-size=1048576 --log-max-old-files=1
        ;;
    stop)
        if [ -f "$PIDFILE" ]; then
            start-stop-daemon -K -q -p "$PIDFILE" 2>/dev/null || true
            rm -f "$PIDFILE"
        fi
        ;;
    restart)
        "$0" stop
        "$0" start
        ;;
    *)
        echo "Aufruf: $0 {start|stop|restart}" >&2
        exit 1
        ;;
esac
EOF
}

write_notices() {
    local ext=$1
    cat > "$ext/THIRD_PARTY_NOTICES.md" <<'EOF'
# Drittquellen und Lizenzen

Dieses Laborprojekt ist keine Distribution mit eigener Support- oder
Sicherheitszusage. Die gebauten Komponenten unterliegen ihren jeweiligen
Lizenzen. Vor einer Weitergabe müssen die vollständigen Lizenztexte und
Quelltextangebote mitgeliefert werden.

- Buildroot 2025.02.20: https://buildroot.org/ und https://github.com/buildroot/buildroot
- Linux 6.12.117: https://www.kernel.org/ und https://github.com/torvalds/linux
  Der Hash steht in Buildroot 2025.02.20 linux/linux.hash.
- Eigener Device Tree `marvell/kirkwood-ts410-6281`: von Mainline Linux
  `kirkwood-ts419-6281.dts` sowie `kirkwood-ts219.dtsi` und
  `kirkwood-ts419.dtsi` abgeleitet, GPL-2.0; die inkludierten Dateien
  tragen ihre eigenen GPL-Vermerke. Die eigene Aenderung setzt
  den Speicher auf 256 MiB und den Modellnamen auf TS-410.
  https://github.com/torvalds/linux/blob/master/arch/arm/boot/dts/marvell/kirkwood-ts419-6281.dts
- Kernel-Fragment abgeleitet aus Revival OS v1.90:
  https://github.com/LoreXaI/Revival-OS/blob/v1.90/buildroot/board/ts419/linux.fragment
  Revival OS steht unter GPL-3.0-or-later; die Projektdateien sind entsprechend
  zu kennzeichnen. Revival OS selbst zielt auf TS-419P+/6282, nicht auf TS-410.
- qcontrol 0.5.7: GPL-3.0-or-later,
  https://www.hellion.org.uk/qcontrol/ und
  https://www.hellion.org.uk/qcontrol/releases/0.5.7/qcontrol-0.5.7.tar.xz
- Vier qcontrol-Patches und das TS-41x-Profil stammen aus Revival OS v1.90:
  https://github.com/LoreXaI/Revival-OS/tree/v1.90/buildroot/package/revival-qcontrol
  Sie betreffen Lua 5.4, den ersten Temperaturwert, einen privaten Socket und
  sofortige volle Luefterdrehzahl ueber 65 °C.
- Bootlin-Toolchain `armv5-eabi-glibc-stable`: https://toolchains.bootlin.com/
- BusyBox, Dropbear, Lua, Samba, e2fsprogs, mtd-utils, rsync und smartmontools:
  jeweils die im Buildroot-Paket ausgewiesenen Lizenzen.
- Optionales Syncthing v2.2.0: MPL-2.0,
  https://github.com/syncthing/syncthing/releases/tag/v2.2.0

Die offiziellen Syncthing-Build-Workflows setzen für ARM `GOARM=6`:
https://github.com/syncthing/syncthing/blob/v2.2.0/.github/workflows/build-syncthing.yaml
Dieser Generator kompiliert den optionalen Eigenbau stattdessen mit `GOARM=5`
und `CGO_ENABLED=0` (modernc-sqlite). Das ist ein experimenteller Port.
EOF

    cat > "$ext/README.md" <<'EOF'
# TS-410 MicroNAS Lab

Experimenteller Buildroot-Aussenbaum fuer ausschliesslich QNAP TS-410 mit
Marvell 88F6281/ARMv5TE. Nicht fuer TS-410U, TS-419P+ oder andere 6282-Modelle.

## Build auf einem x86_64-Linux-Rechner

Die herunterladbare Bootlin-External-Toolchain wird von Buildroot nur auf
x86_64-Hosts angeboten. Auf anderen Hostarchitekturen bricht der Build mit
einer ausdruecklichen Meldung ab.

~~~sh
bash ./build-ts410-micronas.sh init ./ts410-lab
bash ./build-ts410-micronas.sh check ./ts410-lab
bash ./build-ts410-micronas.sh all ./ts410-lab
~~~

`check` ersetzt keinen Build: Es prueft Shell-/Python-Syntax, Pflichtdateien,
Slot-Konstanten und das Fehlen automatischer Flash-/Formatierbefehle im
Rettungs-Init.

Optional mit experimentellem Syncthing-Eigenbau fuer ARMv5:

~~~sh
WITH_SYNCTHING=1 bash ./build-ts410-micronas.sh all ./ts410-lab
~~~

Voraussetzungen sind unter anderem Bash, Python 3, curl, make, lzma
(meist aus xz-utils), ssh-keygen, die Buildroot-Hostpakete und genug freier
Speicher. Die Cross-Toolchain lädt Buildroot selbst von Bootlin.
Fuer Syncthing zusaetzlich Go 1.26.2 oder neuer. Die genauen Hostpakete hängen
von der Linux-Distribution ab; siehe Buildroot-Handbuch.

## Ausgaben

- `output/rescue/images/ts410-kernel-6281.bin`: zImage plus 6281-DTB, auf
  exakt 2 MiB aufgefuellt; die Groessenpruefung stoppt bei Ueberlauf.
- `output/rescue/images/ts410-rootfs1.bin`: Rettungs-Initramfs, auf exakt
  9 MiB aufgefuellt.
- `output/system/images/rootfs.ext4`: 2-GiB-ext4-Systemimage, Label TS410ROOT.
- `output/system/images/rootfs.tar.gz`: dieselbe Systembasis als Tar fuer eine
  manuelle Installation.
- `output/BUILD-INFO.txt`: Versionen, Pruefsummen und Teststatus.

## Sicherheits- und Teststatus

Das Skript flasht, partitioniert und formatiert nichts. Es erzeugt auch kein
automatisches Installationsprogramm. Vor einem Zugriff auf den Flash sind eine
vollstaendige Datensicherung, MTD0-MTD5-Sicherungen und ein getesteter
QNAP-TFTP-Rueckweg Pflicht. Die erzeugten Images sind nicht kompiliert oder
hardwaregetestet, nur weil dieser Aussenbaum vorliegt.

SSH ist schluesselbasiert. Der private Schluessel liegt unter `keys/` und muss
gesichert, aber nicht weitergegeben werden. `keys/authorized_keys` kann durch
genau einen eigenen öffentlichen Schluessel ersetzt werden.

qcontrol setzt den Luefter vor dem Root-Umschalt nachweisbar auf `full` und
startet danach die temperaturgesteuerte Regelung. Ohne funktionierenden
qcontrol-Dienst bleibt das Rettungssystem aktiv. Den Status pruefst du mit
`cat /run/qcontrol-status` und `/etc/init.d/S30qcontrol status`.

SMB wird erst nach manueller Anlage des Samba-Passworts fuer `nas` nutzbar.
Syncthing ist optional, lokale GUI nur ueber SSH-Tunnel. Luefter, LEDs, RTC,
Poweroff, beide LAN-Ports, alle vier SATA-Bays und der Root-Umschaltvorgang
sind am echten TS-410 zu qualifizieren. Der eigene DTS basiert auf dem
Mainline-DTS `kirkwood-ts419-6281`, das Debian auch fuer TS-410/6281
verwendet; er ueberschreibt dessen 512-MiB-Angabe mit den laut QNAP
vorhandenen 256 MiB. Die vier Bays hinter zwei SATA-Controllerports und
die Port-Multiplier-Erkennung sind trotzdem ungetestet.
Nicht als produktives oder internet-exponiertes NAS verwenden.

Siehe `THIRD_PARTY_NOTICES.md` fuer Quellen und Lizenzen.
EOF
}

init_project() {
    local ext=$1
    need_cmd ssh-keygen
    need_cmd python3

    if [ -d "$ext" ] && [ -n "$(find "$ext" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]; then
        die "Projektverzeichnis ist nicht leer: $ext"
    fi

    mkdir -p "$ext"/{configs,keys,packages,scripts,work,dl,output}
    mkdir -p "$ext/board/ts410" "$ext/overlay/rescue" "$ext/overlay/system"

    if [ ! -f "$ext/keys/id_ed25519" ]; then
        ssh-keygen -q -t ed25519 -N '' -C 'ts410-micronas-admin' -f "$ext/keys/id_ed25519"
    fi
    cp "$ext/keys/id_ed25519.pub" "$ext/keys/authorized_keys"
    chmod 700 "$ext/keys"
    chmod 600 "$ext/keys/id_ed25519"
    chmod 644 "$ext/keys/id_ed25519.pub" "$ext/keys/authorized_keys"

    write_common_files "$ext"
    printf 'Projekt erzeugt: %s\n' "$ext"
    printf 'Privater SSH-Schluessel: %s\n' "$ext/keys/id_ed25519"
    printf 'Öffentlicher Schlüssel: %s\n' "$ext/keys/authorized_keys"
    printf 'Noch nichts geflasht oder formatiert.\n'
}

require_project() {
    local ext=$1
    [ -f "$ext/external.desc" ] || die "Kein MicroNAS-Projekt: $ext (zuerst init ausführen)"
    [ -f "$ext/keys/authorized_keys" ] || die "keys/authorized_keys fehlt"
    [ "$(wc -l < "$ext/keys/authorized_keys")" -eq 1 ] || die "authorized_keys muss genau eine Zeile enthalten"
    grep -Eq '^ssh-(ed25519|rsa) [A-Za-z0-9+/=]+' "$ext/keys/authorized_keys" || \
        die "authorized_keys enthält keinen unterstützten öffentlichen SSH-Schlüssel"
}

check_project() {
    local ext=$1
    local script
    require_project "$ext"
    need_cmd python3

    for script in \
        "$ext/overlay/rescue/init" \
        "$ext/overlay/rescue/etc/udhcpc.script" \
        "$ext/overlay/system/etc/udhcpc.script" \
        "$ext/overlay/system/etc/init.d/S30qcontrol" \
        "$ext/overlay/system/etc/init.d/S40network" \
        "$ext/overlay/system/etc/init.d/S91smb" \
        "$ext/overlay/system/etc/init.d/S95syncthing" \
        "$ext/scripts/post-build-rescue.sh" \
        "$ext/scripts/post-build-system.sh" \
        "$ext/scripts/post-fakeroot-system.sh" \
        "$ext/scripts/post-image-rescue.sh" \
        "$ext/scripts/post-image-system.sh"
    do
        [ -f "$script" ] || die "Pflichtdatei fehlt: $script"
        sh -n "$script" || die "Shell-Syntaxfehler: $script"
    done

    python3 - "$ext" "$KERNEL_VERSION" <<'PY'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
kernel_version = sys.argv[2]
required = [
    "external.desc", "external.mk", "Config.in",
    "configs/ts410_rescue_defconfig", "configs/ts410_system_defconfig",
    "package/ts410-qcontrol/ts410-qcontrol.mk",
    "package/ts410-qcontrol/ts410-qcontrol.hash",
    "board/ts410/linux.fragment", "board/busybox.fragment",
    "board/ts410/dts/marvell/kirkwood-ts410-6281.dts",
]
for name in required:
    if not (root / name).is_file():
        raise SystemExit(f"Pflichtdatei fehlt: {name}")

for path in (root / "scripts").glob("*.py"):
    compile(path.read_bytes(), str(path), "exec")

for name in ("ts410_rescue_defconfig", "ts410_system_defconfig"):
    text = (root / "configs" / name).read_text()
    for symbol in (
        f'BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="{kernel_version}"',
        "BR2_LINUX_KERNEL_ZIMAGE=y",
        'BR2_LINUX_KERNEL_CUSTOM_DTS_DIR="$(BR2_EXTERNAL_TS410_MICRONAS_PATH)/board/ts410/dts"',
        "BR2_PACKAGE_TS410_QCONTROL=y",
        "BR2_PACKAGE_LUA_5_4=y",
        "BR2_DOWNLOAD_FORCE_CHECK_HASHES=y",
    ):
        if symbol not in text:
            raise SystemExit(f"{name}: fehlender Eintrag {symbol}")
    if "BR2_LINUX_KERNEL_INSTALL_TARGET=y" in text:
        raise SystemExit(f"{name}: INSTALL_TARGET wuerde das Rescue-Initramfs vergroessern")
    if "BR2_LINUX_KERNEL_APPENDED_ZIMAGE=y" in text:
        raise SystemExit(f"{name}: Doppelt angehaengter DTB; Packaging haengt bereits einen an")

dts = (root / "board/ts410/dts/marvell/kirkwood-ts410-6281.dts").read_text()
for required_text in (
    '#include "kirkwood-ts219.dtsi"',
    '#include "kirkwood-ts419.dtsi"',
    "reg = <0x00000000 0x10000000>;",
    'model = "QNAP TS-410 (88F6281)";',
):
    if required_text not in dts:
        raise SystemExit(f"TS-410-DTS: erwartete Angabe fehlt: {required_text}")
fragment = (root / "board/ts410/linux.fragment").read_text()
for required_text in (
    "CONFIG_KERNEL_LZMA=y",
    "# CONFIG_HIGHMEM is not set",
    'CONFIG_ARM_APPENDED_DTB_FILE=""',
):
    if required_text not in fragment:
        raise SystemExit(f"Kernel-Fragment: erwartete Größenoption fehlt: {required_text}")

rescue = (root / "overlay/rescue/init").read_text()
for pattern in (
    r"(?m)^\s*(?:mke2fs|mkfs(?:\.[A-Za-z0-9]+)?|flashcp|flash_erase|fdisk|dd)\b",
    r"(?m)^\s*cat\s+[^\n]*>\s*/dev/mtd",
):
    if re.search(pattern, rescue):
        raise SystemExit(f"Verbotener automatischer Speicherzugriff im Rescue-Init: {pattern}")
for required_text in (
    "qcontrol --direct fanspeed full",
    "switch_root /newroot /sbin/init",
    "start_qcontrol || true",
    "killall dropbear",
):
    if required_text not in rescue:
        raise SystemExit(f"Rescue-Init: erwartete Schutzfunktion fehlt: {required_text}")

patches = sorted((root / "package/ts410-qcontrol").glob("*.patch"))
if len(patches) != 4:
    raise SystemExit(f"qcontrol: vier Patches erwartet, {len(patches)} gefunden")
private_socket = (root / "package/ts410-qcontrol/0003-create-private-actuator-socket.patch").read_text()
if private_socket.count("that a socket was inherited") != 1:
    raise SystemExit("qcontrol: Socket-Patch ist beschädigt oder enthält Duplikate")
for text in ("/run/qcontrol", "control.sock", "flock"):
    if text not in private_socket:
        raise SystemExit(f"qcontrol: Socket-Patch ohne {text}")

package = (root / "scripts/package-rescue-images.py").read_text()
for constant in ("KERNEL_SLOT = 2_097_152", "ROOTFS1_SLOT = 9_437_184"):
    if constant not in package:
        raise SystemExit(f"Slot-Pruefung fehlt: {constant}")

print("Statische Projektpruefung OK: Syntax, Pflichtdateien, Slots und Schutzfunktionen.")
print("Nicht geprueft: Kompilierung, Patch-Anwendung, Image-Groesse und echte TS-410-Hardware.")
PY
}

fetch_buildroot() {
    local ext=$1
    local archive="$ext/work/buildroot-$BUILDROOT_VERSION.tar.xz"
    need_cmd curl
    need_cmd tar
    need_cmd sha256sum
    need_cmd make

    if [ ! -f "$archive" ]; then
        printf 'Lade Buildroot %s\n' "$BUILDROOT_VERSION"
        curl -fsSL "https://buildroot.org/downloads/buildroot-$BUILDROOT_VERSION.tar.xz" -o "$archive.download"
        mv "$archive.download" "$archive"
    fi
    printf '%s  %s\n' "$BUILDROOT_SHA256" "$archive" | sha256sum -c -
    if [ ! -d "$ext/work/buildroot-$BUILDROOT_VERSION" ]; then
        tar -C "$ext/work" -xf "$archive"
    fi
}

require_build_symbol() {
    local out=$1
    local symbol=$2
    grep -Fqx "$symbol" "$out/.config" || \
        die "Buildroot hat $symbol in $out/.config nicht aktiviert; Abbruch statt still fehlender Funktion"
}

build_one() {
    local ext=$1
    local profile=$2
    local defconfig=$3
    local jobs=${JOBS:-4}
    local br="$ext/work/buildroot-$BUILDROOT_VERSION"
    local out="$ext/output/$profile"
    local symbol

    case "$jobs" in
        ''|*[!0-9]*) die "JOBS muss eine positive Ganzzahl sein" ;;
    esac
    [ "$jobs" -gt 0 ] || die "JOBS muss groesser als 0 sein"
    [ "$(uname -m)" = "x86_64" ] || \
        die "Die Bootlin-External-Toolchain erfordert einen x86_64-Buildhost (gefunden: $(uname -m))"

    check_project "$ext"
    fetch_buildroot "$ext"
    mkdir -p "$out" "$ext/dl"
    printf 'Konfiguriere %s\n' "$profile"
    make -C "$br" O="$out" BR2_EXTERNAL="$ext" "$defconfig"

    # Kconfig kann nicht erfuellbare Symbole still abwaehlen. Diese
    # Nachpruefung verhindert etwa ein System ohne Samba oder qcontrol.
    for symbol in \
        'BR2_arm=y' \
        'BR2_arm926t=y' \
        'BR2_TOOLCHAIN_EXTERNAL_BOOTLIN_ARMV5_EABI_GLIBC_STABLE=y' \
        "BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE=\"$KERNEL_VERSION\"" \
        'BR2_LINUX_KERNEL_DTS_SUPPORT=y' \
        'BR2_LINUX_KERNEL_ZIMAGE=y' \
        'BR2_PACKAGE_DROPBEAR=y' \
        'BR2_PACKAGE_LUA_5_4=y' \
        'BR2_PACKAGE_TS410_QCONTROL=y'
    do
        require_build_symbol "$out" "$symbol"
    done
    if [ "$profile" = "system" ]; then
        require_build_symbol "$out" 'BR2_INIT_BUSYBOX=y'
        require_build_symbol "$out" 'BR2_PACKAGE_SAMBA4=y'
    else
        require_build_symbol "$out" 'BR2_INIT_NONE=y'
    fi
    if grep -q '^BR2_LINUX_KERNEL_INSTALL_TARGET=y' "$out/.config"; then
        die "BR2_LINUX_KERNEL_INSTALL_TARGET ist aktiv; Rescue-Initramfs wuerde vergroessert"
    fi

    printf 'Baue %s mit %s Jobs\n' "$profile" "$jobs"
    make -j"$jobs" -C "$br" O="$out" BR2_EXTERNAL="$ext" BR2_DL_DIR="$ext/dl"
}

build_rescue() {
    local ext=$1
    build_one "$ext" rescue ts410_rescue_defconfig
}

build_system() {
    local ext=$1
    build_one "$ext" system ts410_system_defconfig
}

build_syncthing() {
    local ext=$1
    local archive="$ext/work/syncthing-source-$SYNCTHING_VERSION.tar.gz"
    local src="$ext/work/syncthing-src"
    local binary="$ext/packages/syncthing"
    local go_raw

    need_cmd go
    need_cmd curl
    need_cmd tar
    need_cmd sha256sum
    need_cmd python3

    go_raw=$(go env GOVERSION)
    python3 - "$go_raw" <<'PY'
import re
import sys
raw = sys.argv[1]
match = re.fullmatch(r"go(\d+)\.(\d+)(?:\.(\d+))?", raw)
if not match:
    raise SystemExit(f"Go-Version nicht eindeutig erkennbar: {raw}; benötigt wird Go 1.26.2 oder neuer")
major, minor, patch = (int(x or 0) for x in match.groups())
if (major, minor, patch) < (1, 26, 2):
    raise SystemExit(f"Go {raw} ist zu alt; Syncthing v2.2.0 benötigt laut go.mod Go 1.26.2 oder neuer")
PY

    if [ ! -f "$archive" ]; then
        printf 'Lade Syncthing-Quelltext %s\n' "$SYNCTHING_VERSION"
        curl -fsSL "https://github.com/syncthing/syncthing/releases/download/$SYNCTHING_VERSION/syncthing-source-$SYNCTHING_VERSION.tar.gz" -o "$archive.download"
        mv "$archive.download" "$archive"
    fi
    printf '%s  %s\n' "$SYNCTHING_SOURCE_SHA256" "$archive" | sha256sum -c -

    rm -rf "$src"
    mkdir -p "$src"
    tar -C "$src" --strip-components=1 -xf "$archive"
    [ -f "$src/go.mod" ] || die "Unerwartetes Syncthing-Quellarchiv"
    [ -d "$src/vendor" ] || die "Dem Release-Quellarchiv fehlt vendor/; kein reproduzierbarer Offline-Go-Build möglich"

    printf 'Baue Syncthing experimentell mit GOOS=linux GOARCH=arm GOARM=5 CGO_ENABLED=0\n'
    (
        cd "$src"
        export CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=5
        go build -mod=vendor -trimpath -buildvcs=false \
            -tags 'sqlite_omit_load_extension sqlite_dbstat netgo osusergo noupgrade' \
            -ldflags "-w -s -X github.com/syncthing/syncthing/lib/build.Version=$SYNCTHING_VERSION" \
            -o "$binary" ./cmd/syncthing
    )

    go version -m "$binary" | grep -q 'GOARM=5' || \
        die "Build-Information bestätigt GOARM=5 nicht; Binary wird nicht verwendet"
    chmod 755 "$binary"
    printf 'Experimentelles ARMv5-Syncthing gebaut: %s\n' "$binary"
    printf 'Laufzeit und Speicherverbrauch sind am TS-410 noch zu testen.\n'
}

compare_kernels() {
    local ext=$1
    local rescue="$ext/output/rescue/images"
    local system="$ext/output/system/images"
    local name
    for name in zImage kirkwood-ts410-6281.dtb; do
        [ -f "$rescue/$name" ] && [ -f "$system/$name" ] || die "Kernelvergleich: $name fehlt"
        cmp -s "$rescue/$name" "$system/$name" || \
            die "Kernel/$name unterscheidet sich zwischen Rescue und System; keine Installation"
    done
}

write_build_info() {
    local ext=$1
    local info="$ext/output/BUILD-INFO.txt"
    {
        printf 'TS-410 MicroNAS Lab %s\n' "$PROJECT_VERSION"
        printf 'Buildroot: %s\n' "$BUILDROOT_VERSION"
        printf 'Linux: %s (Hash aus Buildroot %s)\n' "$KERNEL_VERSION" "$BUILDROOT_VERSION"
        printf 'Device Tree: marvell/kirkwood-ts410-6281.dtb\n'
        printf 'qcontrol: 0.5.7 mit vier lokalen Revival-OS-Patches; Hardwaretest ausstehend\n'
        if [ -f "$ext/packages/syncthing" ]; then
            printf 'Syncthing: %s, experimenteller Eigenbau mit GOARM=5/CGO_ENABLED=0\n' "$SYNCTHING_VERSION"
        else
            printf 'Syncthing: nicht gebaut\n'
        fi
        printf 'Build-Zeitpunkt (UTC): %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        printf '\nSTATUS: Build-Geruest und Image-Erzeugung, kein Hardwaretest.\n'
        printf 'Vor Installation: Daten- und MTD0-MTD5-Backup sowie QNAP-TFTP-Recovery vorbereiten.\n'
        printf 'Dieses Skript hat keine Flash-, Partitionierungs- oder Formatierungsaktion ausgefuehrt.\n\n'
        printf 'Image-Pruefsummen:\n'
        cat "$ext/output/rescue/images/SHA256SUMS"
        cat "$ext/output/system/images/SHA256SUMS"
    } > "$info"
    chmod 644 "$info"
    printf '\nBuild-Information: %s\n' "$info"
}

main() {
    local command=${1:-}
    [ $# -gt 0 ] || { usage; exit 2; }
    shift
    [ $# -eq 1 ] || { usage; exit 2; }
    local ext
    ext=$(absolute_dir "$1")

    case "$command" in
        init)
            init_project "$ext"
            ;;
        check)
            check_project "$ext"
            ;;
        rescue)
            require_project "$ext"
            build_rescue "$ext"
            ;;
        syncthing)
            require_project "$ext"
            build_syncthing "$ext"
            ;;
        system)
            require_project "$ext"
            build_system "$ext"
            ;;
        all)
            require_project "$ext"
            build_rescue "$ext"
            if [ "${WITH_SYNCTHING:-0}" = "1" ]; then
                build_syncthing "$ext"
            fi
            build_system "$ext"
            compare_kernels "$ext"
            write_build_info "$ext"
            ;;
        *)
            usage
            exit 2
            ;;
    esac
}

main "$@"
