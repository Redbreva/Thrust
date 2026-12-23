import AppKit
import BBCController
import BBCFrame
import simd
import ThrustCore

@inline(__always) func v2(_ v: Vec2) -> SIMD2<Float> { SIMD2(Float(v.x), Float(v.y)) }

protocol GameSceneHost: AnyObject {
    func toggleFullscreen()
}

struct Banner {
    var title: String
    var subtitle: String
    var time: Double
    var duration: Double
    var tint: RGBA
}

/// Owns the 6502 Thrust session, screens, the BBC framebuffer and the Hi-Res view, audio, haptics, the HUD and
/// the function-key strip.
final class GameScene {
    enum Screen { case title, playing, paused, initials }
    /// The title page's extra pages, on F5, F6 and F7.
    enum Page { case none, scores, controls, scoring }

    let atlas: Atlas
    let renderer: Renderer
    let audio: AudioEngine
    let input: InputManager
    let effects = Effects()
    let scores = HighScoreStore()
    let bbcRenderer = BBCRenderer()
    weak var host: GameSceneHost?

    private(set) var screen: Screen = .title
    var displayMode: DisplayMode = .micro
    private var game: Game?
    private var shownLevel: Level?
    private var titleLevelIndex = 0
    private var titleLevelTime = 0.0
    private var time = 0.0

    // Hi-Res camera: the BBC's own 320 x 256 window (y up, width wraps mod 1024) fills the 4:3 picture, exactly as the
    // BBC Micro framebuffer does, so the two pictures show the same thing. The score line covers the top of it, where the
    // BBC has its yellow status bar.
    private var cam = SIMD2<Float>(512, 400)
    private let viewWorldWidth: Float = 320
    private let viewWorldHeight: Float = 256
    private var viewPoints = CGSize(width: 1024, height: 768)
    private var pixelHeight: Float = 1536

    // UI state
    private var page: Page = .none
    private var banner: Banner?
    private var fade: Float = 0
    private var gameOverTime = 0.0
    private var initials: [Character] = ["A", "A", "A"]
    private var initialsCursor = 0
    private var lastPlacedRank: Int?
    /// The last game's score, for the score line on the title page.
    private var lastScore = 0
    private var pendingBlasts: [(t: Double, p: SIMD2<Float>, s: Float)] = []
    private var smokeClock = 0.0
    private var muted = false
    private var musicOn = true
    private let musicVolumeOn: Double
    /// F8: keyboard only (the default), or a joystick as well; kept between runs. No mouse: rotating needs keys or a stick.
    let controllerSession: BBCControllerSession
    private var controlMode: ControlMode { controllerSession.mode }
    /// The function-key strip's place in the host view (points, y up), the view's size, and the key under the mouse.
    var stripRect: CGRect = .zero
    var hostViewSize: CGSize = .zero
    var stripHover: Int?

    // Colours for the score line and the pages.
    private let black = RGBA(0, 0, 0, 1)
    private let labelBlue = color(0.45, 0.78, 1.0)
    private let gold = color(1.0, 0.85, 0.43)
    private let ink = color(0.92, 0.95, 1.0)
    private let grey = color(0.58, 0.64, 0.74)

    init(renderer: Renderer, audio: AudioEngine, input: InputManager) {
        self.renderer = renderer
        self.atlas = renderer.atlas
        self.audio = audio
        self.input = input
        self.controllerSession = BBCControllerSession(monitor: input.controllerMonitor, allowedModes: [.keys, .joystick])
        input.setDevices(controller: controllerSession.isJoystickActive)
        musicVolumeOn = audio.musicVolume
        showTitleLevel(0)
        audio.startSong(Song.title, loop: true)
    }

    private var isRetro: Bool { displayMode != .modern }

    // MARK: Screens

    private func showTitleLevel(_ i: Int) {
        titleLevelIndex = i % LevelLibrary.all.count
        titleLevelTime = 0
        let level = Level(LevelLibrary.all[titleLevelIndex])
        setShownLevel(level)
        let sp = level.def.spawnPoints[0]
        cam = v2(level.toHD(Vec2(sp.midpointX, sp.midpointY)))
    }

    private func setShownLevel(_ level: Level) {
        if shownLevel !== level {
            shownLevel = level
            renderer.setLevel(level)
            effects.level = level
        }
    }

    func startGame(at levelIndex: Int = 0) {
        controllerSession.clearPauseBanner()
        let g = Game(seed: UInt64(Date().timeIntervalSince1970), startLevel: levelIndex)
        game = g
        setShownLevel(g.level)
        screen = .playing
        page = .none
        effects.reset()
        fade = 1
        input.clearAll()
        audio.startSong(nil, loop: false)
        handle(g.drainEvents(), game: g)
    }

    /// Stops the engine, shield, tractor, alarm and fuel sounds.
    private func silence() {
        audio.thrustLevel = 0
        audio.shieldOn = false
        audio.tractorOn = false
        audio.alarmOn = false
        audio.fuelFlowOn = false
    }

    private func returnToTitle() {
        controllerSession.clearPauseBanner()
        if let g = game { lastScore = g.score }
        game = nil
        screen = .title
        page = .none
        banner = nil
        silence()
        effects.reset()
        input.clearAll()
        showTitleLevel(titleLevelIndex + 1)
        audio.startSong(Song.title, loop: true)
        fade = 0
    }

    func pauseIfPlaying() {
        if screen == .playing, game?.phase != .gameOver {
            screen = .paused
            silence()
            input.clearAll()
        }
    }

    private func resume() {
        guard screen == .paused else { return }
        controllerSession.clearPauseBanner()
        screen = .playing
        input.clearAll()
    }

    /// F11: leaves the game for the title page, by way of the initials if the score makes the table.
    private func abandonGame() {
        if let g = game, scores.qualifies(g.score) { beginInitials() } else { returnToTitle() }
    }

    func toggleMute() {
        muted.toggle()
        audio.masterMuted = muted
    }

    func toggleMusic() {
        musicOn.toggle()
        audio.musicVolume = musicOn ? musicVolumeOn : 0
    }

    /// F9: steering normal or reversed (kept between runs).
    func toggleSteer() {
        input.invertSteer.toggle()
    }

    /// F12: Hi-Res or the BBC Micro picture.
    func cycleDisplayMode() {
        displayMode = displayMode == .modern ? .micro : .modern
        UserDefaults.standard.set(displayMode.rawValue, forKey: "displayMode")
    }

    /// The display to start in: Classic the first time the game is run, then the one last chosen.
    func restoreDisplayMode() {
        displayMode = (UserDefaults.standard.object(forKey: "displayMode") as? Int).flatMap(DisplayMode.init(rawValue:)) ?? .micro
    }

    // MARK: Function keys

    /// The twelve keys on the strip, as they stand now.
    func stripKeys() -> [StripKey] {
        let isTitle = screen == .title, paused = screen == .paused, entry = screen == .initials
        let inGame = screen == .playing || paused
        let over = game?.phase == .gameOver
        let f8Active = (isTitle || paused) && controllerSession.canToggleF8
        let f8State: StripKey.State = f8Active ? (controllerSession.f8IsHighlighted ? .on : .normal) : .dim
        return [
            StripKey(label: "F1", title: isTitle ? "PLAY" : (paused ? "RESUME" : "PLAYING"),
                     state: isTitle || paused ? .normal : (entry ? .dim : .on)),
            StripKey(label: "F2", title: "PAUSE", status: paused ? "ON" : "",
                     state: inGame && !over ? (paused ? .on : .normal) : .dim),
            StripKey(label: "F3", title: "SOUND", status: muted ? "OFF" : "ON"),
            StripKey(label: "F4", title: "MUSIC", status: musicOn ? "ON" : "OFF"),
            StripKey(label: "F5", title: "HI-SCORES", state: isTitle ? (page == .scores ? .on : .normal) : .dim),
            StripKey(label: "F6", title: "CONTROLS", state: isTitle ? (page == .controls ? .on : .normal) : .dim),
            StripKey(label: "F7", title: "SCORING", state: isTitle ? (page == .scoring ? .on : .normal) : .dim),
            StripKey(label: "F8", title: "CONTROL", status: controllerSession.mode.title, state: f8State),
            StripKey(label: "F9", title: "STEER", status: input.invertSteer ? "REVERSED" : "NORMAL", state: entry ? .dim : .normal),
            StripKey(label: "F10", title: "FULLSCRN"),
            StripKey.endGame(isActiveGame: inGame, state: inGame ? .normal : .dim),
            StripKey(label: "F12", title: "HI-RES", status: isRetro ? "OFF" : "ON", state: isRetro ? .normal : .on),
        ]
    }

    /// A function key pressed, or its button on the strip clicked (1-12).
    func pressKey(_ f: Int) {
        let keys = stripKeys()
        guard (1 ... 12).contains(f), keys[f - 1].state != .dim else { return }
        switch f {
        case 1:
            if screen == .title { audio.menuSelect(); startGame() } else if screen == .paused { resume() }
        case 2: if screen == .paused { resume() } else { pauseIfPlaying() }
        case 3: toggleMute()
        case 4: toggleMusic()
        case 5: page = page == .scores ? .none : .scores; audio.menuMove()
        case 6: page = page == .controls ? .none : .controls; audio.menuMove()
        case 7: page = page == .scoring ? .none : .scoring; audio.menuMove()
        case 8:
            controllerSession.cycleMode()
            input.setDevices(controller: controllerSession.isJoystickActive)
            audio.menuMove()
        case 9: toggleSteer(); audio.menuMove()
        case 10: host?.toggleFullscreen()
        case 11: abandonGame()
        case 12: cycleDisplayMode()
        default: break
        }
    }

