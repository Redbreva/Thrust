# Thrust — v1.6

An authentic BBC Micro gravity cave-flying game called **Thrust**, rebuilt for macOS from Jeremy C. Smith's 1986 6502 original (via Kieran Connell's disassembly and James Randall's MIT-licensed `ts-thrust`). It is played in a fixed 4:3 picture over a strip of twelve red BBC function keys, as an authentic **BBC Micro** Mode 1 picture or in sharp **Hi-Res** (a Metal renderer with hi-res hero sprites, SDF terrain lighting and HDR bloom), with chip audio and controller haptics.

Fly down into each planet, lock onto the glowing **pod** with your tractor beam, and tow it back out of orbit on a rigid tether while gun emplacements fire at you and your fuel runs down. Blast switches to open sliding, step, and chevron blast doors, suppress or overload the reactor, and escape before the 10-second meltdown countdown expires.

## Gallery

| Title page (Hi-Res) | Title page (BBC Micro) |
|---|---|
| ![Title page (Hi-Res)](docs/00_title.png) | ![Title page (BBC Micro)](docs/01_title_micro.png) |

| Towing the pod (Hi-Res) | Towing the pod (BBC Micro) |
|---|---|
| ![Towing the pod (Hi-Res)](docs/10_pod_towing_hd.png) | ![Towing the pod (BBC Micro)](docs/11_pod_towing_bbc.png) |

| Planet 4 blast door (Hi-Res) | Planet 4 blast door (BBC Micro) |
|---|---|
| ![Planet 4 blast door and switches (Hi-Res)](docs/08_level3_door_hd.png) | ![Planet 4 blast door and switches (BBC Micro)](docs/09_level3_door_bbc.png) |

| High scores (F5) | Controls (F6) |
|---|---|
| ![High scores page](docs/02_high_scores.png) | ![Controls page](docs/03_controls.png) |

| Scoring (F7) | Paused |
|---|---|
| ![Scoring page](docs/04_scoring.png) | ![Paused](docs/13_pause.png) |

## Downloads

| Release | What | Files |
|---|---|---|
| **v1.6** | A clean start (this code) | `Thrust-v1.6-macOS-arm64.dmg`, `Thrust-v1.6-macOS-arm64.zip` |
| **v1.5** | Remembered display | `Thrust-v1.5-macOS-arm64.dmg`, `Thrust-v1.5-macOS-arm64.zip` |
| **v1.4** | Controller pause and low-battery warning | `Thrust-v1.4-macOS-arm64.dmg`, `Thrust-v1.4-macOS-arm64.zip` |
| **v1.3** | The BBC frame and function-key strip | `Thrust-v1.3-macOS-arm64.dmg`, `Thrust-v1.3-macOS-arm64.zip` |
| **v1.2** | Earlier release | `Thrust-v1.2-macOS-arm64.dmg`, `Thrust-v1.2-macOS-arm64.zip` |
| **v1.1** | Earlier HD release | `Thrust-v1.1-macOS-arm64.dmg`, `Thrust-v1.1-macOS-arm64.zip` |
| **v1.0** | First release, as Tether | `Tether-v1.0-macOS-arm64.dmg`, `Tether-v1.0-macOS-arm64.zip` |

