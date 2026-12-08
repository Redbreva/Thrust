// Ported from James Randall's MIT-licensed ts-thrust (`src/game.ts`, `src/scroll.ts`, `src/bullets.ts`,
// `src/fuelCollection.ts`, `src/generator.ts`, `src/explosions.ts`, `src/stars.ts`, `src/main.ts`),
// derived from Kieran Connell's 6502 disassembly of Jeremy C. Smith's 1986 BBC Micro Thrust.

import Foundation

// MARK: - Input

public struct InputState: Sendable {
    /// -1 = anticlockwise (left), 0 = none, +1 = clockwise (right).
    public var rotate: Int
    public var thrust: Bool
    public var fire: Bool
    /// Shield, which doubles as fuel siphon & pod tractor beam (and reveals invisible terrain).
    public var shield: Bool

    public init(rotate: Int = 0, thrust: Bool = false, fire: Bool = false, shield: Bool = false) {
        self.rotate = rotate
        self.thrust = thrust
        self.fire = fire
        self.shield = shield
    }
}

// MARK: - Scrolling Camera (6502 Dead Zone)

public struct ScrollConfig: Sendable {
    public let statusBarOffset: Double
    public let yScrollUpTrigger: Double
    public let yBrakeUpStop: Double
    public let yBrakeDownStop: Double
    public let yScrollDownTrigger: Double
    public let xScrollLeftTrigger: Double
    public let xBrakeLeftStop: Double
    public let xBrakeRightStop: Double
    public let xScrollRightTrigger: Double

    public static func bbcDefault() -> ScrollConfig {
        let vw = Double(Level.internalWidth) / Level.worldScaleX   // 80
        let vh = Double(Level.internalHeight) / Level.worldScaleY // 128
        let sb = Double(Level.statusBarHeightPx) / Level.worldScaleY // 4? Wait: 16 / 2 = 8!
        _ = sb
        // Matches ts-thrust: VIEWPORT_W = 80, VIEWPORT_H = 128, STATUS_BAR_H = 16 / 2 = 8.
        let statusH = Double(Level.statusBarHeightPx) / Level.worldScaleY
        return ScrollConfig(
            statusBarOffset: statusH,
            yScrollUpTrigger:   (vh * 0.33).rounded(),
            yBrakeUpStop:       (vh * 0.42).rounded(),
            yBrakeDownStop:     (vh * 0.56).rounded(),
            yScrollDownTrigger: (vh * 0.65).rounded(),
            xScrollLeftTrigger:  (vw * 0.25).rounded(),
            xBrakeLeftStop:      (vw * 0.45).rounded(),
            xBrakeRightStop:     (vw * 0.55).rounded(),
            xScrollRightTrigger: (vw * 0.75).rounded()
        )
    }
}

public struct ScrollState: Sendable {
    public var windowPos: Vec2
    public var scrollSpeed: Vec2

    public static func create(midpointX: Double, midpointY: Double, config: ScrollConfig) -> ScrollState {
        let vw = Double(Level.internalWidth) / Level.worldScaleX
        let vh = Double(Level.internalHeight) / Level.worldScaleY
        return ScrollState(
            windowPos: Vec2(
                midpointX - vw / 2.0,
                midpointY - (vh + config.statusBarOffset) / 2.0
            ),
            scrollSpeed: .zero
        )
    }

    public mutating func update(midpointWorld: Vec2, config: ScrollConfig) {
        let midpointViewY = midpointWorld.y - windowPos.y - config.statusBarOffset
        if midpointViewY < config.yScrollUpTrigger {
            scrollSpeed.y = midpointViewY - config.yScrollUpTrigger
        } else if midpointViewY > config.yScrollDownTrigger {
            scrollSpeed.y = midpointViewY - config.yScrollDownTrigger
        } else if scrollSpeed.y > 0 {
            scrollSpeed.y = max(0, scrollSpeed.y - 1)
        } else if scrollSpeed.y < 0 {
            scrollSpeed.y = min(0, scrollSpeed.y + 1)
        }

        let midpointViewX = midpointWorld.x - windowPos.x
        if midpointViewX < config.xScrollLeftTrigger {
            scrollSpeed.x = midpointViewX - config.xScrollLeftTrigger
        } else if midpointViewX > config.xScrollRightTrigger {
            scrollSpeed.x = midpointViewX - config.xScrollRightTrigger
        } else if scrollSpeed.x > 0 {
            scrollSpeed.x = max(0, scrollSpeed.x - 1)
        } else if scrollSpeed.x < 0 {
            scrollSpeed.x = min(0, scrollSpeed.x + 1)
        }

        windowPos.x += scrollSpeed.x
        windowPos.y += scrollSpeed.y
    }
}

// MARK: - Subsystems

public struct TurretBullet: Sendable {
    public var x: Double
    public var y: Double
    public var dx: Double
    public var dy: Double
}

public struct TurretFiringState: Sendable {
    public var bullets: [TurretBullet] = []
    public var shootProbability: Int = 1
    public var tickCounter: Int = 0
}

public struct PlayerBullet: Sendable {
    public var x: Double = 0
    public var y: Double = 0
    public var dx: Double = 0
    public var dy: Double = 0
    public var active: Bool = false
    public var lifetime: Int = 0
}

public struct PlayerShootingState: Sendable {
    public var bullets: [PlayerBullet] = Array(repeating: PlayerBullet(), count: 4)
    public var bulletIndex: Int = 0
    public var pressedFire: Bool = false
}

public struct ExplosionParticle: Sendable {
    public var x: Double
    public var y: Double
    public var dx: Double
    public var dy: Double
    public var lifetime: Int
    public var color: BBCColor
}

public struct FuelCollectionState: Sendable {
    public var tractorCounters: [Int]
    public var collectingFuelIndex: Int = -1
    public var tickCounter: Int = 0

    public init(count: Int) {
        self.tractorCounters = Array(repeating: 0, count: count)
    }
}

public struct GeneratorState: Sendable {
    public var turretDisableTimer: Int = 15
    public var generatorTotalDamage: Int = 50
    public var planetCountdown: Int = -1
    public var countdownTicks: Int = 0
    public var destroyed: Bool = false
    public var visible: Bool = true
    public var tickCounter: Int = 0
}

public struct BBCStar: Sendable {
    public var x: Double
    public var y: Double
    public var lifetime: Int
    public var color: BBCColor
}

public struct StarFieldState: Sendable {
    public var stars: [BBCStar] = []
    public var tickCounter: Int = 0
}

