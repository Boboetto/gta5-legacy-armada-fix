# GTA V Legacy fix for ArmadaOS (Snapdragon handhelds)

Makes **Grand Theft Auto V Legacy (Steam, appid 271590)** start and run at a stable 30 fps on ArmadaOS with Proton ARM64 + FEX.

Tested on: **Retroid Pocket 6 (Snapdragon 8 Gen 2 / SM8550, Adreno 740, 12 GB RAM)**, ArmadaOS 20261109, Proton 11.0-3 (ARM64), Mesa Turnip 26.2.

🇮🇹 [Italiano più sotto](#italiano)

## The problem

1. **Crash on startup.** The game reaches "Game Init" and then dies with exception `0xC000001D` (illegal instruction) inside `C:\windows\system32\dxgi.dll`.
   Proton ARM64 installs the **native ARM64 DXVK** `dxgi.dll`. GTA V and the Rockstar overlay install **x86 hooks** on DXGI functions (such as `Present`). When the hooked ARM64 code runs, the CPU hits x86 bytes, which are an illegal instruction.
2. **Out-of-memory kills / endless loading.** The Rockstar Launcher and Social Club are emulated Chromium processes that take about 5 GB of RAM+swap. On a 12 GB device, zram filled up and the kernel OOM-killed `GTA5.exe` while it was loading.
3. **Low fps (15–28).** The Armada profile was set to FEX `compatible`, which disables Multiblock. Social Club's renderer also kept eating about 1.5 big cores during gameplay.
4. **Pause menu stuck loading in Game Mode.** On the desktop the menu opened fine. Under gamescope it showed an endless spinner. Disabling the gamescope Vulkan WSI layer fixed it. Armada already does the same for Red Dead Redemption 2.
5. **Textures stop loading, respawn and "Mission failed" never finish, and the game sometimes hangs (intermittent).** RAM ran out even at minimum settings: about 400 MB was left while GTA was streaming. Armada's default zram is as big as the RAM (11.2 GB), and with the launcher's idle Chromium pages it held about 4 GB of *real* RAM. The kernel then started swapping GTA itself out. Killing the Social Club overlay processes doesn't help, because the launcher respawns them at once.

## The fix

| What | Why |
|---|---|
| Copy Proton's **x86_64 DXVK** `dxgi.dll` + `d3d11.dll` into the game folder | x86 code is emulated by FEX, so the game's x86 hooks work. Proton's `dxgi=n` override loads the game-folder DLLs first. |
| Armada profile: FEX **`default`**, `DXVK_FRAME_RATE=30`, `cores: big` | Multiblock and reduced x87 precision give a big speedup. The 30 fps cap gives steady frame pacing and less heat. |
| Armada profile: `DISABLE_GAMESCOPE_WSI=1` | Makes the pause menu work in Game Mode. |
| **`gta-tame`** user service | While `GTA5.exe` runs, it pins the Rockstar Launcher, Social Club and helpers to the LITTLE cores (0-2), leaving the big cores (3-7) to the game. Their priority is left unchanged. |
| Optional (`--swap`): **12 GB disk swapfile + zram reduced to 4 GB** | zram keeps the hot pages (using at most about 2 GB of RAM). The launcher's cold pages go to the disk swapfile, so GTA keeps more real RAM. Needs one reboot. ⚠️ *Experimental:* this was just applied and isn't confirmed yet to fix item 5. |

## Install

```bash
git clone https://github.com/Boboetto/gta5-legacy-armada-fix
cd gta5-legacy-armada-fix
./install.sh --swap     # drop --swap if you already have enough swap
```

Then launch GTA V Legacy from Steam (Game Mode recommended). Keep the launch options Armada sets (`/usr/libexec/armada/armada-game-launch %command%`).

Recommended in-game settings: 1280×720, Texture Quality Normal, most other settings low/off. **Don't set Population Variety too low**: at 0.5 the scripted police in the prologue mission didn't spawn. Keep Armada on the **Balanced** power profile. `cpu_underclock = medium` is a good balance between fps and temperature.

### Measured (Retroid Pocket 6, Game Mode, 5 min of gameplay)
- 30 fps cap holding, "very smooth" in play (the device has no reliable fps counter under Armada, so this is subjective)
- SoC max temperature 69–72 °C on Balanced + `medium` underclock, with the stock fan curve
- 1.2–2.5 GB of RAM still available, with no crashes and no OOM kills

### Things that did *not* help
- FEX with `MemcpySetTSOEnabled=1` (alone or with `VectorTSOEnabled=1`) didn't help. It hung on "Loading Story Mode" 2 out of 2 times. The same hang later happened with `default` too, so it's intermittent and not caused by the FEX profile. The likely cause is memory pressure (see item 5).
- Killing the Social Club overlay Chromium processes doesn't help: the launcher respawns them within seconds, and the new ones are bigger.
- Running the Rockstar helpers at nice 19 didn't help either. It's not needed, because they're already on the LITTLE cores.

> ⚠️ "Verify integrity of game files" in Steam may delete `dxgi.dll`/`d3d11.dll` from the game folder. Run `./install.sh` again if the crash comes back.

## Uninstall

```bash
./uninstall.sh
```

## Notes

- GTA Online is not supported on Linux/Proton by Rockstar (BattlEye). This targets **Story Mode**.
- The "8192 MB" video memory shown in the game's graphics menu is the Vulkan heap that Turnip reports (¾ of RAM on unified-memory chips). It is not a RAM limit.
- This repo does **not** ship any game or DXVK binaries. The installer copies DXVK from your own Proton install.

---

## Italiano

Fa partire **GTA V Legacy (Steam)** su ArmadaOS e lo fa girare a 30 fps stabili. Testato su Retroid Pocket 6 da 12 GB.

**Cosa sistema:**
1. **Crash all'avvio** (`0xC000001D` in `dxgi.dll`). La DXGI ARM64 di Proton riceve gli hook x86 del gioco e dell'overlay Rockstar e va in crash. La soluzione è usare la DXVK **x86_64** di Proton nella cartella del gioco.
2. **Caricamento infinito o chiusura per memoria esaurita.** Il launcher e Social Club emulati occupano circa 5 GB. La soluzione (opzionale, `--swap`) è un file di swap da 12 GB e la zram ridotta a 4 GB, così le pagine inattive del launcher vanno su disco e la RAM resta a GTA. Serve un riavvio. *Sperimentale.*
3. **Pochi fps.** La soluzione è il profilo FEX `default` con limite a 30 fps, più `gta-tame`, che sposta il launcher sui core piccoli.
4. **Menu pausa bloccato in Game Mode.** La soluzione è `DISABLE_GAMESCOPE_WSI=1`.
5. **Texture che non si caricano, respawn bloccato, blocchi intermittenti.** La causa è la RAM esaurita: la zram predefinita (11,2 GB) occupava circa 4 GB di RAM vera. La soluzione è la stessa del punto 2 (sperimentale).

Consiglio: non abbassare troppo la **Varietà popolazione**. A 0,5 nella prima missione i poliziotti non comparivano.

**Installazione:**
```bash
git clone https://github.com/Boboetto/gta5-legacy-armada-fix
cd gta5-legacy-armada-fix
./install.sh --swap
```
Disinstallazione: `./uninstall.sh`. Se Steam "verifica i file", rilancia `./install.sh`.

## License

MIT. See [LICENSE](LICENSE).