    // MARK: Update

    func update(dt rawDt: Double, viewPoints: CGSize, pixelHeight: CGFloat) {
        let dt = min(rawDt, 0.1)
        self.viewPoints = viewPoints
        self.pixelHeight = Float(pixelHeight)
        time += dt
        fade = min(1, fade + Float(dt) * 1.6)

        let isActivePlaying = (screen == .playing && game?.phase != .gameOver)
        let ctrlTick = controllerSession.tick(
            dt: dt,
            isPlaying: isActivePlaying,
            isPaused: screen == .paused,
            allowBatteryPopup: screen != .initials
        )
        if ctrlTick.shouldAutoPause { pauseIfPlaying() }
        input.setDevices(controller: controllerSession.isJoystickActive)
        for (code, f) in KeyStrip.fKeyCodes where input.wasPressed(code) { pressKey(f) }
        if screen != .initials {
            if input.wasPressed(InputManager.K.m) { toggleMute() }
            if input.wasPressed(InputManager.K.g) { cycleDisplayMode() }
            if input.wasPressed(InputManager.K.f) { host?.toggleFullscreen() }
        }

        switch screen {
        case .title: updateTitle(dt)
        case .playing: updatePlaying(dt)
        case .paused: updatePaused(dt)
        case .initials: updateInitials(dt)
        }

        if var b = banner {
            b.time += dt
            banner = b.time < b.duration ? b : nil
        }
        effects.update(dt: Float(dt))
        let isActivePlay = screen == .playing && (game?.phase == .playing) && (game?.deathSequence == nil)
        let fuelFrac = Float(min(1.0, Double(game?.fuel ?? Game.initialFuel) / Double(Game.initialFuel)))
        let alarm = screen == .playing && ((game?.generator.planetCountdown ?? -1) >= 0)
        input.updateFeedback(
            thrust: (isActivePlay && game?.thrustHeld == true) ? 1.0 : 0.0,
            fuelFraction: fuelFrac,
            alarm: alarm,
            time: time,
            active: screen == .playing && game?.phase != .gameOver
        )
        input.endFrame()
    }

    private func updateTitle(_ dt: Double) {
        titleLevelTime += dt
        if titleLevelTime > 16 { showTitleLevel(titleLevelIndex + 1) }
        if let level = shownLevel {
            let t = Float(titleLevelTime)
            let w = Float(level.hdWidth), h = Float(level.hdHeight)
            let sp = level.def.spawnPoints[0]
            let base = v2(level.toHD(Vec2(sp.midpointX, sp.midpointY)))
            cam.x = base.x + sinf(t / 16 * .pi * 2) * (w * 0.18)
            // Look up into open sky: the title and tagline sit above the planet, its surface low in the picture.
            cam.y = min(h - 128, base.y + 34 - 12 * (0.5 - 0.5 * cosf(t / 16 * .pi)))
        }
        // Space, Return (or the controller's A, with JOYSTICK on F8) plays; a click never does.
        let m = input.menu()
        if page != .none, m.back { page = .none; audio.menuMove(); return }
        if m.confirm {
            audio.menuSelect()
            startGame()
        }
    }

    private func updatePaused(_ dt: Double) {
        silence()
        let m = input.menu()
        // The drop-out screen offers Space for the keys
        if m.pause || m.back || (controllerSession.pauseBanner == .disconnected && m.confirm) { resume() }
    }

    private func beginInitials() {
        screen = .initials
        silence()
        initials = ["A", "A", "A"]
        initialsCursor = 0
        input.clearAll()
        audio.startSong(Song.title, loop: true)
    }

    private func updateInitials(_ dt: Double) {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .")
        for ch in input.typedCharacters {
            let up = Character(ch.uppercased())
            if letters.contains(up) && up != " " {
                initials[initialsCursor] = up
                initialsCursor = min(2, initialsCursor + 1)
                audio.menuMove()
            }
        }
        if input.wasPressed(InputManager.K.delete) { initialsCursor = max(0, initialsCursor - 1) }
        let m = input.menu()
        func shift(_ d: Int) {
            let i = letters.firstIndex(of: initials[initialsCursor]) ?? 0
            initials[initialsCursor] = letters[(i + d + letters.count) % letters.count]
            audio.menuMove()
        }
        if m.up { shift(1) }
        if m.down { shift(-1) }
        if m.left { initialsCursor = max(0, initialsCursor - 1) }
        if m.right { initialsCursor = min(2, initialsCursor + 1) }
        let enter = input.wasPressed(InputManager.K.enter) || input.wasPressed(InputManager.K.keypadEnter)
        if enter || (m.confirm && !input.wasPressed(InputManager.K.space)) {
            if initialsCursor < 2 && !enter && input.lastDevice.isController {
                initialsCursor += 1
                audio.menuMove()
                return
            }
            if let g = game {
                lastPlacedRank = scores.insert(HighScoreEntry(initials: String(initials), score: g.score, planet: g.levelNumber))
            }
            audio.menuSelect()
            returnToTitle()
            titleLevelTime = 0
        }
    }

    private func updatePlaying(_ dt: Double) {
        guard let g = game else { return }
        if input.menu().pause {
            pauseIfPlaying()
            return
        }

        // Authentic debug / level shortcuts matching ts-thrust (1-6 select planet, 0 toggles modifiers)
        let levelKeys = [InputManager.K.one, InputManager.K.two, InputManager.K.three,
                         InputManager.K.four, InputManager.K.five, InputManager.K.six]
        for (idx, code) in levelKeys.enumerated() where input.wasPressed(code) {
            g.jumpToLevel(idx)
            setShownLevel(g.level)
            effects.reset()
            return
        }
        if input.wasPressed(InputManager.K.zero) {
            g.toggleCycleModifiers()
            setShownLevel(g.level)
            effects.reset()
            return
        }

        let state = input.gameplay()
        g.step(state, dt: dt)
        handle(g.drainEvents(), game: g)
        setShownLevel(g.level)

        // Continuous audio (active only while actually flying on-planet)
        let activeShip = g.phase == .playing && g.deathSequence == nil
        audio.thrustLevel = (activeShip && g.thrustHeld && !g.shieldKeyHeld) ? 1.0 : 0
        audio.shieldOn = activeShip && g.shieldKeyHeld && g.fuelCollection.collectingFuelIndex < 0 && !g.tractorBeamStarted && !g.physics.state.podAttached
        audio.tractorOn = activeShip && g.tractorBeamStarted && !g.physics.state.podAttached
        audio.fuelFlowOn = activeShip && g.fuelCollection.collectingFuelIndex >= 0
        audio.alarmOn = (g.phase == .playing || g.phase == .dying) && g.generator.planetCountdown >= 0

        // Continuous Modern HD effects (scaled for 320x256 HD world)
        let fdt = Float(dt)
        if activeShip && g.thrustHeld && g.teleport == nil && displayMode == .modern {
            let pos = hdShipPos(g)
            let fwd = hdForward(g)
            let vel = hdVelocity(g)
            effects.exhaust(at: pos - fwd * 9, dir: -fwd, shipVel: vel * 0.45, amount: 0.42, dt: fdt)
        }
        if activeShip && displayMode == .modern, case let idx = g.fuelCollection.collectingFuelIndex, idx >= 0 {
            let f = g.level.def.fuel[idx]
            let fp = v2(g.level.toHD(f))
            let sp = hdShipPos(g)
            effects.stream(from: SIMD2(wrapNear(fp.x + 8, ref: sp.x), fp.y - 7), to: sp, tint: color(1, 0.78, 0.2), rate: 45, dt: fdt)
        }
        if activeShip && displayMode == .modern && g.tractorBeamStarted && !g.physics.state.podAttached {
            let sp = hdShipPos(g)
            let podHD = v2(g.level.toHD(g.level.def.podPedestal))
            effects.stream(from: SIMD2(wrapNear(podHD.x + 5.5, ref: sp.x), podHD.y - 4), to: sp, tint: color(0.4, 0.95, 1), rate: 55, dt: fdt)
        }
        smokeClock += dt
        if smokeClock > 0.14 && displayMode == .modern {
            smokeClock = 0
            let rPos = v2(g.level.toHD(g.level.def.powerPlant))
            if !g.generator.destroyed {
                let heat = Float(min(1.0, Double(g.generator.generatorTotalDamage) / 255.0))
                effects.smokePuff(at: SIMD2(wrapNear(rPos.x + 10, ref: cam.x), rPos.y - 2),
                                  tint: color(0.7, 0.7, 0.72, 0.14 + heat * 0.18), rise: 14 + heat * 18)
            }
        }
        pendingBlasts = pendingBlasts.filter { b in
            if b.t <= time {
                effects.explosion(at: b.p, size: b.s * 0.45, tint: color(1, 0.6, 0.3), debris: 5, gravity: 25)
                audio.explosion(big: b.s > 1.2, pan: 0)
                return false
            }
            return true
        }

        // Match 6502 dead-zone scroll window 1:1 (no drift)
        cam = hdCameraCenter(g)

        if g.phase == .gameOver {
            gameOverTime += dt
            if gameOverTime > 4.0 {
                gameOverTime = 0
                if scores.qualifies(g.score) { beginInitials() } else { returnToTitle() }
            }
        }
    }

    // MARK: HD Coordinate Helpers

    private func hdCameraCenter(_ g: Game) -> SIMD2<Float> {
        let cx = Float(g.scroll.windowPos.x * Level.worldScaleX + Double(Level.internalWidth) * 0.5)
        let cy = Float(g.level.hdHeight - (g.scroll.windowPos.y * Level.worldScaleY + Double(Level.internalHeight) * 0.5))
        return SIMD2(cx, cy)
    }

