# Thrust — v1.2

An authentic BBC Micro gravity cave-flying game called **Thrust**, rebuilt for macOS from Jeremy C. Smith's 1986 6502 original (via Kieran Connell's disassembly and James Randall's MIT-licensed `ts-thrust`), with three 4:3 display modes: **BBC Micro**, **Arcade CRT**, and a 1:1 **Modern HD** Metal renderer featuring PS5-style hero sprites, SDF terrain lighting, HDR bloom, chip audio, and controller haptics.

Fly down into each planet, lock onto the glowing **pod** with your tractor beam, and tow it back out of orbit on a rigid tether while gun emplacements fire at you and your fuel runs down. Blast switches to open sliding, step, and chevron blast doors, suppress or overload the reactor, and escape before the 10-second meltdown countdown expires.

## Gallery

| Title screen | Towing the pod (Modern HD) |
|---|---|
| ![Title screen](docs/00_title.png) | ![Towing the pod (Modern HD)](docs/11_towing.png) |
| ![BBC Micro Mode 1](docs/16_micro.png) | ![Blast door & switches (Modern HD)](docs/14_gate.png) |

## Downloads

| Release | What | Files |
|---|---|---|
| **v1.2** | Current version (this code) | `Thrust-v1.2-macOS-arm64.dmg`, `Thrust-v1.2-macOS-arm64.zip` |
| **v1.1** | Earlier HD release | `Thrust-v1.1-macOS-arm64.dmg`, `Thrust-v1.1-macOS-arm64.zip` |
| **v1.0** | First release, as Tether | `Tether-v1.0-macOS-arm64.dmg`, `Tether-v1.0-macOS-arm64.zip` |

1. Download `Thrust-v1.2-macOS-arm64.dmg` (or the `.zip`) from the
   [Releases](https://github.com/Redbreva/Thrust/releases) page. It needs a Mac with Apple silicon and macOS 14 or later.
2. Open the disk image and drag **Thrust** into **Applications**.
3. The app is ad-hoc signed, not notarised, so macOS blocks it the first time. Try to open it once, then go to
   **System Settings → Privacy & Security** and click **Open Anyway**. Or run
   `xattr -dr com.apple.quarantine /Applications/Thrust.app` in Terminal.

To make a new release package: `./package_release.sh 1.2` (writes `~/Developer/Builds/Thrust/dist/`).

## Key Features

- **Authentic 6502 BBC Micro core**:
  - Six original BBC Micro planets, cycling through standard, reverse-gravity, invisible-terrain, and combined reverse-gravity + invisible-terrain loops.
  - Q7.8 fixed-timestep physics (~33.33 Hz), 32-step rotation on 3 of every 4 ticks, dead-zone camera scrolling, and rigid-rod pod tether with pendulum torque.
  - Exact `slide`, `step`, and `chevron` blast doors triggered by wall switches, pixel-accurate collision buffer, fuel siphoning (plus 300-point drain bonus), and reactor suppression / 10-second meltdown countdown.
  - `STEER NORMAL / REVERSED` option on the title and pause menus.
- **Three 4:3 Display Modes (`G`)**:
  - **BBC Micro**: Exact `320×256` Mode 1 4-colour pixel framebuffer with crisp retro palettes.
  - **Arcade CRT**: BBC Micro framebuffer rendered with CRT curvature, scanlines, and aperture mask.
  - **Modern HD**: Locked 1:1 to the exact 4:3 `320×256` playfield and collision footprints, pairing hi-res 3D hero `ship` and `pod` sprites with glowing 4:3 side rails, SDF terrain bevel lighting & soft shadows, HDR bloom, tractor beam, tow tether, fuel siphon beams, exact door geometry, and teleport cross animations.
- **Sound & Haptics**: real-time chip synthesiser (square waves and 15-bit LFSR noise with filtering and reverb) plus controller rumble, impact haptics, and DualSense fuel light bar / trigger feedback.
- **Desktop & Polish**: updated hi-res app icon, visible macOS pointer over the window and menus, and top-8 high scores saved to `~/Library/Application Support/Thrust/highscores.json`.

## Controls

| Action | Keyboard | Mouse / trackpad | DualSense | Xbox |
|---|---|---|---|---|
| Rotate | `Z`/`X`, `←`/`→` or `A`/`D` | | Left stick or D-pad `←`/`→` | Left stick or D-pad `←`/`→` |
| Thrust | `Shift`, `↑` or `W` | Click and hold | `R2` | `RT` |
| Fire | `Return`, `J` or `Ctrl` (`/` also works) | Right click / two-finger click | `✕` or `R1` | `A` or `RB` |
| Shield / tractor | `Space`, `↓`, `S` or `K` | Force Click / middle button | `L2`, `L1` or `○` | `LT`, `LB` or `B` |
| Pause | `Esc` or `P` | | Options | Menu |

Also: `M` mute, `G` display mode, `F` (or `⌃⌘F`) full screen, and `STEER NORMAL / REVERSED` in the menus.

On a DualSense the light bar shows your fuel (green, amber, red) and flashes during a meltdown. Both DualSense and Xbox controllers get engine rumble and impact haptics. Connect either over Bluetooth in System Settings, then launch the game.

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

Render the screenshot set (title, BBC Micro, Arcade CRT, Modern HD, Level 3 door, pod towing) without opening a window:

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
| `Sources/ThrustApp/Renderer.swift`, `Shaders.swift` | Metal pipeline, 4:3 scissor clipping, SDF lighting, bloom, CRT composite |
| `Sources/ThrustApp/Art.swift`, `RetroArt.swift`, `SpriteBankData.swift`, `Atlas.swift`, `IconRenderer.swift` | PS5 hero sprites, Core Graphics art, glyph atlas, app icon |
| `Sources/ThrustApp/GameScene.swift`, `Effects.swift`, `Batch.swift` | Screens, HUD, 4:3 Modern HD & BBC framing, particles |
| `Sources/ThrustApp/Audio.swift` | Chip synthesiser, sound effects, and title music |
| `Sources/ThrustApp/Input.swift`, `main.swift` | Keyboard, mouse/trackpad, controllers, haptics, window & menu |
| `Tests/ThrustCoreTests/` | Unit tests |
