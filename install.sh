#!/bin/bash
# GTA V Legacy fix for ArmadaOS (Snapdragon / FEX / Proton ARM64) — v2
# - Fixes the startup crash (0xC000001D illegal instruction in dxgi.dll): x86_64 DXVK in the game folder
# - dxvk.conf: caps the reported VRAM (stops RAM exhaustion) + CPU-friendly DXVK options
# - Armada per-game profile: server-side Wine sync (no streaming freezes), FEX "fast",
#   30 fps cap
# - Balanced power profile: cpu_underclock = medium, governor schedutil
# - gta-boost system service: while GTA runs, GPU capped at 550 MHz (cooler, same fps); 64K mTHP
# - Optional (--swap): 12 GB disk swapfile + zram reduced to 4 GB
set -euo pipefail

APPID=271590
DO_SWAP=0
[ "${1:-}" = "--swap" ] && DO_SWAP=1

STEAM="$HOME/.local/share/Steam"
SRC="$(cd "$(dirname "$0")" && pwd)/files"
say() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# 1. Find the GTA V Legacy install folder in any Steam library
GAME_DIR=""
for lib in $(grep -oP '"path"\s*"\K[^"]+' "$STEAM/steamapps/libraryfolders.vdf"); do
  if [ -f "$lib/steamapps/appmanifest_$APPID.acf" ]; then
    GAME_DIR="$lib/steamapps/common/Grand Theft Auto V"
    PFX="$lib/steamapps/compatdata/$APPID/pfx"
    break
  fi
done
[ -n "$GAME_DIR" ] && [ -f "$GAME_DIR/GTA5.exe" ] || die "GTA V Legacy (appid $APPID) not found in your Steam libraries."
say "Game folder: $GAME_DIR"
if pgrep -x GTA5.exe >/dev/null || pgrep -f '[P]layGTAV\.exe' >/dev/null; then
  die "GTA V is running. Close it (and the Rockstar Launcher) first, then run this again."
fi

# 2. x86_64 DXVK dxgi/d3d11 from an installed ARM64 Proton + dxvk.conf
PROTON=""
for p in "$STEAM/steamapps/common/Proton 11.0 (ARM64)" "$STEAM/steamapps/common/Proton Experimental (ARM64)" "$STEAM"/steamapps/common/Proton*ARM64*; do
  [ -f "$p/files/lib/wine/dxvk/x86_64-windows/dxgi.dll" ] && { PROTON="$p"; break; }
