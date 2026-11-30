import XCTest
@testable import ThrustCore

final class LevelTests: XCTestCase {
    func testEveryLevelParses() throws {
        for def in LevelLibrary.all {
            XCTAssertNoThrow(try Level(def), def.name)
        }
    }

    func testEveryLevelHasCoreReactorAndGuns() throws {
        for def in LevelLibrary.all {
            let level = try Level(def)
            let kinds = level.spawns.map(\.kind)
            XCTAssertEqual(kinds.filter { $0 == .pod }.count, 1, "\(def.name) needs exactly one core")
            XCTAssertEqual(kinds.filter { $0 == .reactor }.count, 1, "\(def.name) needs exactly one reactor")
            XCTAssertGreaterThan(kinds.filter { $0 == .turret }.count, 0, "\(def.name) needs guns")
            if !level.gates.isEmpty {
                XCTAssertGreaterThan(kinds.filter { $0 == .switchPanel }.count, 0, "\(def.name) has gates but no switch")
            }
        }
    }

    func testStartIsInOpenSky() throws {
        for def in LevelLibrary.all {
            let level = try Level(def)
            XCTAssertFalse(level.isSolid(level.startPosition), def.name)
            XCTAssertGreaterThan(level.distance(level.startPosition), 40, def.name)
        }
    }

    /// Flood fill through cells that are not solid rock: the core and every object must be reachable from the sky.
    func testObjectsReachableFromSky() throws {
        for def in LevelLibrary.all {
            let level = try Level(def)
            let w = level.width, h = level.height
            var seen = [Bool](repeating: false, count: w * h)
            var queue = [(Int, Int)]()
            for x in 0..<w where level.shape(x, h - 1) == .empty {
                queue.append((x, h - 1)); seen[(h - 1) * w + x] = true
            }
            while let (x, y) = queue.popLast() {
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, nx < w, ny >= 0, ny < h, !seen[ny * w + nx] else { continue }
                    guard level.shape(nx, ny) != .full else { continue }
                    seen[ny * w + nx] = true
                    queue.append((nx, ny))
                }
            }
            for s in level.spawns {
                XCTAssertTrue(seen[s.cellY * w + s.cellX], "\(def.name): \(s.kind) at \(s.cellX),\(s.cellY) is sealed in")
            }
        }
    }

    func testDistanceFieldSigns() throws {
        let level = try Level(LevelLibrary.all[0])
        XCTAssertLessThan(level.distance(Vec2(32, 32)), 0, "deep rock is negative")
        XCTAssertGreaterThan(level.distance(level.startPosition), 0, "sky is positive")
        // Every outline segment's midpoint sits on (or very near) the zero contour.
        for s in level.boundary.prefix(60) {
            let mid = (s.a + s.b) * 0.5
            XCTAssertLessThan(abs(level.distance(mid)), 3.5)
        }
    }

    func testSlopesAreSolidOnTheRightSide() throws {
        let def = LevelDef(name: "T", tagline: "", rows: ["..", "/\\", "##"], gravity: 50, aggression: 1,
                           reactorLimit: 5, palette: 0, dark: false)
        let level = try Level(def)
        let c = Level.cellSize
        // '/' cell (0,1): solid bottom-right
        XCTAssertTrue(level.isSolid(Vec2(c * 0.8, c * 1.2)))
        XCTAssertFalse(level.isSolid(Vec2(c * 0.2, c * 1.8)))
        // '\' cell (1,1): solid bottom-left
        XCTAssertTrue(level.isSolid(Vec2(c * 1.2, c * 1.2)))
        XCTAssertFalse(level.isSolid(Vec2(c * 1.8, c * 1.8)))
    }
}

final class GameTests: XCTestCase {
    func testShipFallsUnderGravity() {
        let game = Game(seed: 1)
        let y0 = game.ship.position.y
        for _ in 0..<60 { game.step(InputState(), dt: 1.0 / 120) }
        XCTAssertLessThan(game.ship.position.y, y0)
        XCTAssertLessThan(game.ship.velocity.y, 0)
    }

