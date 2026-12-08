// Ported verbatim from James Randall's MIT-licensed ts-thrust (`src/physics.ts`)
// derived from Kieran Connell's 6502 disassembly of Jeremy C. Smith's 1986 BBC Micro Thrust.

import Foundation

public struct PhysicsInput: Sendable {
    public var thrust: Bool
    /// -1 = anticlockwise, 0 = none, +1 = clockwise (matching 6502 step index 0..31).
    public var rotate: Int
    public var shield: Bool

    public init(thrust: Bool = false, rotate: Int = 0, shield: Bool = false) {
        self.thrust = thrust
        self.rotate = rotate
        self.shield = shield
    }
}

public struct PodPhysicsState: Sendable {
    public var x: Double = 0
    public var y: Double = 0
    public var angleShipToPod: Int = 0
    public var angleFrac: Double = 0
    public var angularVelocity: Double = 0
    public var tetherIndex: Int = Physics6502.tetherTopNibbleIndex

    public init() {}
}

public struct ThrustPhysicsState: Sendable {
    /// Position of the ship (or midpoint when pod attached) in 6502 world units (y down).
    public var x: Double = 0
    public var y: Double = 0
    public var vx: Double = 0
    public var vy: Double = 0
    /// Discrete 32-step angle (0 = up, 8 = right, 16 = down, 24 = left).
    public var angle: Int = 0
    public var forceX: Double = 0
    public var forceY: Double = 0

    public var podAttached: Bool = false
    public var pod = PodPhysicsState()

    public var shipX: Double = 0
    public var shipY: Double = 0
    public var podX: Double = 0
    public var podY: Double = 0

    public var level: Int = 0
    public var reverseGravity: Bool = false
}

/// Faithful Q7.8 / fixed-timestep 6502 Thrust physics model (~33.33 Hz ticks, 6/16 active force slots).
public final class Physics6502 {
    private static let angleToYInt: [Int] = [
        0xFD, 0xFD, 0xFD, 0xFD, 0xFE, 0xFE, 0xFF, 0xFF,
        0x00, 0x00, 0x00, 0x01, 0x01, 0x02, 0x02, 0x02,
        0x02, 0x02, 0x02, 0x02, 0x01, 0x01, 0x00, 0x00,
        0x00, 0xFF, 0xFF, 0xFE, 0xFE, 0xFD, 0xFD, 0xFD,
    ]
    private static let angleToYFrac: [Int] = [
        0x80, 0x8D, 0xB1, 0xEC, 0x3C, 0x9D, 0x0C, 0x84,
        0x00, 0x7C, 0xF4, 0x63, 0xC4, 0x14, 0x4F, 0x73,
        0x80, 0x73, 0x4F, 0x14, 0xC4, 0x63, 0xF4, 0x7C,
        0x00, 0x84, 0x0C, 0x9D, 0x3C, 0xEC, 0xB1, 0x8D,
    ]
    private static let angleToXInt: [Int] = [
        0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x01, 0x01,
        0x01, 0x01, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00,
        0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE, 0xFE, 0xFE,
        0xFE, 0xFE, 0xFE, 0xFE, 0xFF, 0xFF, 0xFF, 0xFF,
    ]
    private static let angleToXFrac: [Int] = [
        0x00, 0x3E, 0x7A, 0xB1, 0xE2, 0x0A, 0x27, 0x39,
        0x40, 0x39, 0x27, 0x0A, 0xE2, 0xB1, 0x7A, 0x3E,
        0x00, 0xC2, 0x86, 0x4F, 0x1E, 0xF6, 0xD9, 0xC7,
        0xC0, 0xC7, 0xD9, 0xF6, 0x1E, 0x4F, 0x86, 0xC2,
    ]

    @inline(__always)
    private static func q78ToFloat(_ intByte: Int, _ fracByte: Int) -> Double {
        let signed = intByte > 0x7F ? intByte - 256 : intByte
        return Double(signed) + Double(fracByte) / 256.0
    }

    public static let angleY: [Double] = (0..<32).map { q78ToFloat(angleToYInt[$0], angleToYFrac[$0]) }
    public static let angleX: [Double] = (0..<32).map { q78ToFloat(angleToXInt[$0], angleToXFrac[$0]) }