public struct DeathSequence: Sendable {
    public var timer: Int = 0x3C
    public var shipDestroyed: Bool = false
    public var backgroundDarkened: Bool = false
    public var midpointYAtDeath: Double
    public var hadPodAtDeath: Bool
}

public struct TeleportAnimation: Sendable {
    public var isDisappearing: Bool
    public var step: Int = 0
    public var timer: Double = 0
    public var shipCX: Int
    public var shipCY: Int
    public var podCX: Int
    public var podCY: Int
    public var hasPod: Bool
}

public enum PendingAction: Sendable, Equatable {
    case retry
    case nextLevel
    case gameOver
}

public enum Phase: Sendable, Equatable {
    case playing
    case teleporting
    case dying
    case message
    case gameOver
}

public enum GameEvent: Sendable {
    case shipFired(Vec2, Int)
    case turretFired(Vec2, Int)
    case bulletHitRock(Vec2, hostile: Bool)
    case shieldBlocked(Vec2)
    case turretDestroyed(Vec2)
    case fuelCellDestroyed(Vec2)
    case fuelCellDrained(Vec2)
    case generatorHit(Vec2, criticalStarted: Bool, heatFraction: Double)
    case switchHit(Vec2)
    case podAttached(Vec2)
    case shipDestroyed(Vec2)
    case podDestroyed(Vec2)
    case planetExploding(Vec2)
    case countdownTick(Int)
    case enterOrbit
    case missionComplete(score: Int, bonus: Int, planetDestroyed: Bool)
    case extraLife
    case levelStarted(Int)
    case gameOver
    case scored(Vec2, Int)
}

// MARK: - Game Engine (6502 Faithful)

public final class Game {
    // 6502 Timing & Tuning constants (verbatim from ts-thrust)
    public static let tickStepS: Double = 3.0 / 100.0
    public static let vsyncStepS: Double = 1.0 / 50.0
    public static let teleportFrameDuration: Double = 1.0 / 25.0
    public static let fuelActiveSlots: Set<Int> = [0, 3, 5, 8, 11, 13]

    public static let initialFuel: Int = 1000
    public static let extraLifeThreshold: Int = 10_000
    public static let messageDuration: Int = 66
    public static let orbitEscapeY: Double = 288.0

    public static let tractorBeamStartDist: Int = 0x75 // 117
    public static let tractorAttachDist: Int = 0x84    // 132

    public static let scoreGunDestroyed: Int = 750
    public static let scoreFuelShot: Int = 150
    public static let scoreFuelCollected: Int = 300
    public static let fuelAddPerTick: Int = 11
    public static let fuelTractorThreshold: Int = 26
    public static let bonusLoopsBase: Int = 5
    public static let bonusLoopsPlanetDestroyed: Int = 5
    public static let bonusScorePerLoop: Int = 400

    private static let planetExplodeBgTable: [Int] = [
        0x00, 0x00, 0x04, 0x01, 0x05, 0x02, 0x06, 0x03,
        0x07, 0x07, 0x03, 0x06, 0x02, 0x05, 0x01, 0x04,
    ]

    private static let spreadTable: [Int] = [0x01, 0x03, 0x07, 0x0F]
    private static let bulletOffsets: [TurretDirection: Vec2] = [
        .upRight: Vec2(4, 0),
        .downRight: Vec2(4, 8),
        .upLeft: Vec2(1, 0),
        .downLeft: Vec2(1, 8),
    ]

    public let levels: [LevelDef]
    public private(set) var levelIndex: Int = 0
    public private(set) var loop: Int = 0
    public private(set) var missionNumber: Int = 0
    public private(set) var level: Level

    public private(set) var physics: Physics6502
    public var playerX: Double { physics.state.shipX }
    public var playerY: Double { physics.state.shipY }
    public var playerRotation: Double { physics.angleRadians }
    public private(set) var oldShipX: Double = 0
    public private(set) var oldShipY: Double = 0

    public private(set) var fuel: Int = Game.initialFuel
    public private(set) var fuelEmpty: Bool = false
    public private(set) var lives: Int = 3
    public private(set) var score: Int = 0
    public private(set) var lastCollision: CollisionResult = .none
    public private(set) var shieldActive: Bool = false
    public private(set) var shieldKeyHeld: Bool = false
    public private(set) var thrustHeld: Bool = false

    public private(set) var scrollConfig = ScrollConfig.bbcDefault()
    public private(set) var scroll: ScrollState
    private var scrollAccumulator: Double = 0
    private var messageAccumulator: Double = 0

    public private(set) var turretFiring = TurretFiringState()
    public private(set) var playerShooting = PlayerShootingState()
    public private(set) var destroyedTurrets = Set<Int>()
    public private(set) var destroyedFuel = Set<Int>()
    public private(set) var explosions: [ExplosionParticle] = []
    public private(set) var fuelCollection: FuelCollectionState
    public private(set) var generator = GeneratorState()
    public private(set) var doorState = DoorState()
    public private(set) var starField = StarFieldState()

    public private(set) var tractorBeamStarted: Bool = false
    public private(set) var podLineExists: Bool = false
    private var fuelTickCounter: Int = 0

    public private(set) var reverseGravity: Bool = false
    public private(set) var invisibleLandscape: Bool = false

    public private(set) var teleport: TeleportAnimation?
    public private(set) var deathSequence: DeathSequence?
    public private(set) var messageText: String?
    public private(set) var messageTimer: Int = 0
    public private(set) var pendingAction: PendingAction?
    public private(set) var gameOver: Bool = false

    public private(set) var planetExplodeAnim: Int = 0
    private var planetExplodeAccumulator: Double = 0
    private var frameCounter: Int = 0
    private var planetKilled: Bool = false
    private var escapedToOrbit: Bool = false
    private var levelEndedFlag: Bool = false

    public let collisionBuffer = CollisionBuffer()
    private var rng: GameRNG
    public private(set) var events: [GameEvent] = []

    public var levelNumber: Int { loop * levels.count + levelIndex + 1 }

    public var phase: Phase {
        if gameOver { return .gameOver }
        if messageTimer > 0 { return .message }
        if teleport != nil { return .teleporting }
        if deathSequence != nil { return .dying }
        return .playing
    }

    public var planetExplodeBackgroundColor: BBCColor? {
        guard planetExplodeAnim > 0 else { return nil }
        return BBCColor.bbcPhysical(Self.planetExplodeBgTable[planetExplodeAnim])
    }

