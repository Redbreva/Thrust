import Foundation

// MARK: - Input

/// One frame of player intent, already merged from keyboard, mouse and controllers.
public struct InputState: Sendable {
    /// Turn rate request: +1 turns anticlockwise (left), -1 clockwise (right).
    public var turn: Double = 0
    /// When set, the ship turns towards this world angle (mouse or stick aiming).
    public var aimAngle: Double?
    /// 0...1 (analogue triggers give partial thrust).
    public var thrust: Double = 0
    public var fire = false
    /// Shield, which doubles as the tractor beam.
    public var shield = false

    public init(turn: Double = 0, aimAngle: Double? = nil, thrust: Double = 0, fire: Bool = false, shield: Bool = false) {
        self.turn = turn
        self.aimAngle = aimAngle
        self.thrust = thrust
        self.fire = fire
        self.shield = shield
    }
}

// MARK: - Entities

public struct Ship: Sendable {
    public var position: Vec2
    public var velocity: Vec2 = .zero
    /// World angle of the nose (pi/2 = straight up).
    public var angle: Double = .pi / 2
    public var alive = true
    public var thrust: Double = 0
    public var shield = false
    public var fireCooldown: Double = 0

    public var forward: Vec2 { Vec2.fromAngle(angle) }

    /// Collision points around the hull.
    public var hullPoints: [Vec2] {
        let f = forward, s = forward.perp
        return [
            position + f * 15,
            position + f * 6 + s * 6,
            position + f * 6 - s * 6,
            position - f * 9 + s * 12,
            position - f * 9 - s * 12,
            position - f * 9
        ]
    }

    public var enginePosition: Vec2 { position - forward * 11 }
    public var nosePosition: Vec2 { position + forward * 16 }
}

public struct Pod: Sendable {
    public var restPosition: Vec2
    public var cradle: Vec2
    public var position: Vec2
    public var velocity: Vec2 = .zero
    public var attached = false
    public var alive = true
    public var rodLength: Double = Game.rodLength

    public static let radius: Double = 13
}

public struct Turret: Sendable {
    public var base: Vec2
    public var normal: Vec2
    public var barrelAngle: Double
    public var alive = true
    public var cooldown: Double
    public var flash: Double = 0

    public var center: Vec2 { base + normal * 11 }
    public var pivot: Vec2 { base + normal * 15 }
    public static let radius: Double = 17
}

public struct Reactor: Sendable {
    public var base: Vec2
    public var heat: Double = 0
    public var limit: Int
    public var critical = false
    public var countdown: Double = 0
    public var destroyed = false
    /// Seconds the guns stay offline after a hit.
    public var powerDip: Double = 0
    public var hitFlash: Double = 0

    public var center: Vec2 { base + Vec2(0, 30) }
    public static let radius: Double = 40
    public var heatFraction: Double { critical ? 1 : min(1, heat / Double(limit)) }
}

public struct FuelCell: Sendable {
    public var base: Vec2
    public var amount: Double = Game.fuelCellAmount
    public var alive = true
    public var draining = false

    public var center: Vec2 { base + Vec2(0, 19) }
    public static let radius: Double = 16
}

public struct SwitchPanel: Sendable {
    public var base: Vec2
    public var normal: Vec2
    public var flash: Double = 0

    public var center: Vec2 { base + normal * 7 }
    public static let radius: Double = 14
}

public struct Bullet: Sendable {
    public var position: Vec2
    public var velocity: Vec2
    public var life: Double
    public var hostile: Bool
}

public enum TractorTarget: Sendable, Equatable {
    case pod
    case fuel(Int)
}

public enum Phase: Sendable, Equatable {
    case playing
    case dying
    case levelComplete
    case gameOver
}

public struct LevelSummary: Sendable {
    public var planet: String
    public var coreBonus: Int
    public var reactorBonus: Int
    public var gunsDestroyed: Int
    public var gunsTotal: Int
    public var coreRecovered: Bool
    public var planetDestroyed: Bool
}

public enum GameEvent: Sendable {
    case shipFired(Vec2, Double)
    case turretFired(Vec2, Double)
    case bulletHitRock(Vec2, Vec2, hostile: Bool)
    case shieldBlocked(Vec2)
    case turretDestroyed(Vec2, Vec2)
    case fuelCellDestroyed(Vec2)
    case fuelCellEmptied(Vec2)
    case podAttached(Vec2)
    case podLost(Vec2)
    case shipDestroyed(Vec2, Vec2)
    case reactorHit(Vec2, Double)
    case reactorCritical(Vec2)
    case countdownTick(Int)
    case planetDestroyed(Vec2)
    case switchHit(Vec2)
    case gatesOpened
    case gatesClosing
    case gatesClosed
    case escapeBlocked
    case levelComplete(LevelSummary)
    case levelStarted(Int)
    case respawned
    case extraLife
    case gameOver
    case scored(Vec2, Int)
}

