import XCTest
@testable import ThrustCore

final class LevelAndSpriteTests: XCTestCase {
    func testAllSixBBCLevelsExistAndBuildSDF() {
        XCTAssertEqual(LevelLibrary.all.count, 6)
        for (i, def) in LevelLibrary.all.enumerated() {
            let level = Level(def)
            XCTAssertEqual(level.def.name, "Level \(i)")
            XCTAssertFalse(def.spawnPoints.isEmpty)
            XCTAssertFalse(def.turrets.isEmpty)
            XCTAssertFalse(def.fuel.isEmpty)
            XCTAssertEqual(level.sdfWidth, 256)
            XCTAssertGreaterThan(level.sdfHeight, 250)
            // Start point in open sky should have positive signed distance
            let sp = def.spawnPoints[0]
            let hdStart = level.toHD(Vec2(sp.midpointX, sp.midpointY))
            XCTAssertGreaterThan(level.signedDistance(hdStart), 0, "\(def.name) start should be in open sky")
            // Deep cavern rock below floor should be solid
            let hdRock = level.toHD(Vec2(20, level.maxYUnits - 20))
            XCTAssertLessThan(level.signedDistance(hdRock), 0, "\(def.name) rock should be negative in SDF")
        }
    }

    func testBBCSpritesAndFontDecodedCleanly() {
        XCTAssertEqual(BBCSprites.ships.count, 32)
        for (i, sh) in BBCSprites.ships.enumerated() {
            XCTAssertFalse(sh.mask.isEmpty, "Ship \(i) mask should not be empty")
            XCTAssertGreaterThan(sh.centerX, 0)
            XCTAssertGreaterThan(sh.centerY, 0)
        }
        XCTAssertEqual(BBCSprites.fuel.width, 16)
        XCTAssertEqual(BBCSprites.fuel.height, 14)
        XCTAssertEqual(BBCSprites.powerPlant.width, 20)
        XCTAssertEqual(BBCSprites.pod.width, 11)
        XCTAssertEqual(BBCSprites.podStand.height, 19)
        XCTAssertEqual(BBCFont.glyphs.count, 41)
    }
}

final class Physics6502Tests: XCTestCase {
    func testRotationUsesThreeOfEveryFourTicksAndWraps32Steps() {
        let p = Physics6502(x: 112, y: 401, angle: 0, level: 0)
        // Slot 0 skips rotation
        p.tickStep(PhysicsInput(rotate: 1))
        XCTAssertEqual(p.state.angle, 0)
        // Slots 1, 2, 3 rotate
        p.tickStep(PhysicsInput(rotate: 1))
        XCTAssertEqual(p.state.angle, 1)
        p.tickStep(PhysicsInput(rotate: 1))
        XCTAssertEqual(p.state.angle, 2)
        p.tickStep(PhysicsInput(rotate: 1))
        XCTAssertEqual(p.state.angle, 3)

        // Wrap anticlockwise from 3 -> 0
        p.tickStep(PhysicsInput(rotate: -1)) // slot 4 skips
        XCTAssertEqual(p.state.angle, 3)
        p.tickStep(PhysicsInput(rotate: -1))
        XCTAssertEqual(p.state.angle, 2)
    }

    func testGravityAndReverseGravityDirection() {
        let normal = Physics6502(x: 112, y: 401, angle: 0, level: 0, reverseGravity: false)
        normal.tickStep(PhysicsInput())
        XCTAssertGreaterThan(normal.state.forceY, 0, "Normal gravity pulls +y (downward)")

        let rev = Physics6502(x: 112, y: 401, angle: 16, level: 0, reverseGravity: true)
        rev.tickStep(PhysicsInput())
        XCTAssertLessThan(rev.state.forceY, 0, "Reverse gravity pulls -y (upward)")
    }

    func testPodAttachmentSeparatesShipAndPodAndAppliesTorque() {
        let p = Physics6502(x: 143, y: 420, angle: 8, level: 0) // facing right
        p.attachPod(podWorldX: 144, podWorldY: 446)
        XCTAssertTrue(p.state.podAttached)
        XCTAssertGreaterThan(hypot(p.state.shipX - p.state.podX, p.state.shipY - p.state.podY), 10)
        for _ in 0..<40 {
            p.tickStep(PhysicsInput(thrust: true))
        }
        XCTAssertNotEqual(p.state.pod.angularVelocity, 0, "Off-axis thrust should spin the pendulum")
    }
}

