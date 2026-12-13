#!/bin/bash
# GTA V Legacy fix for ArmadaOS (Snapdragon / FEX / Proton ARM64) — v2
# - Fixes the startup crash (0xC000001D illegal instruction in dxgi.dll): x86_64 DXVK in the game folder
# - dxvk.conf: caps the reported VRAM (stops RAM exhaustion) + CPU-friendly DXVK options
# - FEX-2612 (tuned for Snapdragon 8 Gen 2) in Proton 11.0 ARM64 + fsync (falls back to Proton's
#   FEX + server-side sync on other CPUs/Proton versions)
# - Armada per-game profile: FEX "fast", LAVD scheduler, native XAudio2, 4 GiB FEX code cache
# - Balanced power profile: cpu_underclock = medium, governor schedutil, "moderate" fan curve
#   that starts ramping at 55 C (keeps GTA around 65 C)
# - gta-boost system service: GPU <= 550 MHz, big cores <= 1.65 GHz, prime core on a temperature
#   curve, main thread alone on the prime core, launcher memory fence, audio priority; 64K mTHP
# - GTA graphics preset: 720p, High textures, GPU-side effects up, CPU-heavy ones down (backup kept)
# - Optional (--swap): 12 GB disk swapfile + 6 GB zram (at most 2 GB of real RAM)
# - Optional (--logger): session logger user service, reports with ~/gta-test/analyze-log.py
# - Optional (--fpscap): 30 fps cap through MangoHud (desktop). Off by default: GTA started more
#   reliably without the MangoHud layer; in Game Mode set 30 fps in the Steam quick menu instead
set -euo pipefail

APPID=271590
DO_SWAP=0
DO_LOGGER=0
DO_FPSCAP=0
for a in "$@"; do case "$a" in --swap) DO_SWAP=1;; --logger) DO_LOGGER=1;; --fpscap) DO_FPSCAP=1;; esac; done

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

# 2b. FEX-2612 into Proton 11.0 (ARM64). Proton's bundled FEX makes fsync stall (game threads
# wait forever on a futex nobody signals); with 2612 no stall was seen, and fsync gives the best fps.
# Built with Snapdragon 8 Gen 2 instructions (i8mm, dotprod): other CPUs keep Proton's FEX.
FSYNC=0
PW="$PROTON/files/lib/wine"
if [ -f "$SRC/fex-2612/libarm64ecfex.dll" ] && [ "$(basename "$PROTON")" = "Proton 11.0 (ARM64)" ] \
   && grep -qw i8mm /proc/cpuinfo && grep -qw asimddp /proc/cpuinfo; then
  for f in aarch64-windows/libarm64ecfex.dll aarch64-windows/libwow64fex.dll \
           aarch64-unix/libarm64ecfex.so aarch64-unix/libwow64fex.so; do
    [ -f "$PW/$f" ] && [ ! -f "$PW/$f.gta5fix.bak" ] && cp "$PW/$f" "$PW/$f.gta5fix.bak"
    cp "$SRC/fex-2612/$(basename "$f")" "$PW/$f"
  done
  FSYNC=1
  say "FEX-2612 installed in $(basename "$PROTON") (originals: *.gta5fix.bak); Wine sync: fsync"
else
  echo "    (FEX-2612 skipped: needs Proton 11.0 (ARM64) and a Snapdragon 8 Gen 2-class CPU; using server-side sync)"
fi

# 2c. Mesa 26.3.2 Turnip as an Armada user driver (newer than the system one; stable in our tests)
TURNIP=0
if [ -f "$SRC/turnip-26.3.2/libvulkan_freedreno.so" ]; then
  TD="$HOME/.local/share/armada/turnip/mesa2632"
  mkdir -p "$TD" && cp "$SRC/turnip-26.3.2/libvulkan_freedreno.so" "$TD/" \
    && printf '{"name":"Mesa 26.3.2 (custom RP6)"}\n' > "$TD/meta.json" && TURNIP=1
  say "Turnip 26.3.2 installed as Armada user driver"
fi