done
[ -n "$PROTON" ] || die "Proton 11.0 (ARM64) not found. Launch GTA V once from Steam (it downloads Proton automatically), close it, then run this again."
say "Using DXVK from: $PROTON"
chmod u+w "$GAME_DIR/dxgi.dll" "$GAME_DIR/d3d11.dll" 2>/dev/null || true
# DXVK: native ARM64X build (DXVK's CPU work runs natively, no FEX) when the game is launched
# with -nobattleye; otherwise Proton's x86_64 DXVK (hooks break the ARM64X dxgi.dll).
NOBE=0
grep -q -- '-nobattleye' "$STEAM"/userdata/*/config/localconfig.vdf 2>/dev/null && NOBE=1
if [ $NOBE = 1 ] && [ -f "$SRC/dxvk-arm64x/dxgi.dll" ]; then
  cp -v "$SRC/dxvk-arm64x/dxgi.dll" "$SRC/dxvk-arm64x/d3d11.dll" "$GAME_DIR/"
  say "DXVK 3.2.1 native ARM64X installed"
else
  cp -v "$PROTON/files/lib/wine/dxvk/x86_64-windows/dxgi.dll" "$PROTON/files/lib/wine/dxvk/x86_64-windows/d3d11.dll" "$GAME_DIR/"
  echo "    (add -nobattleye to the launch options and re-run to get the faster native ARM64X DXVK)"
fi
cp -v "$SRC/dxvk.conf" "$GAME_DIR/dxvk.conf"

# 3. Armada per-game profile + Balanced power profile (root)
say "Writing Armada game profile and power profile (sudo)…"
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
# keep env vars the user added before (e.g. DXVK_HUD=fps); ours take precedence
old_env = data["games"].get(appid, {}).get("env", {})
data["games"][appid] = {
    "name": "Grand Theft Auto V Legacy",
    "cores": "all",
    "nice": 0,
    "fexProfile": "fast",
    # Armada starts the sched_ext LAVD scheduler while GTA runs (latency-critical chains
    # like game thread <-> wineserver get priority)
    "scheduler": "lavd",
    "env": {
        # use Wine's native ARM64X XAudio2 (FAudio) instead of Microsoft's x86 one (emulated)
        "WINEDLLOVERRIDES": "xaudio2_7=n,b;x3daudio1_7=n,b",
        # 25 (not 30) leaves the CPU some headroom: fewer audio underruns when driving
        "DXVK_FRAME_RATE": "25",
        # bigger audio buffer: the emulated game mixes audio late when the CPU is busy (crackling)
        "PULSE_LATENCY_MSEC": "100",
        "PROTON_NO_NTSYNC": "1",
        "PROTON_NO_FSYNC": "1",
        # FEX caps its translated-code disk cache at 1 GiB and then STOPS caching:
        # GTA fills it, so every new area was re-translated each session. Allow 4 GiB.
        "FEX_DISKCACHEMAXFILESIZE": "4294967296",
    },
}
old_env.pop("DISABLE_GAMESCOPE_WSI", None)  # v2.2 and older; no longer needed (black screen on exit)
data["games"][appid]["env"] = {**old_env, **data["games"][appid]["env"]}
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
print("  ok:", path)

# Balanced profile: medium underclock + schedutil (keeps the user's other keys)
import configparser
pp = "/etc/armada/power-profiles.conf"
cp = configparser.ConfigParser()
cp.read(pp)
if not cp.has_section("profile.balanced"):
    cp.add_section("profile.balanced")
cp.set("profile.balanced", "cpu_underclock", "medium")
cp.set("profile.balanced", "cpu_governor", "schedutil")
# prime core (policy7) a bit higher than "medium": the heaviest GTA thread lands there
cp.set("profile.balanced", "cpu_max_policy7", "2476800")
with open(pp, "w") as f:
    cp.write(f)
print("  ok:", pp)
PY
armada-power reload >/dev/null 2>&1 || true

# 3b. FEX per-executable config: SMCChecks=none for GTA5.exe ONLY.
# The game's anti-tamper code is self-modifying; skipping FEX's checks helps a lot.
# Do NOT set it globally (FEX_SMCCHECKS): the Rockstar Launcher (Chromium JIT) crashes.
APPCFG="$PROTON/files/share/fex-emu/AppConfig"
if [ -d "$APPCFG" ]; then
  printf '{\n  "Config": {\n    "SMCChecks": "none"\n  }\n}\n' > "$APPCFG/GTA5.exe.json"
  say "FEX app config: $APPCFG/GTA5.exe.json"
else
  echo "    (FEX AppConfig folder not found in $PROTON, skipping SMCChecks)"
fi

# 3b2. Native audio: GTA installs Microsoft's x86-64 XAudio2_7.dll in the prefix, which runs
# through FEX. Replace it with Proton's ARM64X builtin (backup kept next to it).
S32="${PFX:-}/drive_c/windows/system32"
AWIN="$PROTON/files/lib/wine/aarch64-windows"
if [ -d "$S32" ] && [ -f "$AWIN/xaudio2_7.dll" ]; then
  for d in XAudio2_7.dll x3daudio1_7.dll; do
    src="$AWIN/$(echo $d | tr 'A-Z' 'a-z')"
    [ -f "$src" ] || continue
    [ -f "$S32/$d" ] && [ ! -f "$S32/$d.gta5fix.bak" ] && cp "$S32/$d" "$S32/$d.gta5fix.bak"
    cp "$src" "$S32/$d"
  done
  say "Native ARM64X XAudio2 installed in the prefix"
fi

# 3c. Rockstar Launcher service start timeout (Wine default: 10 s).
# After every launcher update, RockstarService.exe is new code that FEX must translate from
# scratch; it takes longer than 10 s and the launcher fails with "unable to connect to the
# Rockstar Games Services" (service_log: error 1053). Wine reads ServicesPipeTimeout (REG_SZ, ms).
REG="${PFX:-}/system.reg"
if [ -f "$REG" ]; then
  if pgrep -x wineserver >/dev/null; then
    echo "    (Wine is running: close GTA/Steam games and re-run to set the service timeout)"
  elif ! grep -q '"ServicesPipeTimeout"' "$REG"; then
    cp "$REG" "$REG.gta5fix.bak"
    printf '\n[System\\\\ControlSet001\\\\Control] 1796905523\n"ServicesPipeTimeout"="60000"\n' >> "$REG"
    say "Rockstar service start timeout set to 60 s (backup: system.reg.gta5fix.bak)"
  fi
else
  echo "    (GTA's Proton prefix not created yet: launch the game once, then re-run for the service timeout)"
fi

# 4. gta-boost system service (GPU cap while GTA runs, 64K mTHP)
say "Installing gta-boost service (sudo)…"
sudo install -Dm755 "$SRC/gta-boost" /etc/gta-boost/gta-boost
sudo install -Dm644 "$SRC/gta-boost.service" /etc/systemd/system/gta-boost.service
sudo systemctl daemon-reload
sudo systemctl enable --now gta-boost.service
# Fedora's zram default (swappiness 180) swaps GTA's own pages too eagerly; 80 keeps them in RAM
echo 'vm.swappiness = 80' | sudo tee /etc/sysctl.d/90-gta5-swappiness.conf >/dev/null
sudo sysctl -q -w vm.swappiness=80

# Old user service from v1, if present
systemctl --user disable --now gta-tame.service 2>/dev/null || true
rm -f "$HOME/.local/bin/gta-tame" "$HOME/.config/systemd/user/gta-tame.service"

# 5. Optional swap tuning
if [ $DO_SWAP = 1 ]; then
  if ! grep -q 'gta5-legacy-armada-fix' /etc/systemd/zram-generator.conf 2>/dev/null; then
    say "Setting zram to 4 GB (sudo, active after reboot)…"
    [ -f /etc/systemd/zram-generator.conf ] && sudo cp /etc/systemd/zram-generator.conf /etc/systemd/zram-generator.conf.bak
    sudo tee /etc/systemd/zram-generator.conf >/dev/null <<'EOF'
# gta5-legacy-armada-fix: smaller zram so GTA V keeps more real RAM;
# cold pages go to the disk swapfile (/var/swapfile). Original: zram-generator.conf.bak
[zram0]
zram-size = 4096
zram-resident-limit = 2048
compression-algorithm = zstd
swap-priority = 100
fs-type = swap
EOF
    NEED_REBOOT=1
  fi
  if swapon --show=NAME,SIZE --noheadings --bytes | awk '$1=="/var/swapfile" && $2>=12000000000{f=1} END{exit !f}'; then
    say "12 GB swapfile already active."
  else
    say "Creating 12 GB swapfile at /var/swapfile (sudo)…"
    sudo systemctl stop var-swapfile.swap 2>/dev/null || sudo swapoff /var/swapfile 2>/dev/null || true
    sudo rm -f /var/swapfile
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

say "Done! Launch GTA V Legacy from Steam."
echo "    Recommended: Steam -> GTA V -> Properties -> Launch options, add -nobattleye at the end:"
echo "      /usr/libexec/armada/armada-game-launch %command% -nobattleye"
echo "    (official Rockstar option: BattlEye is only needed for GTA Online, which doesn't work on Linux)"
echo "    In-game: 1280x720, DirectX 11, textures Normal, shaders High, shadows High (soft shadows off),"
echo "    reflections/particles Normal, FXAA on, grass/distance low, Population Variety 1.0, replay buffer low."
echo "    Proton updates may reset the FEX AppConfig: run ./install.sh again after one."
[ "${NEED_REBOOT:-0}" = 1 ] && echo "    ⚠️  Reboot once so the new zram size takes effect."
[ $DO_SWAP = 0 ] && echo "    Tip: on 12 GB devices run './install.sh --swap' to avoid out-of-memory freezes."
