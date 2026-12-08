// Ported from James Randall's MIT-licensed ts-thrust (`src/collision.ts`, `src/doors.ts`, `src/rendering.ts`)
// derived from Kieran Connell's 6502 disassembly of Jeremy C. Smith's 1986 BBC Micro Thrust.

import Foundation

public enum CollisionResult: UInt8, Sendable, Equatable, Comparable {
    case none = 0
    case terrain = 1
    case fuel = 2
    case turret = 3
    case powerPlant = 4
    case pod = 5
    case `switch` = 6

    public static func < (lhs: CollisionResult, rhs: CollisionResult) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct DoorState: Sendable {
    public var counterA: Int = 0
    public var counterB: Int = 0

    public init() {}

    public mutating func trigger() {
        counterA = 0xFF
    }

    public mutating func tick(config: DoorConfig?) {
        guard let config else { return }
        if counterA > 0 { counterA -= 1 }
        if counterA < config.threshold {
            counterB = counterA
        } else if counterB < config.threshold {
            counterB += 1
        }
    }

    /// Returns screen-space polygon points for the door in 320x256 space, or nil if fully open.
    public func polygon(config: DoorConfig?, camX: Int, camY: Int) -> [Vec2]? {
        guard let config else { return nil }
        let sx = Level.worldScaleX
        let sy = Level.worldScaleY
        let fx = Double(camX)
        let fy = Double(camY)

        switch config.type {
        case .slide:
            let doorX = config.closedX - Double(counterB)
            if doorX <= config.innerX { return nil }
            let left = config.innerX * sx - fx
            let right = doorX * sx - fx
            let top = config.worldY * sy - fy
            let bottom = (config.worldY + Double(config.scanlines)) * sy - fy
            return [Vec2(left, top), Vec2(right, top), Vec2(right, bottom), Vec2(left, bottom)]

        case .step:
            if counterB >= config.threshold { return nil }
            let closedStartY = config.worldY + Double(counterB)
            let closedEndY = config.worldY + Double(config.scanlines)
            let left = config.innerX * sx - fx
            let right = config.closedX * sx - fx
            let top = closedStartY * sy - fy
            let bottom = closedEndY * sy - fy
            return [Vec2(left, top), Vec2(right, top), Vec2(right, bottom), Vec2(left, bottom)]

        case .chevron:
            let baseX = config.closedX - Double(counterB)
            if baseX + 6.0 <= config.innerX { return nil }
            let innerSX = config.innerX * sx - fx
            var pts: [Vec2] = []
            pts.append(Vec2(innerSX, config.worldY * sy - fy))
            var x = baseX
            for i in 0..<7 {
                let effX = max(x, config.innerX)
                pts.append(Vec2(effX * sx - fx, (config.worldY + Double(i)) * sy - fy))
                x += 1
            }
            for i in 0..<8 {
                let effX = max(x, config.innerX)
                pts.append(Vec2(effX * sx - fx, (config.worldY + 7.0 + Double(i)) * sy - fy))
                x -= 1
            }
            pts.append(Vec2(innerSX, (config.worldY + Double(config.scanlines)) * sy - fy))
            return pts
        }
    }
}

/// 320x256 pixel-accurate offscreen sentinel buffer matching `ts-thrust/src/collision.ts`.
public final class CollisionBuffer {
    public let width = Level.internalWidth
    public let height = Level.internalHeight
    public var cells: [UInt8]
    private var intersections: [Double] = []

    public init() {
        cells = [UInt8](repeating: 0, count: Level.internalWidth * Level.internalHeight)
        intersections.reserveCapacity(32)
    }

    /// Scanline-parity polygon rasterizer (draws every other scanline locked to world `camY`).
    public func fillPolygon(_ points: [Vec2], value: UInt8, camY: Int) {
        guard points.count >= 3 else { return }
        var minY = Double.infinity
        var maxY = -Double.infinity
        for p in points {
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }
        let startY = max(0, Int(ceil(minY)))
        let endY = min(height - 1, Int(floor(maxY)))
        guard startY <= endY else { return }

        for y in startY...endY {
            if ((y + camY) & 1) != 0 { continue }
            intersections.removeAll(keepingCapacity: true)
            let fy = Double(y)
            for i in 0..<points.count {
                let a = points[i]
                let b = points[(i + 1) % points.count]
                if (a.y <= fy && b.y > fy) || (b.y <= fy && a.y > fy) {
                    let t = (fy - a.y) / (b.y - a.y)
                    intersections.append(a.x + t * (b.x - a.x))
                }
            }
            intersections.sort()
            var i = 0
            while i + 1 < intersections.count {
                let x1 = max(0, Int(ceil(intersections[i])))
                let x2 = min(width - 1, Int(floor(intersections[i + 1])))
                if x2 >= x1 {
                    let row = y * width
                    for x in x1...x2 {
                        cells[row + x] = value
                    }
                }
                i += 2
            }
        }
    }

    private func fillRect(x: Int, y: Int, w: Int, h: Int, value: UInt8) {
        let x0 = max(0, x), y0 = max(0, y)
        let x1 = min(width, x + w), y1 = min(height, y + h)
        guard x0 < x1, y0 < y1 else { return }
        for py in y0..<y1 {
            let row = py * width
            for px in x0..<x1 {
                cells[row + px] = value
            }
        }
    }