    private func hdPoint(_ g: Game, _ pt: Vec2) -> SIMD2<Float> {
        v2(g.level.toHD(pt))
    }

    private func wrapNear(_ x: Float, ref: Float) -> Float {
        let w = Float(Level.hdWorldWidth)
        var r = x
        while r - ref < -w * 0.5 { r += w }
        while r - ref > w * 0.5 { r -= w }
        return r
    }

    private func hdShipPos(_ g: Game) -> SIMD2<Float> {
        hdPoint(g, Vec2(g.playerX, g.playerY))
    }

    private func hdForward(_ g: Game) -> SIMD2<Float> {
        let a = Float(g.playerRotation)
        // 6502 rotation: 0 = straight up (+Y in HD), pi/2 = right (+X in HD)
        return SIMD2(sinf(a), cosf(a))
    }

    private func hdVelocity(_ g: Game) -> SIMD2<Float> {
        SIMD2(Float(g.physics.state.forceX * Level.worldScaleX * 33.3),
              Float(-g.physics.state.forceY * Level.worldScaleY * 33.3))
    }

    // MARK: Events

    private func pan(_ p: Vec2, in g: Game) -> Double {
        let hdx = wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x)
        return Double(max(-0.8, min(0.8, (hdx - cam.x) / (viewWorldHeight * 0.9))))
    }

    private func handle(_ events: [GameEvent], game g: Game) {
        let pal = Palette.all[g.levelIndex % Palette.all.count]
        for e in events {
            switch e {
            case let .shipFired(p, _):
                audio.shipFire()
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.add(Particle(p: hp, v: .zero, life: 0.07, maxLife: 0.07, size0: 11, size1: 4,
                                     c0: glow(color(0.5, 0.9, 1), 2.5), c1: glow(color(0.5, 0.9, 1), 0),
                                     sprite: Effects.S.flare, rot: -Float(g.playerRotation)))
                input.rumble(intensity: 0.25, sharpness: 0.9)

            case let .turretFired(p, angle):
                audio.turretFire(pan: pan(p, in: g))
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.add(Particle(p: hp, v: .zero, life: 0.07, maxLife: 0.07, size0: 10, size1: 4,
                                     c0: glow(color(1, 0.35, 0.15), 2.5), c1: glow(color(1, 0.35, 0.15), 0),
                                     sprite: Effects.S.flare, rot: Float(angle) / 32.0 * .pi * 2))

            case let .bulletHitRock(p, hostile):
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.sparks(at: hp, normal: SIMD2(0, 1), count: 5, tint: hostile ? color(1, 0.4, 0.15) : pal.edge, speed: 65)
                audio.hitRock(pan: pan(p, in: g))

            case let .shieldBlocked(p):
                let hp = hdPoint(g, p)
                effects.sparks(at: hp, normal: SIMD2(0, 1), count: 8, tint: color(0.4, 0.9, 1), speed: 95)
                audio.shieldBlock()
                input.rumble(intensity: 0.5, sharpness: 0.8)

            case let .turretDestroyed(p):
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.explosion(at: hp, size: 0.35, tint: color(1, 0.5, 0.2), debris: 6, gravity: 25)
                audio.explosion(big: false, pan: pan(p, in: g))
                input.rumble(intensity: 0.6, sharpness: 0.5, duration: 0.15)

            case let .fuelCellDestroyed(p):
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.explosion(at: hp, size: 0.32, tint: color(1, 0.7, 0.2), debris: 4, gravity: 25)
                audio.explosion(big: false, pan: pan(p, in: g))

            case let .fuelCellDrained(p):
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.sparks(at: hp, normal: SIMD2(0, 1), count: 10, tint: color(1, 0.8, 0.3), speed: 60)
                audio.fuelDone()
                if displayMode == .modern {
                    banner = Banner(title: "FUEL CELL DRAINED", subtitle: "", time: 0, duration: 1.4, tint: color(1, 0.8, 0.3))
                }

            case let .generatorHit(p, criticalStarted, heat):
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.sparks(at: hp, normal: SIMD2(0, 1), count: 8, tint: color(1, 0.6 - Float(heat) * 0.4, 0.2), speed: 85)
                effects.flash(at: hp, color: color(1, 0.5, 0.2), intensity: 1.2, radius: 110, life: 0.25)
                audio.reactorHit()
                input.rumble(intensity: criticalStarted ? 0.9 : 0.4, sharpness: criticalStarted ? 0.2 : 0.6,
                             duration: criticalStarted ? 0.5 : 0)
                if criticalStarted && displayMode == .modern {
                    banner = Banner(title: "REACTOR CRITICAL", subtitle: "Escape orbit — now!", time: 0, duration: 3, tint: color(1, 0.25, 0.15))
                }

            case let .switchHit(p):
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.sparks(at: hp, normal: SIMD2(0, 1), count: 6, tint: color(0.4, 1, 0.5), speed: 65)
                audio.switchHit()
                audio.gateHum(closing: false)

            case let .podAttached(p):
                audio.podAttached()
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.add(Particle(p: hp, v: .zero, life: 0.45, maxLife: 0.45, size0: 10, size1: 60,
                                     c0: glow(color(0.4, 0.95, 1), 2), c1: glow(color(0.4, 0.95, 1), 0), sprite: Effects.S.ring))
                input.rumble(intensity: 0.7, sharpness: 0.3, duration: 0.2)
                if displayMode == .modern {
                    banner = Banner(title: "CORE SECURED", subtitle: "Climb out of orbit", time: 0, duration: 2.2, tint: color(0.4, 0.95, 1))
                }

            case let .shipDestroyed(p):
                let hp = hdPoint(g, p)
                effects.explosion(at: hp, size: 0.55, tint: color(1, 0.6, 0.25), debris: 10, gravity: 25)
                effects.screenFlash = color(1, 0.6, 0.3) * 0.4
                audio.explosion(big: true, pan: pan(p, in: g))
                input.rumble(intensity: 1, sharpness: 0.3, duration: 0.6)

            case let .podDestroyed(p):
                let hp = hdPoint(g, p)
                effects.explosion(at: hp, size: 0.42, tint: color(0.4, 0.95, 1), debris: 6, gravity: 25)
                audio.explosion(big: false, pan: pan(p, in: g))

            case let .planetExploding(p):
                let c = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.explosion(at: c, size: 0.9, tint: color(1, 0.6, 0.3), debris: 14, gravity: 25)
                effects.screenFlash = RGBA(2.0, 1.8, 1.4, 0)
                effects.shake = 10
                audio.explosion(big: true)
                input.rumble(intensity: 1, sharpness: 0.1, duration: 1.0)
                for k in 0..<8 {
                    let off = SIMD2(effects.r(-140, 140), effects.r(-100, 100))
                    pendingBlasts.append((time + Double(k) * 0.16 + 0.1, cam + off, effects.r(0.7, 1.2)))
                }

            case let .countdownTick(n):
                audio.tick(high: n <= 3)

            case .enterOrbit:
                audio.gateHum(closing: false)

            case .missionComplete:
                audio.startSong(Song.planetClear, loop: false)
                audio.alarmOn = false

            case .extraLife:
                audio.extraLife()
                if displayMode == .modern {
                    banner = Banner(title: "EXTRA SHIP", subtitle: "", time: 0, duration: 2, tint: color(0.5, 1, 0.6))
                }

            case let .levelStarted(n):
                setShownLevel(g.level)
                effects.reset()
                pendingBlasts.removeAll()
                cam = hdCameraCenter(g)
                fade = 0.8
                if displayMode == .modern {
                    banner = Banner(title: "PLANET \(n)", subtitle: g.reverseGravity ? "REVERSE GRAVITY" : (g.invisibleLandscape ? "INVISIBLE LANDSCAPE" : ""),
                                    time: 0, duration: 2.6, tint: pal.edge)
                }

            case .gameOver:
                audio.startSong(Song.gameOver, loop: false)
                gameOverTime = 0

            case let .scored(p, pts):
                let hp = SIMD2(wrapNear(Float(p.x * Level.worldScaleX), ref: cam.x), Float(g.level.hdHeight - p.y * Level.worldScaleY))
                effects.score(pts, at: hp + SIMD2(0, 10))
            }
        }
    }

    // MARK: Screenshot harness hooks

    var currentGame: Game? { game }

    func debugPump(input: InputState, seconds: Double) {
        guard let g = game else { return }
        var t = 0.0
        let stepDt = 1.0 / 60.0
        while t < seconds {
            g.step(input, dt: stepDt)
            handle(g.drainEvents(), game: g)
            setShownLevel(g.level)
            effects.update(dt: Float(stepDt))
            time += stepDt
            t += stepDt
        }
        cam = hdCameraCenter(g)
        fade = 1
    }

    func debugSetView(_ size: CGSize, pixelHeight: CGFloat) {
        viewPoints = size
        self.pixelHeight = Float(pixelHeight)
    }

    func debugAdvanceTitle(_ seconds: Double) {
        var t = 0.0
        while t < seconds { update(dt: 1.0 / 60, viewPoints: viewPoints, pixelHeight: CGFloat(pixelHeight)); t += 1.0 / 60 }
    }

    func debugPause() { pauseIfPlaying() }

    // MARK: Frame building

    func buildFrame(_ frame: FrameData) {
        frame.reset()
        let W = Float(viewPoints.width), H = Float(viewPoints.height)
        frame.hudXform = SIMD4(W / 2, H / 2, 2 / W, 2 / H)
        var hud = SpriteBatch(atlas: atlas)

        if isRetro {
            // The authentic 320 x 256 BBC Micro framebuffer fills the picture, its yellow FUEL / LIVES / SCORE bar along
            // the top as the score line.
            if let g = game, screen != .title {
                bbcRenderer.render(game: g, paused: false)
                if screen == .paused { drawPaused(into: &hud, W: W, H: H) }
                if screen == .initials { drawInitials(into: &hud, W: W, H: H) }
            } else {
                // The same drift over the planet as the Hi-Res title (the camera centre back to the BBC's window).
                let level = shownLevel ?? Level(LevelLibrary.all[0])
                let camXUnits = (Double(cam.x) - Double(Level.internalWidth) / 2) / Level.worldScaleX
                let camYUnits = (level.hdHeight - Double(cam.y) - Double(Level.internalHeight) / 2) / Level.worldScaleY
                bbcRenderer.renderTitlePreview(level: level.def, camXUnits: camXUnits, camYUnits: camYUnits)
                // The bar as a new game starts (a full tank, three ships), with the last game's score.
                bbcRenderer.drawStatusBar(fuel: Game.initialFuel, lives: 3, score: lastScore)
                drawTitle(into: &hud, W: W, H: H)
            }
            frame.retroPixels = bbcRenderer.pixels
            if controllerSession.showLowBatteryBanner {
                BBCOverlay.drawLowBatteryBanner(
                    percent: controllerSession.lowBatteryToastPercent,
                    time: time,
                    viewWidth: W,
                    viewHeight: H,
                    into: &hud
                )
            }
            frame.hud = hud.items
            frame.composite.a = SIMD4(Float(DisplayMode.micro.rawValue), 0, Float(time), fade)
            frame.composite.flash = effects.screenFlash
            addStrip(to: frame)
            return
        }

        // Hi-Res: the BBC's 320 x 256 window fills the picture, 1:1 with the collision footprint.
        var shakeOff = SIMD2<Float>(0, 0)
        if effects.shake > 0 {
            shakeOff = SIMD2(effects.r(-1, 1), effects.r(-1, 1)) * effects.shake * 0.45
        }
        let c = cam + shakeOff
        frame.worldXform = SIMD4(c.x, c.y, 2 / viewWorldWidth, 2 / viewWorldHeight)
        if let level = shownLevel {
            frame.terrain = terrainUniforms(level: level, cam: c, viewW: viewWorldWidth, viewH: viewWorldHeight)
        }

        var world = SpriteBatch(atlas: atlas)
        if let g = game, screen != .title {
            drawModernWorld(g, camX: c.x, into: &world)
        }
        effects.draw(into: &world)
        effects.drawTexts(into: &world)

        switch screen {
        case .title: drawTitle(into: &hud, W: W, H: H)
        case .playing: if let g = game { drawModernHUD(g, into: &hud, W: W, H: H) }
        case .paused:
            if let g = game { drawModernHUD(g, into: &hud, W: W, H: H) }
            drawPaused(into: &hud, W: W, H: H)
        case .initials: drawInitials(into: &hud, W: W, H: H)
        }

        frame.world = world.items
        if controllerSession.showLowBatteryBanner {
            BBCOverlay.drawLowBatteryBanner(
                percent: controllerSession.lowBatteryToastPercent,
                time: time,
                viewWidth: W,
                viewHeight: H,
                into: &hud
            )
        }
        frame.hud = hud.items
        frame.composite.a = SIMD4(Float(DisplayMode.modern.rawValue), 0.32, Float(time), fade)
        frame.composite.flash = effects.screenFlash
        addStrip(to: frame)
    }

    /// The function-key strip, in the host view's points.
    private func addStrip(to frame: FrameData) {
        guard stripRect.width > 0, hostViewSize.width > 0 else { return }
        var strip = SpriteBatch(atlas: atlas)
        KeyStrip.draw(stripKeys(), into: &strip, strip: stripRect, hover: stripHover)
        frame.overlay = strip.items
        let vw = Float(hostViewSize.width), vh = Float(hostViewSize.height)
        frame.overlayXform = SIMD4(vw / 2, vh / 2, 2 / vw, 2 / vh)
    }

    private func terrainUniforms(level: Level, cam c: SIMD2<Float>, viewW: Float, viewH: Float) -> TerrainUniforms {
        let palIdx = game?.levelIndex ?? titleLevelIndex
        let pal = Palette.all[palIdx % Palette.all.count]
        var u = TerrainUniforms()
        u.cam = SIMD4(c.x, c.y, viewW, viewH)
        let dark = (game?.invisibleLandscape == true) && (game?.shieldKeyHeld == false)
        u.params = SIMD4(Float(time), dark ? 0.02 : 1.0, viewH / max(1, pixelHeight), Float(palIdx) * 7.3)
        u.level = SIMD4(Float(level.hdWidth), Float(level.hdHeight), Float(level.hdWidth) * 0.72, Float(level.hdHeight))
        u.rockA = pal.rockA; u.rockB = pal.rockB; u.rockC = pal.rockC; u.edge = pal.edge
        u.skyTop = pal.skyTop; u.skyBottom = pal.skyBottom
        u.cave = SIMD4(pal.cave.x, pal.cave.y, pal.cave.z, 0)
        u.planet = SIMD4(pal.planet.x, pal.planet.y, pal.planet.z, pal.ringTilt)

        typealias L = (SIMD4<Float>, SIMD4<Float>)
        func light(_ p: SIMD2<Float>, _ radius: Float, _ k: Float, _ col: RGBA) -> L {
            (SIMD4<Float>(p.x, p.y, radius, k), col)
        }
        var lights: [L] = []
        if let g = game, screen != .title, g.deathSequence == nil {
            let sp = hdShipPos(g)
            let fwd = hdForward(g)
            if g.thrustHeld {
                lights.append(light(sp - fwd * 9, 130, 1.5, color(1.0, 0.6, 0.3)))
            }
            lights.append(light(sp + fwd * 14, dark ? 210 : 120, dark ? 2.2 : 0.4, color(0.75, 0.88, 1.0)))
            if g.shieldActive {
                lights.append(light(sp, 85, 0.8, color(0.4, 0.9, 1)))
            }
            if !g.generator.destroyed {
                let gp = v2(g.level.toHD(g.level.def.powerPlant))
                let gx = wrapNear(gp.x + 10, ref: c.x)
                let heat = Float(min(1.0, Double(g.generator.generatorTotalDamage) / 255.0))
                let tint = lerp(color(0.4, 0.85, 1), color(1, 0.35, 0.1), heat)
                lights.append(light(SIMD2(gx, gp.y - 8), 140, 0.9 + heat * 1.3, tint))
            }
        }
        for l in effects.lights {
            let k = l.life / l.maxLife
            lights.append((SIMD4(l.p.x, l.p.y, l.radius, l.intensity * k * k), l.color))
        }
        for (i, l) in lights.prefix(6).enumerated() { u.setLight(i, pos: l.0, col: l.1) }
        return u
    }

    // MARK: 1:1 4:3 Modern HD World Drawing

    /// Where a Hi-Res turret sits: on the rock nearest its BBC sprite, turned to the slope, barrel out into open space.
    private func turretPose(_ lvl: Level, _ tu: TurretSpawn) -> (centre: SIMD2<Float>, rotation: Float, aim: Float) {
        let sp: BBCSprite
        let d: Vec2
        switch tu.direction {
        case .upLeft: sp = BBCSprites.gunUpLeft; d = Vec2(-1, 1)
        case .upRight: sp = BBCSprites.gunUpRight; d = Vec2(1, 1)
        case .downLeft: sp = BBCSprites.gunDownLeft; d = Vec2(-1, -1)
        case .downRight: sp = BBCSprites.gunDownRight; d = Vec2(1, -1)
        }
        // The centre of the sprite's lit pixels (the BBC draws it one pixel up).
        var sx = 0.0, sy = 0.0, n = 0.0
        for y in 0..<sp.height {
            for x in 0..<sp.width where sp.pixels[y * sp.width + x] != 0 {
                sx += Double(x) + 0.5; sy += Double(y) + 0.5; n += 1
            }
        }
        let tl = lvl.toHD(Vec2(tu.x, tu.y))
        var p = Vec2(tl.x + sx / max(1, n), tl.y + 1 - sy / max(1, n))
        for _ in 0..<4 { p = p - lvl.normal(p) * lvl.signedDistance(p) }
        let nrm = lvl.normal(p + lvl.normal(p) * 4)
        let rotation = Float(atan2(-nrm.x, nrm.y))
        let centre = p + nrm * 4.3
        let aimV = (nrm + d.normalized * 0.9).normalized
        return (SIMD2(Float(centre.x), Float(centre.y)), rotation, Float(atan2(aimV.y, aimV.x)))
    }

    private func drawModernWorld(_ g: Game, camX cx: Float, into b: inout SpriteBatch) {
        let t = Float(time)
        let lvl = g.level
        let dark = g.invisibleLandscape && !g.shieldKeyHeld
        let shade: RGBA = dark ? color(0.28, 0.3, 0.35) : RGBA(1, 1, 1, 1)

        // Exact animated doors (slide / step / chevron matching 6502 polygon)
        let dCamX = Int((g.scroll.windowPos.x * Level.worldScaleX).rounded())
        let dCamY = Int((g.scroll.windowPos.y * Level.worldScaleY).rounded())
        if let dPts = g.doorState.polygon(config: lvl.def.doorConfig, camX: dCamX, camY: dCamY), !dPts.isEmpty {
            let minY = dPts.map { $0.y + Double(dCamY) }.min() ?? 0
            let maxY = dPts.map { $0.y + Double(dCamY) }.max() ?? 0
            if lvl.def.doorConfig?.type == .chevron, dPts.count >= 4 {
                let leftX = wrapNear(Float(dPts[0].x + Double(dCamX)), ref: cx)
                let rightPts = dPts.dropFirst().dropLast()
                let stepH = Float(max(1.0, (maxY - minY) / Double(max(1, rightPts.count - 1))))
                for pt in rightPts {
                    let rx = wrapNear(Float(pt.x + Double(dCamX)), ref: cx)
                    let rw = max(1, rx - leftX)
                    let ry = Float(lvl.hdHeight - (pt.y + Double(dCamY)))
                    b.rect(x: leftX, y: ry - stepH * 0.5, w: rw, h: max(1.5, stepH * 0.9), color: color(0.22, 0.58, 0.9, 0.92))
                    b.rect(x: rx - 1.5, y: ry - stepH * 0.5, w: 2.0, h: max(1.5, stepH * 0.9), color: glow(color(0.45, 0.95, 1.0), 1.6))
                }
            } else {
                let minX = dPts.map { $0.x + Double(dCamX) }.min() ?? 0
                let maxX = dPts.map { $0.x + Double(dCamX) }.max() ?? 0
                let rx = wrapNear(Float(minX), ref: cx)
                let rw = Float(max(2, maxX - minX))
                let rh = Float(max(3, maxY - minY))
                let bottomY = Float(lvl.hdHeight - maxY)
                b.rect(x: rx, y: bottomY, w: rw, h: rh, color: color(0.2, 0.5, 0.85, 0.92))
                b.segment("beam", from: SIMD2(rx, bottomY + rh * 0.5), to: SIMD2(rx + rw, bottomY + rh * 0.5),
                          thickness: max(4, rh * 0.7), color: glow(color(0.4, 0.92, 1.0), 1.4))
            }
        }

        // Cradle & seated Pod (1:1 collision dimensions: cradle 11x19 top saddle, pod 11x11)
        let standBase = v2(lvl.toHD(lvl.def.podPedestal))
        let standX = wrapNear(standBase.x + Float(BBCSprites.podStand.width) * 0.5, ref: cx)
        let standBottomY = standBase.y + 1 - Float(BBCSprites.podStand.height)
        b.sprite("cradle", x: standX, y: standBottomY + 4.5, w: 13, h: 9, color: shade)
        let seatedPodCenter = SIMD2<Float>(standX, standBase.y - 4.5)
        if !g.physics.state.podAttached {
            let pulse = 0.85 + 0.15 * sinf(t * 3.5)
            b.sprite("dot", x: seatedPodCenter.x, y: seatedPodCenter.y, w: 22, h: 22, color: glow(color(0.2, 0.95, 0.8), 0.35 * pulse))
            b.sprite("pod", x: seatedPodCenter.x, y: seatedPodCenter.y, w: 12, h: 12, color: shade)
        }

        // Fuel cells (1:1 16x14 hitbox)
        for i in 0..<lvl.def.fuel.count where !g.destroyedFuel.contains(i) {
            let fp = v2(lvl.toHD(lvl.def.fuel[i]))
            let fx = wrapNear(fp.x + Float(BBCSprites.fuel.width) * 0.5, ref: cx)
            let fuelBottomY = fp.y + 2 - Float(BBCSprites.fuel.height)
            b.sprite("fuel", x: fx, y: fuelBottomY + 7.5, w: 16, h: 15, color: shade)
            let pulse: Float = g.fuelCollection.collectingFuelIndex == i ? (1.6 + 0.5 * sinf(t * 20)) : 1.0
            b.rect(x: fx - 1.2, y: fuelBottomY + 4.5, w: 2.4, h: 6.5, color: glow(color(1, 0.72, 0.15), 1.5 * pulse))
        }

        // Reactor (1:1 20x18 hitbox)
        let rp = v2(lvl.toHD(lvl.def.powerPlant))
        let rx = wrapNear(rp.x + Float(BBCSprites.powerPlant.width) * 0.5, ref: cx)
        let reactorBottomY = rp.y + 2 - Float(BBCSprites.powerPlant.height)
        if g.generator.destroyed {
            b.sprite("reactorRuin", x: rx, y: reactorBottomY + 9, w: 24, h: 18, color: shade)
        } else if g.generator.visible {
            let heat = Float(min(1.0, Double(g.generator.generatorTotalDamage) / 255.0))
            let tint = lerp(color(0.35, 0.85, 1), color(1, 0.3, 0.08), heat)
            b.sprite("reactor", x: rx, y: reactorBottomY + 9, w: 24, h: 18, color: shade)
            b.sprite("reactorGlow", x: rx, y: reactorBottomY + 9, w: 24, h: 18, color: glow(tint, 1.4 + heat * 2.0))
        }

        // Turrets (1:1 20x14 hitbox): each sits where its BBC sprite does, its base flush on the slope.
        for i in 0..<lvl.def.turrets.count {
            let pose = turretPose(lvl, lvl.def.turrets[i])
            let tx = wrapNear(pose.centre.x, ref: cx), ty = pose.centre.y
            let baseRot = pose.rotation
            if !g.destroyedTurrets.contains(i) {
                let barrelAng = pose.aim
                let dir = SIMD2(cosf(barrelAng), sinf(barrelAng))
                let up = SIMD2(-sinf(baseRot), cosf(baseRot))
                let pivot = SIMD2(tx, ty) - up * 0.7
                b.sprite("turretBarrel", x: pivot.x + dir.x * 4.5, y: pivot.y + dir.y * 4.5, w: 12, h: 3.6, rotation: barrelAng, color: shade)
                b.sprite("turretBase", x: tx, y: ty, w: 18, h: 11, rotation: baseRot, color: shade)
                b.sprite("turretEye", x: tx, y: ty, w: 18, h: 11, rotation: baseRot, color: glow(color(1, 0.18, 0.1), 1.5))
            } else {
                b.sprite("turretWreck", x: tx, y: ty, w: 18, h: 11, rotation: baseRot, color: shade)
            }
        }

        // Switches (1:1 8x14 hitbox)
        for sw in lvl.def.switches {
            let sp = v2(lvl.toHD(Vec2(sw.x, sw.y)))
            let sx = wrapNear(sp.x + 4, ref: cx)
            let sy = sp.y + 1 - 7
            let rot: Float = sw.direction == .left ? .pi / 2 : -.pi / 2
            b.sprite("switchBase", x: sx, y: sy, w: 12, h: 12, rotation: rot, color: shade)
            let lens = g.doorState.counterA > 0 ? color(0.3, 1, 0.45) : color(1, 0.2, 0.15)
            b.sprite("switchLens", x: sx, y: sy, w: 12, h: 12, rotation: rot, color: glow(lens, 1.8))
        }

        let shipP = hdShipPos(g)

        // Fuel siphon dual energy beams
        if g.deathSequence == nil && g.teleport == nil && g.fuelCollection.collectingFuelIndex >= 0 {
            let idx = g.fuelCollection.collectingFuelIndex
            let fp = v2(lvl.toHD(lvl.def.fuel[idx]))
            let fx = wrapNear(fp.x + Float(BBCSprites.fuel.width) * 0.5, ref: shipP.x)
            let fy = fp.y + 2 - Float(BBCSprites.fuel.height) * 0.4
            let pulse: Float = 0.75 + 0.25 * sinf(t * 28)
            for sOff: Float in [-4.5, 4.5] {
                b.segment("beam", from: shipP + SIMD2(sOff, -4), to: SIMD2(fx + sOff * 1.4, fy),
                          thickness: 2.6, color: glow(color(1.0, 0.85, 0.2), 1.6 * pulse))
                b.segment("white", from: shipP + SIMD2(sOff, -4), to: SIMD2(fx + sOff * 1.4, fy),
                          thickness: 0.9, color: color(1.0, 0.98, 0.7, 0.9 * pulse))
            }
        }

        // Pod lock-on tractor beam (pre-attachment) & Tow tether + Attached Pod
        if g.teleport == nil && g.podLineExists && !g.physics.state.podAttached {
            let pulse: Float = 0.7 + 0.3 * sinf(t * 32)
            b.segment("beam", from: shipP, to: seatedPodCenter, thickness: 4.5, color: glow(color(0.35, 0.95, 1.0), 1.4 * pulse))
            b.segment("white", from: shipP, to: seatedPodCenter, thickness: 1.2, color: color(0.85, 1.0, 1.0, 0.9 * pulse))
        }
        if g.physics.state.podAttached {
            let podP = hdPoint(g, Vec2(g.physics.state.podX, g.physics.state.podY))
            let px = wrapNear(podP.x, ref: shipP.x)
            let d = SIMD2(px, podP.y) - shipP
            let ang = atan2f(d.y, d.x)
            b.segment("beam", from: shipP, to: SIMD2(px, podP.y), thickness: 4.0, color: glow(color(0.4, 0.92, 1), 1.0))
            b.segment("white", from: shipP, to: SIMD2(px, podP.y), thickness: 1.2, color: color(0.85, 1, 1, 0.9))
            b.sprite("dot", x: px, y: podP.y, w: 22, h: 22, color: glow(color(0.25, 0.95, 0.8), 0.45))
            b.sprite("pod", x: px, y: podP.y, w: 12, h: 12, rotation: ang - .pi / 2, color: shade)
        }

        // Ship (1:1 21x21 hitbox)
        var hideShip = g.deathSequence?.shipDestroyed == true
        if let tp = g.teleport {
            let step = tp.step
            let sz = step < 6 ? step + 1 : 12 - step
            let isExp = step < 6
            let shipVisible = sz >= 3 || (tp.isDisappearing ? isExp : !isExp)
            hideShip = !shipVisible
        }
        if !hideShip {
            let rot = -Float(g.playerRotation)
            b.sprite("ship", x: shipP.x, y: shipP.y, w: 21, h: 21, rotation: rot, color: RGBA(1, 1, 1, 1))
            if g.thrustHeld && g.teleport == nil {
                let f = hdForward(g)
                let e = shipP - f * 9.5
                let len: Float = 12 + 4 * sinf(t * 60)
                b.segment("bolt", from: e, to: e - f * len, thickness: 5.5, color: glow(color(0.7, 0.9, 1), 2.2))
                b.segment("bolt", from: e, to: e - f * (len * 0.55), thickness: 2.5, color: glow(color(1, 1, 1), 2.2))
            }
            if g.shieldActive && g.teleport == nil {
                let pulse = 0.8 + 0.2 * sinf(t * 18)
                b.sprite("shield", x: shipP.x, y: shipP.y, w: 25, h: 25, rotation: t * 0.7, color: glow(color(0.35, 0.85, 1), 0.95 * pulse))
            }
        }

        // Teleport cross animation in HD
        if let tp = g.teleport {
            let step = tp.step
            let sz = max(1, min(6, step < 6 ? step + 1 : 12 - step))
            func drawHDTeleport(at pos: SIMD2<Float>, tint: RGBA) {
                for s in 1...sz {
                    for i in 0..<s {
                        let off = Float(s + i * 8)
                        b.rect(x: pos.x + off, y: pos.y - 4, w: 1.5, h: 8, color: tint)
                        b.rect(x: pos.x - off - 1.5, y: pos.y - 4, w: 1.5, h: 8, color: tint)
                        b.rect(x: pos.x - 4, y: pos.y + off, w: 8, h: 1.5, color: tint)
                        b.rect(x: pos.x - 4, y: pos.y - off - 1.5, w: 8, h: 1.5, color: tint)
                    }
                }
            }
            drawHDTeleport(at: shipP, tint: glow(color(1.0, 0.88, 0.25), 1.8))
            if g.physics.state.podAttached {
                let podP = hdPoint(g, Vec2(g.physics.state.podX, g.physics.state.podY))
                drawHDTeleport(at: SIMD2(wrapNear(podP.x, ref: shipP.x), podP.y), tint: glow(color(0.45, 0.95, 1.0), 1.8))
            }
        }

        // Bullets (scaled to 320x256 playfield)
        for bl in g.turretFiring.bullets {
            let p = SIMD2(wrapNear(Float(bl.x * Level.worldScaleX), ref: cx), Float(lvl.hdHeight - bl.y * Level.worldScaleY))
            let v = simd_normalize(SIMD2(Float(bl.dx * 4), Float(-bl.dy * 2)) + SIMD2(0.0001, 0))
            b.segment("bolt", from: p - v * 3.2, to: p + v * 2.5, thickness: 2.8, color: glow(color(1, 0.35, 0.12), 2.8))
        }
        for bl in g.playerShooting.bullets where bl.active {
            let p = SIMD2(wrapNear(Float(bl.x * Level.worldScaleX), ref: cx), Float(lvl.hdHeight - bl.y * Level.worldScaleY))
            let v = simd_normalize(SIMD2(Float(bl.dx * 4), Float(-bl.dy * 2)) + SIMD2(0.0001, 0))
            b.segment("bolt", from: p - v * 4.5, to: p + v * 2.0, thickness: 2.4, color: glow(color(0.6, 0.95, 1), 3.0))
        }
    }

    // MARK: Score line, bands and HUD

    /// The bands at the top and bottom of the picture (points at 768). Hi-Res: the 44-point score line and the 24-point
    /// band for the spare ships. BBC Micro: the framebuffer's own 16-row status bar (48 points), and no bottom band.
    private func bands(_ H: Float) -> (top: Float, bottom: Float) {
        let s = H / 768
        return isRetro ? (48 * s, 0) : (44 * s, 24 * s)
    }

    /// Hi-Res's score line along the top: FUEL (gauge and amount) left, HIGH centre, SCORE right, on a black band.
    private func drawScoreLine(_ g: Game?, into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        let size = 24 * s, track = 3 * s
        let y = H - 32 * s
        h.rect(x: 0, y: H - 44 * s, w: W, h: 44 * s, color: black)
        func pair(_ label: String, _ v: String, _ x: Float, _ align: TextAlign, _ lc: RGBA) {
            let lw = h.textWidth(label + "  ", size: size, style: .display, tracking: track)
            let total = lw + h.textWidth(v, size: size, style: .display, tracking: track)
            let x0 = align == .left ? x : (align == .center ? x - total / 2 : x - total)
            h.text(label, x: x0, y: y, size: size, style: .display, color: lc, tracking: track)
            h.text(v, x: x0 + lw, y: y, size: size, style: .display, color: ink, tracking: track)
        }
        // Fuel: the gauge reads a full tank at twice the starting fuel, as before; low fuel blinks red.
        let fuel = Float(g?.fuel ?? Game.initialFuel)
        let frac = min(1, fuel / Float(Game.initialFuel * 2))
        let low = fuel < 250
        let fuelCol = fuel > 500 ? color(0.3, 1, 0.6) : (low ? color(1, 0.2, 0.1) : color(1, 0.7, 0.15))
        let blink: Float = low ? (Int(time * 4) % 2 == 0 ? 1 : 0.35) : 1
        let fx = 32 * s
        h.text("FUEL", x: fx, y: y, size: size, style: .display, color: labelBlue, tracking: track)
        let gx = fx + h.textWidth("FUEL  ", size: size, style: .display, tracking: track), gw = 120 * s
        h.rect(x: gx, y: H - 27 * s, w: gw, h: 10 * s, color: color(0.15, 0.18, 0.22))
        h.rect(x: gx, y: H - 27 * s, w: gw * frac, h: 10 * s, color: glow(fuelCol, 1.3 * blink))
        h.text("\(Int(fuel))", x: gx + gw + 12 * s, y: y, size: size, style: .display, color: fuelCol * blink, tracking: track)

        let score = g?.score ?? lastScore
        pair("HIGH", String(format: "%06d", max(score, scores.entries.first?.score ?? 0)), W / 2 + 40 * s, .center, gold)
        pair("SCORE", String(format: "%06d", score), W - 32 * s, .right, labelBlue)
    }

    /// Hi-Res's band along the bottom: the spare ships on the left, the planet and its loop in the middle.
    private func drawBottomBand(_ g: Game?, into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        h.rect(x: 0, y: 0, w: W, h: 24 * s, color: black)
        guard let g else { return }
        for i in 0..<min(max(0, g.lives - 1), 10) {
            h.sprite("ship", x: (40 + Float(i) * 24) * s, y: 12 * s, w: 18 * s, h: 18 * s)
        }
        var info = "PLANET \(g.levelNumber)"
        if g.reverseGravity { info += "   ·   REVERSE GRAVITY" }
        if g.invisibleLandscape { info += "   ·   INVISIBLE LANDSCAPE" }
        h.text(info, x: W / 2, y: 6 * s, size: 13 * s, style: .mono, align: .center, color: ink)
    }

    private func drawModernHUD(_ g: Game, into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        let pal = Palette.all[g.levelIndex % Palette.all.count]
        drawScoreLine(g, into: &h, W: W, H: H)
        drawBottomBand(g, into: &h, W: W, H: H)

        if g.generator.planetCountdown >= 0 {
            let n = g.generator.planetCountdown
            let pulse: Float = 0.7 + 0.3 * sinf(Float(time) * 12)
            h.glowText("MELTDOWN", x: W / 2, y: H - 96 * s, size: 20 * s, style: .display, color: color(1, 0.3, 0.15) * pulse,
                       glowStrength: 0.6, tracking: 6 * s)
            h.glowText("\(n)", x: W / 2, y: H - 160 * s, size: 56 * s, style: .display, color: color(1, 0.85, 0.3), glowStrength: 0.8)
        }
        if let bn = banner { drawBanner(bn, into: &h, W: W, H: H, s: s) }
        if let txt = g.messageText, g.messageTimer > 0 {
            h.glowText(txt, x: W / 2, y: H / 2, size: 46 * s, style: .display, color: pal.edge, glowStrength: 0.7, tracking: 6 * s)
        }
        if g.phase == .gameOver {
            h.glowText("GAME OVER", x: W / 2, y: H / 2, size: 68 * s, style: .display, color: color(1, 0.35, 0.2), glowStrength: 0.8,
                       tracking: 10 * s)
            h.text("FINAL SCORE  \(g.score)", x: W / 2, y: H / 2 - 48 * s, size: 22 * s, style: .body, align: .center, color: ink,
                   tracking: 2 * s)
        }
    }

    private func drawBanner(_ bn: Banner, into h: inout SpriteBatch, W: Float, H: Float, s: Float) {
        let inT = Float(min(1, bn.time * 4)), outT = Float(min(1, (bn.duration - bn.time) * 3))
        let a = min(inT, outT)
        let y = H * 0.66
        h.segment("vignetteBar", from: SIMD2(W * 0.2, y - 18 * s), to: SIMD2(W * 0.8, y - 18 * s), thickness: 1.2 * s, color: glow(bn.tint, 0.8 * a))
        h.glowText(bn.title, x: W / 2, y: y, size: 34 * s, style: .display, color: bn.tint * a, glowStrength: 0.5, tracking: 4 * s)
        if !bn.subtitle.isEmpty {
            h.text(bn.subtitle, x: W / 2, y: y - 44 * s, size: 19 * s, style: .body, align: .center, color: color(0.85, 0.9, 1) * a,
                   tracking: 1 * s)
        }
    }

    /// The pause screen: no menu, the keys are on the strip.
    private func drawPaused(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        let b = bands(H)
        h.rect(x: 0, y: b.bottom, w: W, h: H - b.top - b.bottom, color: RGBA(0, 0, 0, isRetro ? 0.7 : 0.6))
        let subStyle: FontStyle = isRetro ? .mono : .body
        let endLine = "F11 TO END GAME (RETURN TO TITLE)"
        let statusLine = "F8: \(controllerSession.statusText(showNoController: false))"
        let bannerText: String
        let bannerColor: RGBA
        let subLine: String
        switch controllerSession.pauseBanner {
        case .disconnected:
            bannerText = "CONTROLLER DISCONNECTED"
            bannerColor = color(1.0, 0.38, 0.24)
            subLine = "RECONNECT OR PRESS SPACE / F1 FOR KEYS"
        case .reconnected:
            bannerText = "CONTROLLER RECONNECTED"
            bannerColor = color(0.45, 0.96, 0.44)
            subLine = "F1, F2, ESC OR OPTIONS TO RESUME"
        case .none:
            bannerText = ""
            bannerColor = ink
            subLine = "F2 OR ESC TO CARRY ON"
        }
        let maxW = max(
            380 * s,
            h.textWidth(subLine, size: 15 * s, style: subStyle, tracking: 1.5 * s),
            h.textWidth(bannerText, size: 18 * s, style: .mono),
            h.textWidth(endLine, size: 14 * s, style: .mono),
            h.textWidth(statusLine, size: 14 * s, style: .mono)
        )
        let boxH: Float = 240 * s
        let boxY: Float = H * 0.46 - boxH / 2
        h.rect(x: W / 2 - maxW / 2 - 34 * s, y: boxY, w: maxW + 68 * s, h: boxH, color: black)
        h.glowText("PAUSED", x: W / 2, y: boxY + boxH - 64 * s, size: (isRetro ? 48 : 56) * s, style: isRetro ? .mono : .display,
                   color: isRetro ? BBCTitle.yellow : color(0.85, 0.95, 1), glowStrength: isRetro ? 0 : 0.5, tracking: 10 * s)
        if !bannerText.isEmpty {
            h.text(bannerText, x: W / 2, y: boxY + 116 * s, size: 18 * s, style: .mono, align: .center, color: bannerColor)
            h.text(subLine, x: W / 2, y: boxY + 86 * s, size: 14 * s, style: subStyle, align: .center, color: ink)
        } else {
            h.text(subLine, x: W / 2, y: boxY + 100 * s, size: 15 * s, style: subStyle, align: .center,
                   color: color(0.84, 0.88, 0.94), tracking: 1.5 * s)
        }
        h.text(endLine, x: W / 2, y: boxY + 52 * s, size: 14 * s, style: .mono, align: .center, color: gold)
        h.text(statusLine, x: W / 2, y: boxY + 24 * s, size: 14 * s, style: .mono, align: .center, color: labelBlue)
    }

    // MARK: Title page

    private func drawTitle(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        let b = bands(H)
        // The F5-F7 pages have a solid background of their own, so the planet doesn't show through.
        h.rect(x: 0, y: b.bottom, w: W, h: H - b.top - b.bottom,
               color: page == .none ? RGBA(0, 0, 0, isRetro ? 0.35 : 0.45) : (isRetro ? black : color(0.012, 0.018, 0.035)))
        if !isRetro {
            drawScoreLine(nil, into: &h, W: W, H: H)
            drawBottomBand(nil, into: &h, W: W, H: H)
        }
        switch page {
        case .scores: drawScoresPage(into: &h, W: W, H: H); return
        case .controls: drawControlsPage(into: &h, W: W, H: H); return
        case .scoring: drawScoringPage(into: &h, W: W, H: H); return
        case .none: break
        }

        let t = Float(time)
        let tagY: Float
        if isRetro {
            // The period block title just under the status bar, on its own black so the landscape doesn't show between
            // the letters.
            let y = BBCTitle.yellow, gr = BBCTitle.green, cy = BBCTitle.cyan
            let p = min(15 * s, 660 * s / 47)
            let ly = H - b.top - 22 * s - 4 * p
            h.rect(x: W / 2 - 47 * p / 2 - 16 * s, y: ly - 4 * p - 12 * s, w: 47 * p + 32 * s, h: 8 * p + 24 * s, color: black)
            BBCTitle.draw("THRUST", into: &h, cx: W / 2, cy: ly, width: 47 * p, maxPixel: p, rows: [y, y, y, gr, gr, gr, cy, cy])
            tagY = ly - 4 * p - 46 * s
        } else {
            let logoW = min(W * 0.62, 640 * s), logoH = logoW * 260 / 1100
            let ly = H * 0.64
            h.sprite("dot", x: W / 2, y: ly, w: logoW * 1.4, h: logoH * 1.6, color: glow(color(0.2, 0.5, 1), 0.22))
            h.sprite("logo", x: W / 2, y: ly, w: logoW, h: logoH)
            // The ship towing the pod, swinging above the logo.
            let shipX = W / 2 + sinf(t * 0.6) * logoW * 0.42
            let shipY = ly + logoH * 0.5 + 66 * s + sinf(t * 1.3) * 5 * s
            let swing = sinf(t * 1.9) * 0.5
            let rod = 44 * s
            let podP = SIMD2(shipX + sinf(swing) * rod, shipY - cosf(swing) * rod)
            h.segment("beam", from: SIMD2(shipX, shipY), to: podP, thickness: 5 * s, color: glow(color(0.4, 0.9, 1), 0.7))
            h.sprite("ship", x: shipX, y: shipY, w: 40 * s, h: 40 * s, rotation: sinf(t * 0.6 + 1.2) * 0.25)
            h.sprite("pod", x: podP.x, y: podP.y, w: 26 * s, h: 26 * s, rotation: swing)
            tagY = ly - logoH * 0.62
        }
        // Each line of text on its own black, so the rock doesn't run through it.
        let tagStyle: FontStyle = isRetro ? .mono : .body
        let tag = "RECOVER THE POD.  TOW IT OUT OF ORBIT."
        backing(&h, cx: W / 2, y: tagY, w: h.textWidth(tag, size: 16 * s, style: tagStyle, tracking: 4 * s), size: 16 * s, s: s)
        h.text(tag, x: W / 2, y: tagY, size: 16 * s, style: tagStyle, align: .center,
               color: isRetro ? BBCTitle.cyan : color(0.7, 0.85, 1), tracking: 4 * s)

        let blink: Float = Int(time * 2) % 2 == 0 ? 1 : 0.55
        let press = "PRESS SPACE OR F1 TO PLAY", pressStyle: FontStyle = isRetro ? .mono : .display
        let pressCol = isRetro ? BBCTitle.yellow : gold
        backing(&h, cx: W / 2, y: H * 0.31, w: h.textWidth(press, size: 25 * s, style: pressStyle, tracking: 3 * s), size: 25 * s, s: s)
        h.glowText(press, x: W / 2, y: H * 0.31, size: 25 * s, style: pressStyle, color: pressCol * blink,
                   glowStrength: isRetro ? 0 : 0.3, tracking: 3 * s)
        let top3 = scores.entries.prefix(3)
        if !top3.isEmpty {
            let y0 = H * 0.23, y1 = H * 0.23 - Float(top3.count - 1) * 26 * s
            h.rect(x: W / 2 - 134 * s, y: y1 - 12 * s, w: 268 * s, h: y0 - y1 + 36 * s, color: panel)
        }
        for (i, e) in top3.enumerated() {
            let y = H * 0.23 - Float(i) * 26 * s
            let c = lastPlacedRank == i ? (isRetro ? BBCTitle.yellow : gold) : (isRetro ? BBCTitle.white : ink)
            h.text("\(i + 1).", x: W / 2 - 110 * s, y: y, size: 18 * s, style: .mono, color: isRetro ? BBCTitle.green : labelBlue)
            h.text(e.initials, x: W / 2 - 70 * s, y: y, size: 18 * s, style: .mono, color: c)
            h.text("\(e.score)", x: W / 2 + 110 * s, y: y, size: 18 * s, style: .mono, align: .right, color: c)
        }
        let hint = "F5 HIGH SCORES   ·   F6 CONTROLS   ·   F7 SCORING"
        let hintY = b.bottom + 30 * s
        backing(&h, cx: W / 2, y: hintY, w: h.textWidth(hint, size: 14 * s, style: tagStyle, tracking: 1 * s), size: 14 * s, s: s)
        h.text(hint, x: W / 2, y: hintY, size: 14 * s, style: tagStyle, align: .center, color: grey, tracking: 1 * s)
    }

    /// Behind title text: 70% black in Hi-Res; solid black in the BBC Micro picture.
    private var panel: RGBA { isRetro ? RGBA(0, 0, 0, 1) : RGBA(0, 0, 0, 0.7) }

    /// A black panel behind one line of text centred on cx, with a little padding.
    private func backing(_ h: inout SpriteBatch, cx: Float, y: Float, w: Float, size: Float, s: Float) {
        h.rect(x: cx - w / 2 - 14 * s, y: y - 0.45 * size - 4 * s, w: w + 28 * s, h: size * 1.45 + 8 * s, color: panel)
    }

    private func pageHeading(_ title: String, into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        h.glowText(title, x: W / 2, y: H * 0.80, size: 40 * s, style: isRetro ? .mono : .display, color: isRetro ? BBCTitle.yellow : gold,
                   glowStrength: isRetro ? 0 : 0.4, tracking: 6 * s)
    }

    private func pageFooter(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        h.text("ESC TO CLOSE   ·   SPACE TO PLAY", x: W / 2, y: bands(H).bottom + 30 * s, size: 14 * s, style: isRetro ? .mono : .body,
               align: .center, color: grey, tracking: 1 * s)
    }

    /// The page text styles: the BBC Micro picture keeps to one monospaced face, as the machine did.
    private var bodyStyle: FontStyle { isRetro ? .mono : .body }
    private var headStyle: FontStyle { isRetro ? .mono : .display }

    /// F5: the whole high-score table.
    private func drawScoresPage(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        pageHeading("HIGH SCORES", into: &h, W: W, H: H)
        let top = H * 0.70
        h.text("NAME", x: W / 2 - 150 * s, y: top, size: 14 * s, style: bodyStyle, color: grey, tracking: 2 * s)
        h.text("SCORE", x: W / 2 + 70 * s, y: top, size: 14 * s, style: bodyStyle, align: .right, color: grey, tracking: 2 * s)
        h.text("PLANET", x: W / 2 + 190 * s, y: top, size: 14 * s, style: bodyStyle, align: .right, color: grey, tracking: 2 * s)
        for (i, e) in scores.entries.prefix(8).enumerated() {
            let y = top - 44 * s - Float(i) * 40 * s
            let c = lastPlacedRank == i ? gold : ink
            h.text("\(i + 1).", x: W / 2 - 200 * s, y: y, size: 22 * s, style: .mono, color: labelBlue)
            h.text(e.initials, x: W / 2 - 150 * s, y: y, size: 22 * s, style: .mono, color: c)
            h.text("\(e.score)", x: W / 2 + 70 * s, y: y, size: 22 * s, style: .mono, align: .right, color: c)
            h.text("\(e.planet)", x: W / 2 + 190 * s, y: y, size: 22 * s, style: .mono, align: .right, color: grey)
        }
        pageFooter(into: &h, W: W, H: H)
    }

    /// F6: the keyboard and the controller, the steering (F9) and the control choice (F8).
    private func drawControlsPage(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        pageHeading("CONTROLS", into: &h, W: W, H: H)
        let groups: [(String, [(String, String)])] = [
            ("KEYBOARD", [("Rotate", "Z / X   or   ← / →   or   A / D"), ("Thrust", "Shift   or   ↑ / W"),
                          ("Fire", "Return   or   J / Ctrl"), ("Shield / tractor", "Space   or   ↓ / S"), ("Pause", "F2   Esc   P")]),
            ("JOYSTICK", [("Rotate", "Left stick or D-pad"), ("Thrust", "R2 / RT"), ("Fire", "✕ / A  or  R1 / RB"),
                          ("Shield / tractor", "L2 / LT,  L1 / LB  or  ○ / B"), ("Pause", "Options / Menu")]),
        ]
        var y = H * 0.71
        for (heading, rows) in groups {
            h.text(heading, x: W / 2, y: y, size: 16 * s, style: headStyle, align: .center, color: labelBlue, tracking: 3 * s)
            y -= 30 * s
            for r in rows {
                h.text(r.0.uppercased(), x: W / 2 - 20 * s, y: y, size: 14 * s, style: bodyStyle, align: .right,
                       color: color(0.62, 0.72, 0.82), tracking: 2 * s)
                h.text(r.1, x: W / 2, y: y, size: 16 * s, style: bodyStyle, color: ink)
                y -= 25 * s
            }
            y -= 18 * s
        }
        h.text("1 - 6 JUMP TO A PLANET   ·   0 CYCLES REVERSE GRAVITY / INVISIBLE LANDSCAPE", x: W / 2, y: y, size: 13 * s,
               style: bodyStyle, align: .center, color: grey, tracking: 1 * s)
        h.text("F9 STEERS NORMAL OR REVERSED   ·   NOW: \(input.invertSteer ? "REVERSED" : "NORMAL")", x: W / 2, y: H * 0.15,
               size: 15 * s, style: bodyStyle, align: .center, color: gold, tracking: 1.5 * s)
        h.text("F8 CHOOSES KEYS OR JOYSTICK   ·   NOW: \(controllerSession.statusText(showNoController: true))", x: W / 2, y: H * 0.115, size: 15 * s,
               style: bodyStyle, align: .center, color: gold, tracking: 1.5 * s)
        pageFooter(into: &h, W: W, H: H)
    }

    /// F7: what each thing is worth, and the order of the planets' loops.
    private func drawScoringPage(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        pageHeading("SCORING", into: &h, W: W, H: H)
        h.text("Lift the pod from its pedestal with the tractor beam (SHIELD) and tow it out of orbit.", x: W / 2, y: H * 0.725,
               size: 16 * s, style: bodyStyle, align: .center, color: color(0.86, 0.88, 0.95))
        let r = isRetro ? "retro" : ""
        func name(_ hiRes: String, _ retro: String) -> String { isRetro ? retro : hiRes }
        let bonusLow = Game.bonusLoopsBase * Game.bonusScorePerLoop
        let bonusHigh = (LevelLibrary.all.count - 1 + Game.bonusLoopsBase) * Game.bonusScorePerLoop
        let rows: [(String, Float, Float, String, String)] = [
            (name("fuel", r + "Fuel"), 34, 32, "Shoot a fuel pod", "\(Game.scoreFuelShot)"),
            (name("fuel", r + "Fuel"), 34, 32, "Draw a fuel pod up with the tractor", "\(Game.scoreFuelCollected)"),
            (name("turretBase", r + "TurretBase"), 38, 24, "Destroy a gun turret", "\(Game.scoreGunDestroyed)"),
            (name("pod", r + "Pod"), 28, 28, "Tow the pod out (planet 1 - 6)", "\(bonusLow) - \(bonusHigh)"),
            (name("reactor", r + "Reactor"), 40, 30, "...and blow up the planet", "+\(Game.bonusLoopsPlanetDestroyed * Game.bonusScorePerLoop)"),
        ]
        for (i, row) in rows.enumerated() {
            let y = H * 0.645 - Float(i) * 44 * s
            h.sprite(row.0, x: W / 2 - 300 * s, y: y + 7 * s, w: row.1 * s, h: row.2 * s)
            if row.0 == "turretBase" { h.sprite("turretEye", x: W / 2 - 300 * s, y: y + 7 * s, w: row.1 * s, h: row.2 * s) }
            h.text(row.3, x: W / 2 - 260 * s, y: y, size: 18 * s, style: bodyStyle, color: color(0.90, 0.95, 1))
            h.text(row.4, x: W / 2 + 320 * s, y: y, size: 18 * s, style: .mono, align: .right, color: gold)
        }
        let notes = [
            "Shooting the reactor silences the guns for a while; too many hits and it goes critical:",
            "then you have 10 seconds to get out. An extra ship every \(Game.extraLifeThreshold.formatted()) points.",
        ]
        for (i, l) in notes.enumerated() {
            h.text(l, x: W / 2, y: H * 0.35 - Float(i) * 22 * s, size: 15 * s, style: bodyStyle, align: .center, color: color(0.72, 0.82, 0.90))
        }
        h.text("THE LOOP", x: W / 2, y: H * 0.25, size: 16 * s, style: headStyle, align: .center, color: labelBlue, tracking: 3 * s)
        let loop = ["Planets 1 - 6, then all six again with REVERSE GRAVITY, then with an INVISIBLE LANDSCAPE",
                    "(hold SHIELD to see the rock), then with both, then back to normal."]
        for (i, l) in loop.enumerated() {
            h.text(l, x: W / 2, y: H * 0.21 - Float(i) * 22 * s, size: 15 * s, style: bodyStyle, align: .center, color: ink)
        }
        pageFooter(into: &h, W: W, H: H)
    }

    private func drawInitials(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        let b = bands(H)
        // A solid page, like F5-F7, so the ship and the rock don't run through the letters.
        h.rect(x: 0, y: b.bottom, w: W, h: H - b.top - b.bottom, color: isRetro ? black : color(0.012, 0.018, 0.035))
        if !isRetro {
            drawScoreLine(game, into: &h, W: W, H: H)
            drawBottomBand(game, into: &h, W: W, H: H)
        }
        h.glowText("NEW HIGH SCORE", x: W / 2, y: H * 0.68, size: 50 * s, style: headStyle, color: isRetro ? BBCTitle.yellow : gold,
                   glowStrength: isRetro ? 0 : 0.6, tracking: 8 * s)
        h.text("\(game?.score ?? 0)", x: W / 2, y: H * 0.6, size: 34 * s, style: .mono, align: .center, color: ink)
        for i in 0..<3 {
            let x = W / 2 + Float(i - 1) * 80 * s
            let sel = i == initialsCursor
            let pulse: Float = sel ? 0.7 + 0.3 * sinf(Float(time) * 8) : 0.4
            h.rect(x: x - 30 * s, y: H * 0.42 - 14 * s, w: 60 * s, h: 4 * s,
                   color: isRetro ? BBCTitle.cyan * pulse : glow(color(0.4, 0.9, 1), 1.5 * pulse))
            h.glowText(String(initials[i]), x: x, y: H * 0.42, size: 64 * s, style: headStyle,
                       color: sel ? color(1, 1, 1) : color(0.7, 0.8, 0.9), glowStrength: isRetro ? 0 : (sel ? 0.5 : 0.1))
        }
        h.text("Type your initials, or use ↑ ↓ ← →.  Return to save.", x: W / 2, y: H * 0.3, size: 18 * s, style: bodyStyle,
               align: .center, color: color(0.7, 0.8, 0.9))
    }
}
