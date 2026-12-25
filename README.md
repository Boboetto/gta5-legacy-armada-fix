# GTA V Legacy fix for ArmadaOS (Snapdragon handhelds)

Makes **Grand Theft Auto V Legacy (Steam, appid 271590)** start, stay stable and stay cool on ArmadaOS with Proton ARM64 + FEX.

Tested on: **Retroid Pocket 6 (Snapdragon 8 Gen 2 / SM8550, Adreno 740, 12 GB RAM)**, ArmadaOS 20261109, Proton 11.0-3 (ARM64) + FEX-2612, Mesa Turnip 26.2.6 / 26.3.2, kernel 7.2. Balanced profile, stock clocks or lower (nothing overclocked).

**Other devices:** the fixes are not RP6-specific. Any Snapdragon handheld on **ArmadaOS** can use the one-command installer (FEX-2612 is only installed on 8 Gen 2-class CPUs with i8mm/dotprod; others get Proton's FEX and server-side sync). On **SteamOS ARM** (or another ARM Linux with Steam + Proton ARM64) the same techniques apply — DXVK/`dxvk.conf`, FEX settings, env vars, `gta-boost`, swap/zram — but the installer writes Armada-specific config (`/etc/armada/game-tweaks.json`, `armada-power`), so those parts need adapting by hand.

**Storage matters:** GTA streams the world from disk all the time. Use the internal UFS storage or a **fast microSD (A2, U3/V30)**. A slow card means late textures, pop-in and stutter no tweak can fix.

🇮🇹 [Italiano più sotto](#italiano)

## Result

| Config | fps | SoC temp | Power | Freezes |
|---|---|---|---|---|
| **Default on Snapdragon 8 Gen 2**: 720p, **High textures**, GPU effects high, fsync + FEX-2612 + native DXVK/XAudio2 + `gta-boost` | **30 fps (the cap) most of the time, on foot and driving**; mid-20s in the busiest downtown streets | **63 °C avg, 69 °C max** | **~7.5 W** in game (~5.7 W in menus), ≈3 h battery | none in 45 min (Game Mode) |
| Fallback (other CPUs / Proton versions): server-side sync + Proton's FEX | ~16–27 | ~62–67 °C | ~5–6 W | none seen |
| Old: fsync with Proton's bundled FEX | ~25–31 | ~70–80 °C | ~8–10 W | **yes**, after 3–30 min (see Known issue) |

Story Mode only. GTA Online does not work on Linux (BattlEye, Rockstar's choice).

## The problems and the fixes

| Problem | Cause | Fix |
|---|---|---|
| Crash right after loading (`0xC000001D` in `dxgi.dll`) | Proton ARM64 ships a native ARM64 DXVK. GTA and the Rockstar overlay write **x86 hooks** into it. | Proton's own **x86_64 DXVK** `dxgi.dll` + `d3d11.dll` in the game folder (emulated by FEX, so the hooks work). Mixing x86_64 `dxgi` with ARM64 `d3d11` drops to ~0.2 fps, so don't. |
| RAM runs out after 20–30 min, the whole device freezes | Turnip reports an 8.4 GB "VRAM" heap on unified memory, and GTA fills real RAM with ~7 GB of textures | `dxvk.conf`: `dxgi.maxDeviceMemory` capped (2048 at first; now 4096 for High textures, safe because `gta-boost` frees ~2 GB from the launcher) |
| Textures stop loading, respawn / "Mission failed" never ends, freeze on "Loading Story Mode" | Wake-up lost with ntsync/fsync under FEX ARM64EC (see Known issue) | Server-side sync: `PROTON_NO_NTSYNC=1` + `PROTON_NO_FSYNC=1` |
| 15–28 fps at first | FEX `compatible` profile, heavy underclock | FEX `fast`, Balanced `medium` + schedutil, DXVK CPU options (below) |
| Too hot (75–80 °C) | CPU at stock clocks / governor stuck on `performance`; the GPU at 680 MHz adds heat but no fps | `medium` underclock; while GTA runs (`gta-boost`): CPU governor `ondemand`, GPU scaling on demand but capped at 550 MHz; big cores and prime core both follow temperature curves (big 1.65 → 1.17 GHz, prime 2.48 → 1.98 GHz, from 63–65 °C up to 69.5 °C), so the SoC stays at or just under 70 °C |
| ~130% CPU wasted on the big cores | The Rockstar Launcher's built-in Chromium keeps rendering in the background | `gta-boost` keeps the launcher off GTA's main core from the start, and **90 s after GTA starts** moves it to the little cores at lowest priority with a CPU ceiling (v3.2). ~6–8 °C cooler, better minimum fps |
| v3.1: the launcher was often *not* moved in shorter sessions | `gta-boost` counted loop iterations, not time; with GTA's ~150 threads each loop took >3 s, so "5 minutes" became 10+ | Wall-clock timers. Measured with MangoHud: after the move GTA went from ~2.4 to ~3.4 cores of CPU and fps went up |
| v3.1: ~1 big core lost to Wine helpers | `winedevice.exe` (~45%), Proton's Xalia accessibility helper (~18%), Wine services, all on the big cores next to GTA | `gta-boost` puts Wine's helper processes on the little cores right away; `PROTON_USE_XALIA=0` |
| v3.1: SoC above 70 °C once GTA got the CPU back | More CPU for the game = more frames = more heat; the ARM64X DXVK ignores `DXVK_FRAME_RATE` | Steady **30 fps cap** through MangoHud's limiter (`fps_limit=30`, overlay hidden), Desktop and Game Mode |
| v3.2: during the first minutes the launcher took ~42% of the prime core | Before the delayed move, its Chromium renderer was free to run on cpu7, next to GTA's main thread | From GTA start the launcher may only use cpu0-6 (nice 10); full move after 90 s |
| v3.2: the launcher still burned ~2 cores after the move | Linux priority (nice) is per thread: only each process's first thread was lowered, Chromium's busy threads were not. ~200% CPU on the little cores = heat for the whole SoC | All its threads get nice 19, and its cgroup gets a CPU ceiling (one core in total; 50% coincided with a launcher crash after 40 min) |
| v3.2: streaming hitches | GTA lowers its own disk-reader threads (`disk$0`) to the lowest priority (nice 19). Fine on Windows with idle cores; here all 8 cores are busy and they wait for their turn | `gta-boost` puts them back at normal priority (0). MangoHud, 5 min downtown: 25 fps avg, 2 frames over 200 ms (worst 220 ms), 69 °C max |
| v3.2: a 72 °C peak near the prime core | Both curves were already at their lowest step | One more step above 69.5 °C on both curves (prime 1.98 GHz, big 1.17 GHz) |
| v5.5: in long sessions and while charging the clocks dropped early and fps with them | The temperature curves were tuned for a cool device under 70 °C; charging alone adds 5–6 °C to the SoC (battery 36–39 °C), so in steady state the curves sat on their low steps | Curves start higher (prime from 67 °C, big from 68.5 °C, GPU 475 MHz step at 73.5 °C, hard safety steps before 75 °C). While GTA runs the **charge current is limited to 3 A** (still charges: more power goes in than GTA uses), restored when it exits. Equilibrium 62–67 °C (peaks up to 73 °C) |
| v5.3: stutter (frames over 100 ms) and short freezes in game | GTA peaks at ~8.2 GB (6.4 GB in RAM incl. ~4.5 GB of GPU buffers, the rest swapped); its own pages started going to swap exactly when it passed the 8 GB protection. The stalls coincide with 50–300 MB reclaim bursts | GTA's RAM protection raised to **9 GB**, and GTA's GPU buffers are no longer swappable while it runs (`msm` `enable_eviction=N`, restored on exit). Benchmark (cool device, uncapped): frames over 100 ms **69 → 34–44**, avg **24.9 → 26.8 fps**, 1% low 2.8 → 4.9–5.6 |
| v5.1: SoC up to 73 °C before GTA even started (repeated launches, charging) | `gta-boost` only acted once GTA5.exe existed; the launcher and Social Club start-up (emulated Chromium) ran at full clocks | The thermal side (CPU/GPU caps, temperature curves, governor) starts with the Rockstar Launcher / PlayGTAV; per-process changes still wait for GTA5.exe. Night test, 10 launches while charging: never at or above 70 °C |
| v5.0: GTA sat at the Rockstar loading screen with ~0% CPU (audio looping), or the launcher hung | GTA waits for the Social Club (emulated Chromium) while it starts; anything that slows the Social Club in that phase (Wine's core services moved to busy little cores at low priority, early pageouts to zram, a tight memory ceiling, the MangoHud layer) made the start-up fail | `gta-boost` no longer touches Wine's core services (services, rpcss, svchost, plugplay, steam.exe); pageouts start at 120 s (v4.7); MangoHud is no longer installed by default. Night test, 10 launches: 9 loaded (35–181 s), 1 unclear, no hang |
| v4.4–v4.9: temperature peaks of 70.7–71.5 °C | The hotspot sensors jump 10+ °C in one reading; the curves went back up in a cool moment and the next spike overshot | "Down fast, up slow": curves follow the peak of the last 20 s and climb one step every 10 s; GPU drops to 475 MHz at 69.5 °C; 64 KB mTHP back to `inherit` (fewer compaction stalls); orphan cleanup only touches processes that existed when GTA exited |
| v4.3: GTA died at random launches with `vkCreateDevice Exception 0xc0000005` (exit 0x3) | After a sudden power-off the Turnip shader cache kept its index but lost the end of its data file (32661 index entries, 31009 records): the driver read past the end while GTA created its Vulkan device | `gta-boost` checks GTA's Mesa/Turnip cache at every boot ([`files/cachecheck.py`](files/cachecheck.py)) and deletes it if it is corrupt; the driver rebuilds it (some extra stutter for a while) |
| v4.2: Armada Control (in Steam's UI) felt stuck | Free RAM sat at 160-180 MB, just above the 128 MB minimum; Steam's UI was among the first things swapped out. (Armada's LAVD scheduler is still ejected ~20 s after GTA starts in most sessions, "sdt_alloc: failed to allocate data from pool", even with this reserve: an Armada/LAVD issue, the system falls back to the normal Linux scheduler) | While GTA runs: `vm.min_free_kbytes` 256 MB and `watermark_scale_factor` 200 (kswapd starts earlier), restored on exit; the Game Mode session cgroup (gamescope + Steam UI) protected up to 768 MB |
| v4.1: with GTA protected, the compositor, audio or controller service could be the ones swapped out (image/audio hitches, late inputs) | Everything that is not GTA was equally "first in line" for swap | `memory.low` also on the cgroups of gamescope (Game Mode) or kwin + Xwayland (desktop), pipewire, pipewire-pulse, wireplumber and inputplumber, and on their ancestors (`memory_recursiveprot`), ~600 MB in total, only while GTA runs. Order under pressure: launcher, Steam and idle services first; GTA and these last |
| v4.0: GTA itself was swapped out (1.5–1.8 GB, ~450 swap-ins/s = stutter) while other programs kept their RAM | Swap is shared by the whole system; the kernel reclaimed GTA like everything else | GTA5.exe and its wineserver live in their own cgroup with `memory.low` (8 GB, incl. its ~5 GB of GPU buffers): under pressure the kernel swaps the launcher, Steam, the desktop and services first, GTA last. A priority, not a hard limit, so it can never cause an out-of-memory kill |
| v3.5: after a launcher crash in Game Mode, the next sessions ran out of memory and the GPU/gamescope went down | The Rockstar Launcher, Social Club and PlayGTAV stayed alive as orphans (17 processes, ~2 GB RAM + 6 GB swap, for 1.5 h) and every new launch stacked on top of them | 20 s after GTA5.exe is gone, `gta-boost` ends the leftover launcher processes; Proton then exits by itself |
| v3.4: GTA's main thread waited ~10% of the time for its own core | It was alone on cpu7 by affinity, but kwin, Xwayland, Steam, gamescope and daemons could still run there | `gta-boost` limits every non-GTA process to cpu0-6 while GTA runs ([`files/cpu7.py`](files/cpu7.py)) and gives the cores back when it exits |
| v3.3: the RP6 froze while GTA was loading | The launcher's home page (emulated Chromium: V8 keeps generating new x86 code that FEX must translate and keep in RAM) grew past 1 GB just as GTA loaded the world; the memory fence and pageouts only started after 90 s | The launcher enters its 1 GB memory cgroup as soon as GTA5.exe starts (above that its new pages go to zram), and its idle pages are pushed to zram at 30, 60 and 120 s, then every 5 min. Measured: cgroup held at 1 GB, ~2-3 GB of RAM left free while GTA loads |
| Rockstar Launcher: "unable to connect to the Rockstar Games Services" after a launcher update | The new `RockstarService.exe` must be translated by FEX from scratch and takes longer than Wine's 10 s service start timeout (error 1053) | `ServicesPipeTimeout` = 60 s in the game's prefix registry (the installer sets it) |
| Audio crackling when driving | The emulated game mixes audio late when the CPU is busy | `PULSE_LATENCY_MSEC=100` and a 25 fps cap (some CPU headroom) |
| BattlEye running for nothing | Only GTA Online needs it, and it doesn't work on Linux anyway | Official launch option `-nobattleye` (Rockstar added it in 2024 for Story Mode) |
| DXVK itself was emulated | Proton's ARM64X DXVK crashed (0xC000001D: BattlEye/overlay hooks patching it), so we used the x86_64 one, which runs through FEX | With `-nobattleye`, a **native ARM64X DXVK 3.2.1** works: the D3D11→Vulkan work runs natively. Shipped in `files/dxvk-arm64x/` (unmodified upstream source, see BUILD.txt) and installed only if `-nobattleye` is set |
| Audio emulated, crackling on explosions | GTA installs Microsoft's x86-64 `XAudio2_7.dll` in the prefix, so all audio mixing runs through FEX | Replaced with Proton's native ARM64X XAudio2 (FAudio), plus a DLL override; the original is backed up |
| Thread ping-pong with wineserver | Default scheduler | Armada's per-game `"scheduler": "lavd"` (sched_ext LAVD, made for the Steam Deck) |
| RAM slowly disappears over a day of play | Every game session leaves ~25 MB `u1000-Shm_*` segments in `/dev/shm` (RAM). We found **3 GB** lost there | `gta-boost` deletes orphaned (unused) segments when GTA exits |
| Big fps dips in every new area, every session | FEX caps its translated-code disk cache at **1 GiB** (`DiskCacheMaxFileSize`) and then stops caching. GTA hits it, so new code is re-translated each time. | `FEX_DISKCACHEMAXFILESIZE=4294967296` (4 GiB). It gets better over sessions as the cache fills. |
| Anti-tamper code is expensive to emulate | GTA5.exe is self-modifying (protection), and FEX keeps checking/re-translating it | `SMCChecks: none` **for GTA5.exe only** via Proton's `files/share/fex-emu/AppConfig/GTA5.exe.json`. Setting `FEX_SMCCHECKS=none` globally crashes the Rockstar Launcher (Chromium JIT). |
| Black screen in Game Mode after closing the game | `DISABLE_GAMESCOPE_WSI=1` (used in v1–v2.2 for an old pause-menu freeze) | Removed: with the current setup the pause menu works with gamescope's WSI layer on |
| Out-of-memory kills while loading | Rockstar Launcher + Social Club (emulated Chromium) use ~5 GB; zram (= RAM size) holds ~4 GB of real RAM | `--swap`: 12 GB disk swapfile + 6 GB zram (max 2 GB of real RAM); `vm.min_free_kbytes` 128 MB |
| Prologue police don't spawn | Population Variety at 0.5 | Population Variety 1.0 |

## Known pitfalls (found the hard way)

- **Whole-device freezes (open problem).** With heavy memory pressure (GTA ~8 GB + Rockstar Launcher/Social Club ~5 GB on 12 GB) the RP6 sometimes hard-freezes with nothing logged (5 times in 2 days of intensive testing, mostly while relaunching/benchmarking). Not solved here: reported to Armada ([#1106](https://github.com/armada-os/armada/issues/1106)) asking for kernel lockup detectors + ramoops so it can be traced. Armada's LAVD scheduler is also ejected at GTA start ([#1107](https://github.com/armada-os/armada/issues/1107)).
- **Steady fps cap (optional):** `dxgi.maxFrameRate = 24` (or 30) in the game folder's `dxvk.conf` works with the native DXVK in both Desktop and Game Mode. On the 120 Hz panel use 24 or 30 (even pacing); 25 judders.
- **Keep the screen on until you are in game.** If the display turns off while the Rockstar Launcher opens its window it can stay stuck; close and relaunch.
- **Benchmarking:** results depend more on the device's heat state than on most tweaks (same config: 26.5 fps cool vs 24.9 fps heat-soaked). Compare settings in steady state, alternating A/B.
- Tried and **not** helpful: higher stock clocks (prime 2.96 GHz, GPU 680 MHz, 75 °C limit: more heat and fan, no gain in steady state), frequency floors, kswapd watermark 600–1000, swappiness 30 (much worse) or 150, 10 GB protection, dxvk `maxDeviceMemory` below 4096 (GTA crashes at start), FEX TSO on.

- **Don't slow down the Social Club while GTA starts.** GTA waits for the Rockstar overlay (emulated Chromium) to load; with its memory or CPU squeezed it times out ("Timed out loading Social Club UI") and GTA hangs at the loading screen. Close other heavy apps before launching.
- **`PROTON_LOG=1`** turns on FEX's internal log and DXVK info logs: slower start-up. (Earlier versions of this README blamed it for the `vkCreateDevice` crash; that crash also happened without it: the real cause was a corrupt Turnip cache, see v4.3.)
- **Game Mode: keep Steam's sharpness/scaling filter off.** With the filter at its maximum (5) gamescope hung the GPU (`hangcheck recover … offending task: gamescope-xwm`) after 2–40 minutes and the whole Game Mode session restarted. Set the frame limit to 30 in the same menu.
- **Crash `GTA5.exe+0x150dc6c`**: first seen with ScriptHookV + Menyoo loaded (4 of 4 dumps), then also once without any mod, so the trainers are not proven guilty. Not reproduced since v5.0.
- **30 fps cap**: the native DXVK ignores `DXVK_FRAME_RATE`. In Game Mode set 30 in Steam's quick menu; on the desktop `./install.sh --fpscap` adds MangoHud's limiter (in our tests start-ups were less reliable with the MangoHud layer).
- **FEX TSO**: turning x86 memory ordering back on (`FEX_TSOENABLED=1`) did not help (6 of 6 loads, but ~40% slower) and is not needed.
- **Change graphics settings before a session, not in the middle.** GTA rebuilds part of its renderer; under FEX + DXVK + Turnip every new piece is translated and compiled, so the menu crawls and memory spikes. New combinations stutter the first time they are used, then get cached. The shader cache is not reset by changing settings.
- **Don't suspend the handheld with GTA open**, and after a crash give `gta-boost` 20 s to clean up the launcher before launching again.

## What `install.sh` does

- DXVK in the game folder: native ARM64X 3.2.1 with `-nobattleye` (else Proton's x86_64 one) + [`files/dxvk.conf`](files/dxvk.conf) (VRAM cap, 2 shader-compiler threads, `relaxedBarriers`, `cachedDynamicResources`)
- **FEX-2612** ([`files/fex-2612`](files/fex-2612), MIT, build flags in BUILD.txt) into Proton 11.0 (ARM64), originals kept as `*.gta5fix.bak`. Only on CPUs with i8mm/dotprod (Snapdragon 8 Gen 2 class); then Wine sync = **fsync**. Otherwise Proton's FEX + server-side sync
- Armada profile in `/etc/armada/game-tweaks.json`: FEX `fast`, LAVD scheduler, **big cores + Wine CPU topology** (GTA sees 5 cores; little cores free), gamescope nice -20, **Mesa 26.3.2 Turnip** ([`files/turnip-26.3.2`](files/turnip-26.3.2), MIT) as Armada user driver, `DXVK_FRAME_RATE=25` (Proton's DXVK) and, only with `--fpscap`, a 30 fps cap via MangoHud's limiter (the ARM64X DXVK ignores `DXVK_FRAME_RATE`), `PROTON_USE_XALIA=0`, `PULSE_LATENCY_MSEC=100`, `PROTON_NO_NTSYNC=1` (+ `PROTON_NO_FSYNC=1` only in fallback), native XAudio2 override, `FEX_DISKCACHEPRUNESTALEENTRIES=0`
- native ARM64X XAudio2 in the prefix; Rockstar service timeout 60 s
- graphics preset ([`files/settings.xml`](files/settings.xml), only the graphics block + resolution, backup kept): 1280×720, "light but high": MSAA 2× + FXAA, reflection MSAA 2×, 16× AF, shaders/shadows/water High, post FX Very High with depth of field and light motion blur, soft shadows, SSAO and tessellation Normal; textures **Normal** (High filled the RAM and pushed GTA itself into swap), low grass/reflections/particles, population variety 0.3 (fewer models to stream = fewer cars popping in)
- `FEX_DISKCACHEMAXFILESIZE=4294967296` in the profile, and `AppConfig/GTA5.exe.json` with `SMCChecks: none` inside Proton ARM64 (GTA only)
- Balanced power profile: `cpu_underclock = medium` (big cores 2.05 GHz) with the prime core at 2.48 GHz, `cpu_governor = schedutil`, **moderate fan curve** that ramps from 55 °C (`0:51,55:60,62:77,66:102,70:140,74:180,78:215,82:255`, temp:PWM). The original file is backed up and restored by `uninstall.sh`
- **`gta-boost`** system service ([`files/gta-boost`](files/gta-boost)): while `GTA5.exe` runs: CPU governor `ondemand`, GPU on demand capped at 550 MHz, big cores on a temperature curve 1.65→1.17 GHz and the prime core on one 2.48→1.98 GHz, steps from 63 to 69.5 °C (stock clocks only, never overclocked). GTA's main thread (the process's first thread: profiling showed it is the game loop) is pinned alone on the prime core (cpu7), all other GTA threads and wineserver on the big cores 3-6. The **streaming threads** (found by bytes read from disk: one reader loads GBs of the world, its helpers decompress) get priority -5, so distant objects and textures arrive sooner when the cores are contended; GTA's own disk-reader threads (`disk$0`), which the game drops to nice 19, go back to 0. Profiling showed the microSD busy only ~26% of the time, so the wait was for CPU turns, not the card. Audio threads get priority -15 (fewer crackles under load). Wine's helper processes (`winedevice`, services, Xalia) go to the little cores right away; the Rockstar Launcher is kept off the prime core from the start and 90 s (wall clock) after GTA starts goes to the little cores too, all threads at nice 19 with a cgroup CPU ceiling (one core), and every 5 minutes its idle pages (Launcher, RockstarService, Social Club's Chromium: ~2 GB) are pushed to zram with `process_madvise(MADV_PAGEOUT)` ([`files/pageout.py`](files/pageout.py)); they come back by themselves if the launcher is used. A cgroup memory limit can't do this: the launcher's memory stays charged to the cgroup it was allocated in. That ~2 GB is what makes High textures fit. Also sets `vm.swappiness = 80` (Fedora default 180). When GTA exits: power profile defaults back, orphaned `/dev/shm` segments removed; it also enables 64 KB mTHP
- `--swap`: 12 GB `/var/swapfile` + 6 GB zram (needs one reboot); `vm.min_free_kbytes = 131072` (fewer kernel "page allocation failure" when RAM is tight)

## Install (one command)

1. Install **GTA V Legacy** from Steam, launch it once (Steam downloads Proton 11.0 ARM64), then close it.
2. In Desktop Mode open **Konsole** and paste:

```bash
curl -fsSL https://raw.githubusercontent.com/Boboetto/gta5-legacy-armada-fix/main/get.sh | bash
```

It asks for your password (for the system settings), then sets up everything. Reboot once at the end. Running it again later updates and re-applies the fix.

<details><summary>Manual install</summary>

```bash
git clone https://github.com/Boboetto/gta5-legacy-armada-fix
cd gta5-legacy-armada-fix
./install.sh --swap     # drop --swap if you already have enough swap
./install.sh --swap --logger   # optional: per-session log in ~/gta-test/logs (temps, clocks, per-thread CPU/wait, memory, crashes)
```
</details>

Keep the launch options Armada sets (`/usr/libexec/armada/armada-game-launch %command%`) and **Proton 11.0 (ARM64)**.

**In-game settings** (the installer presets them): 1280×720, DirectX 11, textures **High**, MSAA 2× + FXAA, anisotropic 16×, shaders/water/SSAO/soft shadows/post-FX high, shadows Normal, reflections/particles/grass Normal, distance scaling 0, population density ~0.3. If the city stutters, set textures to Normal first. **"Ignore suggested limits" off.** In Steam → Properties → General, set the game resolution to Default (it may be forced to 640×360).

> ⚠️ "Verify integrity of game files" deletes `dxgi.dll`/`d3d11.dll`/`dxvk.conf`, and a Proton update may delete the FEX `AppConfig`. Run `./install.sh` again after either one.

**Launch options (recommended):** `/usr/libexec/armada/armada-game-launch %command% -nobattleye`

## Known issue: freezes with fsync/ntsync

With fsync or ntsync the game runs at ~25–31 fps but stalls after a few minutes. Streaming requests stay "loading" forever (`crashcontext.log`: `Status: 3`, `Out of memory: No`), then the game freezes or crashes at `GTA5.exe+0x168f128`. During the stall the main thread spins in FEX-JIT code. About 80 worker threads sleep in `NtWaitForSingleObject → fsync_wait_objects` and never wake up. With server-side sync it never happens. Reported to Valve: [ValveSoftware/Proton#37](https://github.com/ValveSoftware/Proton/issues/37). Possibly related: [FEX-Emu/FEX#6073](https://github.com/FEX-Emu/FEX/issues/6073).

Root cause found later: the fsync objects the threads wait on are never signaled (state 0); an external FUTEX_WAKE doesn't help. With **FEX-2612** (shipped here) no stall was seen, so the installer now uses fsync with it. If you still get stalls, add `"PROTON_NO_FSYNC": "1"` to the GTA profile env in `/etc/armada/game-tweaks.json`.

## Things that did *not* help

Proton Experimental ARM64, Proton CachyOS ARM64, x86_64 Proton through Steam's FEX compat tool (the Rockstar Launcher showed a white window and used ~3× the RAM), DXVK 1.10.3, FEX `MemcpySetTSO`/`VectorTSO`, ntsync, wineserver at realtime priority, the prime core at its full 2.96 GHz stock clock (+0–2 fps, +10 °C; now capped by the temperature curve instead), CPU at stock clocks (80 °C), DirectX 10, Box64 (it can't replace FEX inside Proton ARM64), freezing the Rockstar Launcher (Story Mode talks to it; `gta-boost` only slows it down).

## Uninstall

```bash
./uninstall.sh
```

## ☕ Support

This project is free and made in my spare time. If it helped you, a donation keeps me updating it, fixing it on new ArmadaOS / Proton / FEX / Mesa versions and starting new ports for ARM64 Linux handhelds:

<a href="https://paypal.me/jebbasta/5USD"><img src="https://img.shields.io/badge/Donate-%245-00457C?style=for-the-badge&logo=paypal&logoColor=white" alt="Donate $5"></a> <a href="https://paypal.me/jebbasta/10USD"><img src="https://img.shields.io/badge/Donate-%2410-00457C?style=for-the-badge&logo=paypal&logoColor=white" alt="Donate $10"></a> <a href="https://paypal.me/jebbasta/15USD"><img src="https://img.shields.io/badge/Donate-%2415-00457C?style=for-the-badge&logo=paypal&logoColor=white" alt="Donate $15"></a> <a href="https://paypal.me/jebbasta"><img src="https://img.shields.io/badge/Any%20amount-PayPal-0079C1?style=for-the-badge&logo=paypal&logoColor=white" alt="Donate any amount"></a>

A ⭐ or a bug report with logs helps too. Thank you! 💜

🇮🇹 Ti è stato utile? Puoi supportarmi su [paypal.me/jebbasta](https://paypal.me/jebbasta).

---

## Italiano

Fa partire **GTA V Legacy (Steam)** su ArmadaOS (testato su Retroid Pocket 6, 12 GB), stabile e fresco: **~16-27 fps a ~62-67 °C, circa 4 ore di batteria**, senza blocchi.

- **Crash all'avvio** → DXVK **x86_64** di Proton nella cartella del gioco (gli hook x86 dell'overlay Rockstar mandavano in crash la DXGI ARM64).
- **RAM esaurita e blocco dell'RP6** → `dxvk.conf` limita la "VRAM" (Turnip dichiara 8,4 GB e GTA riempiva la RAM di texture): ora 4 GB, perché `gta-boost` libera ~2 GB spostando in zram il launcher inattivo (Social Club compreso) ogni 5 minuti. Così le **texture Alte** ci stanno. zram 6 GB, riserva di memoria del kernel 128 MB.
- **Texture che non si caricano, respawn bloccato con fsync** → bug del FEX incluso in Proton (segnalato su [Proton#37](https://github.com/ValveSoftware/Proton/issues/37)). L'installatore mette **FEX-2612** (compilato per Snapdragon 8 Gen 2) e usa fsync: 28-30 fps a piedi a ~66 °C, nessun blocco visto. Su altre CPU resta il FEX di Proton con sincronizzazione lato server (più lenta ma stabile).
- **Grafica preimpostata**: 720p, effetti GPU alti (MSAA 2×, SSAO, ombre morbide, acqua, shader, post FX, filtro 16×), texture **Alte**, erba/riflessi/particelle/popolazione bassi. Backup delle tue impostazioni conservato.
- **Ventola**: curva "moderate" che sale dai 55 °C, per restare intorno ai 65 °C. Il file originale viene ripristinato con `./uninstall.sh`.
- **Calore** → CPU `medium`; durante il gioco `gta-boost` mette il governor `ondemand`, la GPU on demand fino a 550 MHz, core grandi e core prime su curve di temperatura (grandi 1,65 → 1,17 GHz, prime 2,48 → 1,98 GHz, gradini da 63 a 69,5 °C, solo frequenze stock). Il thread principale di GTA ha il core prime tutto per sé, gli altri thread vanno sui core grandi. I **thread dello streaming** (riconosciuti da quanti dati leggono dal disco) hanno priorità più alta: gli oggetti lontani arrivano prima, senza costi di calore o fps. Thread audio a priorità alta, launcher in una gabbia di memoria da 1 GB, swappiness 80.
- **Il launcher Rockstar sprecava ~130% di CPU sui core grandi** (il suo Chromium) → `gta-boost` lo tiene fuori dal core prime da subito e dopo 90 secondi lo sposta sui core piccoli a priorità minima, con un tetto di CPU: 6-8 °C in meno e minimi più alti.
- **v3.1**: `gta-boost` contava i giri del ciclo invece del tempo reale, così nelle sessioni brevi il launcher non veniva spostato: ora usa l'orologio. Sposta subito sui core piccoli anche i processi di servizio di Wine (`winedevice`, Xalia…), che rubavano quasi un core grande. Misurato con MangoHud: GTA passa da ~2,4 a ~3,4 core di CPU e gli fps salgono. Per non superare i 70 °C c'è un **limite fisso a 30 fps** (limitatore di MangoHud, senza overlay), anche in Game Mode.
- **v4.3 e trappole note**: a ogni accensione `gta-boost` controlla la cache degli shader di Turnip e la cancella se uno spegnimento improvviso l'ha rovinata (causava crash casuali all'avvio di GTA). Da evitare: il filtro di nitidezza di Steam in Game Mode (blocca la GPU), rallentare il Social Club mentre GTA si avvia, cambiare la grafica a partita in corso (meglio prima), sospendere la console con GTA aperto.
- **v5.5**: curve termiche che partono più in alto (in carica la console sta 5–6 °C più calda e le frequenze scendevano troppo presto) e **carica limitata a 3 A mentre GTA è aperto** (ricarica comunque), ripristinata alla chiusura. **v5.3**: protezione della RAM di GTA a 9 GB e memoria della GPU fuori dallo swap mentre GTA gira: scatti oltre 100 ms da 69 a 34–44, fps medi da 24,9 a 26,8. Problema aperto: blocchi totali della console sotto forte pressione di memoria, senza log (segnalato ad Armada, #1106). Opzionale: limite fisso con `dxgi.maxFrameRate = 24` (o 30) in `dxvk.conf`; sullo schermo a 120 Hz 25 fps tremolano.
- **v5.1**: le curve termiche partono già con il launcher (prima solo con GTA: 73 °C all'avvio sotto carica). **v5.0**: `gta-boost` non tocca più i servizi di Wine; MangoHud non viene più installato (con lui gli avvii fallivano più spesso: per i 30 fps usa il menu rapido di Steam, o `--fpscap` sul desktop). Prova notturna: 9 avvii su 10 caricati, nessun blocco al caricamento. Correzioni: `PROTON_LOG` e i trainer non erano la causa certa dei crash (vedi sezione inglese). Regola: mai rallentare il Social Club mentre GTA si avvia.
- **v3.3**: la pagina principale del launcher (Chromium emulato) superava 1 GB proprio mentre GTA caricava il mondo, e l'RP6 si bloccava. Ora il launcher entra nella sua gabbia di memoria da 1 GB appena parte GTA e le sue pagine inattive vanno in zram a 30, 60 e 120 secondi, poi ogni 5 minuti.
- **v3.2**: il launcher non tocca più il core di GTA nemmeno nei primi minuti; la priorità minima vale per tutti i suoi thread (su Linux è per thread: prima ne veniva abbassato uno solo) e ha un tetto di CPU. I thread di lettura dal disco di GTA (`disk$0`), che il gioco mette a priorità minima, tornano normali. Un gradino in più sopra i 69,5 °C sulle due curve. MangoHud, 5 minuti in centro: 25 fps di media, 2 frame oltre i 200 ms, massimo 69 °C.
- **Altri dispositivi**: vale per tutti gli handheld Snapdragon con **ArmadaOS** (installatore automatico); su **SteamOS ARM** le stesse tecniche funzionano ma le parti specifiche di Armada vanno adattate a mano. **Serve memoria veloce**: interna UFS o microSD **A2 / U3 / V30**, perché GTA carica il mondo dal disco di continuo.
- **Launcher Rockstar: "impossibile connettersi ai servizi Rockstar" dopo un aggiornamento** → il servizio, tradotto da zero da FEX, impiega più dei 10 s concessi da Wine: l'installatore porta il limite a 60 s (`ServicesPipeTimeout`).
- **Audio che scoppietta in macchina** → buffer audio a 100 ms e limite a 25 fps.
- **Opzioni di avvio consigliate:** `/usr/libexec/armada/armada-game-launch %command% -nobattleye` (opzione ufficiale Rockstar: BattlEye serve solo per GTA Online).
- **DXVK nativo ARM64X** (con `-nobattleye`): la traduzione DirectX → Vulkan non passa più dall'emulatore.
- **Audio nativo**: l'XAudio2 x86 di Microsoft (emulato) sostituito con quello ARM64X di Proton → meno CPU e meno scoppiettii.
- **Scheduler LAVD** di Armada per GTA.
- **RAM che sparisce dopo tante sessioni** → ogni sessione lasciava ~25 MB in `/dev/shm` (memoria RAM): trovati 3 GB persi. `gta-boost` li pulisce alla chiusura di GTA.
- **Cali di fps in ogni zona nuova** → la cache del codice tradotto di FEX era limitata a 1 GB e poi smetteva di salvare: alzata a 4 GB (`FEX_DISKCACHEMAXFILESIZE`). Migliora di sessione in sessione.
- **Protezione anti-manomissione costosa sotto emulazione** → `SMCChecks: none` **solo per GTA5.exe** (file `AppConfig/GTA5.exe.json` di Proton). Non globale: farebbe crashare il launcher.
- **Schermo nero in Game Mode dopo aver chiuso il gioco** → tolto `DISABLE_GAMESCOPE_WSI` (con la configurazione attuale il menu pausa funziona anche senza).
- **Poliziotti assenti nel prologo** → Varietà popolazione 1,0.

Installazione (un comando, da Konsole in modalità desktop, dopo aver avviato GTA una volta da Steam):
`curl -fsSL https://raw.githubusercontent.com/Boboetto/gta5-legacy-armada-fix/main/get.sh | bash`, poi riavvia. Disinstallazione: `./uninstall.sh`. Se Steam "verifica i file", rilancia `./install.sh`.

## Credits

Developed with the help of [Claude Code](https://claude.com/claude-code).

## License

MIT. See [LICENSE](LICENSE).