    func testThrustUsesFuelAndClimbs() {
        let game = Game(seed: 1)
        let f0 = game.fuel
        for _ in 0..<120 { game.step(InputState(thrust: 1), dt: 1.0 / 120) }
        XCTAssertLessThan(game.fuel, f0)
        XCTAssertGreaterThan(game.ship.velocity.y, 0)
    }

    func testRodKeepsLength() {
        let game = Game(seed: 1)
        game.debugPlaceShip(at: Vec2(game.level.worldWidth / 2, game.level.worldHeight + 40))
        game.debugAttachPod()
        for i in 0..<600 {
            game.step(InputState(turn: i < 300 ? 1 : -1, thrust: 0.6), dt: 1.0 / 120)
        }
        guard game.ship.alive else { return }
        let d = game.ship.position.distance(to: game.pod.position)
        XCTAssertEqual(d, Game.rodLength, accuracy: 1.0)
    }

    func testCrashIntoRockKillsShip() {
        let game = Game(seed: 1)
        game.debugPlaceShip(at: Vec2(100, 64 * 12 + 20), velocity: Vec2(0, -300))
        for _ in 0..<60 { game.step(InputState(), dt: 1.0 / 120) }
        XCTAssertFalse(game.ship.alive)
        XCTAssertEqual(game.phase, .dying)
    }

    func testTractorPicksUpCore() {
        let game = Game(seed: 1)
        let above = game.pod.position + Vec2(0, Game.rodLength)
        for _ in 0..<60 {
            game.debugPlaceShip(at: above)
            game.step(InputState(shield: true), dt: 1.0 / 120)
        }
        XCTAssertTrue(game.pod.attached)
    }

    func testCannotLeaveWithoutCore() {
        let game = Game(seed: 1)
        game.debugPlaceShip(at: Vec2(200, game.level.worldHeight + 100), velocity: Vec2(0, 200))
        for _ in 0..<30 { game.step(InputState(thrust: 1), dt: 1.0 / 120) }
        XCTAssertEqual(game.phase, .playing)
        XCTAssertLessThanOrEqual(game.ship.position.y, game.level.worldHeight + 111)
    }

    func testLeavingWithCoreCompletesPlanet() {
        let game = Game(seed: 1)
        game.debugPlaceShip(at: Vec2(200, game.level.worldHeight + 100), velocity: Vec2(0, 200))
        game.debugAttachPod()
        for _ in 0..<30 { game.step(InputState(thrust: 1), dt: 1.0 / 120) }
        XCTAssertEqual(game.phase, .levelComplete)
        XCTAssertGreaterThan(game.score, 0)
        for _ in 0..<(120 * 6) { game.step(InputState(), dt: 1.0 / 120) }
        XCTAssertEqual(game.level.def.name, LevelLibrary.all[1].name)
    }

    func testReactorMeltdownAfterEnoughHits() {
        let game = Game(seed: 1)
        game.debugSetReactorCritical()
        XCTAssertEqual(game.reactor?.critical, true)
        game.debugPlaceShip(at: Vec2(200, game.level.worldHeight + 100), velocity: Vec2(0, 200))
        for _ in 0..<30 { game.step(InputState(thrust: 1), dt: 1.0 / 120) }
        XCTAssertEqual(game.phase, .levelComplete, "a melting reactor lets you leave without the core")
    }

    func testHighScoresInsertAndTrim() {
        let store = HighScoreStore(url: nil)
        XCTAssertEqual(store.insert(HighScoreEntry(initials: "abcd", score: 99_999, planet: 3)), 0)
        XCTAssertEqual(store.entries.first?.initials, "ABC")
        XCTAssertEqual(store.entries.count, HighScoreStore.capacity)
        XCTAssertNil(store.insert(HighScoreEntry(initials: "LOW", score: 1, planet: 1)))
    }
}
