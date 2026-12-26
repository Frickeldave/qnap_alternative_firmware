#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"

for cmd in bash python3 ssh-keygen; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        printf 'Fehler: %s fehlt. Zuerst bash scripts/wsl-install.sh --install ausfuehren.\n' "$cmd" >&2
        exit 1
    fi
done

for script in \
    ./build-ts410-micronas.sh \
    ./scripts/wsl-install.sh \
    ./scripts/evaluate-built.sh \
    ./scripts/test-wsl.sh
do
    bash -n "$script"
done

export PYTHONDONTWRITEBYTECODE=1
python3 -m unittest discover -s tests -p 'test_*.py' -v
