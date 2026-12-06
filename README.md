# GTA V Legacy fix for ArmadaOS (Snapdragon handhelds)

Makes **Grand Theft Auto V Legacy (Steam, appid 271590)** start and run at a stable 30 fps on ArmadaOS with Proton ARM64 + FEX.

Tested on: **Retroid Pocket 6 (Snapdragon 8 Gen 2 / SM8550, Adreno 740, 12 GB RAM)**, ArmadaOS 20261109, Proton 11.0-3 (ARM64), Mesa Turnip 26.2.

🇮🇹 [Italiano più sotto](#italiano)

## The problem

1. **Crash on startup.** The game reaches "Game Init" and then dies with exception `0xC000001D` (illegal instruction) inside `C:\windows\system32\dxgi.dll`.
   Proton ARM64 installs the **native ARM64 DXVK** `dxgi.dll`. GTA V and the Rockstar overlay install **x86 hooks** on DXGI functions (such as `Present`). When the hooked ARM64 code runs, the CPU hits x86 bytes, which are an illegal instruction.
2. **Out-of-memory kills / endless loading.** The Rockstar Launcher and Social Club are emulated Chromium processes that take about 5 GB of RAM+swap. On a 12 GB device, zram filled up and the kernel OOM-killed `GTA5.exe` while it was loading.
3. **Low fps (15–28).** The Armada profile was set to FEX `compatible`, which disables Multiblock. Social Club's renderer also kept eating about 1.5 big cores during gameplay.

## The fix

| What | Why |
|---|---|
| Copy Proton's **x86_64 DXVK** `dxgi.dll` + `d3d11.dll` into the game folder | x86 code is emulated by FEX, so the game's x86 hooks work. Proton's `dxgi=n` override loads the game-folder DLLs first. |
| Armada profile: FEX **`default`**, `DXVK_FRAME_RATE=30`, `cores: big` | Multiblock and reduced x87 precision give a big speedup. The 30 fps cap gives steady frame pacing and less heat. |
| **`gta-tame`** user service | While `GTA5.exe` runs, it pins the Rockstar Launcher, Social Club and helpers to the LITTLE cores (0-2), leaving the big cores (3-7) to the game. It does **not** lower their priority: at nice 19 the pause menu got stuck loading. |
| Optional **12 GB swapfile** (`--swap`) | Lower priority than zram. Idle launcher pages go there instead of the game getting OOM-killed. |

## Install

```bash
git clone https://github.com/Boboetto/gta5-legacy-armada-fix
cd gta5-legacy-armada-fix
./install.sh --swap     # drop --swap if you already have enough swap
```

Then launch GTA V Legacy from Steam (Game Mode recommended). Keep the launch options Armada sets (`/usr/libexec/armada/armada-game-launch %command%`).

Recommended in-game settings: 1280×720, Texture Quality Normal, everything else low/off. Keep Armada on the **Balanced** power profile. `cpu_underclock = medium` is a good balance between fps and temperature.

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
2. **Caricamento infinito o chiusura per memoria esaurita.** Il launcher e Social Club emulati occupano circa 5 GB. La soluzione è un file di swap da 12 GB (opzionale, `--swap`).
3. **Pochi fps.** La soluzione è il profilo FEX `default` con limite a 30 fps, più `gta-tame`, che sposta il launcher sui core piccoli.

**Installazione:**
```bash
git clone https://github.com/Boboetto/gta5-legacy-armada-fix
cd gta5-legacy-armada-fix
./install.sh --swap
```
Disinstallazione: `./uninstall.sh`. Se Steam "verifica i file", rilancia `./install.sh`.

## License

MIT. See [LICENSE](LICENSE).