    private static let levelGravityFrac: [Int] = [0x05, 0x07, 0x09, 0x0B, 0x0C, 0x0D]
    public static let originalFrameS: Double = 3.0 / 100.0
    private static let massShiftShip = 4
    private static let massShiftShipAndPod = 5
    private static let dragXPerStep: Double = 1.0 - 1.0 / 64.0
    private static let dragYPerStep: Double = 1.0 - 1.0 / 256.0
    private static let angularDragPerStep: Double = 1.0 - 1.0 / 64.0
    public static let tetherTopNibbleIndex = 14
    private static let lookupTopNibble: [Int] = [
        0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80,
        0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0,
    ]
    private static let activeSlots: Set<Int> = [0, 3, 5, 8, 11, 13]
    private static let torqueSkipSlots: Set<Int> = [3, 11]

    public var state: ThrustPhysicsState
    private var accumulator: Double = 0
    private var tickCounter: Int = 0

    public init(x: Double = 0, y: Double = 0, angle: Int = 0, level: Int = 0, reverseGravity: Bool = false) {
        var s = ThrustPhysicsState()
        s.x = x
        s.y = y
        s.shipX = x
        s.shipY = y
        s.podX = x
        s.podY = y
        s.angle = angle & 0x1F
        s.level = level
        s.reverseGravity = reverseGravity
        self.state = s
    }

    public var gravityPerStep: Double {
        let idx = min(max(0, state.level), Self.levelGravityFrac.count - 1)
        let gravFrac = Self.levelGravityFrac[idx]
        if state.reverseGravity {
            return Self.q78ToFloat(0xFF, gravFrac ^ 0xFF)
        }
        return Double(gravFrac) / 256.0
    }

    private var massShift: Int {
        state.podAttached ? Self.massShiftShipAndPod : Self.massShiftShip
    }

    public var angleRadians: Double {
        (Double(state.angle) / 32.0) * .pi * 2.0
    }

    public func update(dtSeconds: Double, input: PhysicsInput) {
        let dt = min(dtSeconds, 0.1)
        accumulator += dt
        while accumulator >= Self.originalFrameS {
            accumulator -= Self.originalFrameS
            tickStep(input)
        }
        derivePositions()
    }

    public func tickStep(_ input: PhysicsInput) {
        let slot = tickCounter & 0x0F
        tickCounter = (tickCounter + 1) & 0xFF

        if (slot & 0x03) != 0 && input.rotate != 0 {
            state.angle = ((state.angle + input.rotate) + 32) & 0x1F
        }

        if Self.activeSlots.contains(slot) {
            let angleIdx = state.angle & 0x1F
            state.forceY += gravityPerStep

            if input.thrust {
                let scale = Double(1 << massShift)
                state.forceY += Self.angleY[angleIdx] / scale
                state.forceX += Self.angleX[angleIdx] / scale
            }

            if state.podAttached && input.thrust && !Self.torqueSkipSlots.contains(slot) {
                applyThrustTorque(angleIdx)
            }

            if state.podAttached {
                state.pod.angularVelocity *= Self.angularDragPerStep
            }

            state.forceX *= Self.dragXPerStep
            state.forceY *= Self.dragYPerStep
        }

        state.vx = state.forceX
        state.vy = state.forceY
        state.x += state.forceX
        state.y += state.forceY

        if state.podAttached {
            integrateAngularVelocity()
        }

        derivePositions()
    }

    private func applyThrustTorque(_ angleIdx: Int) {
        let diffAngle = (angleIdx - state.pod.angleShipToPod) & 0x1F
        let tangentialForce = Self.angleX[diffAngle] * 8.0
        state.pod.angularVelocity += tangentialForce / 2.0
    }

    private func integrateAngularVelocity() {
        state.pod.angleFrac += state.pod.angularVelocity
        while state.pod.angleFrac >= 256.0 {
            state.pod.angleFrac -= 256.0
            state.pod.angleShipToPod = (state.pod.angleShipToPod + 1) & 0x1F
        }
        while state.pod.angleFrac < 0.0 {
            state.pod.angleFrac += 256.0
            state.pod.angleShipToPod = (state.pod.angleShipToPod - 1 + 32) & 0x1F
        }
    }