// MARK: - Game

public final class Game {
    // Tuning
    public static let rodLength: Double = 74
    public static let thrustAcceleration: Double = 168
    public static let turnRate: Double = 4.1
    public static let shipMass: Double = 1.0
    public static let podMass: Double = 1.55
    public static let startFuel: Double = 1000
    public static let maxFuel: Double = 2000
    public static let fuelCellAmount: Double = 350
    public static let thrustBurn: Double = 20
    public static let shieldBurn: Double = 11
    public static let tractorRange: Double = 22
    public static let shipBulletSpeed: Double = 430
    public static let maxShipBullets = 6
    public static let extraLifeEvery = 10_000
    public static let gateOpenTime: Double = 9
    public static let meltdownTime: Double = 10

    public let levels: [LevelDef]
    public private(set) var level: Level
    public private(set) var levelIndex: Int = 0
    public private(set) var loop: Int = 0
    public private(set) var phase: Phase = .playing
    public private(set) var phaseTime: Double = 0
    public private(set) var time: Double = 0

    public private(set) var score = 0
    public private(set) var lives = 3
    public private(set) var fuel = Game.startFuel
    private var nextExtraLife = Game.extraLifeEvery

    public private(set) var ship: Ship
    public private(set) var pod: Pod
    public private(set) var turrets: [Turret] = []
    public private(set) var fuelCells: [FuelCell] = []
    public private(set) var switches: [SwitchPanel] = []
    public private(set) var reactor: Reactor?
    public private(set) var bullets: [Bullet] = []
    public private(set) var gateTimer: Double = 0
    public private(set) var gateOpenAmount: Double = 0
    public private(set) var tractor: TractorTarget?
    private var tractorTime: Double = 0
    public private(set) var summary: LevelSummary?
    public private(set) var planetLost = false
    public private(set) var gravity: Double = 50
    public private(set) var aggression: Double = 1
    private var gunsAtStart = 0
    private var escapeWarned: Double = 0
    private var lastTick = -1

    public private(set) var events: [GameEvent] = []
    private var rng: GameRNG

    public var levelNumber: Int { loop * levels.count + levelIndex + 1 }
    public var isDark: Bool { level.def.dark }
    public var gatesBlocking: Bool { gateOpenAmount < 0.5 }

    public init(seed: UInt64 = 2027, levels: [LevelDef] = LevelLibrary.all, startLevel: Int = 0) {
        self.levels = levels
        rng = GameRNG(seed: seed)
        // swiftlint:disable:next force_try
        let first = try! Level(levels[startLevel])
        level = first
        ship = Ship(position: first.startPosition)
        pod = Pod(restPosition: .zero, cradle: .zero, position: .zero)
        load(levelIndex: startLevel)
    }

    /// Hands the frame's events to the caller and clears them.
    public func drainEvents() -> [GameEvent] {
        let e = events
        events.removeAll(keepingCapacity: true)
        return e
    }

    // MARK: Level setup

    private func load(levelIndex index: Int) {
        levelIndex = index
        // Level definitions are validated by the test suite.
        // swiftlint:disable:next force_try
        level = try! Level(levels[index])
        let def = level.def
        gravity = def.gravity * pow(1.12, Double(loop))
        aggression = def.aggression + 0.3 * Double(loop)

        turrets = []
        fuelCells = []
        switches = []
        reactor = nil
        var podSpawn: Spawn?
        for s in level.spawns {
            switch s.kind {
            case .turret:
                turrets.append(Turret(base: s.position, normal: s.normal, barrelAngle: s.normal.angle,
                                      cooldown: 1.5 + rng.range(0, 2)))
            case .fuel:
                fuelCells.append(FuelCell(base: s.position))
            case .switchPanel:
                switches.append(SwitchPanel(base: s.position, normal: s.normal))
            case .reactor:
                reactor = Reactor(base: s.position, limit: def.reactorLimit + loop * 2)
            case .pod:
                podSpawn = s
            case .start:
                break
            }
        }
        let cradle = podSpawn?.position ?? Vec2(level.worldWidth / 2, 64)
        let rest = cradle + Vec2(0, 25)
        pod = Pod(restPosition: rest, cradle: cradle, position: rest)
        gunsAtStart = turrets.count
        gateTimer = 0
        gateOpenAmount = 0
        planetLost = false
        summary = nil
        spawnShip()
        phase = .playing
        phaseTime = 0
        events.append(.levelStarted(levelNumber))
    }