    public init(seed: UInt64 = 1986, levels: [LevelDef] = LevelLibrary.all, startLevel: Int = 0) {
        self.levels = levels
        self.rng = GameRNG(seed: seed)
        let idx = min(max(0, startLevel), levels.count - 1)
        self.levelIndex = idx
        let firstLevel = Level(levels[idx])
        self.level = firstLevel
        let spawn = levels[idx].spawnPoints[0]
        self.physics = Physics6502(x: spawn.midpointX, y: spawn.midpointY, angle: 0, level: idx, reverseGravity: false)
        self.scroll = ScrollState.create(midpointX: spawn.midpointX, midpointY: spawn.midpointY, config: ScrollConfig.bbcDefault())
        self.fuelCollection = FuelCollectionState(count: levels[idx].fuel.count)
        setupLevel(idx, preserveModifiers: false, pendingBanner: nil)
    }

    public func drainEvents() -> [GameEvent] {
        let out = events
        events.removeAll(keepingCapacity: true)
        return out
    }

    private func setupLevel(_ idx: Int, preserveModifiers: Bool, pendingBanner: String?) {
        levelIndex = idx
        let def = levels[idx]
        if level.def.name != def.name {
            level = Level(def)
        }
        if !preserveModifiers {
            reverseGravity = false
            invisibleLandscape = false
        }
        let spawn = def.spawnPoints[0]
        let startAngle = reverseGravity ? 16 : 0
        physics = Physics6502(x: spawn.midpointX, y: spawn.midpointY, angle: startAngle, level: idx, reverseGravity: reverseGravity)
        oldShipX = spawn.midpointX
        oldShipY = spawn.midpointY
        scroll = ScrollState.create(midpointX: spawn.midpointX, midpointY: spawn.midpointY, config: scrollConfig)
        scrollAccumulator = 0
        messageAccumulator = 0
        turretFiring = TurretFiringState()
        playerShooting = PlayerShootingState()
        destroyedTurrets.removeAll()
        destroyedFuel.removeAll()
        explosions.removeAll()
        fuelCollection = FuelCollectionState(count: def.fuel.count)
        generator = GeneratorState()
        doorState = DoorState()
        starField = StarFieldState()
        seedStarField()
        fuel = Game.initialFuel
        fuelEmpty = false
        fuelTickCounter = 0
        shieldActive = false
        shieldKeyHeld = false
        thrustHeld = false
        tractorBeamStarted = false
        podLineExists = false
        lastCollision = .none
        deathSequence = nil
        teleport = nil
        planetExplodeAnim = 0
        planetExplodeAccumulator = 0
        frameCounter = 0
        planetKilled = false
        escapedToOrbit = false
        levelEndedFlag = false
        messageText = pendingBanner
        messageTimer = pendingBanner == nil ? 0 : Game.messageDuration
        pendingAction = nil
        if pendingBanner == nil {
            startTeleport(isDisappearing: false)
        }
        events.append(.levelStarted(levelNumber))
    }

    // MARK: Main Frame Step

    public func step(_ input: InputState, dt rawDt: Double) {
        let dt = min(max(0, rawDt), 0.1)
        guard !gameOver else { return }

        // Message overlay (black screen + status bar + centered BBC text)
        if messageTimer > 0 {
            thrustHeld = false
            shieldKeyHeld = false
            shieldActive = false
            messageAccumulator += dt
            while messageAccumulator >= Game.tickStepS && messageTimer > 0 {
                messageAccumulator -= Game.tickStepS
                messageTimer -= 1
                if messageTimer == 0 {
                    let act = pendingAction
                    pendingAction = nil
                    messageText = nil
                    if let act {
                        switch act {
                        case .retry:
                            retryLevel()
                        case .nextLevel:
                            advanceToNextLevel()
                        case .gameOver:
                            gameOver = true
                            events.append(.gameOver)
                        }
                    } else {
                        // Informational message banner (e.g., REVERSE GRAVITY / INVISIBLE LANDSCAPE) finished
                        startTeleport(isDisappearing: false)
                    }
                }
            }
            return
        }

        // Teleport animation (25 Hz, 12 steps)
        if var tp = teleport {
            thrustHeld = false
            shieldKeyHeld = false
            shieldActive = false
            tp.timer += dt
            while tp.timer >= Game.teleportFrameDuration {
                tp.timer -= Game.teleportFrameDuration
                tp.step += 1
            }
            if tp.step >= 12 {
                let wasDisappearing = tp.isDisappearing
                teleport = nil
                if wasDisappearing {
                    processOrbitEscape()
                }
            } else {
                teleport = tp
            }
            return
        }

        // VSync clock for planet explosion background cycling (50 Hz)
        planetExplodeAccumulator += dt
        while planetExplodeAccumulator >= Game.vsyncStepS {
            planetExplodeAccumulator -= Game.vsyncStepS
            frameCounter += 1
            if planetExplodeAnim > 0 && (frameCounter & 1) == 0 {
                planetExplodeAnim -= 1
            }
        }

        let dying = deathSequence != nil
        let spacebarDown = !dying && input.shield
        let thrustDown = !dying && input.thrust
        shieldKeyHeld = spacebarDown
        thrustHeld = thrustDown && !fuelEmpty

        oldShipX = playerX
        oldShipY = playerY

        let physInput = PhysicsInput(
            thrust: thrustDown && !fuelEmpty,
            rotate: dying ? 0 : input.rotate,
            shield: spacebarDown && !fuelEmpty
        )
        physics.update(dtSeconds: dt, input: physInput)

        // Tick 33.33 Hz gameplay loop
        scrollAccumulator += dt
        var scrollUpdated = false
        while scrollAccumulator >= Game.tickStepS {
            scrollAccumulator -= Game.tickStepS
            scrollUpdated = true
            tickGameplayStep(dying: dying, spacebarDown: spacebarDown, thrustDown: thrustDown, fireDown: input.fire)
        }
        if !scrollUpdated {
            scroll.update(midpointWorld: Vec2(physics.state.x, physics.state.y), config: scrollConfig)
        }

        // Rebuild collision buffer & evaluate collisions matching ts-thrust/src/main.ts
        evaluateCollisions(spacebarDown: spacebarDown)
    }

