---
title: Thrust
subtitle: A BBC Micro gravity cave-flying classic for macOS, version 1.3
cover: ../11_pod_towing_bbc.png
cover_alt: Towing the pod in the BBC Micro picture
palette: 880E4F C2185B FBE3EE
---
An authentic reworking of the 1986 BBC Micro gravity cave-flying classic Thrust for macOS — faithfully preserving the 6502 physics, scrolling dead zone, levels, and Mode 1 visuals alongside a 1:1 4:3 Hi-Res Metal edition, built in Swift with AppKit, Metal, AVFoundation, GameController and CoreHaptics — zero external dependencies.

Fly down into each planet, lock onto the glowing **pod** with your tractor beam, and tow it back out into orbit on a rigid tether while turrets fire and fuel runs low. The game is played in a fixed 4:3 picture over a strip of twelve red BBC Micro function keys, as an authentic **BBC Micro** picture or in sharp **Hi-Res**.

# Gallery

| ![Title page (Hi-Res)](../00_title.png) | ![Title page (BBC Micro)](../01_title_micro.png) |
|---|---|
| ![Towing the pod (Hi-Res)](../10_pod_towing_hd.png) | ![Towing the pod (BBC Micro)](../11_pod_towing_bbc.png) |
| ![Planet 4 blast door (Hi-Res)](../08_level3_door_hd.png) | ![Planet 4 blast door (BBC Micro)](../09_level3_door_bbc.png) |

# The screen

The game fills a fixed 4:3 picture (1024 × 768) with a strip of twelve red BBC function keys under it. The window is 1024 × 832 and keeps its shape when you resize it or go full screen, with black bars round it.

- **The score line** runs along the top of the picture. In Hi-Res it shows **FUEL** (a gauge and the count), **HIGH** and **SCORE**; the BBC Micro picture keeps the authentic **FUEL / LIVES / SCORE** bar.
- **Spare ships** sit along the bottom left in Hi-Res, with the **planet** and its loop twist (reverse gravity, invisible landscape) in the middle of the bottom band.
- **The function-key strip** shows what each key does now. Press the key on the keyboard or click it on the strip. A key that can't be used is dimmed; a key that is on (the page you are looking at, PLAYING, PAUSE, HI-RES) is blue.
- **The mouse pointer** always stays visible, and a click never starts a game.

# The title page

The title page shows a planet with the THRUST logo, **PRESS SPACE OR F1 TO PLAY** and the top three scores, on dark panels. Press **Space**, **Return** or **F1** to play. **F5** shows the whole high-score table, **F6** the controls and **F7** what everything is worth; press the key again or **Esc** to close the page.

In the BBC Micro picture the title is a period one: a blocky THRUST built from 8 × 8 character cells in MODE 2 colours, with the page's text in the BBC font.

| ![High scores page (F5)](../02_high_scores.png) | ![Controls page (F6)](../03_controls.png) |
|---|---|

# Pausing

**F2**, **Esc** or **P** pauses the game and shows a plain **PAUSED** screen. **F2**, **Esc** or **F1** (RESUME) carries on; **F11** goes back to the title page. You can change the control with **F8** while paused.

| ![Scoring page (F7)](../04_scoring.png) | ![Paused](../13_pause.png) |
|---|---|

# Features
- **Authentic 6502 BBC Micro core**: Ported from James Randall's MIT-licensed `ts-thrust` and Kieran Connell's 6502 disassembly of Jeremy C. Smith's 1986 original.
  - All six original BBC Micro planets, cycling across standard, reverse-gravity, invisible-terrain, and combined reverse-gravity + invisible-terrain loops.
  - Faithful Q7.8 fixed-timestep physics (~33.33 Hz), 32-step ship rotation (3 of every 4 ticks) with **STEER NORMAL / REVERSED** on F9, and pendulum torque on the rigid pod tether.
  - Pixel-accurate collision buffer, dead-zone camera scrolling, fuel siphoning from canisters (and 300-point drain bonus), reactor gun suppression and 10-second meltdown countdown, plus exact `slide`, `step`, and `chevron` switch-triggered blast doors.
- **Two Pictures (F12)**:
  - **Hi-Res**: Locked 1:1 to the exact 4:3 `320×256` playfield and collision footprints, pairing hi-res 3D hero `ship` and `pod` sprites with SDF terrain lighting and dynamic shadows, HDR bloom, tractor beam/tow tether, fuel siphon beams, exact door geometry, and teleport cross animations. A clean picture: no haze, film grain or colour fringing, a dark sky and sharp rock, with the gun turrets sitting flush on their slopes exactly where the BBC Micro ones are.
  - **BBC Micro**: Exact `320×256` 4-colour Mode 1 pixel framebuffer with crisp retro rendering, authentic per-planet palettes, the BBC font and a blocky title page.
- **Audio & Haptics**: Real-time 8-bit chip synthesiser (square waves and 15-bit LFSR noise with filtering and reverb); with JOYSTICK chosen on F8, controller rumble, impact pulses, and DualSense fuel light bar / trigger feedback.
- **Scoring**: shoot a fuel pod 150, draw one up with the tractor 300, destroy a gun turret 750, tow the pod out 2000–4000 (by planet), and +2000 more for blowing up the planet. An extra ship every 10,000 points.
- **High scores**: top 8 with initials, on the title page (top three) and the F5 page, saved to `~/Library/Application Support/Thrust/highscores.json`.

