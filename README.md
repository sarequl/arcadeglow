# Afterglow

A native macOS frontend for the games you play on an R36S. It runs the same libretro cores those handhelds use, built natively for Apple Silicon, inside a SwiftUI app with CRT and LCD shaders.

Plug in your R36S SD card, point Afterglow at its `roms` folder, and your library shows up with box art.

![Pause menu](docs/pause-menu.jpg)
![CRT filter](docs/crt.jpg)

## What it does

- Reads the `roms/<system>/` layout used by ArkOS, dArkOS and ROCKNIX, including `gamelist.xml` names and images.
- Downloads cores on first play from libretro's official nightly buildbot (`buildbot.libretro.com`, `apple/osx/arm64`). If you already have RetroArch, its cores are reused.
- Renders through Metal with four filters: Pixel (sharp bilinear), Scanlines, CRT (curvature, aperture grille, bloom) and LCD (pixel grid for handhelds).
- Save states with thumbnails (4 slots), battery saves, fast-forward, and a pause menu you can drive with keyboard or gamepad.
- Any controller macOS supports works out of the box, up to four players. Select+Start opens the menu, same as on the R36S.
- Ships with **Glowworm**, a tiny original snake game written as a libretro core, so the app does something with zero ROMs.

## Supported systems

NES, SNES, Game Boy, Game Boy Color, GBA, Mega Drive/Genesis, Master System, Game Gear, PC Engine, PlayStation, Neo Geo Pocket, WonderSwan, Atari 2600, and arcade (FBNeo).

Cores that need OpenGL or Vulkan (N64, PSP, Dreamcast) aren't supported yet. That needs a hardware-render path (`RETRO_ENVIRONMENT_SET_HW_RENDER`), and it's the obvious next big feature.

## Build

You only need the Xcode Command Line Tools (no full Xcode).

```bash
./scripts/bundle.sh
```

```bash
open dist/Afterglow.app
```

For quick iteration, `swift run` works too. The demo core is picked up from `.build/cores`.

## Controls

| RetroPad | Keyboard |
|---|---|
| D-Pad | Arrow keys |
| B / A | Z / X |
| Y / X | A / S |
| L / R | Q / W |
| Start / Select | Return / Shift |
| Pause menu | Esc |
| Fast-forward | Hold Tab |
| Save / load state | F2 / F4 |

## Where things live

- Cores: `~/Library/Application Support/Afterglow/Cores`
- BIOS files: `~/Library/Application Support/Afterglow/System` (PlayStation wants `scph5501.bin` or similar)
- Saves and states: `~/Library/Application Support/Afterglow/Saves` and `States`

## Project layout

```
Sources/CLibretro        minimal libretro header + C log shim
Sources/Afterglow
  Emulation/             core loader (dlopen), emulation thread, audio, input
  Render/                Metal renderer and shaders
  Library/               systems table, ROM scanner, core downloader, box art
  Views/                 SwiftUI screens
TestCore/glowworm.c      the built-in demo game, also a frontend test
scripts/                 app bundling and icon rendering
```

## Legal

Afterglow contains no games, BIOS files or copyrighted assets. Bring your own legally obtained ROMs. Cores are downloaded from libretro and keep their own licenses (several are non-commercial or GPL); Afterglow doesn't bundle them, except Glowworm, which is part of this repo.

Afterglow itself is MIT licensed.