    private func tickGameplayStep(dying: Bool, spacebarDown: Bool, thrustDown: Bool, fireDown: Bool) {
        let slot = fuelTickCounter & 0x0F
        let shieldGate = (fuelTickCounter & 0x02) != 0
        fuelTickCounter = (fuelTickCounter + 1) & 0xFF

        if thrustDown && !fuelEmpty && Game.fuelActiveSlots.contains(slot) {
            fuel -= 1
        }
        if spacebarDown && !fuelEmpty && shieldGate {
            fuel -= 1
        }
        if fuel <= 0 {
            fuel = 0
            fuelEmpty = true
        }
        shieldActive = spacebarDown && !fuelEmpty && shieldGate

        if dying {
            tickDeathSequence()
        }

        scroll.update(midpointWorld: Vec2(physics.state.x, physics.state.y), config: scrollConfig)

        let camX = Int((scroll.windowPos.x * Level.worldScaleX).rounded())
        let camY = Int((scroll.windowPos.y * Level.worldScaleY).rounded())

        tickTurrets(camX: camX, camY: camY)
        tickPlayerShooting(fireKeyDown: !dying && fireDown)
        tickPlayerBullets()
        tickExplosions()
        tickStarField()
        tickGenerator()
        doorState.tick(config: level.def.doorConfig)
        tickFuelCollection(shieldDown: spacebarDown && !fuelEmpty)

        // Tractor beam logic for pod pickup
        if !physics.state.podAttached {
            if !(spacebarDown && !fuelEmpty) {
                tractorBeamStarted = false
                podLineExists = false
            } else {
                let shipSX = Int((playerX * Level.worldScaleX).rounded()) - camX
                let shipSY = Int((playerY * Level.worldScaleY).rounded()) - camY
                let podSX = Int((level.def.podPedestal.x * Level.worldScaleX).rounded()) - camX + 5
                let podSY = Int((level.def.podPedestal.y * Level.worldScaleY).rounded()) - camY + 4

                if podSX >= 0 && podSX < Level.internalWidth && podSY >= 0 && podSY < Level.internalHeight {
                    let dist = tractorDistance(shipSX: shipSX, shipSY: shipSY, podSX: podSX, podSY: podSY)
                    if dist < Game.tractorBeamStartDist {
                        tractorBeamStarted = true
                        podLineExists = true
                    } else if dist >= Game.tractorAttachDist && tractorBeamStarted {
                        let podWX = level.def.podPedestal.x + 5.0 / Level.worldScaleX
                        let podWY = level.def.podPedestal.y + 4.0 / Level.worldScaleY
                        physics.attachPod(podWorldX: podWX, podWorldY: podWY)
                        podLineExists = true
                        events.append(.podAttached(Vec2(podWX, podWY)))
                    }
                }
                podLineExists = tractorBeamStarted && shieldActive
            }
        }

        if !dying && physics.state.y < Game.orbitEscapeY && !levelEndedFlag {
            escapedToOrbit = true
        }
    }

    private func evaluateCollisions(spacebarDown: Bool) {
        let camX = Int((scroll.windowPos.x * Level.worldScaleX).rounded())
        let camY = Int((scroll.windowPos.y * Level.worldScaleY).rounded())
        let podDetached = physics.state.podAttached
        let podRemoved = podDetached || tractorBeamStarted
        let doorPoly = doorState.polygon(config: level.def.doorConfig, camX: camX, camY: camY)

        collisionBuffer.render(
            level: level.def,
            camX: camX,
            camY: camY,
            destroyedTurrets: destroyedTurrets,
            destroyedFuel: destroyedFuel,
            generatorDestroyed: generator.destroyed,
            podRemoved: podRemoved,
            doorPolygon: doorPoly
        )

        // Remove turret bullets hitting terrain
        turretFiring.bullets.removeAll { b in
            let bx = Int((b.x * Level.worldScaleX - Double(camX)).rounded())
            let by = Int((b.y * Level.worldScaleY - Double(camY)).rounded())
            for px in 0..<2 {
                for py in 0..<2 {
                    if collisionBuffer.sample(bx + px, by + py) == .terrain {
                        return true
                    }
                }
            }
            return false
        }

        // Player bullet hits via collision buffer
        let fuelExplCol = BBCColor.or(level.def.terrainColor, level.def.objectColor)
        for i in 0..<playerShooting.bullets.count where playerShooting.bullets[i].active {
            let b = playerShooting.bullets[i]
            let bx = Int((b.x * Level.worldScaleX - Double(camX)).rounded())
            let by = Int((b.y * Level.worldScaleY - Double(camY)).rounded())
            var hitKind: CollisionResult = .none
            outer: for px in 0..<2 {
                for py in 0..<2 {
                    let s = collisionBuffer.sample(bx + px, by + py)
                    if s != .none {
                        hitKind = s
                        break outer
                    }
                }
            }
            guard hitKind != .none else { continue }
            playerShooting.bullets[i].active = false

            switch hitKind {
            case .switch:
                doorState.trigger()
                spawnExplosion(worldX: b.x, worldY: b.y, color: .yellow)
                events.append(.switchHit(Vec2(b.x, b.y)))

            case .turret:
                if let idx = nearestIndex(from: Vec2(b.x, b.y), candidates: level.def.turrets.map { Vec2($0.x, $0.y) }, excluded: destroyedTurrets) {
                    destroyedTurrets.insert(idx)
                    let t = level.def.turrets[idx]
                    spawnExplosion(worldX: t.x + 2, worldY: t.y + 4, color: .yellow)
                    addScore(Game.scoreGunDestroyed)
                    events.append(.turretDestroyed(Vec2(t.x + 2, t.y + 4)))
                    events.append(.scored(Vec2(t.x + 2, t.y + 4), Game.scoreGunDestroyed))
                }

            case .fuel:
                if let idx = nearestIndex(from: Vec2(b.x, b.y), candidates: level.def.fuel, excluded: destroyedFuel) {
                    destroyedFuel.insert(idx)
                    let f = level.def.fuel[idx]
                    spawnExplosion(worldX: f.x + 2, worldY: f.y + 4, color: fuelExplCol)
                    addScore(Game.scoreFuelShot)
                    events.append(.fuelCellDestroyed(Vec2(f.x + 2, f.y + 4)))
                    events.append(.scored(Vec2(f.x + 2, f.y + 4), Game.scoreFuelShot))
                }

            case .powerPlant where !generator.destroyed:
                handleGeneratorHit(bulletX: b.x, bulletY: b.y)

            default:
                events.append(.bulletHitRock(Vec2(b.x, b.y), hostile: false))
            }
        }

        // Ship & pod collisions (skipped once death sequence is underway)
        let spriteIdx = rotationToSpriteIndex(playerRotation)
        let shipSprite = BBCSprites.ships[spriteIdx]
        let shipScreenX = Int((playerX * Level.worldScaleX - Double(camX) - shipSprite.centerX).rounded())
        let shipScreenY = Int((playerY * Level.worldScaleY - Double(camY) - shipSprite.centerY).rounded())

        if deathSequence == nil {
            let col = collisionBuffer.testShipCollision(mask: shipSprite.mask, shipScreenX: shipScreenX, shipScreenY: shipScreenY)
            lastCollision = col
            if col != .none {
                destroyPlayerShip()
            } else if physics.state.podAttached {
                let shipCX = Int((playerX * Level.worldScaleX - Double(camX)).rounded())
                let shipCY = Int((playerY * Level.worldScaleY - Double(camY)).rounded())
                let podCX = Int((physics.state.podX * Level.worldScaleX - Double(camX)).rounded())
                let podCY = Int((physics.state.podY * Level.worldScaleY - Double(camY)).rounded())

                if collisionBuffer.testLineCollision(x0: shipCX, y0: shipCY, x1: podCX, y1: podCY) {
                    destroyAttachedPod()
                } else {
                    let podW = BBCSprites.pod.width
                    let podH = BBCSprites.pod.height
                    let podLeft = podCX - podW / 2
                    let podTop = podCY - podH / 2
                    if collisionBuffer.testRectCollision(sx: podLeft, sy: podTop, w: podW, h: podH) {
                        destroyAttachedPod()
                    }
                }
            }

            // Bullet-ship collision
            if checkHostileBulletsHittingShip(mask: shipSprite.mask, shipScreenX: shipScreenX, shipScreenY: shipScreenY, camX: camX, camY: camY) {
                if shieldActive {
                    events.append(.shieldBlocked(Vec2(playerX, playerY)))
                } else {
                    destroyPlayerShip()
                }
            }
        }

        // Planet self-destruct countdown reached 0
        if planetKilled {
            planetKilled = false
            if planetExplodeAnim == 0 && deathSequence == nil {
                planetExplodeAnim = 15
                destroyPlayerShip()
                events.append(.planetExploding(level.def.powerPlant))
                for i in 0..<level.def.turrets.count where !destroyedTurrets.contains(i) {
                    destroyedTurrets.insert(i)
                    let t = level.def.turrets[i]
                    spawnExplosion(worldX: t.x + 2, worldY: t.y + 4, color: .yellow)
                }
                for i in 0..<level.def.fuel.count where !destroyedFuel.contains(i) {
                    destroyedFuel.insert(i)
                    let f = level.def.fuel[i]
                    spawnExplosion(worldX: f.x + 2, worldY: f.y + 4, color: .yellow)
                }
                if !generator.destroyed {
                    generator.destroyed = true
                    spawnExplosion(worldX: level.def.powerPlant.x + 4, worldY: level.def.powerPlant.y + 4, color: .yellow)
                }
            }
        }

        if escapedToOrbit {
            escapedToOrbit = false
            events.append(.enterOrbit)
            startTeleport(isDisappearing: true)
        }

        if levelEndedFlag {
            levelEndedFlag = false
            if fuelEmpty {
                triggerMessage("OUT OF FUEL", action: .gameOver)
            } else {
                lives -= 1
                if lives <= 0 {
                    triggerMessage("GAME OVER", action: .gameOver)
                } else if generator.planetCountdown >= 0 {
                    triggerMessage("PLANET DESTROYED", action: .nextLevel, duration: Game.messageDuration * 2)
                } else {
                    retryLevel()
                }
            }
        }
    }

