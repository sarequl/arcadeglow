# ArcadeGlow

A native macOS app for playing retro games. It runs libretro cores (the same emulators RetroArch uses) built natively for Apple Silicon, inside a SwiftUI app with CRT and LCD shaders.

Open it, pick a free game, click **Get**, and you're playing a few seconds later. Already have ROM files? Add their folder and they get box art and the same one-click play.

![The Free Games catalog](docs/free-games.png)

![Pause menu](docs/pause-menu.png)
![CRT filter](docs/crt.png)

## What it does

- **Free Games**: a built-in catalog of homebrew games (Cave Story for Mega Drive, Nova the Squirrel, µCity, Starfall Salvage and more). One click downloads the game from its author's own release page, checks it against a pinned SHA-256, installs the emulator core it needs, and launches it.
- Scans your ROM folders, sorts games by system (by folder name like `snes/`, or by file extension), and pulls box art from libretro-thumbnails. `gamelist.xml` metadata is used when present.
- Downloads each emulator core the first time you play that system, from libretro's official nightly buildbot. If you already have RetroArch, its cores are reused.
- Renders through Metal with four filters: Pixel (sharp bilinear), Scanlines, CRT (curvature, aperture grille, bloom) and LCD (pixel grid for handhelds).
- Runs OpenGL cores (N64, PSP) in an offscreen GL 4.1 context and feeds their frames into the same Metal pipeline, so the filters work there too.
- Save states with thumbnails (4 slots), battery saves, fast-forward, and a pause menu you can drive with keyboard or gamepad.
- Any controller macOS supports works out of the box, up to four players.
- Ships with **Glowworm**, a tiny original snake game written as a libretro core, so the app does something before you add any games.

ArcadeGlow doesn't bundle any games. Catalog games are fetched from their creators' release pages, and the catalog only lists original homebrew whose authors publish it for free (see `Sources/ArcadeGlow/Library/Catalog.swift` for the rules and sources).

## Supported systems

NES, SNES, Nintendo 64, Game Boy, Game Boy Color, GBA, Mega Drive/Genesis, Master System, Game Gear, PC Engine, PlayStation, PSP, Neo Geo Pocket, WonderSwan, Atari 2600, arcade (FBNeo), and Java phone games (`.jar`).

Vulkan-only cores aren't supported.

## Build

You only need the Xcode Command Line Tools (no full Xcode).

```bash
./scripts/bundle.sh
```

```bash
open dist/ArcadeGlow.app
```

For quick iteration, `swift run` works too. The demo core is picked up from `.build/cores`.

## Controls

Every keyboard key below can be changed in **Settings → Controls**: click a binding, press the new key. A key you reuse moves from its old action, and **Restore Defaults** puts everything back.

| RetroPad | Default key |
|---|---|
| D-Pad and left stick | Arrow keys |
| Right stick (N64 C-buttons) | I J K L |
| B / A | Z / X |
| Y / X | A / S |
| L / R | Q / W |
| L2 / R2 | E / R |
| Start / Select | Return / Shift |
| Pause menu | Esc (Home or Select+Start on a gamepad) |
| Fast-forward | Hold Tab |
| Save / load state | F2 / F4 |

Up to four players: the keyboard and each controller can be set to P1–P4 (or off) under **Players** in the same pane, and the choice is remembered per controller. Press a button on a pad and its row lights up, so two identical pads are easy to tell apart. Gamepads work with no setup. Face buttons follow Nintendo positions by default (the bottom button is B); turn on **Match printed button labels** in the same pane if you'd rather Xbox A act as A.

Java phone games use a phone layout instead: arrows or 2/4/6/8 move, Z, Space or Return is fire/OK, Q and W are the left and right soft keys, the number row (or numpad) is the keypad, and A/S are `*` and `#`.

## Where things live

- Cores: `~/Library/Application Support/ArcadeGlow/Cores`
- BIOS and core support files: `~/Library/Application Support/ArcadeGlow/System` (PlayStation wants `scph5501.bin` or similar; PSP's PPSSPP assets and the Java runtime for phone games are fetched automatically)
- Saves and states: `~/Library/Application Support/ArcadeGlow/Saves` and `States`

## Project layout

```
Sources/CLibretro        minimal libretro header, log shim, offscreen OpenGL host
Sources/ArcadeGlow
  Emulation/             core loader (dlopen), emulation thread, audio, input
  Render/                Metal renderer and shaders
  Library/               systems table, ROM scanner, core downloader, box art
  Views/                 SwiftUI screens
TestCore/glowworm.c      the built-in demo game (software rendering test)
TestCore/gltest.c        OpenGL test core for the hardware-render path
scripts/                 app bundling and icon rendering
```

## Legal

ArcadeGlow contains no games, BIOS files or copyrighted assets. Bring your own legally obtained ROMs. Cores are downloaded from libretro (the Java phone core from the FreeJ2ME-Plus project) and keep their own licenses (several are non-commercial or GPL); ArcadeGlow doesn't bundle them, except Glowworm, which is part of this repo.

ArcadeGlow itself is MIT licensed.
