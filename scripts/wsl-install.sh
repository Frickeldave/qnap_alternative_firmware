#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'EOF'
Aufruf:
  bash scripts/wsl-install.sh --check
  bash scripts/wsl-install.sh --install

--check    Prueft Architektur und benoetigte Programme, installiert nichts.
--install  Installiert die Buildroot-/Testpakete mit apt-get und sudo.

Voraussetzung: WSL2 oder natives Linux auf x86_64 mit Debian/Ubuntu.
Es werden kein Firmware-Build und keine Hardware-Zugriffe ausgefuehrt.
QEMU wird nur fuer Userland-Tests installiert, nicht fuer eine Systemboot-
Emulation des TS-410.
EOF
}

MODE=${1:-"--check"}
if [ "$#" -gt 1 ]; then
    usage >&2
    exit 2
fi

case "$MODE" in
    --check|--install)
        ;;
    -h|--help)
        usage
        exit 0
        ;;
    *)
        usage >&2
        exit 2
        ;;
esac

if [ "$(uname -m)" != "x86_64" ]; then
    printf 'Fehler: Der Builder erfordert x86_64, gefunden: %s\n' "$(uname -m)" >&2
    exit 1
fi

if grep -qiE 'microsoft|wsl' /proc/sys/kernel/osrelease 2>/dev/null; then
    printf 'WSL erkannt: %s\n' "$(cat /proc/sys/kernel/osrelease)"
else
    printf 'Hinweis: Kein WSL-Kernel erkannt; die Pruefung laeuft trotzdem auf nativem Linux.\n'
fi

check_commands() {
    local failed=0
    local cmd
    for cmd in bash python3 ssh-keygen curl make gcc g++ bc bison flex cpio file git rsync wget unzip xz lzma dtc qemu-arm-static readelf gzip tar; do
        if command -v "$cmd" >/dev/null 2>&1; then
            printf 'OK: %s\n' "$cmd"
        else
            printf 'FEHLT: %s\n' "$cmd"
            failed=1
        fi
    done
    return "$failed"
}

if [ "$MODE" = "--check" ]; then
    check_commands
    exit 0
fi

if ! command -v apt-get >/dev/null 2>&1; then
    printf 'Fehler: --install unterstuetzt nur Debian/Ubuntu mit apt-get.\n' >&2
    exit 1
fi

SUDO=()
if [ "$(id -u)" -ne 0 ]; then
    if ! command -v sudo >/dev/null 2>&1; then
        printf 'Fehler: Fuer die Installation wird sudo benoetigt.\n' >&2
        exit 1
    fi
    SUDO=(sudo)
    sudo -v
fi

"${SUDO[@]}" apt-get update
"${SUDO[@]}" apt-get install -y --no-install-recommends \
    binutils build-essential bc bison flex curl cpio device-tree-compiler \
    file g++ gcc git gzip libncurses-dev libssl-dev make openssh-client \
    python3 qemu-user-static rsync tar unzip wget xz-utils

check_commands