    // MARK: Subsystem Ticks

    private func randomByte() -> Int {
        Int(rng.next() & 0xFF)
    }

    private func tickTurrets(camX: Int, camY: Int) {
        let suppressed = !(generator.turretDisableTimer == 0 && generator.planetCountdown < 0)
        var firedAny = false
        for i in 0..<level.def.turrets.count where !destroyedTurrets.contains(i) {
            if suppressed { continue }
            let turret = level.def.turrets[i]
            let sx = turret.x * Level.worldScaleX - Double(camX)
            let sy = turret.y * Level.worldScaleY - Double(camY)
            if sx < 0 || sx >= Double(Level.internalWidth) || sy < 0 || sy >= Double(Level.internalHeight) { continue }
            if randomByte() >= turretFiring.shootProbability { continue }
            if turretFiring.bullets.count >= 31 { continue }

            let param = Int(turret.gunParam)
            let spreadIndex = param & 0x03
            let baseOffset = param & 0x1C
            let spreadMask = Self.spreadTable[spreadIndex]
            let jitter = randomByte() & 0x03
            let spread = randomByte() & spreadMask
            let angle = (spread + baseOffset + jitter) & 0x1F

            let dx = Physics6502.angleX[angle]
            let dy = Physics6502.angleY[angle]
            let off = Self.bulletOffsets[turret.direction] ?? .zero
            turretFiring.bullets.append(TurretBullet(x: turret.x + off.x, y: turret.y + off.y, dx: dx, dy: dy))
            if !firedAny {
                events.append(.turretFired(Vec2(turret.x + off.x, turret.y + off.y), angle))
                firedAny = true
            }
        }

        turretFiring.bullets.removeAll { b in
            false
        }
        for i in stride(from: turretFiring.bullets.count - 1, through: 0, by: -1) {
            turretFiring.bullets[i].x += turretFiring.bullets[i].dx
            turretFiring.bullets[i].y += turretFiring.bullets[i].dy
            let sx = turretFiring.bullets[i].x * Level.worldScaleX - Double(camX)
            let sy = turretFiring.bullets[i].y * Level.worldScaleY - Double(camY)
            if !(sx > -2 && sx < Double(Level.internalWidth) && sy > -2 && sy < Double(Level.internalHeight)) {
                turretFiring.bullets.remove(at: i)
            }
        }
        turretFiring.tickCounter = (turretFiring.tickCounter + 1) & 0xFF
    }