# Controls

The game starts with the keyboard only. **F8** (on the title page or when paused) chooses **KEYS** or **JOYSTICK**; the choice is remembered between runs, and a controller only plays when chosen. The keyboard always works. There is no mouse play: rotating the ship needs keys or a stick.

| Action | Keyboard | DualSense (F8 JOYSTICK) | Xbox (F8 JOYSTICK) |
|---|---|---|---|
| Rotate | Z / X, ← / → or A / D | Left stick or D-pad | Left stick or D-pad |
| Thrust | Shift, ↑ or W | R2 | RT |
| Fire | Return, J or Ctrl (/ also works) | ✕ or R1 | A or RB |
| Shield / tractor | Space, ↓, S or K | L2, L1 or ○ | LT, LB or B |
| Pause | F2, Esc or P | Options | Menu |

Space, Return or F1 start a game; a click never does. Also: **M** mute, **G** Hi-Res / BBC Micro, **F** (or ⌃⌘F) full screen.

With JOYSTICK chosen, a DualSense's light bar shows remaining fuel (green, amber, red) and flashes during a meltdown, and both DualSense and Xbox controllers play engine rumble and impact haptics. Connect a controller over Bluetooth in System Settings, then launch the game and press F8.

# Function keys

| Key | What | Key | What |
|---|---|---|---|
| F1 | Play (Resume when paused) | F7 | Scoring page (title page) |
| F2 | Pause | F8 | Control: KEYS / JOYSTICK (title page or paused) |
| F3 | Sound on/off | F9 | Steer: NORMAL / REVERSED |
| F4 | Music on/off | F10 | Full screen (also ⌃⌘F) |
| F5 | High scores page (title page) | F11 | Back to the title page |
| F6 | Controls page (title page) | F12 | Hi-Res on/off (off is the BBC Micro picture) |

Keys that can't be used are dimmed; a key that is on is blue.

\pagebreak

# Installing a release
1. Download `Thrust-v1.3-macOS-arm64.dmg` (or the `.zip`) from the [Releases](https://github.com/Redbreva/Thrust/releases) page. It needs a Mac with Apple silicon and macOS 14 or later.
2. Open the disk image and drag **Thrust** into **Applications**.
3. The app is ad-hoc signed, not notarised, so macOS blocks it the first time. Try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/Thrust.app` in Terminal.

To make a new release package: `./package_release.sh 1.3` (writes `~/Developer/Builds/Thrust/dist/`).

# Building and running

Everything builds outside iCloud Drive, in `~/Developer/Builds/Thrust` (`THRUST_BUILD_DIR` to change it).

Needs macOS 14 or later and Xcode (Swift 5.10+).

```
./bundle_app.sh
open ~/Developer/Builds/Thrust/Thrust.app
```

Run the unit tests (BBC renderer, collision buffer, doors, fuel siphon, scroll dead zone, level/SDF validity, 6502 physics):

```
./run_tests.sh
```

Render the screenshot set (title pages, F5–F7 pages, planet 1, the planet 4 door, pod towing and the pause screen, in Hi-Res and the BBC Micro picture) without opening a window:

```
~/Developer/Builds/Thrust/.build/release/ThrustApp --snapshot ~/Developer/Builds/Thrust/snapshots
```

# Layout

| Path | What |
|---|---|
| `Sources/ThrustCore/Game.swift`, `Physics6502.swift` | 6502 Thrust simulation, fixed-timestep physics, pod tether, camera scroll |
| `Sources/ThrustCore/LevelLibrary.swift`, `Level.swift` | Original 6 BBC Micro levels, blast doors, switches, SDF generation |
| `Sources/ThrustCore/BBCRenderer.swift`, `BBCSprites.swift`, `CollisionBuffer.swift` | Mode 1 `320×256` framebuffer, pixel sprites, collision buffer |
| `Sources/ThrustCore/HighScores.swift`, `Vec2.swift` | Persistent top-8 high scores and vector helpers |
| `Sources/ThrustApp/Renderer.swift`, `Shaders.swift` | Metal pipeline, 4:3 picture placement, SDF lighting, bloom |
| `Sources/ThrustApp/Art.swift`, `RetroArt.swift`, `SpriteBankData.swift`, `Atlas.swift`, `IconRenderer.swift` | PS5 hero sprites, Core Graphics art, glyph atlas, app icon |
| `Sources/ThrustApp/GameScene.swift`, `Effects.swift`, `Batch.swift` | Title page, F5–F7 pages, pause, score line, Hi-Res & BBC Micro pictures, particles |
| `Sources/ThrustApp/BBCFrame.swift`, `BBCTitle.swift` | The BBC frame and function-key strip; the BBC Micro block title |
| `Sources/ThrustApp/Audio.swift` | Chip synthesiser, sound effects, and title music |
| `Sources/ThrustApp/Input.swift`, `main.swift` | Keyboard, controllers (F8), haptics, window & menu, `--snapshot` |
| `Tests/ThrustCoreTests/` | Unit tests |