    private func spawnShip() {
        ship = Ship(position: level.startPosition)
        bullets.removeAll()
        tractor = nil
        tractorTime = 0
        pod.attached = false
        pod.alive = true
        pod.position = pod.restPosition
        pod.velocity = .zero
        pod.rodLength = Game.rodLength
        if var r = reactor, !r.critical {
            r.heat = 0
            reactor = r
        }
    }

    // MARK: Step

    public func step(_ input: InputState, dt: Double) {
        time += dt
        phaseTime += dt
        switch phase {
        case .playing:
            updateShip(input, dt: dt)
            updateBullets(dt: dt)
            updateTurrets(dt: dt)
            updateWorld(dt: dt)
            if phase == .playing { checkCollisions() }
            if phase == .playing { checkEscape() }
        case .dying:
            updateBullets(dt: dt)
            updateTurrets(dt: dt)
            updateWorld(dt: dt)
            if phaseTime > 2.6 { afterDeath() }
        case .levelComplete:
            ship.position += ship.velocity * dt
            ship.velocity.y += 120 * dt
            if phaseTime > 4.8 { nextLevel() }
        case .gameOver:
            updateBullets(dt: dt)
        }
    }

    private func updateShip(_ input: InputState, dt: Double) {
        // Turning
        if let target = input.aimAngle {
            let diff = wrapAngle(target - ship.angle)
            let maxStep = Game.turnRate * 1.3 * dt
            ship.angle = wrapAngle(ship.angle + clamp(diff, -maxStep, maxStep))
        } else {
            ship.angle = wrapAngle(ship.angle + clamp(input.turn, -1, 1) * Game.turnRate * dt)
        }

        // Thrust and shield use fuel
        let thrust = fuel > 0 ? clamp(input.thrust, 0, 1) : 0
        ship.thrust = thrust
        fuel = max(0, fuel - thrust * Game.thrustBurn * dt)
        ship.shield = input.shield && fuel > 0
        updateTractor(dt: dt)
        if ship.shield && tractor == nil {
            fuel = max(0, fuel - Game.shieldBurn * dt)
        }

        // Firing
        ship.fireCooldown -= dt
        if input.fire && ship.fireCooldown <= 0 {
            let mine = bullets.reduce(0) { $0 + ($1.hostile ? 0 : 1) }
            if mine < Game.maxShipBullets {
                let dir = ship.forward
                bullets.append(Bullet(position: ship.nosePosition, velocity: ship.velocity + dir * Game.shipBulletSpeed,
                                      life: 1.15, hostile: false))
                ship.fireCooldown = 0.16
                events.append(.shipFired(ship.nosePosition, ship.angle))
            }
        }

        // Integrate ship (and the core when tethered)
        let thrustAccel = ship.forward * (Game.thrustAcceleration * thrust)
        let g = Vec2(0, -gravity)
        let drag = 0.06
        ship.velocity += (thrustAccel + g) * dt
        ship.velocity *= (1 - drag * dt)
        ship.position += ship.velocity * dt

        if pod.attached {
            pod.velocity += g * dt
            pod.velocity *= (1 - drag * dt)
            pod.position += pod.velocity * dt
            pod.rodLength += (Game.rodLength - pod.rodLength) * min(1, dt * 3)
            applyRod()
        }

        // Keep the ship inside the planet's airspace horizontally
        let margin = 18.0
        if ship.position.x < margin { ship.position.x = margin; ship.velocity.x = max(0, ship.velocity.x) }
        if ship.position.x > level.worldWidth - margin {
            ship.position.x = level.worldWidth - margin
            ship.velocity.x = min(0, ship.velocity.x)
        }
    }

    private func applyRod() {
        let delta = pod.position - ship.position
        let dist = delta.length
        guard dist > 1e-6 else { return }
        let n = delta / dist
        let ws = 1 / Game.shipMass, wp = 1 / Game.podMass
        let diff = dist - pod.rodLength
        let corr = diff / (ws + wp)
        ship.position += n * (corr * ws)
        pod.position -= n * (corr * wp)
        let rel = (pod.velocity - ship.velocity).dot(n)
        let impulse = rel / (ws + wp)
        ship.velocity += n * (impulse * ws)
        pod.velocity -= n * (impulse * wp)
    }