    private func tickPlayerShooting(fireKeyDown: Bool) {
        if shieldActive {
            playerShooting.pressedFire = true
            return
        }
        if !fireKeyDown {
            playerShooting.pressedFire = false
            return
        }
        if playerShooting.pressedFire { return }
        let idx = playerShooting.bulletIndex
        if playerShooting.bullets[idx].active { return }

        playerShooting.pressedFire = true
        let angleIdx = physics.state.angle & 0x1F
        let dx = Physics6502.angleX[angleIdx] + physics.state.forceX
        let dy = Physics6502.angleY[angleIdx] + physics.state.forceY
        let bx = playerX + dx * 2.0
        let by = playerY + dy * 2.0
        playerShooting.bullets[idx] = PlayerBullet(x: bx, y: by, dx: dx, dy: dy, active: true, lifetime: 40)
        playerShooting.bulletIndex = (idx + 1) & 0x03
        events.append(.shipFired(Vec2(bx, by), angleIdx))
    }

    private func tickPlayerBullets() {
        for i in 0..<playerShooting.bullets.count where playerShooting.bullets[i].active {
            playerShooting.bullets[i].x += playerShooting.bullets[i].dx
            playerShooting.bullets[i].y += playerShooting.bullets[i].dy
            playerShooting.bullets[i].lifetime -= 1
            if playerShooting.bullets[i].lifetime <= 0 {
                playerShooting.bullets[i].active = false
            }
        }
    }

    private func checkHostileBulletsHittingShip(mask: [PixelOffset], shipScreenX: Int, shipScreenY: Int, camX: Int, camY: Int) -> Bool {
        var maskSet = Set<Int>(minimumCapacity: mask.count)
        for off in mask {
            let x = shipScreenX + off.dx, y = shipScreenY + off.dy
            maskSet.insert((y << 16) ^ x)
        }
        var hit = false
        for i in stride(from: turretFiring.bullets.count - 1, through: 0, by: -1) {
            let b = turretFiring.bullets[i]
            let bx = Int((b.x * Level.worldScaleX - Double(camX)).rounded())
            let by = Int((b.y * Level.worldScaleY - Double(camY)).rounded())
            var collided = false
            for px in 0..<2 where !collided {
                for py in 0..<2 where !collided {
                    if maskSet.contains(((by + py) << 16) ^ (bx + px)) {
                        collided = true
                    }
                }
            }
            if collided {
                turretFiring.bullets.remove(at: i)
                hit = true
            }
        }
        return hit
    }

    private func tickFuelCollection(shieldDown: Bool) {
        fuelCollection.collectingFuelIndex = -1
        for i in 0..<level.def.fuel.count where !destroyedFuel.contains(i) {
            let f = level.def.fuel[i]
            if abs(f.x - playerX) >= 6.0 { continue }
            if abs(f.y - playerY) >= 28.0 { continue }
            if !shieldDown || physics.state.podAttached { continue }

            fuelCollection.collectingFuelIndex = i
            fuelCollection.tractorCounters[i] += 1
            fuel += Game.fuelAddPerTick
            if fuelCollection.tractorCounters[i] >= Game.fuelTractorThreshold {
                destroyedFuel.insert(i)
                addScore(Game.scoreFuelCollected)
                events.append(.fuelCellDrained(f))
                events.append(.scored(f, Game.scoreFuelCollected))
            }
            break
        }
        fuelCollection.tickCounter += 1
    }

    private func tickGenerator() {
        generator.tickCounter = (generator.tickCounter + 1) & 0xFF
        if (generator.tickCounter & 1) == 0 && generator.turretDisableTimer > 0 {
            generator.turretDisableTimer -= 1
        }
        if generator.planetCountdown >= 0 {
            generator.countdownTicks -= 1
            if generator.countdownTicks < 0 {
                generator.countdownTicks = 32
                if generator.planetCountdown > 0 {
                    generator.planetCountdown -= 1
                    events.append(.countdownTick(generator.planetCountdown))
                }
            }
            if generator.planetCountdown == 0 {
                planetKilled = true
            }
            if !generator.destroyed && generator.planetCountdown > 0 {
                generator.visible = (generator.countdownTicks & 0x04) != 0
            }
        }
        if !generator.destroyed && generator.turretDisableTimer == 0 && generator.planetCountdown < 0 && (generator.tickCounter & 0x0F) == 0 {
            explosions.append(ExplosionParticle(
                x: level.def.powerPlant.x + 4.0,
                y: level.def.powerPlant.y - 1.5,
                dx: 0,
                dy: -0.2,
                lifetime: 20,
                color: level.def.objectColor
            ))
        }
    }

    private func handleGeneratorHit(bulletX: Double, bulletY: Double) {
        var explosionAngle = randomByte() & 0x1F
        for _ in 0..<3 {
            let rndA = randomByte()
            let rndB = randomByte()
            let angle = (explosionAngle + (rndA & 0x03)) & 0x1F
            let baseDx = Physics6502.angleX[angle] / 16.0
            let baseDy = Physics6502.angleY[angle] / 16.0
            let mag = (rndB & 0x03) + 2
            let dx = baseDx * Double(mag)
            let dy = baseDy * Double(mag)
            let lifetimeBase = (mag << 3) ^ 0x1F
            let lifetime = ((rndA & 0x0F) >> 1) + lifetimeBase + 8
            explosions.append(ExplosionParticle(x: bulletX, y: bulletY, dx: dx, dy: dy, lifetime: lifetime, color: .white))
            explosionAngle = (explosionAngle + 4) & 0x1F
        }

        let newRecharge = (randomByte() & 0x1F) + generator.generatorTotalDamage
        var justWentCritical = false
        if newRecharge > 255 {
            if generator.planetCountdown < 0 {
                generator.planetCountdown = 10
                generator.countdownTicks = 1
                justWentCritical = true
            }
            generator.turretDisableTimer = 255
            generator.generatorTotalDamage = newRecharge & 0xFF
        } else {
            generator.turretDisableTimer = newRecharge
            generator.generatorTotalDamage = newRecharge
        }
        let heat = generator.planetCountdown >= 0 ? 1.0 : Double(generator.generatorTotalDamage) / 255.0
        events.append(.generatorHit(Vec2(bulletX, bulletY), criticalStarted: justWentCritical, heatFraction: heat))
    }

    public func spawnExplosion(worldX: Double, worldY: Double, color: BBCColor, startAngle: Int? = nil) {
        var angleBase = (startAngle ?? randomByte()) & 0x1F
        for _ in 0..<8 {
            let rndA = randomByte()
            let rndB = randomByte()
            let angle = (angleBase + (rndA & 0x03)) & 0x1F
            let baseDx = Physics6502.angleX[angle] / 16.0
            let baseDy = Physics6502.angleY[angle] / 16.0
            let mag = (rndB & 0x03) + 2
            let dx = baseDx * Double(mag)
            let dy = baseDy * Double(mag)
            let lifetimeBase = (mag << 3) ^ 0x1F
            let lifetime = ((rndA & 0x0F) >> 1) + lifetimeBase + 8
            explosions.append(ExplosionParticle(x: worldX + dx * 2.0, y: worldY + dy * 2.0, dx: dx, dy: dy, lifetime: lifetime, color: color))
            angleBase = (angleBase + 4) & 0x1F
        }
    }

