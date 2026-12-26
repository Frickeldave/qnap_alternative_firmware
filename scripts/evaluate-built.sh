#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

if ! command -v python3 >/dev/null 2>&1; then
    printf 'Fehler: python3 fehlt. Zuerst bash scripts/wsl-install.sh --install ausfuehren.\n' >&2
    exit 1
fi

exec python3 "$ROOT/scripts/evaluate-built.py" "$@"