    private func updateTractor(dt: Double) {
        var target: TractorTarget?
        for i in fuelCells.indices { fuelCells[i].draining = false }
        if ship.shield {
            if !pod.attached && pod.alive {
                let d = ship.position.distance(to: pod.position)
                if d < Game.rodLength + Game.tractorRange && ship.position.y > pod.position.y - 8 {
                    target = .pod
                }
            }
            if target == nil {
                for (i, cell) in fuelCells.enumerated() where cell.alive {
                    let dx = abs(ship.position.x - cell.base.x)
                    let dy = ship.position.y - cell.base.y
                    if dx < 46 && dy > 20 && dy < 160 && level.lineIsClear(ship.position, cell.center + Vec2(0, 14)) {
                        target = .fuel(i)
                        break
                    }
                }
            }
        }

        if target != tractor { tractorTime = 0 }
        tractor = target
        guard let target else { return }
        tractorTime += dt
        switch target {
        case .pod:
            if tractorTime > 0.3 {
                pod.attached = true
                pod.rodLength = max(40, ship.position.distance(to: pod.position))
                pod.velocity = .zero
                tractor = nil
                events.append(.podAttached(pod.position))
            }
        case .fuel(let i):
            let take = min(150 * dt, fuelCells[i].amount, Game.maxFuel - fuel)
            fuelCells[i].amount -= take
            fuelCells[i].draining = true
            fuel += take
            if fuelCells[i].amount <= 0.5 || fuel >= Game.maxFuel {
                if fuelCells[i].amount <= 0.5 {
                    fuelCells[i].alive = false
                    events.append(.fuelCellEmptied(fuelCells[i].center))
                    addScore(300, at: fuelCells[i].center)
                }
                tractor = nil
            }
        }
    }

    private func gateBlocks(_ p: Vec2) -> Bool {
        guard gatesBlocking else { return false }
        for g in level.gates where p.x >= g.minCorner.x && p.x <= g.maxCorner.x && p.y >= g.minCorner.y + 26 && p.y <= g.maxCorner.y - 26 {
            return true
        }
        return false
    }

    private func blocked(_ p: Vec2) -> Bool { level.isSolid(p) || gateBlocks(p) }

    private func updateBullets(dt: Double) {
        var i = 0
        while i < bullets.count {
            var b = bullets[i]
            b.position += b.velocity * dt
            b.life -= dt
            var remove = b.life <= 0
            if !remove && blocked(b.position) {
                remove = true
                events.append(.bulletHitRock(b.position, level.normal(b.position - b.velocity.normalized * 4), hostile: b.hostile))
            }
            if !remove {
                if b.hostile {
                    if phase == .playing && ship.alive && b.position.distance(to: ship.position) < 14 {
                        remove = true
                        if ship.shield {
                            events.append(.shieldBlocked(b.position))
                        } else {
                            killShip()
                        }
                    }
                } else {
                    remove = hitTargets(b)
                }
            }
            if remove { bullets.remove(at: i) } else { bullets[i] = b; i += 1 }
        }
    }

    private func hitTargets(_ b: Bullet) -> Bool {
        for i in turrets.indices where turrets[i].alive {
            if b.position.distance(to: turrets[i].center) < Turret.radius {
                turrets[i].alive = false
                events.append(.turretDestroyed(turrets[i].center, turrets[i].normal))
                addScore(750, at: turrets[i].center)
                return true
            }
        }
        if var r = reactor, !r.destroyed, b.position.distance(to: r.center) < Reactor.radius {
            r.hitFlash = 0.18
            if !r.critical {
                r.heat += 1
                r.powerDip = max(1.2, 3.2 - 0.4 * Double(loop))
                if r.heat >= Double(r.limit) {
                    r.critical = true
                    r.countdown = Game.meltdownTime
                    lastTick = Int(Game.meltdownTime)
                    events.append(.reactorCritical(r.center))
                }
            }
            reactor = r
            events.append(.reactorHit(b.position, r.heatFraction))
            return true
        }
        for i in fuelCells.indices where fuelCells[i].alive {
            if b.position.distance(to: fuelCells[i].center) < FuelCell.radius {
                fuelCells[i].alive = false
                events.append(.fuelCellDestroyed(fuelCells[i].center))
                addScore(150, at: fuelCells[i].center)
                return true
            }
        }
        for i in switches.indices where b.position.distance(to: switches[i].center) < SwitchPanel.radius {
            switches[i].flash = 0.4
            let wasShut = gateTimer <= 0
            gateTimer = Game.gateOpenTime
            events.append(.switchHit(switches[i].center))
            if wasShut { events.append(.gatesOpened) }
            addScore(50, at: switches[i].center)
            return true
        }
        return false
    }

