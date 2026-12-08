// Ported from James Randall's MIT-licensed ts-thrust
// (derived from Kieran Connell's 6502 disassembly of Jeremy C. Smith's 1986 BBC Micro Thrust).

import Foundation

/// Authentic BBC Micro physical 8-colour palette plus channel-OR helper matching MODE 2 / MODE 5 logic.
public struct BBCColor: Sendable, Equatable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public static let black   = BBCColor(0x00, 0x00, 0x00)
    public static let red     = BBCColor(0xFF, 0x00, 0x00)
    public static let green   = BBCColor(0x00, 0xFF, 0x00)
    public static let yellow  = BBCColor(0xFF, 0xFF, 0x00)
    public static let blue    = BBCColor(0x00, 0x00, 0xFF)
    public static let magenta = BBCColor(0xFF, 0x00, 0xFF)
    public static let cyan    = BBCColor(0x00, 0xFF, 0xFF)
    public static let white   = BBCColor(0xFF, 0xFF, 0xFF)

    public static func or(_ a: BBCColor, _ b: BBCColor) -> BBCColor {
        BBCColor(a.r | b.r, a.g | b.g, a.b | b.b)
    }

    /// PAL/BBC MODE 5 bitmap index palette (matches PLANET_EXPLODE_BG_TABLE physical colours).
    public static func bbcPhysical(_ code: Int) -> BBCColor {
        switch code & 0x07 {
        case 0: return .black
        case 1: return .red
        case 2: return .green
        case 3: return .yellow
        case 4: return .blue
        case 5: return .magenta
        case 6: return .cyan
        default: return .white
        }
    }
}

public enum TurretDirection: Sendable, Equatable {
    case upLeft, upRight, downLeft, downRight
}

public enum SwitchDirection: Sendable, Equatable {
    case left, right
}

public enum DoorType: Sendable, Equatable {
    case slide, step, chevron
}

public struct TurretSpawn: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let direction: TurretDirection
    public let gunParam: UInt8

    public init(x: Double, y: Double, direction: TurretDirection, gunParam: UInt8) {
        self.x = x
        self.y = y
        self.direction = direction
        self.gunParam = gunParam
    }
}

public struct SwitchSpawn: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let direction: SwitchDirection

    public init(x: Double, y: Double, direction: SwitchDirection) {
        self.x = x
        self.y = y
        self.direction = direction
    }
}

public struct DoorConfig: Sendable, Equatable {
    public let type: DoorType
    public let worldY: Double
    public let threshold: Int
    public let scanlines: Int
    public let closedX: Double
    public let openX: Double
    public let innerX: Double

    public init(type: DoorType, worldY: Double, threshold: Int, scanlines: Int, closedX: Double, openX: Double, innerX: Double) {
        self.type = type
        self.worldY = worldY
        self.threshold = threshold
        self.scanlines = scanlines
        self.closedX = closedX
        self.openX = openX
        self.innerX = innerX
    }
}

public struct SpawnPoint: Sendable, Equatable {
    public let midpointX: Double
    public let midpointY: Double
    public let windowX: Double
    public let windowY: Double

    public init(midpointX: Double, midpointY: Double, windowX: Double, windowY: Double) {
        self.midpointX = midpointX
        self.midpointY = midpointY
        self.windowX = windowX
        self.windowY = windowY
    }
}

public struct LevelDef: Sendable {
    public let name: String
    public let terrainColor: BBCColor
    public let objectColor: BBCColor
    public let spawnPoints: [SpawnPoint]
    /// Flat `[x0, y0, x1, y1, ...]` vertices matching `ts-thrust/src/levels.ts`.
    public let polygons: [[Double]]
    public let turrets: [TurretSpawn]
    public let powerPlant: Vec2
    public let podPedestal: Vec2
    public let fuel: [Vec2]
    public let switches: [SwitchSpawn]
    public let doorConfig: DoorConfig?
}

