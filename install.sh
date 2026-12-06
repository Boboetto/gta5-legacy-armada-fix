#!/bin/bash
# GTA V Legacy fix for ArmadaOS (Snapdragon / FEX / Proton ARM64)
# - Fixes the startup crash (0xC000001D illegal instruction in dxgi.dll)
# - Applies a faster Armada per-game profile (FEX "default", 30 fps cap, big cores,
#   gamescope WSI layer off so the pause menu works in Game Mode)
# - Installs gta-tame (moves Rockstar Launcher / Social Club to LITTLE cores)
# - Optional: adds a 12 GB swapfile (--swap)
set -euo pipefail

APPID=271590
DO_SWAP=0
[ "${1:-}" = "--swap" ] && DO_SWAP=1

STEAM="$HOME/.local/share/Steam"
say() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# 1. Find the GTA V Legacy install folder in any Steam library
GAME_DIR=""
for lib in $(grep -oP '"path"\s*"\K[^"]+' "$STEAM/steamapps/libraryfolders.vdf"); do
  if [ -f "$lib/steamapps/appmanifest_$APPID.acf" ]; then
    GAME_DIR="$lib/steamapps/common/Grand Theft Auto V"
    break
  fi
done
[ -n "$GAME_DIR" ] && [ -f "$GAME_DIR/GTA5.exe" ] || die "GTA V Legacy (appid $APPID) not found in your Steam libraries."
say "Game folder: $GAME_DIR"

# 2. Copy the x86_64 DXVK dxgi/d3d11 from an installed ARM64 Proton into the game folder
PROTON=""
for p in "$STEAM/steamapps/common/Proton 11.0 (ARM64)" "$STEAM/steamapps/common/Proton Experimental (ARM64)" "$STEAM"/steamapps/common/Proton*ARM64*; do
  [ -f "$p/files/lib/wine/dxvk/x86_64-windows/dxgi.dll" ] && { PROTON="$p"; break; }
done
[ -n "$PROTON" ] || die "No ARM64 Proton with x86_64 DXVK found. Install 'Proton 11.0 (ARM64)' from Steam first."
say "Using DXVK from: $PROTON"
cp -v "$PROTON/files/lib/wine/dxvk/x86_64-windows/dxgi.dll" "$PROTON/files/lib/wine/dxvk/x86_64-windows/d3d11.dll" "$GAME_DIR/"

# 3. Armada per-game profile (needs root: /etc/armada/game-tweaks.json)
say "Writing Armada game profile (sudo)…"
sudo python3 -I - "$APPID" <<'PY'
import json, os, sys
appid = sys.argv[1]
path = "/etc/armada/game-tweaks.json"
data = {}
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
data.setdefault("games", {})
data.setdefault("global", {})
data["games"][appid] = {
    "name": "Grand Theft Auto V Legacy",
    "cores": "big",
    "nice": 0,
    "fexProfile": "default",
    "env": {"DXVK_FRAME_RATE": "30", "DISABLE_GAMESCOPE_WSI": "1"},
}
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
print("  ok:", path)
PY

# 4. gta-tame user service
say "Installing gta-tame user service…"
SRC="$(cd "$(dirname "$0")" && pwd)/files"
install -Dm755 "$SRC/gta-tame" "$HOME/.local/bin/gta-tame"
install -Dm644 "$SRC/gta-tame.service" "$HOME/.config/systemd/user/gta-tame.service"
systemctl --user daemon-reload
systemctl --user enable --now gta-tame.service

# 5. Optional swapfile
if [ $DO_SWAP = 1 ]; then
  if swapon --show=NAME --noheadings | grep -q '^/var/swapfile$'; then
    say "Swapfile already active."
  else
    say "Creating 12 GB swapfile at /var/swapfile (sudo)…"
    sudo btrfs filesystem mkswapfile --size 12g /var/swapfile
    sudo tee /etc/systemd/system/var-swapfile.swap >/dev/null <<'EOF'
[Unit]
Description=Swapfile for GTA V and other heavy emulated games

[Swap]
What=/var/swapfile
Priority=10

[Install]
WantedBy=swap.target
EOF
    sudo systemctl daemon-reload
    sudo systemctl enable --now var-swapfile.swap
  fi
fi

say "Done! Launch GTA V Legacy from Steam (Game Mode recommended)."
[ $DO_SWAP = 0 ] && echo "    Tip: on 12 GB devices run './install.sh --swap' to avoid out-of-memory kills during loading."