    private func updateTurrets(dt: Double) {
        let offline = (reactor?.powerDip ?? 0) > 0 || (reactor?.critical ?? false)
        let range = 560.0
        for i in turrets.indices where turrets[i].alive {
            var t = turrets[i]
            t.flash = max(0, t.flash - dt)
            t.cooldown -= dt
            let target = ship.position
            let to = target - t.pivot
            let dist = to.length
            let canSee = ship.alive && phase == .playing && dist < range
                && to.normalized.dot(t.normal) > 0.05 && level.lineIsClear(t.pivot + t.normal * 6, target)
            if canSee {
                // Lead the target a little on later planets.
                let speed = 220 + 25 * aggression
                let lead = aggression >= 1.2 ? ship.velocity * (dist / speed) * 0.6 : .zero
                let aim = (to + lead).angle
                let diff = wrapAngle(aim - t.barrelAngle)
                let turn = 2.2 * dt
                t.barrelAngle = wrapAngle(t.barrelAngle + clamp(diff, -turn, turn))
                // Never point into the rock it sits on.
                let rel = wrapAngle(t.barrelAngle - t.normal.angle)
                let lim = 1.45
                if abs(rel) > lim { t.barrelAngle = wrapAngle(t.normal.angle + (rel > 0 ? lim : -lim)) }
                if t.cooldown <= 0 && abs(diff) < 0.2 && !offline {
                    let spread = rng.range(-0.07, 0.07)
                    let dir = Vec2.fromAngle(t.barrelAngle + spread)
                    let muzzle = t.pivot + dir * 18
                    bullets.append(Bullet(position: muzzle, velocity: dir * speed, life: 3.2, hostile: true))
                    events.append(.turretFired(muzzle, t.barrelAngle))
                    t.flash = 0.12
                    t.cooldown = (1.4 + rng.range(0, 1.8)) / aggression
                }
            } else if t.cooldown < 0 {
                t.cooldown = 0.3
            }
            turrets[i] = t
        }
    }

    private func updateWorld(dt: Double) {
        for i in switches.indices { switches[i].flash = max(0, switches[i].flash - dt) }

        // Gates
        if gateTimer > 0 {
            let before = gateTimer
            gateTimer -= dt
            if before > 2.5 && gateTimer <= 2.5 { events.append(.gatesClosing) }
            if gateTimer <= 0 { events.append(.gatesClosed) }
        }
        let wantOpen = gateTimer > 0 ? 1.0 : 0.0
        gateOpenAmount += clamp(wantOpen - gateOpenAmount, -dt * 3, dt * 3)

        // Reactor
        if var r = reactor, !r.destroyed {
            r.powerDip = max(0, r.powerDip - dt)
            r.hitFlash = max(0, r.hitFlash - dt)
            if r.critical {
                r.countdown -= dt
                let tick = Int(ceil(r.countdown))
                if tick != lastTick && tick >= 0 {
                    lastTick = tick
                    events.append(.countdownTick(tick))
                }
                if r.countdown <= 0 {
                    r.destroyed = true
                    planetLost = true
                    events.append(.planetDestroyed(r.center))
                    reactor = r
                    if phase == .playing { killShip() }
                    return
                }
            } else {
                r.heat = max(0, r.heat - dt * 0.35)
            }
            reactor = r
        }
        escapeWarned = max(0, escapeWarned - dt)
    }