/// Parsed 6502 planet definition plus HD signed-distance field for the Metal shader.
public final class Level {
    public static let worldScaleX: Double = 4.0
    public static let worldScaleY: Double = 2.0
    public static let worldWidthUnits: Double = 256.0
    public static let hdWorldWidth: Double = worldWidthUnits * worldScaleX // 1024
    public static let internalWidth: Int = 320
    public static let internalHeight: Int = 256
    public static let statusBarHeightPx: Int = 16
    public static let sdfResolution: Double = 4.0
    public static let sdfRange: Double = 64.0

    public let def: LevelDef
    public let maxYUnits: Double
    public let hdWidth: Double
    public let hdHeight: Double

    public let sdfWidth: Int
    public let sdfHeight: Int
    /// Interleaved `(signedDistance, depthBelowSurface)` in HD coordinates, bottom row (`hdY = 0`) first.
    public let sdf: [Float]

    private struct CachedSDF: @unchecked Sendable {
        let width: Int
        let height: Int
        let data: [Float]
    }
    private static let sdfCacheLock = NSLock()
    private static var sdfCache: [String: CachedSDF] = [:]

    public init(_ def: LevelDef) {
        self.def = def
        var maxY = 600.0
        for poly in def.polygons {
            var i = 1
            while i < poly.count {
                if poly[i] > maxY { maxY = poly[i] }
                i += 2
            }
        }
        self.maxYUnits = maxY
        self.hdWidth = Level.hdWorldWidth
        self.hdHeight = maxY * Level.worldScaleY

        Self.sdfCacheLock.lock()
        let cached = Self.sdfCache[def.name]
        Self.sdfCacheLock.unlock()
        if let cached {
            self.sdfWidth = cached.width
            self.sdfHeight = cached.height
            self.sdf = cached.data
            return
        }

        // Build HD signed-distance field (wrapping seamlessly across x = 0 / 1024).
        let sw = Int(Level.hdWorldWidth / Level.sdfResolution)
        let sh = Int(ceil(hdHeight / Level.sdfResolution))
        self.sdfWidth = sw
        self.sdfHeight = sh

        // Precompute HD-space polygons across wrapped offsets [-1024, 0, +1024].
        var hdPolys: [[Vec2]] = []
        for poly in def.polygons {
            var base: [Vec2] = []
            var i = 0
            while i + 1 < poly.count {
                base.append(Vec2(poly[i] * Level.worldScaleX, hdHeight - poly[i + 1] * Level.worldScaleY))
                i += 2
            }
            for off in [-Level.hdWorldWidth, 0.0, Level.hdWorldWidth] {
                hdPolys.append(base.map { Vec2($0.x + off, $0.y) })
            }
        }

        // Collect exposed edges only: skip outer bounds and skip internal seams shared by solid rock on both sides.
        @inline(__always)
        func pointInPolys(_ pt: Vec2) -> Bool {
            var inside = false
            for poly in hdPolys where poly.count >= 3 {
                var j = poly.count - 1
                for i in 0..<poly.count {
                    let pi = poly[i], pj = poly[j]
                    if ((pi.y > pt.y) != (pj.y > pt.y)) &&
                        (pt.x < (pj.x - pi.x) * (pt.y - pi.y) / (pj.y - pi.y + 1e-12) + pi.x) {
                        inside.toggle()
                    }
                    j = i
                }
            }
            return inside
        }

        struct Seg { var a: Vec2; var b: Vec2 }
        var segs: [Seg] = []
        for p in hdPolys where p.count >= 3 {
            for k in 0..<p.count {
                let a = p[k], b = p[(k + 1) % p.count]
                if abs(a.y) < 1 && abs(b.y) < 1 { continue }
                if abs(a.x - b.x) < 1e-4 {
                    let modX = a.x.truncatingRemainder(dividingBy: Level.hdWorldWidth)
                    if abs(modX) < 1e-4 { continue }
                }
                let d = b - a
                let len = d.length
                if len < 1e-4 { continue }
                let mid = (a + b) * 0.5
                let perp = Vec2(-d.y / len, d.x / len) * 1.5
                if pointInPolys(mid + perp) == pointInPolys(mid - perp) { continue }
                segs.append(Seg(a: a, b: b))
            }
        }

        // Shallow surface estimate at high sky threshold: average surface height ~ (maxY - 420) * 2
        let res = Level.sdfResolution
        var field = [Float](repeating: 0, count: sw * sh * 2)
        // Track highest rock Y per column for smooth "underground" backdrop transition in HD mode.
        var highestRockY = [Double](repeating: 0, count: sw)
        for sx in 0..<sw {
            let x = (Double(sx) + 0.5) * res
            var topY = 0.0
            for sy in stride(from: sh - 1, through: 0, by: -1) {
                let y = (Double(sy) + 0.5) * res
                if pointInPolys(Vec2(x, y)) {
                    topY = y
                    break
                }
            }
            highestRockY[sx] = topY
        }

        for sy in 0..<sh {
            let y = (Double(sy) + 0.5) * res
            for sx in 0..<sw {
                let x = (Double(sx) + 0.5) * res
                let p = Vec2(x, y)
                let solid = pointInPolys(p)
                var bestD = Level.sdfRange
                for seg in segs {
                    // Quick bounding rejection on X and Y
                    let minX = min(seg.a.x, seg.b.x) - Level.sdfRange
                    let maxX = max(seg.a.x, seg.b.x) + Level.sdfRange
                    if x < minX || x > maxX { continue }
                    let minY = min(seg.a.y, seg.b.y) - Level.sdfRange
                    let maxY = max(seg.a.y, seg.b.y) + Level.sdfRange
                    if y < minY || y > maxY { continue }
                    let d = distanceToSegment(p, seg.a, seg.b)
                    if d < bestD { bestD = d }
                }
                let signed = solid ? -bestD : bestD
                let idx = (sy * sw + sx) * 2
                field[idx] = Float(signed)
                field[idx + 1] = Float(highestRockY[sx] - y)
            }
        }
        self.sdf = field
        Self.sdfCacheLock.lock()
        Self.sdfCache[def.name] = CachedSDF(width: sw, height: sh, data: field)
        Self.sdfCacheLock.unlock()
    }

