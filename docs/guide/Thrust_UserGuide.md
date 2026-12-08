---
title: Thrust
subtitle: A BBC Micro gravity cave-flying classic for macOS, version 1.2
cover: ../16_micro.png
cover_alt: BBC Micro Mode 1
palette: 880E4F C2185B FBE3EE
---
An authentic reworking of the 1986 BBC Micro gravity cave-flying classic Thrust for macOS — faithfully preserving the 6502 physics, scrolling dead zone, levels, and Mode 1 visuals alongside an Arcade CRT view and a 1:1 4:3 Modern HD Metal edition, built in Swift with AppKit, Metal, AVFoundation, GameController and CoreHaptics — zero external dependencies.

Fly down into each planet, lock onto the glowing **pod** with your tractor beam, and tow it back out into orbit on a rigid tether while turrets fire and fuel runs low. Blast switches to open sliding, step, and chevron blast doors, suppress or overload the reactor for a 10-second meltdown escape, and switch anytime between **BBC Micro**, **Arcade CRT**, and **Modern HD**.

# Gallery

| ![Title screen](../00_title.png) | ![Towing the pod (Modern HD)](../11_towing.png) |
|---|---|
| ![BBC Micro Mode 1](../16_micro.png) | ![Blast door & switches (Modern HD)](../14_gate.png) |

# Features
- **Authentic 6502 BBC Micro core**: Ported from James Randall's MIT-licensed `ts-thrust` and Kieran Connell's 6502 disassembly of Jeremy C. Smith's 1986 original.
  - All six original BBC Micro planets, cycling across standard, reverse-gravity, invisible-terrain, and combined reverse-gravity + invisible-terrain loops.
  - Faithful Q7.8 fixed-timestep physics (~33.33 Hz), 32-step ship rotation (3 of every 4 ticks) with an optional `STEER NORMAL / REVERSED` toggle, and pendulum torque on the rigid pod tether.
  - Pixel-accurate collision buffer, dead-zone camera scrolling, fuel siphoning from canisters (and 300-point drain bonus), reactor gun suppression and 10-second meltdown countdown, plus exact `slide`, `step`, and `chevron` switch-triggered blast doors.
- **Three 4:3 Display Modes (G)**:
  - **BBC Micro**: Exact `320×256` 4-colour Mode 1 pixel framebuffer with crisp retro rendering and authentic per-planet palettes.
  - **Arcade CRT**: The BBC Micro framebuffer through a curved CRT shader with scanlines and aperture grille mask.
  - **Modern HD**: Locked 1:1 to the exact 4:3 `320×256` playfield and collision footprints, pairing hi-res 3D hero `ship` and `pod` sprites with glowing 4:3 side rails, SDF terrain lighting with dynamic shadows, HDR bloom, tractor beam/tow tether, fuel siphon beams, exact door geometry, and teleport cross animations.
- **Audio & Haptics**: Real-time 8-bit chip synthesiser (square waves and 15-bit LFSR noise with filtering and reverb) plus controller rumble, impact pulses, and DualSense fuel light bar / trigger feedback.
- **Desktop & Polish**: Top-8 high-score table saved to `~/Library/Application Support/Thrust/highscores.json`, updated hi-res app icon, and a visible macOS mouse pointer over the window and menus.

# Controls

| Action | Keyboard | Mouse / trackpad | DualSense | Xbox |
|---|---|---|---|---|
| Rotate | `Z`/`X`, `←`/`→` or `A`/`D` |  | Left stick or D-pad `←`/`→` | Left stick or D-pad `←`/`→` |
| Thrust | `Shift`, `↑` or `W` | Click and hold | `R2` | `RT` |
| Fire | `Return`, `J` or `Ctrl` (`/` also works) | Right click / two-finger click | `✕` or `R1` | `A` or `RB` |
| Shield / tractor | `Space`, `↓`, `S` or `K` | Force Click / middle button | `L2`, `L1` or `○` | `LT`, `LB` or `B` |
| Pause | `Esc` or `P` |  | Options | Menu |

Also: `M` mute, `G` cycle display mode, `F` (or `⌃⌘F`) full screen, and **STEER NORMAL / REVERSED** on the title or pause menu to flip left/right rotation.

On a DualSense the light bar shows remaining fuel (green, amber, red) and flashes during a meltdown. Both DualSense and Xbox controllers play engine rumble and impact haptics. Connect a controller over Bluetooth in System Settings, then launch the game.

# Installing a release
1. Download Thrust-v1.2-macOS-arm64.dmg (or the .zip) from the [Releases](https://github.com/Redbreva/Thrust/releases) page. It needs a Mac with Apple silicon and macOS 14 or later.
2. Open the disk image and drag **Thrust** into **Applications**.
3. The app is ad-hoc signed, not notarised, so macOS blocks it the first time. Try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/Thrust.app` in Terminal.

To make a new release package: `./package_release.sh 1.2` (writes `~/Developer/Builds/Thrust/dist/`).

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

Render the screenshot set (title, BBC Micro, Arcade CRT, Modern HD, Level 3 door, pod towing) without opening a window:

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
| `Sources/ThrustApp/Renderer.swift`, `Shaders.swift` | Metal pipeline, 4:3 scissor clipping, SDF lighting, bloom, CRT composite |
| `Sources/ThrustApp/Art.swift`, `RetroArt.swift`, `SpriteBankData.swift`, `Atlas.swift`, `IconRenderer.swift` | PS5 hero sprites, Core Graphics art, glyph atlas, app icon |
| `Sources/ThrustApp/GameScene.swift`, `Effects.swift`, `Batch.swift` | Screens, HUD, 4:3 Modern HD & BBC framing, particles |
| `Sources/ThrustApp/Audio.swift` | Chip synthesiser, sound effects, and title music |
| `Sources/ThrustApp/Input.swift`, `main.swift` | Keyboard, mouse/trackpad, controllers, haptics, window & menu |
| `Tests/ThrustCoreTests/` | Unit tests |
