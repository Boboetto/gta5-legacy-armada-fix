#!/bin/bash
# Reverts install.sh. The swapfile is left in place (see the last line to remove it).
set -uo pipefail
APPID=271590
STEAM="$HOME/.local/share/Steam"

for lib in $(grep -oP '"path"\s*"\K[^"]+' "$STEAM/steamapps/libraryfolders.vdf"); do
  d="$lib/steamapps/common/Grand Theft Auto V"
  [ -f "$d/GTA5.exe" ] && rm -fv "$d/dxgi.dll" "$d/d3d11.dll" "$d/dxvk.conf"
  s32="$lib/steamapps/compatdata/271590/pfx/drive_c/windows/system32"
  for x in XAudio2_7.dll x3daudio1_7.dll; do
    [ -f "$s32/$x.gta5fix.bak" ] && mv -fv "$s32/$x.gta5fix.bak" "$s32/$x"
  done
done
rm -fv "$STEAM"/steamapps/common/Proton*ARM64*/files/share/fex-emu/AppConfig/GTA5.exe.json

sudo systemctl disable --now gta-boost.service 2>/dev/null
sudo rm -fv /etc/systemd/system/gta-boost.service /etc/gta-boost/gta-boost
sudo systemctl daemon-reload
sudo rm -fv /etc/sysctl.d/90-gta5-swappiness.conf && sudo sysctl -q --system
sudo rmdir /sys/fs/cgroup/gta-launcher 2>/dev/null
armada-power gpu-auto >/dev/null 2>&1

systemctl --user disable --now gta-tame.service 2>/dev/null
rm -f "$HOME/.local/bin/gta-tame" "$HOME/.config/systemd/user/gta-tame.service"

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
echo "Uninstalled. The Balanced power profile keeps medium/schedutil; change it in Armada if you like."
echo "Swapfile, if created: sudo systemctl disable --now var-swapfile.swap && sudo rm /var/swapfile"