    /// Converts 6502 world units (y down) to Metal HD world coordinates (y up).
    @inline(__always)
    public func toHD(_ pt: Vec2) -> Vec2 {
        Vec2(pt.x * Level.worldScaleX, hdHeight - pt.y * Level.worldScaleY)
    }

    @inline(__always)
    public func toHDDelta(_ v: Vec2) -> Vec2 {
        Vec2(v.x * Level.worldScaleX, -v.y * Level.worldScaleY)
    }

    /// Bilinear lookup in the HD signed-distance field, wrapping X modulo `hdWidth`.
    public func signedDistance(_ p: Vec2) -> Double {
        let fx = p.x.truncatingRemainder(dividingBy: hdWidth)
        let wx = fx < 0 ? fx + hdWidth : fx
        let gx = wx / Level.sdfResolution - 0.5
        let gy = p.y / Level.sdfResolution - 0.5
        let x0 = Int(floor(gx))
        let y0 = clamp(Int(floor(gy)), 0, sdfHeight - 1)
        let x1 = (x0 + 1)
        let y1 = clamp(y0 + 1, 0, sdfHeight - 1)
        let tx = gx - Double(x0)
        let ty = clamp(gy - Double(y0), 0, 1)
        let wx0 = ((x0 % sdfWidth) + sdfWidth) % sdfWidth
        let wx1 = ((x1 % sdfWidth) + sdfWidth) % sdfWidth

        @inline(__always) func at(_ x: Int, _ y: Int) -> Double { Double(sdf[(y * sdfWidth + x) * 2]) }
        let a = at(wx0, y0) * (1 - tx) + at(wx1, y0) * tx
        let b = at(wx0, y1) * (1 - tx) + at(wx1, y1) * tx
        return a * (1 - ty) + b * ty
    }

    public func isSolid(_ p: Vec2) -> Bool {
        if p.y <= 0 { return true }
        return signedDistance(p) < 0
    }

    public func normal(_ p: Vec2) -> Vec2 {
        let e = 2.0
        let dx = signedDistance(p + Vec2(e, 0)) - signedDistance(p - Vec2(e, 0))
        let dy = signedDistance(p + Vec2(0, e)) - signedDistance(p - Vec2(0, e))
        let g = Vec2(dx, dy)
        return g.length > 1e-6 ? g.normalized : Vec2(0, 1)
    }
}
