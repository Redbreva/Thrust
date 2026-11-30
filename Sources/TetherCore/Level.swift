import Foundation

public enum CellShape: UInt8, Sendable {
    case empty, full
    case lowerRight  // '/'  rock below the rising diagonal
    case lowerLeft   // '\'  rock below the falling diagonal
    case upperRight  // ']'  rock above the falling diagonal
    case upperLeft   // '['  rock above the rising diagonal

    /// Is the point (fx, fy) in 0...1 cell space inside rock?
    @inline(__always)
    public func contains(fx: Double, fy: Double) -> Bool {
        switch self {
        case .empty: return false
        case .full: return true
        case .lowerRight: return fy <= fx
        case .lowerLeft: return fy <= 1 - fx
        case .upperRight: return fy >= 1 - fx
        case .upperLeft: return fy >= fx
        }
    }

    /// Counter-clockwise outline in unit cell coordinates.
    var polygon: [(Int, Int)] {
        switch self {
        case .empty: return []
        case .full: return [(0, 0), (1, 0), (1, 1), (0, 1)]
        case .lowerRight: return [(0, 0), (1, 0), (1, 1)]
        case .lowerLeft: return [(0, 0), (1, 0), (0, 1)]
        case .upperRight: return [(1, 0), (1, 1), (0, 1)]
        case .upperLeft: return [(0, 0), (1, 1), (0, 1)]
        }
    }

    /// Height of the rock's top edge at fx, or nil if the column is open.
    func topFraction(fx: Double) -> Double? {
        switch self {
        case .empty: return nil
        case .full, .upperRight, .upperLeft: return 1
        case .lowerRight: return fx
        case .lowerLeft: return 1 - fx
        }
    }
}

public enum ObjectKind: Sendable, Equatable {
    case start, pod, reactor, turret, fuel, switchPanel
}

public struct Spawn: Sendable {
    public var kind: ObjectKind
    public var cellX: Int
    public var cellY: Int
    /// Anchor point on the mounting surface.
    public var position: Vec2
    /// Points away from the surface the object is mounted on.
    public var normal: Vec2
}

public struct Segment: Sendable {
    public var a: Vec2
    public var b: Vec2
}

public struct GateCell: Sendable {
    public var cellX: Int
    public var cellY: Int
    public var minCorner: Vec2
    public var maxCorner: Vec2
}

public enum LevelError: Error, CustomStringConvertible {
    case raggedRows(level: String, row: Int, width: Int, expected: Int)
    case unknownCharacter(level: String, char: Character, row: Int, column: Int)
    case unsupported(level: String, what: String, row: Int, column: Int)

    public var description: String {
        switch self {
        case let .raggedRows(level, row, width, expected):
            return "\(level): row \(row) is \(width) wide, expected \(expected)"
        case let .unknownCharacter(level, char, row, column):
            return "\(level): unknown character '\(char)' at row \(row) column \(column)"
        case let .unsupported(level, what, row, column):
            return "\(level): \(what) at row \(row) column \(column) has nothing to stand on"
        }
    }
}

/// A parsed planet: terrain cells, outline, objects and a signed distance field.
public final class Level {
    public static let cellSize: Double = 64
    /// World units per distance-field texel.
    public static let sdfResolution: Double = 4
    /// Distances are clamped to this many units.
    public static let sdfRange: Double = 64

    public let def: LevelDef
    public let width: Int
    public let height: Int
    public let cells: [CellShape]
    public let spawns: [Spawn]
    public let gates: [GateCell]
    public let boundary: [Segment]
    public let startPosition: Vec2

    public var worldWidth: Double { Double(width) * Level.cellSize }
    public var worldHeight: Double { Double(height) * Level.cellSize }

    public let sdfWidth: Int
    public let sdfHeight: Int
    /// Interleaved (signed distance, depth below the local surface), bottom row first.
    public let sdf: [Float]