    public func calculateTetherDelta() -> (dx: Double, dy: Double) {
        let frac = Int(state.pod.angleFrac) & 0xFF
        let fracPlusEight = frac + 8
        let carry = fracPlusEight > 0xFF ? 1 : 0
        let topNibble = fracPlusEight & 0xF0
        var y = (state.pod.angleShipToPod + carry) & 0x1F

        var dxAcc = Self.angleX[y]
        var dyAcc = Self.angleY[y]

        if state.pod.tetherIndex >= 0 {
            for x in stride(from: min(state.pod.tetherIndex, Self.tetherTopNibbleIndex), through: 0, by: -1) {
                if topNibble == Self.lookupTopNibble[x] {
                    y = (y + 1) & 0x1F
                }
                dxAcc += Self.angleX[y]
                dyAcc += Self.angleY[y]
            }
        }
        return (dxAcc / 4.0, dyAcc / 4.0)
    }

    public func derivePositions() {
        if !state.podAttached {
            state.shipX = state.x
            state.shipY = state.y
            state.podX = state.x
            state.podY = state.y
            return
        }
        let (dx, dy) = calculateTetherDelta()
        state.shipX = state.x + dx
        state.shipY = state.y + dy
        state.podX = state.x - dx
        state.podY = state.y - dy
    }

    public func attachPod(podWorldX: Double, podWorldY: Double) {
        let actualMidX = (state.shipX + podWorldX) / 2.0
        let actualMidY = (state.shipY + podWorldY) / 2.0
        let targetDx = state.shipX - actualMidX
        let targetDy = state.shipY - actualMidY

        state.pod.tetherIndex = Self.tetherTopNibbleIndex
        state.podAttached = true
        state.pod.angleShipToPod = 0
        state.pod.angleFrac = 0

        var stepHi = 0x0A
        var stepLo = 0xAB

        for _ in 0..<7 {
            var bestDist = Double.infinity
            var bestAngle = state.pod.angleShipToPod
            var bestFrac = state.pod.angleFrac

            for _ in 0..<3 {
                let (dx, dy) = calculateTetherDelta()
                let dist = abs(dx - targetDx) + abs(dy - targetDy)
                if dist < bestDist {
                    bestDist = dist
                    bestAngle = state.pod.angleShipToPod
                    bestFrac = state.pod.angleFrac
                }
                let newFrac = Int(state.pod.angleFrac) + stepLo
                let carry = newFrac >= 256 ? 1 : 0
                state.pod.angleFrac = Double(newFrac & 0xFF)
                state.pod.angleShipToPod = (state.pod.angleShipToPod + stepHi + carry) & 0x1F
            }

            state.pod.angleShipToPod = bestAngle
            state.pod.angleFrac = bestFrac

            let combined = (stepHi << 8) | stepLo
            let halved = combined >> 1
            stepHi = (halved >> 8) & 0xFF
            stepLo = halved & 0xFF

            let newFrac = Int(state.pod.angleFrac) - stepLo
            if newFrac < 0 {
                state.pod.angleFrac = Double((newFrac + 256) & 0xFF)
                state.pod.angleShipToPod = (state.pod.angleShipToPod - stepHi - 1 + 32) & 0x1F
            } else {
                state.pod.angleFrac = Double(newFrac & 0xFF)
                state.pod.angleShipToPod = (state.pod.angleShipToPod - stepHi + 32) & 0x1F
            }
        }

        let (dx, dy) = calculateTetherDelta()
        state.x = state.shipX - dx
        state.y = state.shipY - dy
        state.forceX /= 2.0
        state.forceY /= 2.0
        state.pod.angularVelocity = 0
        derivePositions()
    }

    public func detachPod() {
        guard state.podAttached else { return }
        state.x = state.shipX
        state.y = state.shipY
        state.podAttached = false
        state.pod.angularVelocity = 0
        state.pod.angleFrac = 0
        derivePositions()
    }

    public func resetMotion() {
        state.vx = 0
        state.vy = 0
        state.forceX = 0
        state.forceY = 0
        state.pod.angularVelocity = 0
        state.pod.angleFrac = 0
        accumulator = 0
    }

    public func setLevel(_ level: Int) {
        state.level = min(max(0, level), 5)
    }
}