    private func tickExplosions() {
        for i in stride(from: explosions.count - 1, through: 0, by: -1) {
            explosions[i].x += explosions[i].dx
            explosions[i].y += explosions[i].dy
            explosions[i].lifetime -= 1
            if explosions[i].lifetime <= 0 {
                explosions.remove(at: i)
            }
        }
    }

    private func tickStarField() {
        for i in stride(from: starField.stars.count - 1, through: 0, by: -1) {
            starField.stars[i].lifetime -= 1
            if starField.stars[i].lifetime <= 0 {
                starField.stars.remove(at: i)
            }
        }
        starField.tickCounter += 1
        guard (starField.tickCounter & 1) == 0 else { return }
        guard scroll.windowPos.y < 512.0 else { return }

        let rndA = randomByte()
        let rndB = randomByte()
        let y = Double(rndA + 0x64)
        let x = Double(rndB & 0x3F) + scroll.windowPos.x + 5.0
        let col = (rndB & 1) != 0 ? level.def.objectColor : BBCColor.or(level.def.terrainColor, level.def.objectColor)
        starField.stars.append(BBCStar(x: x, y: y, lifetime: 30, color: col))
    }

    private func seedStarField() {
        for _ in 0..<15 {
            let rndA = randomByte()
            let rndB = randomByte()
            let y = Double(rndA + 0x64)
            let x = Double(rndB & 0x3F) + scroll.windowPos.x + 5.0
            let col = (randomByte() & 1) != 0 ? level.def.objectColor : BBCColor.or(level.def.terrainColor, level.def.objectColor)
            let life = Int(rng.unit() * 30.0) + 1
            starField.stars.append(BBCStar(x: x, y: y, lifetime: life, color: col))
        }
    }

    // MARK: Death, Teleport, Progression

    private func destroyPlayerShip() {
        if deathSequence?.shipDestroyed == true { return }
        if deathSequence == nil {
            deathSequence = DeathSequence(
                timer: 0x3C,
                shipDestroyed: false,
                backgroundDarkened: false,
                midpointYAtDeath: physics.state.y,
                hadPodAtDeath: physics.state.podAttached
            )
        }
        deathSequence?.timer = 0x3C
        deathSequence?.shipDestroyed = true
        let ex = oldShipX + 4.0 / Level.worldScaleX
        let ey = oldShipY + 5.0 / Level.worldScaleY
        spawnExplosion(worldX: ex, worldY: ey, color: .white, startAngle: 0x01)
        events.append(.shipDestroyed(Vec2(ex, ey)))
    }

    private func destroyAttachedPod() {
        guard physics.state.podAttached else { return }
        if deathSequence == nil {
            deathSequence = DeathSequence(
                timer: 0x3C,
                shipDestroyed: false,
                backgroundDarkened: false,
                midpointYAtDeath: physics.state.y,
                hadPodAtDeath: physics.state.podAttached
            )
        }
        deathSequence?.timer = 0x3C
        let podPos = Vec2(physics.state.podX, physics.state.podY)
        physics.detachPod()
        spawnExplosion(worldX: podPos.x, worldY: podPos.y, color: .white, startAngle: 0x01)
        events.append(.podDestroyed(podPos))
    }

    private func tickDeathSequence() {
        guard var ds = deathSequence else { return }
        ds.timer -= 1
        if ds.timer <= 0 {
            deathSequence = ds
            levelEndedFlag = true
            return
        }
        if !ds.backgroundDarkened && ds.timer == 0x28 {
            ds.backgroundDarkened = true
        }
        deathSequence = ds
        physics.state.pod.tetherIndex -= 2
        if physics.state.pod.tetherIndex < 0 {
            if !ds.shipDestroyed {
                destroyPlayerShip()
            } else if physics.state.podAttached {
                destroyAttachedPod()
            }
        }
    }

    private func startTeleport(isDisappearing: Bool) {
        let camX = Int((scroll.windowPos.x * Level.worldScaleX).rounded())
        let camY = Int((scroll.windowPos.y * Level.worldScaleY).rounded())
        let shipCX = Int((playerX * Level.worldScaleX).rounded()) - camX
        let shipCY = Int((playerY * Level.worldScaleY).rounded()) - camY
        let hasPod = physics.state.podAttached
        let podCX = hasPod ? (Int((physics.state.podX * Level.worldScaleX).rounded()) - camX) : 0
        let podCY = hasPod ? (Int((physics.state.podY * Level.worldScaleY).rounded()) - camY) : 0
        teleport = TeleportAnimation(isDisappearing: isDisappearing, step: 0, timer: 0, shipCX: shipCX, shipCY: shipCY, podCX: podCX, podCY: podCY, hasPod: hasPod)
    }

    private func processOrbitEscape() {
        if fuelEmpty {
            triggerMessage("OUT OF FUEL", action: .gameOver)
        } else if physics.state.podAttached {
            let bonus = missionComplete()
            events.append(.missionComplete(score: score, bonus: bonus, planetDestroyed: generator.planetCountdown >= 0))
            triggerMessage("MISSION COMPLETE", action: .nextLevel)
        } else if generator.planetCountdown >= 0 {
            lives -= 1
            if lives <= 0 {
                triggerMessage("GAME OVER", action: .gameOver)
            } else {
                triggerMessage("PLANET DESTROYED", action: .nextLevel, duration: Game.messageDuration * 2)
            }
        } else {
            lives -= 1
            if lives <= 0 {
                triggerMessage("GAME OVER", action: .gameOver)
            } else {
                triggerMessage("MISSION INCOMPLETE", action: .retry)
            }
        }
    }