    public init(_ def: LevelDef) throws {
        self.def = def
        let rows = def.rows.map { Array($0) }
        let h = rows.count
        let w = rows.first?.count ?? 0
        for (i, r) in rows.enumerated() where r.count != w {
            throw LevelError.raggedRows(level: def.name, row: i, width: r.count, expected: w)
        }
        width = w
        height = h

        var cells = [CellShape](repeating: .empty, count: w * h)
        var marks: [(Character, Int, Int)] = []
        var gates: [GateCell] = []
        let c = Level.cellSize
        for (r, row) in rows.enumerated() {
            let cy = h - 1 - r
            for (cx, ch) in row.enumerated() {
                let shape: CellShape
                switch ch {
                case ".": shape = .empty
                case "#": shape = .full
                case "/": shape = .lowerRight
                case "\\": shape = .lowerLeft
                case "]": shape = .upperRight
                case "[": shape = .upperLeft
                case "=":
                    shape = .empty
                    gates.append(GateCell(cellX: cx, cellY: cy,
                                          minCorner: Vec2(Double(cx) * c, Double(cy) * c),
                                          maxCorner: Vec2(Double(cx + 1) * c, Double(cy + 1) * c)))
                case "S", "O", "R", "F", "T", ">", "<", "K":
                    shape = .empty
                    marks.append((ch, cx, cy))
                default:
                    throw LevelError.unknownCharacter(level: def.name, char: ch, row: r, column: cx)
                }
                cells[cy * w + cx] = shape
            }
        }
        self.cells = cells
        self.gates = gates

        func shapeAt(_ x: Int, _ y: Int) -> CellShape {
            if y >= h { return .empty }
            if y < 0 { return .full }
            return cells[y * w + clamp(x, 0, w - 1)]
        }

        var spawns: [Spawn] = []
        var start = Vec2((Double(w) / 2) * c, (Double(h) - 2.5) * c)
        for (ch, cx, cy) in marks {
            let floor = Vec2((Double(cx) + 0.5) * c, Double(cy) * c)
            let ceiling = Vec2((Double(cx) + 0.5) * c, Double(cy + 1) * c)
            let leftWall = Vec2(Double(cx) * c, (Double(cy) + 0.5) * c)
            let rightWall = Vec2(Double(cx + 1) * c, (Double(cy) + 0.5) * c)
            let below = shapeAt(cx, cy - 1) == .full
            let above = shapeAt(cx, cy + 1) != .empty
            let left = shapeAt(cx - 1, cy) != .empty
            let right = shapeAt(cx + 1, cy) != .empty
            let row = h - 1 - cy

            func floorSpawn(_ kind: ObjectKind, _ what: String) throws {
                guard below else {
                    throw LevelError.unsupported(level: def.name, what: what, row: row, column: cx)
                }
                spawns.append(Spawn(kind: kind, cellX: cx, cellY: cy, position: floor, normal: Vec2(0, 1)))
            }

            switch ch {
            case "S":
                start = Vec2((Double(cx) + 0.5) * c, (Double(cy) + 0.5) * c)
            case "O": try floorSpawn(.pod, "core cradle")
            case "R": try floorSpawn(.reactor, "reactor")
            case "F": try floorSpawn(.fuel, "fuel cell")
            case "T":
                if below {
                    spawns.append(Spawn(kind: .turret, cellX: cx, cellY: cy, position: floor, normal: Vec2(0, 1)))
                } else if above {
                    spawns.append(Spawn(kind: .turret, cellX: cx, cellY: cy, position: ceiling, normal: Vec2(0, -1)))
                } else {
                    throw LevelError.unsupported(level: def.name, what: "gun", row: row, column: cx)
                }
            case ">":
                guard left else { throw LevelError.unsupported(level: def.name, what: "wall gun", row: row, column: cx) }
                spawns.append(Spawn(kind: .turret, cellX: cx, cellY: cy, position: leftWall, normal: Vec2(1, 0)))
            case "<":
                guard right else { throw LevelError.unsupported(level: def.name, what: "wall gun", row: row, column: cx) }
                spawns.append(Spawn(kind: .turret, cellX: cx, cellY: cy, position: rightWall, normal: Vec2(-1, 0)))
            case "K":
                if left {
                    spawns.append(Spawn(kind: .switchPanel, cellX: cx, cellY: cy, position: leftWall, normal: Vec2(1, 0)))
                } else if right {
                    spawns.append(Spawn(kind: .switchPanel, cellX: cx, cellY: cy, position: rightWall, normal: Vec2(-1, 0)))
                } else if below {
                    spawns.append(Spawn(kind: .switchPanel, cellX: cx, cellY: cy, position: floor, normal: Vec2(0, 1)))
                } else if above {
                    spawns.append(Spawn(kind: .switchPanel, cellX: cx, cellY: cy, position: ceiling, normal: Vec2(0, -1)))
                } else {
                    throw LevelError.unsupported(level: def.name, what: "switch", row: row, column: cx)
                }
            default: break
            }
        }
        self.spawns = spawns
        self.startPosition = start

        // Outline: add every solid cell's edges, cancelling edges shared with a neighbour.
        struct Edge: Hashable { var x0, y0, x1, y1: Int }
        var edges = Set<Edge>()
        for cy in 0..<h {
            for cx in 0..<w {
                let poly = cells[cy * w + cx].polygon
                guard !poly.isEmpty else { continue }
                for i in 0..<poly.count {
                    let a = poly[i], b = poly[(i + 1) % poly.count]
                    let e = Edge(x0: cx + a.0, y0: cy + a.1, x1: cx + b.0, y1: cy + b.1)
                    let rev = Edge(x0: e.x1, y0: e.y1, x1: e.x0, y1: e.y0)
                    if edges.contains(rev) { edges.remove(rev) } else { edges.insert(e) }
                }
            }
        }
        // The rock carries on past the left, right and bottom edges, so those sides are not outline.
        let outline = edges.filter { e in
            !((e.x0 == 0 && e.x1 == 0) || (e.x0 == w && e.x1 == w) || (e.y0 == 0 && e.y1 == 0))
        }
        boundary = outline
            .sorted { ($0.y0, $0.x0, $0.y1, $0.x1) < ($1.y0, $1.x0, $1.y1, $1.x1) }
            .map { Segment(a: Vec2(Double($0.x0) * c, Double($0.y0) * c), b: Vec2(Double($0.x1) * c, Double($0.y1) * c)) }

        // Signed distance field, binned by the cell holding each segment's midpoint.
        let res = Level.sdfResolution
        let perCell = Int(c / res)
        let sw = w * perCell, sh = h * perCell
        sdfWidth = sw
        sdfHeight = sh
        var bins = [[Int]](repeating: [], count: w * h)
        for (i, s) in boundary.enumerated() {
            let mid = (s.a + s.b) * 0.5
            let bx = clamp(Int(floor(mid.x / c)), 0, w - 1)
            let by = clamp(Int(floor(mid.y / c)), 0, h - 1)
            bins[by * w + bx].append(i)
        }

        // Surface height per texel column, for blending sky and cave backdrops.
        var surface = [Double](repeating: 0, count: sw)
        for tx in 0..<sw {
            let x = (Double(tx) + 0.5) * res
            let cx = Int(x / c)
            let fx = x / c - Double(cx)
            var top = 0.0
            for cy in stride(from: h - 1, through: 0, by: -1) {
                if let f = cells[cy * w + cx].topFraction(fx: fx) {
                    top = (Double(cy) + f) * c
                    break
                }
            }
            surface[tx] = top
        }
        // Widen each column's surface to its neighbours so shafts and caves count as underground.
        let reach = perCell * 4
        var widened = surface
        for tx in 0..<sw {
            var m = surface[tx]
            for k in max(0, tx - reach)...min(sw - 1, tx + reach) where surface[k] > m { m = surface[k] }
            widened[tx] = m
        }
        surface = widened

        let range = Level.sdfRange
        let segs = boundary
        var field = [Float](repeating: 0, count: sw * sh * 2)
        for ty in 0..<sh {
            let py = (Double(ty) + 0.5) * res
            let cy = ty / perCell
            for tx in 0..<sw {
                let px = (Double(tx) + 0.5) * res
                let cx = tx / perCell
                let p = Vec2(px, py)
                var best = range
                for by in max(0, cy - 2)...min(h - 1, cy + 2) {
                    for bx in max(0, cx - 2)...min(w - 1, cx + 2) {
                        for si in bins[by * w + bx] {
                            let d = distanceToSegment(p, segs[si].a, segs[si].b)
                            if d < best { best = d }
                        }
                    }
                }
                let fx = px / c - Double(cx), fy = py / c - Double(cy)
                let inside = cells[cy * w + cx].contains(fx: fx, fy: fy)
                let idx = (ty * sw + tx) * 2
                field[idx] = Float(inside ? -best : best)
                field[idx + 1] = Float(surface[tx] - py)
            }
        }
        sdf = field
    }