    private func checkCollisions() {
        guard ship.alive else { return }
        for p in ship.hullPoints where blocked(p) {
            killShip()
            return
        }
        // Objects
        for t in turrets where t.alive && ship.position.distance(to: t.center) < Turret.radius + 10 {
            killShip(); return
        }
        if let r = reactor, !r.destroyed, ship.position.distance(to: r.center) < Reactor.radius + 8 {
            killShip(); return
        }
        for c in fuelCells where c.alive && ship.position.distance(to: c.center) < FuelCell.radius + 9 {
            killShip(); return
        }
        if !pod.attached && pod.alive && ship.position.distance(to: pod.position) < Pod.radius + 10 {
            killShip(); return
        }
        // The core itself
        if pod.attached {
            let r = Pod.radius - 2
            let probes = [Vec2(0, 0), Vec2(r, 0), Vec2(-r, 0), Vec2(0, r), Vec2(0, -r),
                          Vec2(r * 0.7, r * 0.7), Vec2(-r * 0.7, r * 0.7), Vec2(r * 0.7, -r * 0.7), Vec2(-r * 0.7, -r * 0.7)]
            var hit = probes.contains { blocked(pod.position + $0) }
            if !hit {
                hit = turrets.contains { $0.alive && $0.center.distance(to: pod.position) < Turret.radius + Pod.radius - 3 }
                    || (reactor.map { !$0.destroyed && $0.center.distance(to: pod.position) < Reactor.radius + Pod.radius - 4 } ?? false)
                    || fuelCells.contains { $0.alive && $0.center.distance(to: pod.position) < FuelCell.radius + Pod.radius - 3 }
            }
            if hit { killShip() }
        }
    }

    private func checkEscape() {
        let ceiling = level.worldHeight + 110
        guard ship.position.y > ceiling else { return }
        if pod.attached || (reactor?.critical ?? false) {
            completeLevel()
        } else {
            ship.position.y = ceiling
            ship.velocity.y = min(ship.velocity.y, -20)
            if escapeWarned <= 0 {
                events.append(.escapeBlocked)
                escapeWarned = 2
            }
        }
    }

    private func killShip() {
        guard ship.alive else { return }
        ship.alive = false
        ship.thrust = 0
        ship.shield = false
        tractor = nil
        var podPos = Vec2(-1, -1)
        if pod.attached {
            pod.alive = false
            podPos = pod.position
            events.append(.podLost(pod.position))
        }
        events.append(.shipDestroyed(ship.position, podPos))
        phase = .dying
        phaseTime = 0
    }

    private func afterDeath() {
        if lives <= 0 {
            phase = .gameOver
            phaseTime = 0
            events.append(.gameOver)
            return
        }
        lives -= 1
        fuel = max(fuel, 400)
        if planetLost {
            nextLevel()
        } else {
            spawnShip()
            phase = .playing
            phaseTime = 0
            events.append(.respawned)
        }
    }

    private func completeLevel() {
        let critical = reactor?.critical ?? false
        let core = pod.attached
        let coreBonus = core ? 2000 + 500 * levelNumber : 0
        let reactorBonus = critical ? 3000 + (core ? 2000 : 0) : 0
        let killed = turrets.filter { !$0.alive }.count
        summary = LevelSummary(planet: level.def.name, coreBonus: coreBonus, reactorBonus: reactorBonus,
                               gunsDestroyed: killed, gunsTotal: gunsAtStart,
                               coreRecovered: core, planetDestroyed: critical)
        addScore(coreBonus + reactorBonus, at: ship.position)
        if critical, var r = reactor {
            r.destroyed = true
            reactor = r
            events.append(.planetDestroyed(r.center))
        }
        events.append(.levelComplete(summary!))
        phase = .levelComplete
        phaseTime = 0
        tractor = nil
        ship.thrust = 1
    }

    private func nextLevel() {
        var next = levelIndex + 1
        if next >= levels.count {
            next = 0
            loop += 1
        }
        load(levelIndex: next)
    }

    private func addScore(_ points: Int, at p: Vec2) {
        guard points > 0 else { return }
        score += points
        events.append(.scored(p, points))
        while score >= nextExtraLife {
            nextExtraLife += Game.extraLifeEvery
            lives += 1
            events.append(.extraLife)
        }
    }

    // MARK: Test hooks

    /// Places the ship directly (used by tests and the screenshot harness).
    public func debugPlaceShip(at p: Vec2, velocity: Vec2 = .zero, angle: Double = .pi / 2) {
        ship.position = p
        ship.velocity = velocity
        ship.angle = angle
    }

    public func debugAttachPod() {
        pod.attached = true
        pod.position = ship.position - Vec2(0, Game.rodLength)
        pod.velocity = ship.velocity
        pod.rodLength = Game.rodLength
    }

    public func debugSetReactorCritical() {
        guard var r = reactor else { return }
        r.critical = true
        r.countdown = Game.meltdownTime
        reactor = r
    }

    public func debugOpenGates() {
        gateTimer = Game.gateOpenTime
        gateOpenAmount = 1
    }
}
