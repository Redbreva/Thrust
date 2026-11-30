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

/// Owns the game session, screens, camera, effects, audio and HUD, and builds each frame.
final class GameScene {
    enum Screen { case title, playing, paused, initials }

    let atlas: Atlas
    let renderer: Renderer
    let audio: AudioEngine
    let input: InputManager
    let effects = Effects()
    let scores = HighScoreStore()
    weak var host: GameSceneHost?

    private(set) var screen: Screen = .title
    var displayMode: DisplayMode = .modern
    private var game: Game?
    private var shownLevel: Level?
    private var titleLevelIndex = 0
    private var titleLevelTime = 0.0
    private var time = 0.0
    private var accumulator = 0.0
    private let fixedStep = 1.0 / 120.0

    // Camera (world units)
    private var cam = SIMD2<Float>(0, 0)
    private let viewWorldHeight: Float = 580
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
    private var lastGateBlink = 0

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
        // swiftlint:disable:next force_try
        let level = try! Level(LevelLibrary.all[titleLevelIndex])
        setShownLevel(level)
        cam = SIMD2(Float(level.worldWidth * 0.2), Float(level.worldHeight - 120))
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
        screen = .playing
        effects.reset()
        fade = 0
        audio.startSong(nil, loop: false)
        handle(g.drainEvents())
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

    func cycleDisplayMode() {
        displayMode = DisplayMode(rawValue: (displayMode.rawValue + 1) % DisplayMode.allCases.count) ?? .modern
        banner = Banner(title: displayMode.title, subtitle: "Display mode", time: 0, duration: 1.6, tint: color(0.7, 0.9, 1))
    }

    // MARK: Update

    func update(dt rawDt: Double, viewPoints: CGSize, pixelHeight: CGFloat) {
        let dt = min(rawDt, 0.1)
        self.viewPoints = viewPoints
        self.pixelHeight = Float(pixelHeight)
        time += dt
        fade = min(1, fade + Float(dt) * 1.6)

        // Global shortcuts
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
        input.updateFeedback(thrust: Float(game?.ship.thrust ?? 0),
                             fuelFraction: Float((game?.fuel ?? Game.startFuel) / Game.startFuel),
                             alarm: screen == .playing && (game?.reactor.map { $0.critical && !$0.destroyed } ?? false),
                             time: time, active: screen == .playing)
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
        ["LAUNCH", "DISPLAY  \(displayMode.title)", "SOUND  \(muted ? "OFF" : "ON")", "QUIT"]
    }

    private func updateTitle(_ dt: Double) {
        titleLevelTime += dt
        if titleLevelTime > 16 { showTitleLevel(titleLevelIndex + 1) }
        if let level = shownLevel {
            // Slow cinematic drift across the planet.
            let t = Float(titleLevelTime)
            let w = Float(level.worldWidth), h = Float(level.worldHeight)
            let halfW = viewWorldHeight * Float(viewPoints.width / max(1, viewPoints.height)) / 2
            let span = max(0, w - halfW * 2)
            cam.x = halfW + span * (0.5 - 0.5 * cosf(t / 16 * .pi))
            cam.y = h - 140 - 260 * (0.5 - 0.5 * cosf(t / 16 * .pi))
        }
        hoverMenu()
        let m = input.menu()
        let items = titleItems()
        if m.up { menuIndex = (menuIndex + items.count - 1) % items.count; audio.menuMove() }
        if m.down { menuIndex = (menuIndex + 1) % items.count; audio.menuMove() }
        if m.confirm || ((m.left || m.right) && menuIndex > 0 && menuIndex < 3) {
            if input.mousePoint != nil && m.confirm && !menuRects.isEmpty,
               let mp = input.mousePoint, !menuRects.contains(where: { $0.contains(mp) }), input.lastDevice == .mouse {
                // A click outside the menu launches.
                audio.menuSelect()
                startGame()
                return
            }
            audio.menuSelect()
            switch menuIndex {
            case 0: startGame()
            case 1: cycleDisplayMode()
            case 2: toggleMute()
            default: host?.quitApp()
            }
        }
    }