# 3. Armada per-game profile + Balanced power profile (root)
say "Writing Armada game profile and power profile (sudo)…"
sudo python3 -I - "$APPID" "$FSYNC" "$TURNIP" "$DO_FPSCAP" <<'PY'
import glob, json, os, sys
appid = sys.argv[1]
fsync = sys.argv[2] == "1"
turnip = sys.argv[3] == "1"
fpscap = sys.argv[4] == "1"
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
    # big cores only (3-7, prime included) and Wine told so: GTA sizes its worker threads to the
    # cores it sees, and the little cores stay free for the system and the launcher
    "cores": "big",
    "wineTopology": True,
    # the compositor must never wait behind the game
    "gamescopeNice": -20,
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
        # Wine sync: fsync with FEX-2612 (best fps); server-side otherwise (stable, slower)
        "PROTON_NO_NTSYNC": "1",
        # keep FEX's code cache across FEX updates instead of deleting it
        "FEX_DISKCACHEPRUNESTALEENTRIES": "0",
        # FEX caps its translated-code disk cache at 1 GiB and then STOPS caching:
        # GTA fills it, so every new area was re-translated each session. Allow 4 GiB.
        "FEX_DISKCACHEMAXFILESIZE": "4294967296",
        # Proton's Xalia (accessibility helper) used ~18% of a big core next to GTA for nothing
        "PROTON_USE_XALIA": "0",
    },
}
# 30 fps cap (only with --fpscap): the ARM64X DXVK ignores DXVK_FRAME_RATE, so the cap comes from
# MangoHud's limiter (no overlay shown). v5.1: off by default. 2026-12-13 test series without the
# MangoHud layer: 9 of 10 launches loaded, no load hang; with it, start-up hangs were more frequent.
# Game Mode: set the 30 fps limit in the Steam quick menu (QAM) instead.
if not fpscap:
    old_env.pop("MANGOHUD", None); old_env.pop("MANGOHUD_CONFIG", None)
elif glob.glob("/usr/share/vulkan/implicit_layer.d/MangoHud*.json"):
    data["games"][appid]["env"]["MANGOHUD"] = "1"
    data["games"][appid]["env"]["MANGOHUD_CONFIG"] = "fps_limit=30,fps_limit_method=late,no_display"
old_env.pop("DISABLE_GAMESCOPE_WSI", None)  # v2.2 and older; no longer needed (black screen on exit)
old_env.pop("PROTON_NO_FSYNC", None)
if turnip:
    data["games"][appid]["turnipDriver"] = "user:mesa2632"
if not fsync:
    data["games"][appid]["env"]["PROTON_NO_FSYNC"] = "1"
data["games"][appid]["env"] = {**old_env, **data["games"][appid]["env"]}
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
print("  ok:", path)

# Balanced profile: medium underclock + schedutil (keeps the user's other keys)
import configparser, shutil
pp = "/etc/armada/power-profiles.conf"
if os.path.exists(pp) and not os.path.exists(pp + ".gta5fix.bak"):
    shutil.copy2(pp, pp + ".gta5fix.bak")
cp = configparser.ConfigParser()
cp.read(pp)
if not cp.has_section("profile.balanced"):
    cp.add_section("profile.balanced")
cp.set("profile.balanced", "cpu_underclock", "medium")
cp.set("profile.balanced", "cpu_governor", "schedutil")
# prime core (policy7) a bit higher than "medium": the heaviest GTA thread lands there
cp.set("profile.balanced", "cpu_max_policy7", "2476800")
# "moderate" fan curve (temp C : fan PWM 0-255): quiet base, ramps from 55 C, full at 82 C.
# Holds GTA around 65 C instead of letting it creep to 75+.
if not cp.has_section("fan_curve.moderate"):
    cp.add_section("fan_curve.moderate")
cp.set("fan_curve.moderate", "curve", "0:51,55:60,62:77,66:102,70:140,74:180,78:215,82:255")
cp.set("fan_curve.moderate", "label", "Moderate")
cp.set("profile.balanced", "fan_curve", "moderate")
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

# 3d. Graphics preset (files/settings.xml): 1280x720, Normal textures (High filled RAM and pushed
# GTA itself into swap), MSAA 2x + FXAA, reflection MSAA 2x, SSAO/soft shadows/water/shaders/post
# FX high, DoF, light motion blur, 16x AF, low grass/reflections/particles, population variety 0.3
# (fewer models to stream = fewer cars popping in; CPU-heavy under emulation).
# Only the graphics block and resolution are changed; the rest of your settings.xml stays.
SETX="${PFX:-}/drive_c/users/steamuser/Documents/Rockstar Games/GTA V/settings.xml"
if [ -n "${PFX:-}" ] && [ -d "$PFX/drive_c/users/steamuser" ]; then
  mkdir -p "$(dirname "$SETX")"
  if [ -f "$SETX" ]; then
    [ -f "$SETX.gta5fix.bak" ] || cp "$SETX" "$SETX.gta5fix.bak"
    python3 -I - "$SRC/settings.xml" "$SETX" <<'PY'
import re, sys
src, dst = open(sys.argv[1], newline="").read(), open(sys.argv[2], newline="").read()
block = re.search(r"<graphics>.*?</graphics>", src, re.S).group(0)
dst = re.sub(r"<graphics>.*?</graphics>", lambda m: block, dst, flags=re.S)
for k in ("ScreenWidth", "ScreenHeight", "Windowed"):
    v = re.search(r'<%s value="([^"]*)"' % k, src).group(1)
    dst = re.sub(r'(<%s value=")[^"]*(")' % k, lambda m: m.group(1) + v + m.group(2), dst)
open(sys.argv[2], "w", newline="").write(dst)
PY
  else
    cp "$SRC/settings.xml" "$SETX"
  fi
  say "Graphics preset applied (720p; backup: settings.xml.gta5fix.bak)"