final class Game6502Tests: XCTestCase {
    func testFuelSiphonAndDrainAward() {
        let g = Game(seed: 1, startLevel: 0)
        g.debugSkipTeleport()
        let fuelPos = g.level.def.fuel[0]
        g.debugPlaceShip(at: Vec2(fuelPos.x, fuelPos.y - 12), angle: 0)
        let startFuel = g.fuel
        let startScore = g.score

        // Siphon over 26 game ticks (~0.85s) holding shield
        for _ in 0..<55 {
            g.step(InputState(shield: true), dt: 1.0 / 60.0)
            g.debugPlaceShip(at: Vec2(fuelPos.x, fuelPos.y - 12), angle: 0)
        }
        XCTAssertGreaterThan(g.fuel, startFuel, "Fuel should increase while siphoning")
        XCTAssertEqual(g.score, startScore + Game.scoreFuelCollected)
        XCTAssertTrue(g.destroyedFuel.contains(0))
    }

    func testDoorsSlideStepChevronOpenWhenTriggered() {
        for idx in 3...5 {
            let g = Game(seed: 2, startLevel: idx)
            g.debugSkipTeleport()
            let cfg = g.level.def.doorConfig!
            let closedPoly = g.doorState.polygon(config: cfg, camX: 0, camY: 0)!
            let closedMaxX = closedPoly.map(\.x).max() ?? 0

            g.debugTriggerDoor()
            for _ in 0..<45 {
                g.step(InputState(), dt: 1.0 / 30.0)
            }
            XCTAssertEqual(g.doorState.counterB, cfg.threshold, "Door counterB should reach open threshold on level \(idx)")
            let openedPoly = g.doorState.polygon(config: cfg, camX: 0, camY: 0)
            if cfg.type == .step {
                XCTAssertNil(openedPoly, "Step door on level \(idx) returns nil when fully open")
            } else {
                let openMaxX = openedPoly?.map(\.x).max() ?? 0
                XCTAssertLessThan(openMaxX, closedMaxX - 40, "Door on level \(idx) should retract cleanly when open")
            }
        }
    }

    func testScrollDeadZoneTracksMidpoint() {
        let cfg = ScrollConfig.bbcDefault()
        var sc = ScrollState.create(midpointX: 112, midpointY: 401, config: cfg)
        let initial = sc.windowPos
        // Inside dead zone -> stays stationary
        sc.update(midpointWorld: Vec2(114, 403), config: cfg)
        XCTAssertEqual(sc.windowPos, initial)
        // Far outside right edge -> scrolls right
        sc.update(midpointWorld: Vec2(170, 401), config: cfg)
        XCTAssertGreaterThan(sc.windowPos.x, initial.x)
    }

    func testCollisionBufferDetectsTerrain() {
        let g = Game(seed: 3, startLevel: 0)
        g.debugSkipTeleport()
        // Place ship deep inside left terrain wall of Level 0 (x=40, y=500)
        g.debugPlaceShip(at: Vec2(40, 500), angle: 0)
        g.step(InputState(), dt: 1.0 / 60.0)
        XCTAssertEqual(g.lastCollision, .terrain)
        XCTAssertNotNil(g.deathSequence, "Hitting terrain should start death sequence")
    }

    func testLevelCycleModifiersOrder() {
        let g = Game(seed: 4, startLevel: 5)
        XCTAssertFalse(g.reverseGravity)
        XCTAssertFalse(g.invisibleLandscape)

        g.toggleCycleModifiers()
        XCTAssertTrue(g.reverseGravity)
        XCTAssertFalse(g.invisibleLandscape)

        g.toggleCycleModifiers()
        XCTAssertFalse(g.reverseGravity)
        XCTAssertTrue(g.invisibleLandscape)

        g.toggleCycleModifiers()
        XCTAssertTrue(g.reverseGravity)
        XCTAssertTrue(g.invisibleLandscape)

        g.toggleCycleModifiers()
        XCTAssertFalse(g.reverseGravity)
        XCTAssertFalse(g.invisibleLandscape)
    }

    func testBBCRendererProducesValid320x256Pixels() {
        let g = Game(seed: 5, startLevel: 0)
        g.debugSkipTeleport()
        let r = BBCRenderer()
        r.render(game: g)
        XCTAssertEqual(r.pixels.count, 320 * 256 * 4)
        let nonBlackCount = stride(from: 0, to: r.pixels.count, by: 4).filter {
            r.pixels[$0] > 0 || r.pixels[$0 + 1] > 0 || r.pixels[$0 + 2] > 0
        }.count
        XCTAssertGreaterThan(nonBlackCount, 500, "BBC Micro framebuffer should draw status bar, ship, terrain, and stars")
    }
}
