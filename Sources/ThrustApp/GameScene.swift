import AppKit
import simd
import ThrustCore

@inline(__always) func v2(_ v: Vec2) -> SIMD2<Float> { SIMD2(Float(v.x), Float(v.y)) }

protocol GameSceneHost: AnyObject {
    func toggleFullscreen()
    func quitApp()
}

struct Banner {
    var title: String
    var subtitle: String
    var time: Double
    var duration: Double
    var tint: RGBA
}

/// Owns the 6502 Thrust session, screens, BBC framebuffer & interim HD views, audio, haptics, and HUD.
final class GameScene {
    enum Screen { case title, playing, paused, initials }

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

    // Modern HD camera (4:3 320x256 HD world units, y up, width wraps mod 1024)
    private var cam = SIMD2<Float>(512, 400)
    private let viewWorldHeight: Float = 256
    private var viewPoints = CGSize(width: 1440, height: 900)
    private var pixelHeight: Float = 1800

    // UI state
    private var menuIndex = 0
    private var menuRects: [CGRect] = []
    private var banner: Banner?
    private var fade: Float = 0
    private var gameOverTime = 0.0
    private var initials: [Character] = ["A", "A", "A"]
    private var initialsCursor = 0
    private var lastPlacedRank: Int?
    private var pendingBlasts: [(t: Double, p: SIMD2<Float>, s: Float)] = []
    private var smokeClock = 0.0
    private var lastMouse: CGPoint?
    private var muted = false

