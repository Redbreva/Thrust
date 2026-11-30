# TETHER

An original gravity cave-flying game for macOS, in the spirit of the 8-bit home-micro classics of the mid-1980s
but built to current standards: Retina Metal rendering with HDR bloom, dynamic lighting and soft shadows,
procedural rock, particle effects, haptics and full controller support.

Fly a heavy tug down into each planet, lock onto the glowing **core** with your tractor beam and tow it back
out of orbit on a rigid tether, while gun emplacements fire at you and your fuel runs down. Shoot the reactor
to knock the guns offline. Shoot it too often and it melts down, and you have ten seconds to get out.

![Title](docs/00_title.png)
![Towing the core](docs/11_towing.png)

## Features

- **Six original planets**, each with its own palette, gravity and gun aggression, then a harder second loop.
  - *Vesta Reach*: learn the tether.
  - *Cinder Deep*: zig-zag volcanic shafts.
  - *Halcyon Gate*: force gates opened by shooting a switch.
  - *Talus Spire*: switchbacks all the way down.
  - *Umbra*: no sunlight; only your ship's lamp, engine and explosions light the rock.
  - *Gravemaw*: heavy gravity.
- **Physics**: rigid-rod tether between ship and core (position-based constraint), analogue thrust, fuel burn,
  shield and tractor beam on one control, fuel cells you drain from above, rock that kills on contact.
- **Reactor**: each hit raises its heat and briefly takes the guns offline. Push it past its limit for a
  meltdown countdown. Escape with the core for both bonuses.
- **Renderer** (Metal, all drawn in code, no bitmap assets):
  - Signed-distance-field terrain with strata, fractures, mineral glints, bevel lighting and a glowing outline
    in each planet's signature colour.
  - Up to six dynamic lights with SDF soft shadows (engine glow, ship lamp, reactor, muzzle flashes, explosions).
  - Parallax star fields, a ringed gas giant, nebula wisps, cave back-walls and dust.
  - HDR scene with a six-level bloom chain, ACES tone mapping, vignette and grain.
  - Three display modes (`G`): **Modern HD**, **Arcade CRT** (curvature, scanlines, aperture mask) and
    **8-Colour Micro** (chunky pixels dithered to the eight primaries of an 80s home micro).
- **Art**: the ship, core, cradle, gun emplacements, reactor, fuel cells, switches, force gates, debris and logo
  are original vector designs drawn with Core Graphics at high resolution and packed into one mip-mapped atlas.
- **Sound**: a real-time chip synthesiser (square waves and 15-bit LFSR noise, like an 8-bit sound chip) with
  band-limited edges, filtering, stereo panning and reverb. It drives engine roar, shield hum, tractor warble,
  meltdown siren and an original title theme, plus planet-clear and game-over jingles.
- **High scores**: top 8 with initials, saved to `~/Library/Application Support/Tether/highscores.json`.

## Controls

| Action | Keyboard | Mouse / trackpad | DualSense | Xbox |
|---|---|---|---|---|
| Turn / aim | `Z`/`X`, `←`/`→` or `A`/`D` | Point: the ship turns to face the pointer | Left stick (D-pad turns) | Left stick (D-pad turns) |
| Thrust | `Shift`, `↑` or `W` | Click and hold | `R2` (analogue) or `✕` | `RT` (analogue) or `A` |
| Fire | `Return`, `J` or `Ctrl` | Right click / two-finger click | `□` or `R1` | `X` or `RB` |
| Shield / tractor | `Space`, `↓`, `S` or `K` | Force Click, middle button | `L2`, `L1` or `○` | `LT`, `LB` or `B` |
| Pause | `Esc` or `P` | | Options | Menu |

Also: `M` mute, `G` display mode, `F` (or `⌃⌘F`) full screen.

On a DualSense the light bar shows your fuel (green, amber, red) and flashes red during a meltdown. `R2`
pushes back like a throttle, and goes slack and buzzes when the tanks are dry. Both DualSense and Xbox
controllers get engine rumble and impact haptics. Connect either over Bluetooth in System Settings, then
launch the game.

## Installing a release

1. Download `Tether-v1.0-macOS-arm64.dmg` (or the `.zip`) from the
   [Releases](https://github.com/Redbreva/Thrust/releases) page. It needs a Mac with Apple silicon and macOS 14 or later.
2. Open the disk image and drag **Tether** into **Applications**.
3. The app is ad-hoc signed, not notarised, so macOS blocks it the first time. Try to open it once, then go to
   **System Settings → Privacy & Security** and click **Open Anyway**. Or run
   `xattr -dr com.apple.quarantine /Applications/Tether.app` in Terminal.

To make a new release package: `./package_release.sh 1.1` (writes `dist/`).

## Building and running

Needs macOS 14 or later and Xcode (Swift 5.10+).

```zsh
./bundle_app.sh
open Tether.app
```

Run the unit tests (level validity, reachability, distance field, physics, tether, scoring):

```zsh
swift test
```

Render the screenshot set (title, every planet, tractor, towing, combat, dark cave, gate, display modes,
pause) without opening a window:

```zsh
.build/release/TetherApp --snapshot snapshots
```

## Layout

| Path | What |
|---|---|
| `Sources/TetherCore/` | Platform-free game: levels (ASCII maps), distance field, physics, rules, high scores |
| `Sources/TetherApp/Renderer.swift`, `Shaders.swift` | Metal pipeline and shaders |
| `Sources/TetherApp/Art.swift`, `Atlas.swift`, `IconRenderer.swift` | Procedural sprite art, glyph atlas, app icon |
| `Sources/TetherApp/GameScene.swift`, `Effects.swift`, `Batch.swift` | Screens, camera, HUD, particles |
| `Sources/TetherApp/Audio.swift` | Chip synthesiser and music |
| `Sources/TetherApp/Input.swift`, `main.swift` | Keyboard, mouse, trackpad, controllers, window |
| `Tests/TetherCoreTests/` | Unit tests |

Levels are ASCII art in `Sources/TetherCore/LevelLibrary.swift`; the legend is at the top of that file.
The tests reject ragged rows, unsupported objects and anything sealed off from the sky.