    public func render(
        level: LevelDef,
        camX: Int,
        camY: Int,
        destroyedTurrets: Set<Int>,
        destroyedFuel: Set<Int>,
        generatorDestroyed: Bool,
        podRemoved: Bool,
        doorPolygon: [Vec2]?
    ) {
        _ = cells.withUnsafeMutableBytes { ptr in
            ptr.initializeMemory(as: UInt8.self, repeating: 0)
        }

        let ww = Level.hdWorldWidth // 1024
        let sx = Level.worldScaleX
        let sy = Level.worldScaleY
        let fx = Double(camX)
        let fy = Double(camY)

        let baseOffset = (fx / ww).rounded() * ww
        let offsets = [baseOffset - ww, baseOffset, baseOffset + ww]

        for offset in offsets {
            for poly in level.polygons {
                var pts: [Vec2] = []
                pts.reserveCapacity(poly.count / 2)
                var i = 0
                while i + 1 < poly.count {
                    pts.append(Vec2(poly[i] * sx - fx + offset, poly[i + 1] * sy - fy))
                    i += 2
                }
                fillPolygon(pts, value: CollisionResult.terrain.rawValue, camY: camY)
            }
        }

        if let doorPolygon {
            for offset in offsets {
                fillPolygon(doorPolygon.map { Vec2($0.x + offset, $0.y) }, value: CollisionResult.terrain.rawValue, camY: camY)
            }
        }

        @inline(__always)
        func toScreenX(_ worldX: Double) -> Double {
            var x = worldX * sx - fx
            while x < -ww / 2.0 { x += ww }
            while x > ww / 2.0 { x -= ww }
            return x
        }

        if !generatorDestroyed {
            let gx = Int(toScreenX(level.powerPlant.x).rounded())
            let gy = Int((level.powerPlant.y * sy - fy).rounded())
            fillRect(x: gx, y: gy - 2, w: BBCSprites.powerPlant.width, h: BBCSprites.powerPlant.height,
                     value: CollisionResult.powerPlant.rawValue)
        }
        if !podRemoved {
            let px = Int(toScreenX(level.podPedestal.x).rounded())
            let py = Int((level.podPedestal.y * sy - fy).rounded())
            fillRect(x: px, y: py - 1, w: BBCSprites.podStand.width, h: BBCSprites.podStand.height,
                     value: CollisionResult.pod.rawValue)
        }
        for i in 0..<level.fuel.count where !destroyedFuel.contains(i) {
            let f = level.fuel[i]
            let x = Int(toScreenX(f.x).rounded())
            let y = Int((f.y * sy - fy).rounded())
            fillRect(x: x, y: y - 2, w: BBCSprites.fuel.width, h: BBCSprites.fuel.height,
                     value: CollisionResult.fuel.rawValue)
        }
        let tw = BBCSprites.gunUpRight.width, th = BBCSprites.gunUpRight.height
        for i in 0..<level.turrets.count where !destroyedTurrets.contains(i) {
            let t = level.turrets[i]
            let x = Int(toScreenX(t.x).rounded())
            let y = Int((t.y * sy - fy).rounded())
            fillRect(x: x, y: y - 1, w: tw, h: th, value: CollisionResult.turret.rawValue)
        }
        let swW = BBCSprites.switchLeft.width, swH = BBCSprites.switchLeft.height
        for sw in level.switches {
            let x = Int(toScreenX(sw.x).rounded())
            let y = Int((sw.y * sy - fy).rounded())
            fillRect(x: x, y: y - 1, w: swW, h: swH, value: CollisionResult.switch.rawValue)
        }
    }

    @inline(__always)
    public func sample(_ px: Int, _ py: Int) -> CollisionResult {
        guard px >= 0, px < width, py >= 0, py < height else { return .none }
        return CollisionResult(rawValue: cells[py * width + px]) ?? .none
    }

    public func testShipCollision(mask: [PixelOffset], shipScreenX: Int, shipScreenY: Int) -> CollisionResult {
        var best: CollisionResult = .none
        for off in mask {
            let hit = sample(shipScreenX + off.dx, shipScreenY + off.dy)
            if hit == .none || hit == .switch { continue }
            if hit == .terrain { return .terrain }
            if hit == .turret { return .turret }
            if best == .none || hit < best { best = hit }
        }
        return best
    }

    public func testLineCollision(x0: Int, y0: Int, x1: Int, y1: Int) -> Bool {
        var cx = x0, cy = y0
        let dx = abs(x1 - x0), dy = abs(y1 - y0)
        let sx = x0 < x1 ? 1 : -1
        let sy = y0 < y1 ? 1 : -1
        var err = dx - dy
        while true {
            if sample(cx, cy) != .none { return true }
            if cx == x1 && cy == y1 { break }
            let e2 = 2 * err
            if e2 > -dy { err -= dy; cx += sx }
            if e2 < dx { err += dx; cy += sy }
        }
        return false
    }

    public func testRectCollision(sx: Int, sy: Int, w: Int, h: Int) -> Bool {
        for dy in 0..<h {
            for dx in 0..<w {
                if sample(sx + dx, sy + dy) != .none { return true }
            }
        }
        return false
    }
}
