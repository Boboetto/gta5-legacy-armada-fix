#!/bin/bash
# One-command installer: downloads (or updates) the fix into ~/gta5-legacy-armada-fix and runs it.
#   curl -fsSL https://raw.githubusercontent.com/Boboetto/gta5-legacy-armada-fix/main/get.sh | bash
set -euo pipefail
DIR="$HOME/gta5-legacy-armada-fix"
URL="https://github.com/Boboetto/gta5-legacy-armada-fix"
if [ -d "$DIR/.git" ]; then
  git -C "$DIR" pull --ff-only -q
else
  rm -rf "$DIR"
  git clone -q --depth 1 "$URL" "$DIR"
fi
cd "$DIR"
exec ./install.sh --swap </dev/tty