    public func shape(_ cx: Int, _ cy: Int) -> CellShape {
        if cy >= height { return .empty }
        if cy < 0 { return .full }
        return cells[cy * width + clamp(cx, 0, width - 1)]
    }

    /// Exact terrain test (gates excluded).
    public func isSolid(_ p: Vec2) -> Bool {
        let c = Level.cellSize
        let cy = Int(floor(p.y / c))
        if cy >= height { return false }
        if cy < 0 { return true }
        let rawX = Int(floor(p.x / c))
        let cx = clamp(rawX, 0, width - 1)
        var fx = p.x / c - Double(cx)
        if rawX != cx { fx = rawX < 0 ? 0.001 : 0.999 }
        let fy = p.y / c - Double(cy)
        return cells[cy * width + cx].contains(fx: fx, fy: fy)
    }

    /// Bilinear signed distance (negative inside rock), clamped to ±sdfRange.
    public func distance(_ p: Vec2) -> Double {
        let res = Level.sdfResolution
        let u = p.x / res - 0.5, v = p.y / res - 0.5
        let x0 = Int(floor(u)), y0 = Int(floor(v))
        let fx = u - Double(x0), fy = v - Double(y0)
        func at(_ x: Int, _ y: Int) -> Double {
            let xx = clamp(x, 0, sdfWidth - 1), yy = clamp(y, 0, sdfHeight - 1)
            return Double(sdf[(yy * sdfWidth + xx) * 2])
        }
        let a = at(x0, y0), b = at(x0 + 1, y0), c = at(x0, y0 + 1), d = at(x0 + 1, y0 + 1)
        return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy
    }

    /// Outward surface normal estimated from the distance field.
    public func normal(_ p: Vec2) -> Vec2 {
        let e = 3.0
        let g = Vec2(distance(p + Vec2(e, 0)) - distance(p - Vec2(e, 0)),
                     distance(p + Vec2(0, e)) - distance(p - Vec2(0, e)))
        let n = g.normalized
        return n == .zero ? Vec2(0, 1) : n
    }

    /// True when nothing solid lies on the straight line between a and b.
    public func lineIsClear(_ a: Vec2, _ b: Vec2, step: Double = 8) -> Bool {
        let d = b - a
        let n = max(1, Int(d.length / step))
        for i in 1..<n {
            if isSolid(a + d * (Double(i) / Double(n))) { return false }
        }
        return true
    }
}