    private func pauseItems() -> [String] {
        ["RESUME", "DISPLAY  \(displayMode.title)", "SOUND  \(muted ? "OFF" : "ON")", "ABANDON MISSION"]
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
        if m.confirm {
            audio.menuSelect()
            switch menuIndex {
            case 0: screen = .playing
            case 1: cycleDisplayMode()
            case 2: toggleMute()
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
        let shipScreen = worldToScreen(v2(g.ship.position))
        let state = input.gameplay(shipScreen: shipScreen)
        accumulator += dt
        var steps = 0
        while accumulator >= fixedStep && steps < 12 {
            g.step(state, dt: fixedStep)
            accumulator -= fixedStep
            steps += 1
        }
        if steps == 12 { accumulator = 0 }
        handle(g.drainEvents())
        setShownLevel(g.level)

        // Continuous audio
        let playing = g.phase == .playing && g.ship.alive
        audio.thrustLevel = playing ? g.ship.thrust : 0
        audio.shieldOn = playing && g.ship.shield && g.tractor == nil
        audio.tractorOn = playing && g.tractor == .pod
        if case .fuel = g.tractor { audio.fuelFlowOn = playing } else { audio.fuelFlowOn = false }
        audio.alarmOn = (g.phase == .playing || g.phase == .dying) && (g.reactor.map { $0.critical && !$0.destroyed } ?? false)

        // Continuous effects
        let fdt = Float(dt)
        if g.ship.alive && g.ship.thrust > 0.01 && g.phase != .gameOver {
            let f = v2(g.ship.forward)
            effects.exhaust(at: v2(g.ship.enginePosition), dir: -f, shipVel: v2(g.ship.velocity), amount: Float(g.ship.thrust), dt: fdt)
        }
        if g.ship.alive, case .fuel(let i)? = g.tractor, i < g.fuelCells.count {
            effects.stream(from: v2(g.fuelCells[i].center + Vec2(0, 18)), to: v2(g.ship.position), tint: color(1, 0.75, 0.2), rate: 60, dt: fdt)
        }
        if g.ship.alive, g.tractor == .pod {
            effects.stream(from: v2(g.pod.position), to: v2(g.ship.position), tint: color(0.4, 0.95, 1), rate: 70, dt: fdt)
        }
        smokeClock += dt
        if smokeClock > 0.12 {
            smokeClock = 0
            if let r = g.reactor, !r.destroyed {
                let heat = Float(r.heatFraction)
                for s: Float in [-1, 1] where effects.r(0, 1) < 0.5 + heat {
                    effects.smokePuff(at: v2(r.base) + SIMD2(s * 35, 74), tint: color(0.7, 0.7, 0.72, 0.16 + heat * 0.2), rise: 26 + heat * 40)
                }
            } else if let r = g.reactor, r.destroyed {
                effects.smokePuff(at: v2(r.base) + SIMD2(effects.r(-40, 40), 16), tint: color(0.2, 0.18, 0.18, 0.4), rise: 40)
            }
            for t in g.turrets where !t.alive && effects.r(0, 1) < 0.25 {
                effects.smokePuff(at: v2(t.base + t.normal * 6), tint: color(0.25, 0.22, 0.22, 0.3), rise: 22)
            }
        }
        // Planet-destruction chain reaction
        pendingBlasts = pendingBlasts.filter { b in
            if b.t <= time {
                effects.explosion(at: b.p, size: b.s, tint: color(1, 0.6, 0.3), debris: 6, gravity: Float(g.gravity))
                audio.explosion(big: b.s > 1.2, pan: 0)
                return false
            }
            return true
        }

        // Camera
        let shipP = v2(g.ship.position), shipV = v2(g.ship.velocity)
        var target = shipP + shipV * 0.28
        if g.pod.attached { target = target * 0.7 + v2(g.pod.position) * 0.3 }
        if g.phase == .levelComplete { target = shipP }
        let k = min(1, Float(dt) * 4.5)
        cam += (target - cam) * k
        clampCamera(g.level)

        if g.phase == .gameOver {
            gameOverTime += dt
            if gameOverTime > 4.5 {
                gameOverTime = 0
                if scores.qualifies(g.score) { beginInitials() } else { returnToTitle() }
            }
        }
    }

    private func clampCamera(_ level: Level) {
        let halfH = viewWorldHeight / 2
        let halfW = halfH * Float(viewPoints.width / max(1, viewPoints.height))
        let w = Float(level.worldWidth), h = Float(level.worldHeight)
        if w > halfW * 2 { cam.x = min(max(cam.x, halfW), w - halfW) } else { cam.x = w / 2 }
        cam.y = min(max(cam.y, halfH), h + 300 - halfH)
    }

    private func snapCamera() {
        guard let g = game else { return }
        cam = v2(g.ship.position)
        clampCamera(g.level)
    }

    private func worldToScreen(_ p: SIMD2<Float>) -> CGPoint {
        let scale = Float(viewPoints.height) / viewWorldHeight
        let s = (p - cam) * scale
        return CGPoint(x: CGFloat(s.x) + viewPoints.width / 2, y: CGFloat(s.y) + viewPoints.height / 2)
    }

    // MARK: Events

    private func pan(_ p: Vec2) -> Double {
        Double(max(-0.8, min(0.8, (Float(p.x) - cam.x) / (viewWorldHeight * 0.9))))
    }

    private func handle(_ events: [GameEvent]) {
        guard let g = game else { return }
        let pal = Palette.all[g.level.def.palette % Palette.all.count]
        let grav = Float(g.gravity)
        for e in events {
            switch e {
            case let .shipFired(p, a):
                audio.shipFire()
                effects.muzzle(at: v2(p), angle: Float(a), tint: color(0.5, 0.9, 1))
                input.rumble(intensity: 0.25, sharpness: 0.9)
            case let .turretFired(p, a):
                audio.turretFire(pan: pan(p))
                effects.muzzle(at: v2(p), angle: Float(a), tint: color(1, 0.35, 0.15))
            case let .bulletHitRock(p, n, hostile):
                effects.sparks(at: v2(p), normal: v2(n), count: 7, tint: hostile ? color(1, 0.4, 0.15) : pal.edge, speed: 160)
                audio.hitRock(pan: pan(p))
            case let .shieldBlocked(p):
                effects.sparks(at: v2(p), normal: v2((p - g.ship.position).normalized), count: 12, tint: color(0.4, 0.9, 1), speed: 220)
                audio.shieldBlock()
                input.rumble(intensity: 0.5, sharpness: 0.8)
            case let .turretDestroyed(p, _):
                effects.explosion(at: v2(p), size: 0.75, tint: color(1, 0.5, 0.2), debris: 8, gravity: grav)
                audio.explosion(big: false, pan: pan(p))
                input.rumble(intensity: 0.6, sharpness: 0.5, duration: 0.15)
            case let .fuelCellDestroyed(p):
                effects.explosion(at: v2(p), size: 0.6, tint: color(1, 0.7, 0.2), debris: 5, gravity: grav)
                audio.explosion(big: false, pan: pan(p))
            case let .fuelCellEmptied(p):
                effects.sparks(at: v2(p), normal: SIMD2<Float>(0, 1), count: 14, tint: color(1, 0.8, 0.3), speed: 120)
                audio.fuelDone()
                banner = Banner(title: "FUEL CELL DRAINED", subtitle: "", time: 0, duration: 1.4, tint: color(1, 0.8, 0.3))
            case let .podAttached(p):
                audio.podAttached()
                effects.add(Particle(p: v2(p), v: .zero, life: 0.5, maxLife: 0.5, size0: 20, size1: 140,
                                     c0: glow(color(0.4, 0.95, 1), 2), c1: glow(color(0.4, 0.95, 1), 0), sprite: Effects.S.ring))
                input.rumble(intensity: 0.7, sharpness: 0.3, duration: 0.2)
                banner = Banner(title: "CORE SECURED", subtitle: "Climb out of orbit", time: 0, duration: 2.6, tint: color(0.4, 0.95, 1))
            case let .podLost(p):
                effects.explosion(at: v2(p), size: 1.0, tint: color(0.4, 0.95, 1), debris: 8, gravity: grav)
            case let .shipDestroyed(p, _):
                effects.explosion(at: v2(p), size: 1.3, tint: color(1, 0.6, 0.25), debris: 16, gravity: grav)
                effects.screenFlash = color(1, 0.6, 0.3) * 0.5
                audio.explosion(big: true, pan: pan(p))
                input.rumble(intensity: 1, sharpness: 0.3, duration: 0.6)
            case let .reactorHit(p, heat):
                effects.sparks(at: v2(p), normal: SIMD2<Float>(0, 1), count: 10, tint: color(1, 0.6 - Float(heat) * 0.4, 0.2), speed: 200)
                effects.flash(at: v2(p), color: color(1, 0.5, 0.2), intensity: 1.5, radius: 220, life: 0.25)
                audio.reactorHit()
                input.rumble(intensity: 0.4, sharpness: 0.6)
                if g.reactor?.critical == false {
                    banner = Banner(title: "REACTOR \(Int(heat * 100))%", subtitle: "Guns offline", time: 0, duration: 1.2,
                                    tint: color(1, 0.6, 0.2))
                }
            case .reactorCritical:
                banner = Banner(title: "REACTOR CRITICAL", subtitle: "Get out — now!", time: 0, duration: 3, tint: color(1, 0.25, 0.15))
                input.rumble(intensity: 0.9, sharpness: 0.2, duration: 0.5)
            case let .countdownTick(n):
                audio.tick(high: n <= 3)
            case let .planetDestroyed(p):
                let c = v2(p)
                effects.explosion(at: c, size: 2.2, tint: color(1, 0.6, 0.3), debris: 24, gravity: grav)
                effects.screenFlash = RGBA(2.5, 2.2, 1.8, 0)
                effects.shake = 22
                audio.explosion(big: true)
                input.rumble(intensity: 1, sharpness: 0.1, duration: 1.2)
                for k in 0..<10 {
                    let off = SIMD2(effects.r(-400, 400), effects.r(-260, 260))
                    pendingBlasts.append((time + Double(k) * 0.16 + 0.1, c * 0.5 + (cam + off) * 0.5, effects.r(0.8, 1.6)))
                }
            case let .switchHit(p):
                effects.sparks(at: v2(p), normal: SIMD2<Float>(0, 1), count: 8, tint: color(0.4, 1, 0.5), speed: 140)
                audio.switchHit()
            case .gatesOpened:
                audio.gateHum(closing: false)
                banner = Banner(title: "GATE OPEN", subtitle: "", time: 0, duration: 1.4, tint: color(0.4, 1, 0.5))
            case .gatesClosing:
                audio.gateHum(closing: true)
            case .gatesClosed:
                audio.gateHum(closing: true)
            case .escapeBlocked:
                audio.escapeBlocked()
                banner = Banner(title: "CORE NOT RECOVERED", subtitle: "Tow the core out — or melt the reactor down", time: 0,
                                duration: 2.4, tint: color(1, 0.7, 0.2))
            case let .levelComplete(s):
                audio.startSong(Song.planetClear, loop: false)
                audio.alarmOn = false
                if s.planetDestroyed {
                    effects.screenFlash = RGBA(1.5, 1.3, 1.0, 0)
                }
            case .levelStarted(let n):
                setShownLevel(g.level)
                effects.reset()
                pendingBlasts.removeAll()
                snapCamera()
                banner = Banner(title: "PLANET \(n)  ·  \(g.level.def.name)", subtitle: g.level.def.tagline, time: 0, duration: 3.6,
                                tint: pal.edge)
                fade = 0
            case .respawned:
                snapCamera()
                fade = 0.3
                banner = Banner(title: "READY", subtitle: "", time: 0, duration: 1.2, tint: color(0.8, 0.95, 1))
            case .extraLife:
                audio.extraLife()
                banner = Banner(title: "EXTRA SHIP", subtitle: "", time: 0, duration: 2, tint: color(0.5, 1, 0.6))
            case .gameOver:
                audio.startSong(Song.gameOver, loop: false)
                gameOverTime = 0
            case let .scored(p, pts):
                effects.score(pts, at: v2(p) + SIMD2(0, 20))
            }
        }
    }

    // MARK: Screenshot harness hooks

    var currentGame: Game? { game }

    func debugPump(input: InputState, seconds: Double) {
        guard let g = game else { return }
        var t = 0.0
        while t < seconds {
            g.step(input, dt: fixedStep)
            handle(g.drainEvents())
            let fdt = Float(fixedStep)
            if g.ship.alive && g.ship.thrust > 0.01 {
                effects.exhaust(at: v2(g.ship.enginePosition), dir: -v2(g.ship.forward), shipVel: v2(g.ship.velocity),
                                amount: Float(g.ship.thrust), dt: fdt)
            }
            effects.update(dt: fdt)
            time += fixedStep
            t += fixedStep
        }
        let shipP = v2(g.ship.position)
        cam = g.pod.attached ? shipP * 0.7 + v2(g.pod.position) * 0.3 : shipP
        clampCamera(g.level)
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
    func debugExplosion(at p: Vec2) {
        effects.explosion(at: v2(p), size: 1.2, tint: color(1, 0.6, 0.25), debris: 14, gravity: 50)
        for _ in 0..<12 { effects.update(dt: 1.0 / 60) }
    }

    // MARK: Frame building

    func buildFrame(_ frame: FrameData) {
        frame.reset()
        let aspect = Float(viewPoints.width / max(1, viewPoints.height))
        let viewH = viewWorldHeight, viewW = viewH * aspect
        var shakeOff = SIMD2<Float>(0, 0)
        if effects.shake > 0 {
            shakeOff = SIMD2(effects.r(-1, 1), effects.r(-1, 1)) * effects.shake
        }
        let c = cam + shakeOff
        frame.worldXform = SIMD4(c.x, c.y, 2 / viewW, 2 / viewH)
        let W = Float(viewPoints.width), H = Float(viewPoints.height)
        frame.hudXform = SIMD4(W / 2, H / 2, 2 / W, 2 / H)

        if let level = shownLevel {
            frame.terrain = terrainUniforms(level: level, cam: c, viewW: viewW, viewH: viewH)
        }

        var world = SpriteBatch(atlas: atlas)
        var hud = SpriteBatch(atlas: atlas)
        if let g = game, screen != .title {
            drawWorld(g, into: &world)
        }
        effects.draw(into: &world)
        effects.drawTexts(into: &world)

        switch screen {
        case .title: drawTitle(into: &hud, W: W, H: H)
        case .playing: if let g = game { drawHUD(g, into: &hud, W: W, H: H) }
        case .paused:
            if let g = game { drawHUD(g, into: &hud, W: W, H: H) }
            drawMenuPanel(title: "PAUSED", items: pauseItems(), into: &hud, W: W, H: H)
        case .initials: drawInitials(into: &hud, W: W, H: H)
        }
        if input.lastDevice == .mouse, let m = input.mousePoint, screen == .playing {
            hud.sprite("reticle", x: Float(m.x), y: Float(m.y), w: 26, h: 26, color: glow(color(0.6, 0.95, 1), 1.2))
        } else if input.lastDevice == .mouse, let m = input.mousePoint {
            hud.sprite("reticle", x: Float(m.x), y: Float(m.y), w: 20, h: 20, color: glow(color(1, 1, 1), 0.9))
        }

        frame.world = world.items
        frame.hud = hud.items
        frame.composite.a = SIMD4(Float(displayMode.rawValue), displayMode == .crt ? 1.0 : 0.85, Float(time), fade)
        frame.composite.flash = effects.screenFlash
    }

    private func terrainUniforms(level: Level, cam c: SIMD2<Float>, viewW: Float, viewH: Float) -> TerrainUniforms {
        let pal = Palette.all[level.def.palette % Palette.all.count]
        var u = TerrainUniforms()
        u.cam = SIMD4(c.x, c.y, viewW, viewH)
        let dark = level.def.dark
        u.params = SIMD4(Float(time), dark ? 0.035 : 1.0, viewH / max(1, pixelHeight), Float(level.def.palette) * 7.3)
        u.level = SIMD4(Float(level.worldWidth), Float(level.worldHeight), Float(level.worldWidth) * 0.72, Float(level.worldHeight))
        u.rockA = pal.rockA; u.rockB = pal.rockB; u.rockC = pal.rockC; u.edge = pal.edge
        u.skyTop = pal.skyTop; u.skyBottom = pal.skyBottom; u.cave = pal.cave
        u.planet = SIMD4(pal.planet.x, pal.planet.y, pal.planet.z, pal.ringTilt)

        // Lights: ship engine and lamp first (they cast shadows), then the strongest of the rest.
        typealias L = (SIMD4<Float>, SIMD4<Float>)
        func light(_ p: Vec2, _ radius: Float, _ k: Float, _ col: RGBA) -> L {
            let q = v2(p)
            return (SIMD4<Float>(q.x, q.y, radius, k), col)
        }
        var lights: [L] = []
        var others: [L] = []
        if let g = game, screen != .title {
            let s = g.ship
            if s.alive {
                if s.thrust > 0.01 {
                    lights.append(light(s.enginePosition - s.forward * 10, 300, Float(s.thrust) * 1.8, color(1.0, 0.6, 0.3)))
                }
                let lampR: Float = dark ? 460 : 230
                let lampK: Float = dark ? 2.4 : 0.35
                lights.append(light(s.position + s.forward * 30, lampR, lampK, color(0.75, 0.88, 1.0)))
                if s.shield {
                    lights.append(light(s.position, 180, 0.8, color(0.4, 0.9, 1)))
                }
            }
            if g.pod.alive {
                let k: Float = dark ? 1.1 : 0.6
                others.append(light(g.pod.position, 170, k, color(0.35, 0.95, 1)))
            }
            if let r = g.reactor, !r.destroyed {
                let heat = Float(r.heatFraction)
                let pulse: Float = 0.85 + 0.15 * sinf(Float(time) * (2 + heat * 10))
                let k: Float = (0.9 + heat * 1.6 + Float(r.hitFlash) * 6) * pulse
                let tint = lerp(color(0.4, 0.85, 1), color(1, 0.35, 0.1), heat)
                others.append(light(r.center + Vec2(0, 20), 320 + heat * 120, k, tint))
            }
            for t in g.turrets where t.alive && t.flash > 0 {
                others.append(light(t.pivot, 160, Float(t.flash) * 12, color(1, 0.4, 0.15)))
            }
            if g.gateOpenAmount < 0.99 {
                for gc in g.level.gates {
                    let k = Float(1 - g.gateOpenAmount) * 0.7
                    others.append(light((gc.minCorner + gc.maxCorner) * 0.5, 200, k, color(0.4, 0.8, 1)))
                }
            }
        }
        for l in effects.lights {
            let k = l.life / l.maxLife
            others.append((SIMD4<Float>(l.p.x, l.p.y, l.radius, l.intensity * k * k), l.color))
        }
        others.sort { a, b in
            let da = simd_distance(SIMD2(a.0.x, a.0.y), c), db = simd_distance(SIMD2(b.0.x, b.0.y), c)
            return a.0.w / (1 + da / 400) > b.0.w / (1 + db / 400)
        }
        lights.append(contentsOf: others)
        for (i, l) in lights.prefix(6).enumerated() { u.setLight(i, pos: l.0, col: l.1) }
        return u
    }

    // MARK: World drawing

    private func drawWorld(_ g: Game, into b: inout SpriteBatch) {
        let t = Float(time)
        let pal = Palette.all[g.level.def.palette % Palette.all.count]
        let dark = g.level.def.dark
        let objectShade: RGBA = dark ? color(0.32, 0.34, 0.4) : RGBA(1, 1, 1, 1)

        // Gates: runs of force-field cells with emitters at each end
        let gatesByRow = Dictionary(grouping: g.level.gates, by: { $0.cellY })
        for (_, cells) in gatesByRow {
            let xs = cells.map(\.cellX).sorted()
            guard let first = xs.first, let last = xs.last, let row = cells.first else { continue }
            let y = Float((row.minCorner.y + row.maxCorner.y) * 0.5)
            let x0 = Float(first) * 64, x1 = Float(last + 1) * 64
            b.sprite("emitter", x: x0 - 2, y: y, w: 26, h: 26, rotation: .pi / 2, color: objectShade)
            b.sprite("emitter", x: x1 + 2, y: y, w: 26, h: 26, rotation: -.pi / 2, color: objectShade)
            let closed = Float(1 - g.gateOpenAmount)
            if closed > 0.01 {
                var blink: Float = 1
                if g.gateTimer > 0 && g.gateTimer < 2.5 { blink = Int(time * 8) % 2 == 0 ? 1 : 0.4 }
                for k in 0..<3 {
                    let off = Float(k - 1) * 7 + sinf(t * 9 + Float(k) * 2) * 1.5
                    let flick = 0.75 + 0.25 * sinf(t * 31 + Float(k) * 5)
                    b.segment("beam", from: SIMD2(x0, y + off), to: SIMD2(x1, y + off), thickness: 10,
                              color: glow(color(0.45, 0.85, 1), 1.6 * closed * flick * blink))
                }
                b.segment("beam", from: SIMD2(x0, y), to: SIMD2(x1, y), thickness: 46, color: glow(color(0.3, 0.6, 1), 0.35 * closed * blink))
            }
        }

        // Cradle
        b.sprite("cradle", x: Float(g.pod.cradle.x), y: Float(g.pod.cradle.y) + 10, w: 40, h: 20, color: objectShade)

        // Fuel cells
        for cell in g.fuelCells where cell.alive {
            let p = v2(cell.base)
            b.sprite("fuel", x: p.x, y: p.y + 23, w: 34, h: 46.75, color: objectShade)
            let frac = Float(cell.amount / Game.fuelCellAmount)
            let gh = 17.0 * frac
            let pulse: Float = cell.draining ? 1.6 + 0.6 * sinf(t * 20) : 1.0
            b.rect(x: p.x - 2.2, y: p.y + 15.5, w: 4.4, h: gh, color: glow(color(1, 0.72, 0.15), 1.8 * pulse))
            b.sprite("dot", x: p.x, y: p.y + 15.5 + gh, w: 16, h: 16, color: glow(color(1, 0.7, 0.2), 0.5 * pulse))
        }

        // Reactor
        if let r = g.reactor {
            let p = v2(r.base)
            if r.destroyed {
                b.sprite("reactorRuin", x: p.x, y: p.y + 41.25, w: 110, h: 82.5, color: objectShade)
            } else {
                let heat = Float(r.heatFraction)
                b.sprite("reactor", x: p.x, y: p.y + 41.25, w: 110, h: 82.5, color: objectShade)
                let pulse = 0.75 + 0.25 * sinf(t * (2 + heat * 12))
                let tint = lerp(color(0.35, 0.85, 1), color(1, 0.3, 0.08), heat)
                let k = (1.4 + heat * 2.2 + Float(r.hitFlash) * 10) * pulse
                b.sprite("reactorGlow", x: p.x, y: p.y + 41.25, w: 110, h: 82.5, color: glow(tint, k))
                b.sprite("dot", x: p.x, y: p.y + 48, w: 90 + heat * 60, h: 90 + heat * 60, color: glow(tint, 0.35 * pulse))
                // Stack beacons
                let beacon: Float = Int(time * 1.5) % 2 == 0 ? 2.5 : 0.3
                for s: Float in [-1, 1] {
                    b.sprite("dot", x: p.x + s * 35.2, y: p.y + 75.9, w: 10, h: 10, color: glow(color(1, 0.15, 0.1), beacon))
                }
            }
        }

        // Gun emplacements
        for tur in g.turrets {
            let base = v2(tur.base)
            let n = v2(tur.normal)
            let rot = atan2f(n.y, n.x) - .pi / 2
            if tur.alive {
                let pivot = v2(tur.pivot)
                let a = Float(tur.barrelAngle)
                let dir = SIMD2(cosf(a), sinf(a))
                b.sprite("turretBarrel", x: pivot.x + dir.x * 9, y: pivot.y + dir.y * 9, w: 26, h: 7.8, rotation: a, color: objectShade)
                let center = base + n * 11
                b.sprite("turretBase", x: center.x, y: center.y, w: 36, h: 21.6, rotation: rot, color: objectShade)
                let offline = (g.reactor?.powerDip ?? 0) > 0 || (g.reactor?.critical ?? false)
                let eye: Float = offline ? 0.25 + 0.25 * sinf(t * 25) : 1.6 + Float(tur.flash) * 10
                b.sprite("turretEye", x: center.x, y: center.y, w: 36, h: 21.6, rotation: rot, color: glow(color(1, 0.15, 0.08), eye))
            } else {
                let center = base + n * 11
                b.sprite("turretWreck", x: center.x, y: center.y, w: 36, h: 21.6, rotation: rot, color: objectShade)
            }
        }

        // Switches
        for sw in g.switches {
            let n = v2(sw.normal)
            let p = v2(sw.base) + n * 11
            let rot = atan2f(n.y, n.x) - .pi / 2
            b.sprite("switchBase", x: p.x, y: p.y, w: 22, h: 22, rotation: rot, color: objectShade)
            let open = g.gateTimer > 0
            let lens = open ? color(0.3, 1, 0.45) : color(1, 0.2, 0.15)
            let k = 1.5 + Float(sw.flash) * 8 + 0.5 * sinf(t * 4)
            b.sprite("switchLens", x: p.x, y: p.y, w: 22, h: 22, rotation: rot, color: glow(lens, k))
        }

        // Tether
        if g.pod.attached && g.pod.alive {
            let a = v2(g.ship.position - g.ship.forward * 4), pp = v2(g.pod.position) + SIMD2(0, 0)
            let d = pp - a
            let len = simd_length(d)
            let n = max(2, Int(len / 7))
            let ang = atan2f(d.y, d.x)
            for i in 0..<n {
                let q = a + d * ((Float(i) + 0.5) / Float(n))
                b.sprite("chain", x: q.x, y: q.y, w: len / Float(n) + 1, h: len / Float(n) + 1, rotation: ang)
            }
            b.segment("beam", from: a, to: pp, thickness: 8, color: glow(color(0.4, 0.9, 1), 0.5 + 0.2 * sinf(t * 12)))
        }

        // Core
        if g.pod.alive {
            let p = v2(g.pod.position)
            var rot: Float = 0
            if g.pod.attached {
                let d = v2(g.ship.position - g.pod.position)
                rot = atan2f(d.y, d.x) - .pi / 2
            }
            b.sprite("pod", x: p.x, y: p.y, w: 30, h: 30, rotation: rot, color: objectShade)
            let pulse = 0.8 + 0.2 * sinf(t * 3)
            b.sprite("podCore", x: p.x, y: p.y, w: 30, h: 30, rotation: rot, color: glow(color(0.35, 0.95, 1), 1.6 * pulse))
            b.sprite("dot", x: p.x, y: p.y, w: 60, h: 60, color: glow(color(0.3, 0.9, 1), 0.18 * pulse))
        }

        // Tractor beam
        if g.ship.alive, let tr = g.tractor {
            let from = v2(g.ship.position)
            let to: SIMD2<Float>
            let tint: RGBA
            switch tr {
            case .pod: to = v2(g.pod.position); tint = color(0.4, 0.95, 1)
            case .fuel(let i): to = v2(g.fuelCells[i].center + Vec2(0, 18)); tint = color(1, 0.8, 0.25)
            }
            for k in 0..<3 {
                let wob = SIMD2(sinf(t * 17 + Float(k) * 2) * 3, cosf(t * 13 + Float(k)) * 3)
                b.segment("beam", from: from, to: to + wob, thickness: 8 + Float(k) * 6, color: glow(tint, 0.9 - Float(k) * 0.25))
            }
        }

        // Ship
        if g.ship.alive {
            let s = g.ship
            let p = v2(s.position)
            let rot = Float(s.angle) - .pi / 2
            b.sprite("ship", x: p.x, y: p.y, w: 30, h: 30, rotation: rot, color: dark ? color(0.6, 0.62, 0.68) : RGBA(1, 1, 1, 1))
            let thrust = Float(s.thrust)
            // Canopy and engine throats
            b.sprite("shipLights", x: p.x, y: p.y, w: 30, h: 30, rotation: rot,
                     color: glow(lerp(color(0.4, 0.85, 1), color(1, 0.55, 0.2), min(1, thrust * 1.5)), 0.9 + thrust * 2.5))
            // Engine flame
            if thrust > 0.01 {
                let f = v2(s.forward)
                let e = v2(s.enginePosition)
                let flick = 0.85 + 0.15 * sinf(t * 60)
                let len = (14 + 18 * thrust) * flick
                b.segment("bolt", from: e, to: e - f * len, thickness: 9 * thrust + 3, color: glow(color(0.75, 0.9, 1), 2.6 * thrust))
                b.segment("bolt", from: e, to: e - f * len * 0.55, thickness: 5, color: glow(color(1, 1, 1), 2.5 * thrust))
            }
            // Navigation lights
            let side = v2(s.forward.perp)
            let back = v2(s.forward) * -9
            let blink = Int(time * 1.6 + 0.3) % 2 == 0
            let left = p + back + side * 11.8, right = p + back - side * 11.8
            b.sprite("dot", x: left.x, y: left.y, w: blink ? 9 : 5, h: blink ? 9 : 5, color: glow(color(1, 0.15, 0.1), blink ? 3 : 0.8))
            b.sprite("dot", x: right.x, y: right.y, w: blink ? 9 : 5, h: blink ? 9 : 5, color: glow(color(0.2, 1, 0.3), blink ? 3 : 0.8))
            if s.shield {
                let pulse = 0.8 + 0.2 * sinf(t * 18)
                b.sprite("shield", x: p.x, y: p.y, w: 46, h: 46, rotation: t * 0.7, color: glow(color(0.35, 0.85, 1), 0.9 * pulse))
            }
        }

        // Bullets
        for bl in g.bullets {
            let p = v2(bl.position), v = simd_normalize(v2(bl.velocity) + SIMD2(0.0001, 0))
            if bl.hostile {
                b.segment("bolt", from: p - v * 7, to: p + v * 5, thickness: 6, color: glow(color(1, 0.35, 0.12), 3))
                b.sprite("dot", x: p.x, y: p.y, w: 18, h: 18, color: glow(color(1, 0.3, 0.1), 0.6))
            } else {
                b.segment("bolt", from: p - v * 10, to: p + v * 4, thickness: 5, color: glow(color(0.6, 0.95, 1), 3.2))
                b.sprite("dot", x: p.x, y: p.y, w: 14, h: 14, color: glow(color(0.5, 0.9, 1), 0.6))
            }
        }
        _ = pal
    }

    // MARK: HUD

    private func drawHUD(_ g: Game, into h: inout SpriteBatch, W: Float, H: Float) {
        let s = max(0.65, min(1.6, H / 900))
        let pal = Palette.all[g.level.def.palette % Palette.all.count]
        let top = H - 22 * s
        let label = color(0.62, 0.72, 0.85)
        let bright = color(0.95, 0.97, 1)

        // Top bar backdrop
        h.rect(x: 0, y: H - 64 * s, w: W, h: 64 * s, color: RGBA(0, 0, 0, 0.35))
        h.segment("vignetteBar", from: SIMD2(0, H - 64 * s), to: SIMD2(W, H - 64 * s), thickness: 1.5 * s, color: glow(pal.edge, 0.6))

        // Score
        h.text("SCORE", x: 28 * s, y: top - 8 * s, size: 13 * s, style: .body, color: label, tracking: 2 * s)
        h.glowText(String(format: "%07d", g.score), x: 28 * s, y: top - 40 * s, size: 30 * s, style: .mono, align: .left,
                   color: bright, glowStrength: 0.25)

        // Planet
        h.text("PLANET \(g.levelNumber)", x: W / 2, y: top - 8 * s, size: 13 * s, style: .body, align: .center, color: label, tracking: 2 * s)
        h.glowText(g.level.def.name, x: W / 2, y: top - 38 * s, size: 26 * s, style: .display, align: .center, color: pal.edge,
                   glowStrength: 0.35, tracking: 3 * s)

        // Lives
        h.text("SHIPS", x: W - 28 * s, y: top - 8 * s, size: 13 * s, style: .body, align: .right, color: label, tracking: 2 * s)
        for i in 0..<min(g.lives, 8) {
            h.sprite("ship", x: W - 40 * s - Float(i) * 30 * s, y: top - 30 * s, w: 30 * s, h: 30 * s)
        }

        // Fuel gauge
        let fuel = Float(g.fuel)
        let frac = min(1, fuel / Float(Game.maxFuel))
        let gw = 340 * s, gh = 12 * s
        let gx = W / 2 - gw / 2, gy = 34 * s
        let low = fuel < 250
        let fuelCol = fuel > 500 ? color(0.3, 1, 0.6) : (low ? color(1, 0.2, 0.1) : color(1, 0.7, 0.15))
        let blink: Float = low ? (Int(time * 4) % 2 == 0 ? 1 : 0.35) : 1
        h.rect(x: gx - 3 * s, y: gy - 3 * s, w: gw + 6 * s, h: gh + 6 * s, color: RGBA(0, 0, 0, 0.55))
        h.rect(x: gx, y: gy, w: gw, h: gh, color: color(0.15, 0.18, 0.22, 0.9))
        h.rect(x: gx, y: gy, w: gw * frac, h: gh, color: glow(fuelCol, 1.4 * blink))
        for k in 1..<10 { h.rect(x: gx + gw * Float(k) / 10 - 0.5 * s, y: gy, w: 1 * s, h: gh, color: RGBA(0, 0, 0, 0.5)) }
        h.text("FUEL", x: gx - 12 * s, y: gy + 1 * s, size: 14 * s, style: .body, align: .right, color: label, tracking: 2 * s)
        h.text(String(format: "%4d", Int(fuel)), x: gx + gw + 12 * s, y: gy + 1 * s, size: 15 * s, style: .mono, color: fuelCol * blink)
        if low && g.phase == .playing {
            h.glowText("LOW FUEL — DRAIN A FUEL CELL WITH THE TRACTOR", x: W / 2, y: gy + 26 * s, size: 14 * s, style: .body,
                       color: fuelCol * blink, glowStrength: 0.2)
        }

        // Reactor countdown
        if let r = g.reactor, r.critical, !r.destroyed {
            let n = max(0, Int(ceil(r.countdown)))
            let pulse: Float = 0.7 + 0.3 * sinf(Float(time) * 12)
            h.glowText("MELTDOWN", x: W / 2, y: H - 120 * s, size: 22 * s, style: .display, color: color(1, 0.3, 0.15) * pulse,
                       glowStrength: 0.6, tracking: 6 * s)
            h.glowText("\(n)", x: W / 2, y: H - 196 * s, size: 72 * s, style: .display, color: color(1, 0.85, 0.3), glowStrength: 0.8)
        } else if g.gateTimer > 0 {
            h.glowText(String(format: "GATE  %.0f", ceil(g.gateTimer)), x: W / 2, y: H - 104 * s, size: 18 * s, style: .display,
                       color: color(0.4, 1, 0.55), glowStrength: 0.4, tracking: 3 * s)
        }

        // Banner
        if let bn = banner, g.phase != .levelComplete {
            drawBanner(bn, into: &h, W: W, H: H, s: s)
        }

        // Planet summary
        if g.phase == .levelComplete, let sm = g.summary {
            let a = Float(min(1, g.phaseTime * 2))
            h.rect(x: 0, y: H / 2 - 120 * s, w: W, h: 240 * s, color: RGBA(0, 0, 0, 0.55 * a))
            h.glowText(sm.planetDestroyed ? "PLANET DESTROYED" : "PLANET CLEARED", x: W / 2, y: H / 2 + 60 * s, size: 42 * s,
                       style: .display, color: pal.edge * a, glowStrength: 0.6, tracking: 6 * s)
            var y = H / 2 + 10 * s
            func row(_ l: String, _ v: String) {
                h.text(l, x: W / 2 - 20 * s, y: y, size: 20 * s, style: .body, align: .right, color: label * a, tracking: 1.5 * s)
                h.text(v, x: W / 2 + 20 * s, y: y, size: 20 * s, style: .mono, color: bright * a)
                y -= 32 * s
            }
            row("CORE", sm.coreRecovered ? "+\(sm.coreBonus)" : "LOST")
            row("REACTOR", sm.planetDestroyed ? "+\(sm.reactorBonus)" : "INTACT")
            row("GUNS", "\(sm.gunsDestroyed) / \(sm.gunsTotal)")
        }

        if g.phase == .gameOver {
            let a = Float(min(1, g.phaseTime))
            h.glowText("GAME OVER", x: W / 2, y: H / 2, size: 72 * s, style: .display, color: color(1, 0.35, 0.2) * a, glowStrength: 0.8,
                       tracking: 10 * s)
            h.text("FINAL SCORE  \(g.score)", x: W / 2, y: H / 2 - 50 * s, size: 22 * s, style: .body, align: .center, color: bright * a,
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

    // MARK: Menus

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
            let y = topY - Float(i) * 44 * s
            let sel = i == menuIndex
            let tw = h.textWidth(item, size: 24 * s, style: .display, tracking: 3 * s)
            let pts = CGFloat(1)
            menuRects.append(CGRect(x: CGFloat(W / 2 - tw / 2 - 30 * s) * pts, y: CGFloat(y - 12 * s), width: CGFloat(tw + 60 * s),
                                    height: CGFloat(40 * s)))
            if sel {
                let pulse = 0.75 + 0.25 * sinf(Float(time) * 6)
                h.segment("vignetteBar", from: SIMD2(W / 2 - tw / 2 - 60 * s, y + 9 * s), to: SIMD2(W / 2 + tw / 2 + 60 * s, y + 9 * s),
                          thickness: 34 * s, color: glow(color(0.25, 0.7, 1), 0.35 * pulse))
                h.text("›", x: W / 2 - tw / 2 - 24 * s, y: y, size: 24 * s, style: .display, align: .center, color: color(0.5, 0.9, 1))
            }
            h.text(item, x: W / 2, y: y, size: 24 * s, style: .display, align: .center,
                   color: sel ? color(1, 1, 1) : color(0.55, 0.62, 0.72), tracking: 3 * s)
        }
    }

    private func drawTitle(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = max(0.65, min(1.6, H / 900))
        let t = Float(time)
        // Darken for legibility
        h.rect(x: 0, y: 0, w: W, h: H, color: RGBA(0, 0, 0, 0.28))

        // Logo with a ship towing a core beneath it
        let logoW = min(W * 0.62, 820 * s), logoH = logoW * 260 / 1100
        let ly = H * 0.74
        h.sprite("dot", x: W / 2, y: ly, w: logoW * 1.4, h: logoH * 1.6, color: glow(color(0.2, 0.5, 1), 0.22))
        h.sprite("logo", x: W / 2, y: ly, w: logoW, h: logoH)
        h.text("RECOVER  ·  TOW  ·  ESCAPE", x: W / 2, y: ly - logoH * 0.62, size: 18 * s, style: .body, align: .center,
               color: color(0.7, 0.82, 0.95), tracking: 6 * s)

        // Pendulum demo
        let shipX = W / 2 + sinf(t * 0.6) * logoW * 0.42
        let shipY = ly + logoH * 0.62 + sinf(t * 1.3) * 6 * s
        let swing = sinf(t * 1.9) * 0.5
        let rod = 62 * s
        let podP = SIMD2(shipX + sinf(swing) * rod, shipY - cosf(swing) * rod)
        h.segment("beam", from: SIMD2(shipX, shipY), to: podP, thickness: 5 * s, color: glow(color(0.4, 0.9, 1), 0.7))
        h.sprite("ship", x: shipX, y: shipY, w: 48 * s, h: 48 * s, rotation: sinf(t * 0.6 + 1.2) * 0.25)
        h.sprite("shipLights", x: shipX, y: shipY, w: 48 * s, h: 48 * s, rotation: sinf(t * 0.6 + 1.2) * 0.25,
                 color: glow(color(0.4, 0.85, 1), 1.2))
        h.sprite("pod", x: podP.x, y: podP.y, w: 34 * s, h: 34 * s, rotation: swing)
        h.sprite("podCore", x: podP.x, y: podP.y, w: 34 * s, h: 34 * s, rotation: swing, color: glow(color(0.35, 0.95, 1), 1.4))

        drawMenuItems(titleItems(), into: &h, W: W, topY: H * 0.44, s: s)

        // Cycling info panel: controls, then high scores
        let panel = Int(time / 9) % 3
        let py = H * 0.2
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
                "Steal the glowing core from each planet's cradle and tow it out of orbit.",
                "Hold SHIELD near the core to lock the tether; hold it over fuel cells to drain them.",
                "Shoot the reactor to knock the guns offline — overdo it and it melts down.",
                "Everything is heavier with a core in tow. Don't let it touch the rock."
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
        h.text("v1.1", x: W - 20 * s, y: 22 * s, size: 13 * s, style: .mono, align: .right, color: color(0.35, 0.4, 0.5))
    }

    private func drawControls(into h: inout SpriteBatch, W: Float, y: Float, s: Float) {
        let rows: [(String, String)]
        let heading: String
        switch input.lastDevice {
        case .playstation:
            heading = "DUALSENSE"
            rows = [("Aim", "Left stick  (or D-pad to turn)"), ("Thrust", "R2 (analogue)  or  ✕"), ("Fire", "□  or  R1"),
                    ("Shield / tractor", "L2  or  L1  or  ○"), ("Pause", "Options")]
        case .xbox:
            heading = "XBOX CONTROLLER"
            rows = [("Aim", "Left stick  (or D-pad to turn)"), ("Thrust", "RT (analogue)  or  A"), ("Fire", "X  or  RB"),
                    ("Shield / tractor", "LT  or  LB  or  B"), ("Pause", "Menu")]
        case .gamepad:
            heading = "CONTROLLER"
            rows = [("Aim", "Left stick"), ("Thrust", "Right trigger  or  A"), ("Fire", "X  or  right bumper"),
                    ("Shield / tractor", "Left trigger  or  B"), ("Pause", "Menu")]
        case .mouse:
            heading = "MOUSE / TRACKPAD"
            rows = [("Aim", "Point — the ship turns to face the pointer"), ("Thrust", "Click and hold"),
                    ("Fire", "Right click  /  two-finger click"), ("Shield / tractor", "Force Click, middle button or Space"),
                    ("Pause", "Esc")]
        case .keyboard:
            heading = "KEYBOARD"
            rows = [("Turn", "Z / X    or    ← / →    or    A / D"), ("Thrust", "Shift    or    ↑ / W"),
                    ("Fire", "Return    or    J / Ctrl"), ("Shield / tractor", "Space    or    ↓ / S"), ("Pause", "Esc / P")]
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
