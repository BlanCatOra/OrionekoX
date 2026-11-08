#!/bin/bash
# Activity startup gate. Optional package is explicit; additional flags go to the Python driver.
# Usage: regress-pages.sh [repo_root] [device] [package] [--out path] [--waifu-agent id]
set -eu
R="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
E="${2:-emulator-5554}"
PKG="${3:-io.github.blancatora.orionekox}"
exec python3 "$(dirname "$0")/regress-pages.py" --repo "$R" --device "$E" --package "$PKG" "${@:4}"
