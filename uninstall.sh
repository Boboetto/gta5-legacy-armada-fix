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
rm -rf "$HOME/.local/share/armada/turnip/mesa2632"
# FEX-2612 -> Proton's original FEX
for b in "$STEAM"/steamapps/common/Proton*ARM64*/files/lib/wine/aarch64-*/lib*fex.*.gta5fix.bak; do
  [ -f "$b" ] && mv -fv "$b" "${b%.gta5fix.bak}"
done
# graphics settings back to yours
for lib in $(grep -oP '"path"\s*"\K[^"]+' "$STEAM/steamapps/libraryfolders.vdf"); do
  x="$lib/steamapps/compatdata/$APPID/pfx/drive_c/users/steamuser/Documents/Rockstar Games/GTA V/settings.xml"
  [ -f "$x.gta5fix.bak" ] && mv -fv "$x.gta5fix.bak" "$x"
done
# power profile (fan curve, underclock) back to what it was before the first install
[ -f /etc/armada/power-profiles.conf.gta5fix.bak ] && sudo mv -fv /etc/armada/power-profiles.conf.gta5fix.bak /etc/armada/power-profiles.conf && armada-power reload >/dev/null 2>&1

sudo systemctl disable --now gta-boost.service 2>/dev/null
if [ -f "$HOME/.config/systemd/user/gta-logger.service" ]; then
  systemctl --user disable --now gta-logger.service 2>/dev/null
  rm -fv "$HOME/.config/systemd/user/gta-logger.service"   # logs in ~/gta-test/logs are kept
fi
sudo rmdir /sys/fs/cgroup/gta-game /sys/fs/cgroup/gta-launcher 2>/dev/null
sudo rm -fv /etc/systemd/system/gta-boost.service /etc/gta-boost/gta-boost /etc/gta-boost/pageout.py /etc/gta-boost/cpu7.py /etc/gta-boost/cachecheck.py /etc/gta-boost/tune.py
sudo systemctl daemon-reload
sudo rm -fv /etc/sysctl.d/90-gta5-swappiness.conf /etc/sysctl.d/91-gta5-minfree.conf && sudo sysctl -q --system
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
echo "Uninstalled. Power profile restored from the backup made at install time (if any)."
echo "Swapfile, if created: sudo systemctl disable --now var-swapfile.swap && sudo rm /var/swapfile"