fi

# 4. gta-boost system service (GPU cap while GTA runs, 64K mTHP)
say "Installing gta-boost service (sudo)…"
sudo install -Dm755 "$SRC/gta-boost" /etc/gta-boost/gta-boost
sudo install -Dm755 "$SRC/pageout.py" /etc/gta-boost/pageout.py
sudo install -Dm755 "$SRC/cpu7.py" /etc/gta-boost/cpu7.py
sudo install -Dm755 "$SRC/cachecheck.py" /etc/gta-boost/cachecheck.py
sudo install -Dm755 "$SRC/tune.py" /etc/gta-boost/tune.py
sudo install -Dm644 "$SRC/gta-boost.service" /etc/systemd/system/gta-boost.service
sudo systemctl daemon-reload
sudo systemctl enable --now gta-boost.service
# Optional (--logger): per-session log (temps, clocks vs caps, per-thread CPU and wait, GPU, memory,
# background processes, crashes) in ~/gta-test/logs, as a user service that also runs in Game Mode.
if [ $DO_LOGGER = 1 ]; then
  say "Installing the session logger (user service)…"
  install -Dm755 "$SRC/tools/gta-logger.py" "$HOME/gta-test/gta-logger.py"
  install -Dm755 "$SRC/tools/analyze-log.py" "$HOME/gta-test/analyze-log.py"
  mkdir -p "$HOME/.config/systemd/user"
  cat > "$HOME/.config/systemd/user/gta-logger.service" <<UNIT
[Unit]
Description=GTA V session logger (temps, freqs, per-thread CPU/wait, background processes)

[Service]
ExecStart=/usr/bin/python3 -I $HOME/gta-test/gta-logger.py
Nice=19
CPUAffinity=0-2
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
UNIT
  systemctl --user daemon-reload
  systemctl --user enable --now gta-logger.service
  sudo loginctl enable-linger "$USER"   # keeps it running in Game Mode
  say "Logger on. Report: python3 -I ~/gta-test/analyze-log.py"
fi
# Fedora's zram default (swappiness 180) swaps GTA's own pages too eagerly; 80 keeps them in RAM
echo 'vm.swappiness = 80' | sudo tee /etc/sysctl.d/90-gta5-swappiness.conf >/dev/null
sudo sysctl -q -w vm.swappiness=80
# bigger free-memory reserve (128 MB): with High textures RAM gets tight and the kernel logged
# "page allocation failure" for wineserver; the reserve gives it room in those moments
echo 'vm.min_free_kbytes = 131072' | sudo tee /etc/sysctl.d/91-gta5-minfree.conf >/dev/null
sudo sysctl -q -w vm.min_free_kbytes=131072

# Old user service from v1, if present
systemctl --user disable --now gta-tame.service 2>/dev/null || true
rm -f "$HOME/.local/bin/gta-tame" "$HOME/.config/systemd/user/gta-tame.service"

# 5. Optional swap tuning
if [ $DO_SWAP = 1 ]; then
  # v2.8 and older used 4 GB: with 6 GB the launcher's paged-out memory stays compressed in RAM
  # instead of spilling to the (slow) disk swapfile; still at most 2 GB of real RAM
  if grep -q '^zram-size = 4096' /etc/systemd/zram-generator.conf 2>/dev/null \
     && grep -q 'gta5-legacy-armada-fix' /etc/systemd/zram-generator.conf; then
    sudo sed -i 's/^zram-size = 4096/zram-size = 6144/' /etc/systemd/zram-generator.conf
    say "zram raised to 6 GB (active after reboot)"
    NEED_REBOOT=1
  fi
  if ! grep -q 'gta5-legacy-armada-fix' /etc/systemd/zram-generator.conf 2>/dev/null; then
    say "Setting zram to 6 GB (sudo, active after reboot)…"
    [ -f /etc/systemd/zram-generator.conf ] && sudo cp /etc/systemd/zram-generator.conf /etc/systemd/zram-generator.conf.bak
    sudo tee /etc/systemd/zram-generator.conf >/dev/null <<'EOF'
# gta5-legacy-armada-fix: smaller zram so GTA V keeps more real RAM;
# cold pages go to the disk swapfile (/var/swapfile). Original: zram-generator.conf.bak
[zram0]
zram-size = 6144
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
echo "    Graphics are preset (720p, High textures, GPU effects high). If you get stutter or crashes in the city, set textures to Normal."
echo "    Keep the Rockstar Launcher open between sessions: close only the game (avoids a login hang)."
echo "    Proton updates replace FEX-2612 and the FEX AppConfig: run the install command again after one."
[ "${NEED_REBOOT:-0}" = 1 ] && echo "    ⚠️  Reboot once so the new zram size takes effect."
[ $DO_SWAP = 0 ] && echo "    Tip: on 12 GB devices run './install.sh --swap' to avoid out-of-memory freezes."