    private func retryLevel() {
        physics.detachPod()
        let ds = deathSequence
        let midY = ds?.midpointYAtDeath ?? physics.state.y
        let hadPod = ds?.hadPodAtDeath ?? false
        let (spawn, respawnPod) = selectSpawnPoint(currentMidpointY: midY, hasPod: hadPod)

        let startAngle = reverseGravity ? 16 : 0
        physics.state.angle = startAngle
        physics.resetMotion()
        physics.state.x = spawn.midpointX
        physics.state.y = spawn.midpointY
        physics.state.shipX = spawn.midpointX
        physics.state.shipY = spawn.midpointY
        oldShipX = spawn.midpointX
        oldShipY = spawn.midpointY
        scroll = ScrollState.create(midpointX: spawn.midpointX, midpointY: spawn.midpointY, config: scrollConfig)

        if respawnPod {
            physics.state.podAttached = true
            physics.state.pod.angleShipToPod = reverseGravity ? 0x11 : 0x01
            physics.state.pod.angleFrac = 0
            physics.state.pod.angularVelocity = 0
            physics.state.pod.tetherIndex = 15
            physics.derivePositions()
        }

        scrollAccumulator = 0
        turretFiring.bullets.removeAll()
        for i in 0..<playerShooting.bullets.count { playerShooting.bullets[i].active = false }
        playerShooting.bulletIndex = 0
        playerShooting.pressedFire = false
        explosions.removeAll()
        fuelCollection = FuelCollectionState(count: level.def.fuel.count)
        generator = GeneratorState()
        doorState = DoorState()
        starField = StarFieldState()
        seedStarField()
        fuel = Game.initialFuel
        fuelEmpty = false
        fuelTickCounter = 0
        planetKilled = false
        tractorBeamStarted = false
        podLineExists = false
        levelEndedFlag = false
        escapedToOrbit = false
        messageText = nil
        messageTimer = 0
        pendingAction = nil
        teleport = nil
        deathSequence = nil
        planetExplodeAnim = 0
        planetExplodeAccumulator = 0
        lastCollision = .none
        startTeleport(isDisappearing: false)
    }

    private func selectSpawnPoint(currentMidpointY: Double, hasPod: Bool) -> (SpawnPoint, Bool) {
        let points = level.def.spawnPoints
        var selectedIndex = 0
        var respawnWithPod = hasPod
        for (i, sp) in points.enumerated() {
            if sp.midpointY >= currentMidpointY {
                selectedIndex = i
                break
            }
            if i == points.count - 1 {
                selectedIndex = i
                respawnWithPod = false
            }
        }
        if !hasPod && selectedIndex > 0 {
            selectedIndex -= 1
        }
        return (points[selectedIndex], respawnWithPod)
    }

    private func advanceToNextLevel() {
        let nextIdx = (levelIndex + 1) % levels.count
        var banner: String? = nil
        if nextIdx == 0 && levelIndex == levels.count - 1 {
            loop += 1
            let prevRev = reverseGravity
            let prevInv = invisibleLandscape
            reverseGravity.toggle()
            if !reverseGravity {
                invisibleLandscape.toggle()
            }
            if reverseGravity && !prevRev {
                banner = "REVERSE GRAVITY"
            } else if invisibleLandscape && !prevInv {
                banner = "INVISIBLE LANDSCAPE"
            }
        }
        setupLevel(nextIdx, preserveModifiers: true, pendingBanner: banner)
    }

    private func triggerMessage(_ text: String, action: PendingAction?, duration: Int = Game.messageDuration) {
        messageText = text
        messageTimer = duration
        pendingAction = action
    }

    @discardableResult
    public func addScore(_ points: Int) -> Bool {
        let oldLives = score / Game.extraLifeThreshold
        score += points
        let newLives = score / Game.extraLifeThreshold
        if newLives > oldLives {
            lives += (newLives - oldLives)
            events.append(.extraLife)
            return true
        }
        return false
    }

    @discardableResult
    private func missionComplete() -> Int {
        missionNumber += 1
        var loopCount = levelIndex + Game.bonusLoopsBase
        if generator.planetCountdown >= 0 {
            loopCount += Game.bonusLoopsPlanetDestroyed
        }
        let totalBonus = loopCount * Game.bonusScorePerLoop
        for _ in 0..<loopCount {
            addScore(Game.bonusScorePerLoop)
        }
        return totalBonus
    }

    // MARK: Helpers & Debug Hooks

    public func rotationToSpriteIndex(_ radians: Double) -> Int {
        let twoPi = Double.pi * 2.0
        let normalized = ((radians.truncatingRemainder(dividingBy: twoPi)) + twoPi).truncatingRemainder(dividingBy: twoPi)
        return Int((normalized / (twoPi / 32.0)).rounded()) % 32
    }

    private func tractorDistance(shipSX: Int, shipSY: Int, podSX: Int, podSY: Int) -> Int {
        var dy = abs(shipSY - podSY)
        var dx = abs(shipSX - podSX)
        if dx > 255 || dy > 255 { return 255 }
        if dx < dy { swap(&dx, &dy) }
        return min(255, dy + 3 * dx)
    }

    private func nearestIndex(from p: Vec2, candidates: [Vec2], excluded: Set<Int>) -> Int? {
        var bestIdx: Int?
        var bestD = Double.infinity
        for (i, c) in candidates.enumerated() where !excluded.contains(i) {
            let d = (p.x - c.x) * (p.x - c.x) + (p.y - c.y) * (p.y - c.y)
            if d < bestD { bestD = d; bestIdx = i }
        }
        return bestIdx
    }

    public func jumpToLevel(_ idx: Int) {
        let clamped = min(max(0, idx), levels.count - 1)
        setupLevel(clamped, preserveModifiers: false, pendingBanner: nil)
    }

    public func toggleCycleModifiers() {
        reverseGravity.toggle()
        if !reverseGravity { invisibleLandscape.toggle() }
        setupLevel(levelIndex, preserveModifiers: true, pendingBanner: nil)
    }

    public func debugSkipTeleport() {
        teleport = nil
    }

    public func debugAttachPod() {
        let podWX = level.def.podPedestal.x + 5.0 / Level.worldScaleX
        let podWY = level.def.podPedestal.y + 4.0 / Level.worldScaleY
        physics.attachPod(podWorldX: podWX, podWorldY: podWY)
        podLineExists = true
    }

    public func debugPlaceShip(at worldPos: Vec2, angle: Int = 0) {
        teleport = nil
        deathSequence = nil
        physics.detachPod()
        physics.resetMotion()
        physics.state.x = worldPos.x
        physics.state.y = worldPos.y
        physics.state.angle = angle & 0x1F
        physics.derivePositions()
        scroll = ScrollState.create(midpointX: worldPos.x, midpointY: worldPos.y, config: scrollConfig)
    }

    public func debugTriggerDoor() {
        doorState.trigger()
    }
}
