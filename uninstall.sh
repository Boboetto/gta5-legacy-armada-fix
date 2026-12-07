#!/bin/bash
# Reverts install.sh (the swapfile is left in place; remove it manually if you want).
set -uo pipefail
APPID=271590
STEAM="$HOME/.local/share/Steam"

for lib in $(grep -oP '"path"\s*"\K[^"]+' "$STEAM/steamapps/libraryfolders.vdf"); do
  d="$lib/steamapps/common/Grand Theft Auto V"
  [ -f "$d/GTA5.exe" ] && rm -fv "$d/dxgi.dll" "$d/d3d11.dll"
done

systemctl --user disable --now gta-tame.service 2>/dev/null
rm -fv "$HOME/.local/bin/gta-tame" "$HOME/.config/systemd/user/gta-tame.service"
systemctl --user daemon-reload

sudo python3 -I - "$APPID" <<'PY'
import json, os, sys
path = "/etc/armada/game-tweaks.json"
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    if data.get("games", {}).pop(sys.argv[1], None) is not None:
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2)
        print("  removed GTA V profile from", path)
PY
if grep -q 'gta5-legacy-armada-fix' /etc/systemd/zram-generator.conf 2>/dev/null; then
  if [ -f /etc/systemd/zram-generator.conf.bak ]; then
    sudo mv /etc/systemd/zram-generator.conf.bak /etc/systemd/zram-generator.conf
  else
    sudo rm -f /etc/systemd/zram-generator.conf
  fi
  echo "  restored original zram settings (active after reboot)"
fi
echo "Uninstalled. (Swapfile, if created: sudo systemctl disable --now var-swapfile.swap && sudo rm /var/swapfile)"