1. Download `Thrust-v1.6-macOS-arm64.dmg` (or the `.zip`) from the
   [Releases](https://github.com/Redbreva/Thrust/releases) page. It needs a Mac with Apple silicon and macOS 14 or later.
2. Open the disk image and drag **Thrust** into **Applications**.
3. The app is ad-hoc signed, not notarised, so macOS blocks it the first time. Try to open it once, then go to
   **System Settings → Privacy & Security** and click **Open Anyway**. Or run
   `xattr -dr com.apple.quarantine /Applications/Thrust.app` in Terminal.

To make a new release package: `./package_release.sh 1.6` (writes `~/Developer/Builds/Thrust/dist/`).

## What's New in v1.6

- **A clean start**: the key or button that starts a game is no longer also taken as your first move or shot in it.

## What Was New in v1.5

- **The game remembers your display**: it starts in the BBC Micro picture the first time, then in whichever you last chose with `F12`.

The game is unchanged.

## What Was New in v1.4

- **Losing the controller pauses the game**, and the pause screen says when it has reconnected. `Space` or `F1` carries on with the keyboard.
- **Low-battery warning** for the controller.
- **A clearer pause screen**, showing which controls are chosen and that `F11` ends the game.

## What Was New in v1.3

- **The BBC frame**: a fixed 4:3 picture (1024 × 768) over a strip of twelve red BBC function keys. The window is
  1024 × 832 and keeps its shape when resized, with black bars round it. The side rails and the old in-game menus
  have gone.
- **Score line and ships**: in Hi-Res, FUEL (gauge and count), HIGH and SCORE along the top of the picture, the spare
  ships along the bottom left and the planet (with its loop twist: reverse gravity, invisible landscape) in the
  middle of the bottom band. The BBC Micro picture keeps the authentic FUEL / LIVES / SCORE bar.
- **Function keys**: **F1** Play / Resume, **F2** Pause, **F3** Sound, **F4** Music, **F5** High scores, **F6** Controls,
  **F7** Scoring, **F8** Control, **F9** Steer, **F10** Full screen, **F11** Title, **F12** Hi-Res on/off. Keys that
  can't be used are dimmed; a key that is on is blue. Click them on the strip or press them on the keyboard.
- **F9 steers NORMAL or REVERSED** (it was a menu item); the strip and the F6 page show which.
- **F8 chooses the control: KEYS or JOYSTICK**. Keyboard only to start with; the choice is remembered. Change it on
  the title page or when paused. A controller (with its haptics and the DualSense light bar) only plays when chosen.
  Mouse play has gone: rotating the ship needs keys or a stick.
- **The pointer always stays visible**, and a click never starts a game: Space, Return or F1 do.
- **A new title page** (logo, PRESS SPACE OR F1 TO PLAY, the top three scores, on dark panels), **High scores**,
  **Controls** and **Scoring** pages on F5, F6 and F7, and a plain **PAUSED** screen.
- **A period BBC Micro title**: in the BBC Micro picture the title page has a blocky THRUST built from 8 × 8
  character cells in MODE 2 colours, with its text in the BBC font.
- **A cleaner Hi-Res picture**: the haze, film grain and colour fringing have gone, the sky is darker and the rock
  sharper, and the gun turrets now sit flush on their slopes exactly where the BBC Micro ones are.
- **Two pictures, not three**: the Arcade CRT mode has gone; F12 (or `G`) switches between Hi-Res and the BBC Micro
  picture.
- **Smaller screenshots** in this README and the user guide.

## Key Features

- **Authentic 6502 BBC Micro core**:
  - Six original BBC Micro planets, cycling through standard, reverse-gravity, invisible-terrain, and combined reverse-gravity + invisible-terrain loops.
  - Q7.8 fixed-timestep physics (~33.33 Hz), 32-step rotation on 3 of every 4 ticks, dead-zone camera scrolling, and rigid-rod pod tether with pendulum torque.
  - Exact `slide`, `step`, and `chevron` blast doors triggered by wall switches, pixel-accurate collision buffer, fuel siphoning (plus 300-point drain bonus), and reactor suppression / 10-second meltdown countdown.
  - `STEER NORMAL / REVERSED` on `F9`.
- **The BBC Frame**: a fixed 4:3 picture over a strip of twelve red BBC function keys that shows what each key does now.
- **Two Pictures (`F12`)**:
  - **Hi-Res**: locked 1:1 to the exact 4:3 `320×256` playfield and collision footprints, pairing hi-res 3D hero `ship` and `pod` sprites with SDF terrain bevel lighting & soft shadows, HDR bloom, tractor beam, tow tether, fuel siphon beams, exact door geometry, and teleport cross animations.
  - **BBC Micro**: exact `320×256` Mode 1 4-colour pixel framebuffer with crisp retro palettes, the authentic FUEL / LIVES / SCORE bar, the BBC font and a blocky title page.
- **Sound & Haptics**: real-time chip synthesiser (square waves and 15-bit LFSR noise with filtering and reverb); with a controller chosen on `F8`, engine rumble, impact haptics, and DualSense fuel light bar / trigger feedback.
- **Desktop & Polish**: hi-res app icon, a mouse pointer that always stays visible, and top-8 high scores saved to `~/Library/Application Support/Thrust/highscores.json`.

## Controls

The game starts with the keyboard only. `F8` (on the title page or when paused) chooses **KEYS** or **JOYSTICK**; the choice is remembered between runs, and a controller only plays when chosen. The keyboard always works. `Space`, `Return` or `F1` start a game; a click never does. There is no mouse play.

| Action | Keyboard | DualSense (`F8` JOYSTICK) | Xbox (`F8` JOYSTICK) |
|---|---|---|---|
| Rotate | `Z`/`X`, `←`/`→` or `A`/`D` | Left stick or D-pad `←`/`→` | Left stick or D-pad `←`/`→` |
| Thrust | `Shift`, `↑` or `W` | `R2` | `RT` |
| Fire | `Return`, `J` or `Ctrl` (`/` also works) | `✕` or `R1` | `A` or `RB` |
| Shield / tractor | `Space`, `↓`, `S` or `K` | `L2`, `L1` or `○` | `LT`, `LB` or `B` |
| Pause | `F2`, `Esc` or `P` | Options | Menu |

Also: `M` mute, `G` Hi-Res / BBC Micro, `F` (or `⌃⌘F`) full screen.

With JOYSTICK chosen, a DualSense's light bar shows your fuel (green, amber, red) and flashes during a meltdown, and both DualSense and Xbox controllers get engine rumble and impact haptics. Connect either over Bluetooth in System Settings, then launch the game and press `F8`.

### Function Keys

| Key | What | Key | What |
|---|---|---|---|
| `F1` | Play (Resume when paused) | `F7` | Scoring page (title page) |
| `F2` | Pause | `F8` | Control: KEYS / JOYSTICK (title page or paused) |
| `F3` | Sound on/off | `F9` | Steer: NORMAL / REVERSED |
| `F4` | Music on/off | `F10` | Full screen |
| `F5` | High scores page (title page) | `F11` | Back to the title page |
| `F6` | Controls page (title page) | `F12` | Hi-Res on/off (off is the BBC Micro picture) |

Press the key on the keyboard or click it on the strip. Keys that can't be used are dimmed; a key that is on is blue.

## User Guide

The illustrated user guide, `Thrust_UserGuide.pdf`, is packed beside the app in the release downloads.

It is built from `docs/guide/Thrust_UserGuide.md` by `python3 docs/guide/build_guide.py` (it needs `wordcraft-cli`, and Swift to check the page layout). Edit the Markdown, not the PDF: the PDF is not kept in the repository, and `./package_release.sh` rebuilds it.

## Building & Testing

Everything builds outside iCloud Drive, in `~/Developer/Builds/Thrust` (`THRUST_BUILD_DIR` to change it).

Needs macOS 14 or later and Xcode (Swift 5.10+).

```zsh
./bundle_app.sh
open ~/Developer/Builds/Thrust/Thrust.app
```

Run the unit tests (BBC renderer, collision buffer, doors, fuel siphon, scroll dead zone, level/SDF validity, 6502 physics):

```zsh
./run_tests.sh
```

Render the screenshot set (title pages, F5–F7 pages, planet 1, the planet 4 door, pod towing and the pause screen, in Hi-Res and the BBC Micro picture) without opening a window:

```zsh
~/Developer/Builds/Thrust/.build/release/ThrustApp --snapshot ~/Developer/Builds/Thrust/snapshots
```

## Project Structure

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
