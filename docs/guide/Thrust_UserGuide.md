---
title: Thrust
subtitle: macOS Native Edition — Version 1.6
cover: ../10_pod_towing_hd.png
cover_alt: Thrust pod towing in Hi-Res
palette: 880E4F C2185B FBE3EE
---
Dive deep into six subterranean gravity caves, lock your tractor beam onto the glowing **pod**, and haul it back into orbit on a swinging tether before your fuel runs dry or the reactor blows.

Play in the sharp **2027 Hi-Res** Metal edition with 3D-shaded hero craft and dynamic SDF terrain lighting, or switch live (**F12**) to the pixel-exact **1986 BBC Micro** Mode 1 picture. Supports keyboard and DualSense / Xbox game controllers.

# Background

Jeremy C. Smith's 1986 masterpiece **Thrust** (published by Superior Software) became legendary for its unforgiving gravity, pendulum pod physics, and razor-thin cave flying.

This native macOS edition faithfully preserves all six original BBC Micro planets — cycling through reverse-gravity and invisible-terrain loops — inside the standard BBC function-key frame, with exact physics, slide/step/chevron blast doors, fuel siphoning, and DualSense fuel light-bar feedback.

# Gallery

| ![Title page (Hi-Res)](../00_title.png) | ![Title page (BBC Micro)](../01_title_micro.png) |
|---|---|
| ![Towing the pod (Hi-Res)](../10_pod_towing_hd.png) | ![Towing the pod (BBC Micro)](../11_pod_towing_bbc.png) |
| ![Planet 4 blast door (Hi-Res)](../08_level3_door_hd.png) | ![Planet 4 blast door (BBC Micro)](../09_level3_door_bbc.png) |

# How to Play

- **Goal:** Fly down through each cavern, shoot the switches to open blast doors, activate your shield/tractor beam over the **pod** to latch on, and tow it upward out of the atmosphere.
- **Gravity & Loops:** All **six original planets** cycle endlessly with escalating twists: **normal** → **reverse gravity** → **invisible terrain** → **reverse gravity + invisible terrain**.
- **Fuel & Reactor:** Hover over fuel canisters with your tractor beam to siphon fuel (draining one dry awards a **300 pt** bonus). Shooting the planet's reactor suppresses gun turrets temporarily and triggers a **10-second meltdown countdown** if pushed too far.
- **Scoring:** Shoot fuel pod **150** · Siphon fuel pod dry **300** · Destroy gun turret **750** · Tow pod to orbit **2,000–4,000** (by planet) · Destroy planet **+2,000**. Earn an extra ship every **10,000 points**.

| ![High scores page (F5)](../02_high_scores.png) | ![Controls page (F6)](../03_controls.png) |
|---|---|
| ![Scoring page (F7)](../04_scoring.png) | ![Paused](../13_pause.png) |

# The Screen & Function Keys

The game fills a fixed **4:3 picture (1024 × 768)** above a strip of twelve red BBC function keys, inside an aspect-locked window that letterboxes cleanly in full screen.

- **Top bar:** In Hi-Res, **FUEL** gauge and count (left), **HIGH** (centre), and **SCORE** (right); BBC Micro mode preserves the classic **FUEL / LIVES / SCORE** bar.
- **Bottom bar:** spare ships (left) and the current planet and active loop twist (centre).
- **Function-key strip:** press a function key or click it directly. Blue keys are active; dimmed keys are unavailable right now.

## Function Keys

| Key | What It Does |
|---|---|
| F1 | **PLAY** from the title screen; **RESUME** when paused |
| F2 | **PAUSE** and resume gameplay |
| F3 | **SOUND** effects on / off (also **M**) |
| F4 | **MUSIC** on / off |
| F5 | **HI-SCORES:** view the top 8 scores (title screen) |
| F6 | **CONTROLS:** view keyboard and controller bindings (title screen) |
| F7 | **SCORING:** view scoring and planet rules (title screen) |
| F8 | **CONTROL:** switch between **KEYS** and **JOYSTICK** (title screen or paused) |
| F9 | **STEER:** toggle **NORMAL** / **REVERSED** rotation |
| F10 | **FULLSCRN:** toggle full screen (also **F** or **⌃⌘F**) |
| F11 | **END GAME / TITLE:** end the current run and return to the title screen |
| F12 | **HI-RES:** switch live between **2027 Hi-Res** and **1986 BBC Micro** modes (also **G**) |

# Controls & Game Controllers

The keyboard always works. When a DualSense or Xbox controller is connected, press **F8** (on the title screen or while paused) to switch to **JOYSTICK** mode with engine rumble, impact haptics, and a DualSense light bar that shifts from green to amber to red with fuel (flashing during meltdown). If a controller disconnects or runs flat mid-game, **Thrust pauses automatically** — reconnect to resume on controller, or keep playing on keyboard. A non-blocking low-battery banner appears at **20% or below**. You can also pause or end a game from the **Game** menu in the macOS menu bar.

| Action | Keyboard | DualSense (F8 JOYSTICK) | Xbox (F8 JOYSTICK) |
|---|---|---|---|
| Start | Space, Return, or F1 | ✕ | A |
| Rotate | Z / X, ← / →, or A / D | Left stick or D-pad | Left stick or D-pad |
| Thrust | Shift, ↑, or W | R2 | RT |
| Fire | Return, J, Ctrl, or / | ✕ or R1 | A or RB |
| Shield / tractor beam | Space, ↓, S, or K | L2, L1, or ○ | LT, LB, or B |
| Pause / Resume | F2, Esc, or P | Options | Menu |

# Display, Audio & Saves

- **Display Modes:** Press **F12** (or **⌘G**) at any time to switch between **Hi-Res** (clean dark-sky SDF terrain lighting, 3D ship and pod sprites, dynamic shadows, HDR bloom, flush gun turrets matching the original collision footprints) and **BBC Micro** (exact Mode 1 4-colour framebuffer with authentic per-planet palettes). The first time you play, the game starts in the BBC Micro picture; after that it starts in whichever you used last.
- **Audio:** Real-time 8-bit chip synthesis with filtered noise, reverb, and title music.
- **High Scores:** Top 8 scores with initials are saved automatically to `~/Library/Application Support/Thrust/highscores.json`.

# Credits

- **Original game:** *Thrust* (1986) by **Jeremy C. Smith** / **Superior Software**.
- **Reference:** Ported with reference to James Randall's MIT-licensed `ts-thrust` and Kieran Connell's 6502 disassembly.
- **macOS Edition:** Native Swift, AppKit, Metal, AVFoundation, GameController, and CoreHaptics build with zero external runtime dependencies.