    init(renderer: Renderer, audio: AudioEngine, input: InputManager) {
        self.renderer = renderer
        self.atlas = renderer.atlas
        self.audio = audio
        self.input = input
        showTitleLevel(0)
        audio.startSong(Song.title, loop: true)
    }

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
        let g = Game(seed: UInt64(Date().timeIntervalSince1970), startLevel: levelIndex)
        game = g
        setShownLevel(g.level)
        screen = .playing
        effects.reset()
        fade = 1
        audio.startSong(nil, loop: false)
        handle(g.drainEvents(), game: g)
        menuIndex = 0
    }

    private func returnToTitle() {
        game = nil
        screen = .title
        audio.thrustLevel = 0
        audio.shieldOn = false
        audio.tractorOn = false
        audio.alarmOn = false
        audio.fuelFlowOn = false
        effects.reset()
        showTitleLevel(titleLevelIndex + 1)
        audio.startSong(Song.title, loop: true)
        menuIndex = 0
        fade = 0
    }

    func pauseIfPlaying() {
        if screen == .playing {
            screen = .paused
            menuIndex = 0
            input.clearAll()
        }
    }

    func toggleMute() {
        muted.toggle()
        audio.masterMuted = muted
    }

    func toggleSteer() {
        input.invertSteer.toggle()
    }

    func cycleDisplayMode() {
        let cases = DisplayMode.allCases
        let idx = cases.firstIndex(of: displayMode) ?? 0
        displayMode = cases[(idx + 1) % cases.count]
        banner = Banner(title: displayMode.title, subtitle: "Display mode", time: 0, duration: 1.6, tint: color(0.7, 0.9, 1))
    }

    // MARK: Update

    func update(dt rawDt: Double, viewPoints: CGSize, pixelHeight: CGFloat) {
        let dt = min(rawDt, 0.1)
        self.viewPoints = viewPoints
        self.pixelHeight = Float(pixelHeight)
        time += dt
        fade = min(1, fade + Float(dt) * 1.6)

        if input.wasPressed(InputManager.K.m) { toggleMute() }
        if input.wasPressed(InputManager.K.g) { cycleDisplayMode() }
        if input.wasPressed(InputManager.K.f) { host?.toggleFullscreen() }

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

    private func hoverMenu() {
        if let m = input.mousePoint, m != lastMouse {
            lastMouse = m
            if let i = menuRects.firstIndex(where: { $0.contains(m) }), i != menuIndex {
                menuIndex = i
                audio.menuMove()
            }
        }
    }

    private func titleItems() -> [String] {
        [
            "LAUNCH",
            "DISPLAY  \(displayMode.title)",
            "STEER  \(input.invertSteer ? "REVERSED" : "NORMAL")",
            "SOUND  \(muted ? "OFF" : "ON")",
            "QUIT"
        ]
    }

    private func pauseItems() -> [String] {
        [
            "RESUME",
            "DISPLAY  \(displayMode.title)",
            "STEER  \(input.invertSteer ? "REVERSED" : "NORMAL")",
            "SOUND  \(muted ? "OFF" : "ON")",
            "ABANDON MISSION"
        ]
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
            cam.y = min(h - 140, max(260, base.y - 110 - 160 * (0.5 - 0.5 * cosf(t / 16 * .pi))))
        }
        hoverMenu()
        let m = input.menu()
        let items = titleItems()
        if m.up { menuIndex = (menuIndex + items.count - 1) % items.count; audio.menuMove() }
        if m.down { menuIndex = (menuIndex + 1) % items.count; audio.menuMove() }
        if m.confirm || ((m.left || m.right) && menuIndex >= 1 && menuIndex <= 3) {
            if input.mousePoint != nil && m.confirm && !menuRects.isEmpty,
               let mp = input.mousePoint, !menuRects.contains(where: { $0.contains(mp) }), input.lastDevice == .mouse {
                audio.menuSelect()
                startGame()
                return
            }
            audio.menuSelect()
            switch menuIndex {
            case 0: startGame()
            case 1: cycleDisplayMode()
            case 2: toggleSteer()
            case 3: toggleMute()
            default: host?.quitApp()
            }
        }
    }

    private func updatePaused(_ dt: Double) {
        audio.thrustLevel = 0
        audio.shieldOn = false
        audio.tractorOn = false
        audio.fuelFlowOn = false
        audio.alarmOn = false
        hoverMenu()
        let m = input.menu()
        let items = pauseItems()
        if m.pause || m.back { screen = .playing; return }
        if m.up { menuIndex = (menuIndex + items.count - 1) % items.count; audio.menuMove() }
        if m.down { menuIndex = (menuIndex + 1) % items.count; audio.menuMove() }
        if m.confirm || ((m.left || m.right) && menuIndex >= 1 && menuIndex <= 3) {
            audio.menuSelect()
            switch menuIndex {
            case 0: screen = .playing
            case 1: cycleDisplayMode()
            case 2: toggleSteer()
            case 3: toggleMute()
            default:
                if let g = game, scores.qualifies(g.score) { beginInitials() } else { returnToTitle() }
            }
        }
    }

    private func beginInitials() {
        screen = .initials
        initials = ["A", "A", "A"]
        initialsCursor = 0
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
        let m = input.menu()
        if m.pause {
            screen = .paused
            menuIndex = 0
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

    func debugSetScreen(_ s: Screen) { screen = s }
    func debugSetView(_ size: CGSize, pixelHeight: CGFloat) {
        viewPoints = size
        self.pixelHeight = Float(pixelHeight)
    }
    func debugAdvanceTitle(_ seconds: Double) {
        var t = 0.0
        while t < seconds { update(dt: 1.0 / 60, viewPoints: viewPoints, pixelHeight: CGFloat(pixelHeight)); t += 1.0 / 60 }
    }

    // MARK: Frame building

    func buildFrame(_ frame: FrameData) {
        frame.reset()
        let W = Float(viewPoints.width), H = Float(viewPoints.height)
        frame.hudXform = SIMD4(W / 2, H / 2, 2 / W, 2 / H)
        var hud = SpriteBatch(atlas: atlas)

        if displayMode != .modern {
            // Authentic 4:3 BBC Micro 320x256 framebuffer (rendered cleanly for BBC MICRO or through CRT filter for ARCADE CRT)
            if let g = game, screen != .title {
                bbcRenderer.render(game: g, paused: false)
                frame.retroPixels = bbcRenderer.pixels
                if screen == .paused {
                    drawMenuPanel(title: "PAUSED", items: pauseItems(), into: &hud, W: W, H: H)
                } else if screen == .initials {
                    drawInitials(into: &hud, W: W, H: H)
                }
            } else {
                let def = shownLevel?.def ?? LevelLibrary.all[0]
                let sp = def.spawnPoints[0]
                let camXUnits = sp.windowX + sin(titleLevelTime * 0.4) * 28.0
                let camYUnits = sp.windowY + (1.0 - cos(titleLevelTime * 0.25)) * 22.0
                bbcRenderer.renderTitlePreview(level: def, camXUnits: camXUnits, camYUnits: camYUnits)
                frame.retroPixels = bbcRenderer.pixels
                drawTitle(into: &hud, W: W, H: H)
            }
            frame.hud = hud.items
            let bloomAmt: Float = displayMode == .crt ? 0.22 : 0.0
            frame.composite.a = SIMD4(Float(displayMode.rawValue), bloomAmt, Float(time), fade)
            frame.composite.flash = effects.screenFlash
            return
        }

        // Modern HD locked to exact 4:3 (320x256) world geometry matching BBC Micro 1:1
        let aspect = Float(viewPoints.width / max(1, viewPoints.height))
        let fracW = min(Float(1.0), (4.0 / 3.0) / max(0.5, aspect))
        let viewH: Float = 256.0
        let viewW: Float = 320.0 / fracW
        var shakeOff = SIMD2<Float>(0, 0)
        if effects.shake > 0 {
            shakeOff = SIMD2(effects.r(-1, 1), effects.r(-1, 1)) * effects.shake * 0.45
        }
        let c = cam + shakeOff
        frame.worldXform = SIMD4(c.x, c.y, (2.0 * fracW) / 320.0, 2.0 / 256.0)

        if let level = shownLevel {
            frame.terrain = terrainUniforms(level: level, cam: c, viewW: viewW, viewH: viewH, fracW: fracW)
        }

        var world = SpriteBatch(atlas: atlas)
        if let g = game, screen != .title {
            drawModernWorld(g, camX: c.x, into: &world)
        }
        effects.draw(into: &world)
        effects.drawTexts(into: &world)

        switch screen {
        case .title: drawTitle(into: &hud, W: W, H: H)
        case .playing: if let g = game { drawModernHUD(g, into: &hud, W: W, H: H, fracW: fracW) }
        case .paused:
            if let g = game { drawModernHUD(g, into: &hud, W: W, H: H, fracW: fracW) }
            drawMenuPanel(title: "PAUSED", items: pauseItems(), into: &hud, W: W, H: H)
        case .initials: drawInitials(into: &hud, W: W, H: H)
        }

        frame.world = world.items
        frame.hud = hud.items
        frame.composite.a = SIMD4(Float(DisplayMode.modern.rawValue), 0.72, Float(time), fade)
        frame.composite.flash = effects.screenFlash
    }

    private func terrainUniforms(level: Level, cam c: SIMD2<Float>, viewW: Float, viewH: Float, fracW: Float) -> TerrainUniforms {
        let palIdx = game?.levelIndex ?? titleLevelIndex
        let pal = Palette.all[palIdx % Palette.all.count]
        var u = TerrainUniforms()
        u.cam = SIMD4(c.x, c.y, viewW, viewH)
        let dark = (game?.invisibleLandscape == true) && (game?.shieldKeyHeld == false)
        u.params = SIMD4(Float(time), dark ? 0.02 : 1.0, viewH / max(1, pixelHeight), Float(palIdx) * 7.3)
        u.level = SIMD4(Float(level.hdWidth), Float(level.hdHeight), Float(level.hdWidth) * 0.72, Float(level.hdHeight))
        u.rockA = pal.rockA; u.rockB = pal.rockB; u.rockC = pal.rockC; u.edge = pal.edge
        u.skyTop = pal.skyTop; u.skyBottom = pal.skyBottom
        u.cave = SIMD4(pal.cave.x, pal.cave.y, pal.cave.z, fracW)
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

        // Turrets (1:1 20x14 hitbox)
        for i in 0..<lvl.def.turrets.count {
            let tu = lvl.def.turrets[i]
            let tp = v2(lvl.toHD(Vec2(tu.x, tu.y)))
            let tx = wrapNear(tp.x + Float(BBCSprites.gunUpRight.width) * 0.5, ref: cx)
            let ty = tp.y + 1 - Float(BBCSprites.gunUpRight.height) * 0.5
            let baseRot: Float = (tu.direction == .downLeft || tu.direction == .downRight) ? .pi : 0
            let barrelAng: Float
            switch tu.direction {
            case .upRight: barrelAng = .pi * 0.25
            case .upLeft: barrelAng = .pi * 0.75
            case .downLeft: barrelAng = -.pi * 0.75
            case .downRight: barrelAng = -.pi * 0.25
            }
            if !g.destroyedTurrets.contains(i) {
                let dir = SIMD2(cosf(barrelAng), sinf(barrelAng))
                b.sprite("turretBarrel", x: tx + dir.x * 4.5, y: ty + dir.y * 4.5, w: 12, h: 3.6, rotation: barrelAng, color: shade)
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

    // MARK: HUD & Menus

    private func drawModernHUD(_ g: Game, into h: inout SpriteBatch, W: Float, H: Float, fracW: Float) {
        let s = max(0.65, min(1.6, H / 900))
        let pal = Palette.all[g.levelIndex % Palette.all.count]
        let barW = W * fracW
        let leftX = (W - barW) * 0.5
        let rightX = leftX + barW
        let top = H - 14 * s
        let label = color(0.62, 0.72, 0.85)
        let bright = color(0.95, 0.97, 1)

        // Compact top strip matching the BBC 16px status band height so it never occludes caverns
        h.rect(x: leftX, y: H - 52 * s, w: barW, h: 52 * s, color: RGBA(0, 0, 0, 0.5))
        h.segment("vignetteBar", from: SIMD2(leftX, H - 52 * s), to: SIMD2(rightX, H - 52 * s), thickness: 1.5 * s, color: glow(pal.edge, 0.65))

        // Fuel bar (left)
        let fuel = Float(g.fuel)
        let frac = min(1, fuel / Float(Game.initialFuel * 2))
        let low = fuel < 250
        let fuelCol = fuel > 500 ? color(0.3, 1, 0.6) : (low ? color(1, 0.2, 0.1) : color(1, 0.7, 0.15))
        let blink: Float = low ? (Int(time * 4) % 2 == 0 ? 1 : 0.35) : 1
        h.text("FUEL", x: leftX + 20 * s, y: top - 4 * s, size: 11 * s, style: .body, color: label, tracking: 2 * s)
        h.rect(x: leftX + 20 * s, y: top - 24 * s, w: 120 * s, h: 8 * s, color: color(0.15, 0.18, 0.22, 0.9))
        h.rect(x: leftX + 20 * s, y: top - 24 * s, w: 120 * s * frac, h: 8 * s, color: glow(fuelCol, 1.3 * blink))
        h.text("\(Int(fuel))", x: leftX + 148 * s, y: top - 25 * s, size: 13 * s, style: .mono, color: fuelCol * blink)

        // Lives (center)
        h.text("LIVES  \(g.lives)", x: W / 2, y: top - 4 * s, size: 11 * s, style: .body, align: .center, color: label, tracking: 2 * s)
        let shownLives = min(max(0, g.lives), 6)
        let spacing = 22 * s
        let startLX = W / 2 - Float(max(0, shownLives - 1)) * spacing * 0.5
        for i in 0..<shownLives {
            h.sprite("ship", x: startLX + Float(i) * spacing, y: top - 22 * s, w: 18 * s, h: 18 * s)
        }

        // Score (right)
        h.text("SCORE  ·  P\(g.levelNumber)", x: rightX - 20 * s, y: top - 4 * s, size: 11 * s, style: .body, align: .right, color: label, tracking: 2 * s)
        h.glowText(String(format: "%06d", g.score), x: rightX - 20 * s, y: top - 30 * s, size: 22 * s, style: .mono, align: .right,
                   color: bright, glowStrength: 0.25)

        if g.generator.planetCountdown >= 0 {
            let n = g.generator.planetCountdown
            let pulse: Float = 0.7 + 0.3 * sinf(Float(time) * 12)
            h.glowText("MELTDOWN", x: W / 2, y: H - 100 * s, size: 20 * s, style: .display, color: color(1, 0.3, 0.15) * pulse,
                       glowStrength: 0.6, tracking: 6 * s)
            h.glowText("\(n)", x: W / 2, y: H - 166 * s, size: 64 * s, style: .display, color: color(1, 0.85, 0.3), glowStrength: 0.8)
        }
        if let bn = banner { drawBanner(bn, into: &h, W: W, H: H, s: s) }
        if let txt = g.messageText, g.messageTimer > 0 {
            h.glowText(txt, x: W / 2, y: H / 2, size: 46 * s, style: .display, color: pal.edge, glowStrength: 0.7, tracking: 6 * s)
        }
        if g.phase == .gameOver {
            h.glowText("GAME OVER", x: W / 2, y: H / 2, size: 68 * s, style: .display, color: color(1, 0.35, 0.2), glowStrength: 0.8,
                       tracking: 10 * s)
            h.text("FINAL SCORE  \(g.score)", x: W / 2, y: H / 2 - 48 * s, size: 22 * s, style: .body, align: .center, color: bright,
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

    private func drawMenuPanel(title: String, items: [String], into h: inout SpriteBatch, W: Float, H: Float) {
        let s = max(0.65, min(1.6, H / 900))
        h.rect(x: 0, y: 0, w: W, h: H, color: RGBA(0, 0, 0, 0.55))
        h.glowText(title, x: W / 2, y: H * 0.64, size: 56 * s, style: .display, color: color(0.85, 0.95, 1), glowStrength: 0.5,
                   tracking: 10 * s)
        drawMenuItems(items, into: &h, W: W, topY: H * 0.52, s: s)
    }

    private func drawMenuItems(_ items: [String], into h: inout SpriteBatch, W: Float, topY: Float, s: Float) {
        menuRects = []
        for (i, item) in items.enumerated() {
            let y = topY - Float(i) * 42 * s
            let sel = i == menuIndex
            let tw = h.textWidth(item, size: 23 * s, style: .display, tracking: 3 * s)
            menuRects.append(CGRect(x: CGFloat(W / 2 - tw / 2 - 30 * s), y: CGFloat(y - 12 * s), width: CGFloat(tw + 60 * s),
                                    height: CGFloat(38 * s)))
            if sel {
                let pulse = 0.75 + 0.25 * sinf(Float(time) * 6)
                h.segment("vignetteBar", from: SIMD2(W / 2 - tw / 2 - 60 * s, y + 9 * s), to: SIMD2(W / 2 + tw / 2 + 60 * s, y + 9 * s),
                          thickness: 32 * s, color: glow(color(0.25, 0.7, 1), 0.35 * pulse))
                h.text("›", x: W / 2 - tw / 2 - 24 * s, y: y, size: 23 * s, style: .display, align: .center, color: color(0.5, 0.9, 1))
            }
            h.text(item, x: W / 2, y: y, size: 23 * s, style: .display, align: .center,
                   color: sel ? color(1, 1, 1) : color(0.55, 0.62, 0.72), tracking: 3 * s)
        }
    }

    private func drawTitle(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = max(0.65, min(1.6, H / 900))
        let t = Float(time)
        h.rect(x: 0, y: 0, w: W, h: H, color: RGBA(0, 0, 0, 0.35))

        let logoW = min(W * 0.62, 800 * s), logoH = logoW * 260 / 1100
        let ly = H * 0.75
        let retro = displayMode != .modern
        if !retro {
            h.sprite("dot", x: W / 2, y: ly, w: logoW * 1.4, h: logoH * 1.6, color: glow(color(0.2, 0.5, 1), 0.22))
        }
        h.sprite("logo", x: W / 2, y: ly, w: logoW, h: logoH)
        h.text("RECOVER  ·  TOW  ·  ESCAPE", x: W / 2, y: ly - logoH * 0.62, size: 17 * s, style: .body, align: .center,
               color: color(0.7, 0.82, 0.95), tracking: 6 * s)

        let shipX = W / 2 + sinf(t * 0.6) * logoW * 0.42
        let shipY = ly + logoH * 0.62 + sinf(t * 1.3) * 6 * s
        let swing = sinf(t * 1.9) * 0.5
        let rod = 58 * s
        let podP = SIMD2(shipX + sinf(swing) * rod, shipY - cosf(swing) * rod)
        h.segment(retro ? "white" : "beam", from: SIMD2(shipX, shipY), to: podP, thickness: retro ? 2 * s : 5 * s,
                  color: glow(color(0.4, 0.9, 1), retro ? 0.9 : 0.7))
        h.sprite(retro ? "retroShip" : "ship", x: shipX, y: shipY, w: 46 * s, h: 46 * s, rotation: sinf(t * 0.6 + 1.2) * 0.25)
        h.sprite(retro ? "retroPod" : "pod", x: podP.x, y: podP.y, w: 32 * s, h: 32 * s, rotation: swing)

        drawMenuItems(titleItems(), into: &h, W: W, topY: H * 0.46, s: s)

        let panel = Int(time / 9) % 3
        let py = H * 0.18
        if panel == 2 {
            h.text("TOP PILOTS", x: W / 2, y: py + 30 * s, size: 18 * s, style: .display, align: .center, color: color(1, 0.8, 0.35),
                   tracking: 5 * s)
            for (i, e) in scores.entries.prefix(4).enumerated() {
                let y = py - Float(i) * 24 * s
                let c = (lastPlacedRank == i) ? color(1, 0.9, 0.4) : color(0.8, 0.86, 0.95)
                h.text("\(i + 1).  \(e.initials)", x: W / 2 - 150 * s, y: y, size: 18 * s, style: .mono, color: c)
                h.text("\(e.score)", x: W / 2 + 90 * s, y: y, size: 18 * s, style: .mono, align: .right, color: c)
                h.text("P\(e.planet)", x: W / 2 + 150 * s, y: y, size: 18 * s, style: .mono, align: .right, color: c * 0.7)
            }
        } else if panel == 1 {
            let lines = [
                "Steal the pod from its pedestal and tow it out of orbit.",
                "Hold SHIELD near the pod to lock the tether, or over fuel cells to drain them.",
                "Shoot the power plant to stun the guns — overheat it and the planet blows.",
                "1-6 skip planet  ·  0 cycles Reverse Gravity / Invisible Landscape."
            ]
            h.text("BRIEFING", x: W / 2, y: py + 30 * s, size: 18 * s, style: .display, align: .center, color: color(0.4, 0.95, 1),
                   tracking: 5 * s)
            for (i, l) in lines.enumerated() {
                h.text(l, x: W / 2, y: py - Float(i) * 24 * s, size: 17 * s, style: .body, align: .center, color: color(0.8, 0.86, 0.95))
            }
        } else {
            drawControls(into: &h, W: W, y: py + 30 * s, s: s)
        }

        h.text("M  mute    G  display mode    F  full screen    Esc  pause", x: W / 2, y: 22 * s, size: 14 * s, style: .body,
               align: .center, color: color(0.45, 0.52, 0.62), tracking: 1 * s)
        h.text("v1.2", x: W - 20 * s, y: 22 * s, size: 13 * s, style: .mono, align: .right, color: color(0.35, 0.4, 0.5))
    }

    private func drawControls(into h: inout SpriteBatch, W: Float, y: Float, s: Float) {
        let dirNote = input.invertSteer ? " (Reversed)" : ""
        let rows: [(String, String)]
        let heading: String
        switch input.lastDevice {
        case .playstation:
            heading = "DUALSENSE"
            rows = [("Rotate", "Left stick L/R or D-pad\(dirNote)"), ("Thrust", "R2"), ("Fire", "✕ or R1"),
                    ("Shield / tractor", "L2, L1 or ○"), ("Pause", "Options")]
        case .xbox:
            heading = "XBOX CONTROLLER"
            rows = [("Rotate", "Left stick L/R or D-pad\(dirNote)"), ("Thrust", "RT"), ("Fire", "A or RB"),
                    ("Shield / tractor", "LT, LB or B"), ("Pause", "Menu")]
        case .gamepad:
            heading = "CONTROLLER"
            rows = [("Rotate", "Left stick L/R or D-pad\(dirNote)"), ("Thrust", "Right trigger"), ("Fire", "A or right bumper"),
                    ("Shield / tractor", "Left trigger or B"), ("Pause", "Menu")]
        default:
            heading = "KEYBOARD"
            rows = [("Rotate", "Z / X  or  ← / →  or  A / D\(dirNote)"), ("Thrust", "Shift  or  ↑ / W"),
                    ("Fire", "Return  or  J / Ctrl"), ("Shield / tractor", "Space  or  ↓ / S"), ("Pause", "Esc / P")]
        }
        h.text(heading, x: W / 2, y: y, size: 18 * s, style: .display, align: .center, color: color(0.4, 0.95, 1), tracking: 5 * s)
        for (i, r) in rows.enumerated() {
            let yy = y - 30 * s - Float(i) * 23 * s
            h.text(r.0.uppercased(), x: W / 2 - 16 * s, y: yy, size: 15 * s, style: .body, align: .right, color: color(0.55, 0.65, 0.78),
                   tracking: 1.5 * s)
            h.text(r.1, x: W / 2 + 16 * s, y: yy, size: 16 * s, style: .body, color: color(0.9, 0.94, 1))
        }
    }

    private func drawInitials(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = max(0.65, min(1.6, H / 900))
        h.rect(x: 0, y: 0, w: W, h: H, color: RGBA(0, 0, 0, 0.5))
        h.glowText("NEW HIGH SCORE", x: W / 2, y: H * 0.68, size: 52 * s, style: .display, color: color(1, 0.85, 0.35),
                   glowStrength: 0.6, tracking: 8 * s)
        h.text("\(game?.score ?? 0)", x: W / 2, y: H * 0.6, size: 34 * s, style: .mono, align: .center, color: color(1, 1, 1))
        for i in 0..<3 {
            let x = W / 2 + Float(i - 1) * 80 * s
            let sel = i == initialsCursor
            let pulse: Float = sel ? 0.7 + 0.3 * sinf(Float(time) * 8) : 0.4
            h.rect(x: x - 30 * s, y: H * 0.42 - 14 * s, w: 60 * s, h: 4 * s, color: glow(color(0.4, 0.9, 1), 1.5 * pulse))
            h.glowText(String(initials[i]), x: x, y: H * 0.42, size: 64 * s, style: .display, color: sel ? color(1, 1, 1) : color(0.7, 0.8, 0.9),
                       glowStrength: sel ? 0.5 : 0.1)
        }
        h.text("Type your initials, or use ↑ ↓ ← →.  Return to save.", x: W / 2, y: H * 0.3, size: 18 * s, style: .body,
               align: .center, color: color(0.7, 0.8, 0.9))
    }
}
