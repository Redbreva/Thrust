import AppKit
import CoreGraphics
import CoreText
import ImageIO

/// Original sprite art + embedded PS5-ready 3D hero sprites for THRUST.
/// Every design is drawn in its own design space (y up) and scaled into the atlas cell.
enum Art {
    typealias Add = (_ name: String, _ w: Int, _ h: Int, _ design: CGSize?, _ draw: @escaping (CGContext) -> Void) -> Void

    static func cgImage(named key: String) -> CGImage? {
        guard let b64 = SpriteBankData.pngBase64[key],
              let data = Data(base64Encoded: b64) as CFData?,
              let src = CGImageSourceCreateWithData(data, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    // MARK: helpers

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    static func path(_ pts: [(CGFloat, CGFloat)], close: Bool = true) -> CGPath {
        let p = CGMutablePath()
        guard let f = pts.first else { return p }
        p.move(to: CGPoint(x: f.0, y: f.1))
        for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.0, y: q.1)) }
        if close { p.closeSubpath() }
        return p
    }

    static func mirrored(_ pts: [(CGFloat, CGFloat)], about cx: CGFloat) -> [(CGFloat, CGFloat)] {
        pts.map { (2 * cx - $0.0, $0.1) }
    }

    static func linear(_ ctx: CGContext, _ p: CGPath, _ colors: [CGColor], _ a: CGPoint, _ b: CGPoint, locations: [CGFloat]? = nil) {
        ctx.saveGState()
        ctx.addPath(p)
        ctx.clip()
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locations)!
        ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    static func radial(_ ctx: CGContext, _ colors: [CGColor], center: CGPoint, radius: CGFloat, locations: [CGFloat]? = nil,
                       clip: CGPath? = nil) {
        ctx.saveGState()
        if let clip { ctx.addPath(clip); ctx.clip() }
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locations)!
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        ctx.restoreGState()
    }

    static func stroke(_ ctx: CGContext, _ p: CGPath, _ c: CGColor, _ w: CGFloat, cap: CGLineCap = .round) {
        ctx.saveGState()
        ctx.addPath(p)
        ctx.setStrokeColor(c)
        ctx.setLineWidth(w)
        ctx.setLineCap(cap)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func fill(_ ctx: CGContext, _ p: CGPath, _ c: CGColor) {
        ctx.saveGState()
        ctx.addPath(p)
        ctx.setFillColor(c)
        ctx.fillPath()
        ctx.restoreGState()
    }

    static func line(_ ctx: CGContext, _ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ c: CGColor, _ w: CGFloat) {
        stroke(ctx, path([a, b], close: false), c, w)
    }

    static func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2), transform: nil)
    }

    static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat = 0) -> CGPath {
        r > 0 ? CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
              : CGPath(rect: CGRect(x: x, y: y, width: w, height: h), transform: nil)
    }

    /// Diagonal hazard stripes clipped to a path.
    static func hazard(_ ctx: CGContext, _ clip: CGPath, from x0: CGFloat, to x1: CGFloat, y0: CGFloat, y1: CGFloat,
                       width: CGFloat, a: CGColor, b: CGColor) {
        ctx.saveGState()
        ctx.addPath(clip)
        ctx.clip()
        ctx.setFillColor(a)
        ctx.fill(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
        ctx.setFillColor(b)
        var x = x0 - (y1 - y0)
        while x < x1 {
            ctx.addPath(path([(x, y0), (x + width, y0), (x + width + (y1 - y0), y1), (x + (y1 - y0), y1)]))
            ctx.fillPath()
            x += width * 2
        }
        ctx.restoreGState()
    }

    static func rivets(_ ctx: CGContext, _ pts: [(CGFloat, CGFloat)], r: CGFloat) {
        for p in pts {
            radial(ctx, [rgb(0.85, 0.87, 0.9), rgb(0.3, 0.32, 0.36)], center: CGPoint(x: p.0 - r * 0.3, y: p.1 + r * 0.3), radius: r * 1.2,
                   clip: circle(p.0, p.1, r))
        }
    }

    static func text(_ ctx: CGContext, _ s: String, at p: CGPoint, size: CGFloat, color: CGColor, font: String = "AvenirNextCondensed-Heavy",
                     kern: CGFloat = 0) {
        let f = CTFontCreateWithName(font as CFString, size, nil)
        let attr = NSAttributedString(string: s, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): f,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTKernAttributeName as String): kern
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: p.x - CGFloat(w) / 2, y: p.y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // Palette
    static let steelLight = rgb(0.80, 0.83, 0.88)
    static let steelMid = rgb(0.46, 0.49, 0.56)
    static let steelDark = rgb(0.17, 0.18, 0.22)
    static let ink = rgb(0.05, 0.05, 0.07)
    static let amber = rgb(1.0, 0.68, 0.12)
    static let hazardDark = rgb(0.1, 0.1, 0.1)

    // MARK: registry

    static func register(_ add: Add) {
        add("white", 8, 8, nil) { ctx in
            ctx.setFillColor(rgb(1, 1, 1)); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        func addHiRes(_ name: String, _ w: Int, _ h: Int, fallbackDesign: CGSize, _ fallback: @escaping (CGContext) -> Void) {
            if let img = cgImage(named: name) {
                add(name, w, h, nil) { ctx in
                    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
                }
            } else {
                add(name, w, h, fallbackDesign, fallback)
            }
        }
        addHiRes("ship", 256, 256, fallbackDesign: CGSize(width: 100, height: 100), drawShip)
        add("shipLights", 256, 256, CGSize(width: 100, height: 100), drawShipLights)
        addHiRes("pod", 256, 256, fallbackDesign: CGSize(width: 100, height: 100), drawPod)
        add("podCore", 192, 192, CGSize(width: 100, height: 100), drawPodCore)
        add("cradle", 240, 120, CGSize(width: 120, height: 60), drawCradle)
        add("turretBase", 240, 144, CGSize(width: 100, height: 60), drawTurretBase)
        add("turretEye", 240, 144, CGSize(width: 100, height: 60), drawTurretEye)
        add("turretBarrel", 200, 60, CGSize(width: 100, height: 30), drawTurretBarrel)
        add("turretWreck", 240, 144, CGSize(width: 100, height: 60), drawTurretWreck)
        add("reactor", 640, 480, CGSize(width: 200, height: 150), drawReactor)
        add("reactorGlow", 640, 480, CGSize(width: 200, height: 150), drawReactorGlow)
        add("reactorRuin", 640, 480, CGSize(width: 200, height: 150), drawReactorRuin)
        add("fuel", 192, 264, CGSize(width: 80, height: 110), drawFuel)
        add("switchBase", 160, 160, CGSize(width: 60, height: 60), drawSwitch)
        add("switchLens", 160, 160, CGSize(width: 60, height: 60), drawSwitchLens)
        add("emitter", 128, 128, CGSize(width: 64, height: 64), drawEmitter)
        add("dot", 128, 128, CGSize(width: 1, height: 1), drawDot)
        add("spark", 128, 32, CGSize(width: 4, height: 1), drawSpark)
        add("smoke", 128, 128, CGSize(width: 1, height: 1), drawSmoke)
        add("ring", 256, 256, CGSize(width: 1, height: 1), drawRing)
        add("flare", 256, 256, CGSize(width: 1, height: 1), drawFlare)
        add("beam", 64, 64, CGSize(width: 1, height: 1), drawBeam)
        add("bolt", 128, 48, CGSize(width: 8, height: 3), drawBolt)
        add("shield", 384, 384, CGSize(width: 100, height: 100), drawShield)
        add("reticle", 160, 160, CGSize(width: 100, height: 100), drawReticle)
        add("chain", 64, 64, CGSize(width: 16, height: 16), drawChainLink)
        for i in 0..<4 {
            add("debris\(i)", 96, 96, CGSize(width: 20, height: 20)) { ctx in drawDebris(ctx, seed: i) }
        }
        add("logo", 2200, 520, CGSize(width: 1100, height: 260), drawLogo)
        add("vignetteBar", 256, 64, CGSize(width: 1, height: 1), drawBar)
        RetroArt.register(add)
    }

    // MARK: Ship — the "Kestrel" heavy tug

    static let hullRight: [(CGFloat, CGFloat)] = [
        (50, 96), (55, 84), (58, 70), (61, 60), (67, 52), (80, 38), (90, 24), (91, 17), (80, 16), (68, 21), (61, 16)
    ]

    static func drawShip(_ ctx: CGContext) {
        let right = hullRight
        let left = mirrored(Array(right.reversed()), about: 50)
        let hull = path(right + left.dropFirst().dropLast())

        // Landing struts sit behind the hull
        for s: CGFloat in [-1, 1] {
            let x = 50 + s * 26
            line(ctx, (x, 22), (50 + s * 31, 8), steelDark, 3.2)
            line(ctx, (50 + s * 35, 7.5), (50 + s * 27, 7.5), steelMid, 3)
        }
        // Engine bells
        for s: CGFloat in [-1, 1] {
            let bell = path([(50 + s * 3, 17), (50 + s * 11, 17), (50 + s * 13, 7), (50 + s * 1.5, 7)])
            linear(ctx, bell, [rgb(0.32, 0.33, 0.37), rgb(0.12, 0.12, 0.14)], CGPoint(x: 50 + s * 13, y: 17), CGPoint(x: 50, y: 7))
            stroke(ctx, bell, ink, 1)
            let mouth = CGPath(ellipseIn: CGRect(x: min(50 + s * 1.5, 50 + s * 13), y: 5.5, width: 11.5, height: 3), transform: nil)
            fill(ctx, mouth, rgb(0.9, 0.45, 0.15, 0.85))
        }

        // Hull body with key light from the upper left
        linear(ctx, hull, [rgb(0.86, 0.88, 0.92), rgb(0.55, 0.58, 0.64), rgb(0.26, 0.28, 0.33)],
               CGPoint(x: 20, y: 80), CGPoint(x: 80, y: 15), locations: [0, 0.45, 1])

        // Darker underside panels on the wings
        for s: CGFloat in [-1, 1] {
            let wing = path([(50 + s * 15, 46), (50 + s * 30, 38), (50 + s * 40, 24), (50 + s * 41, 17), (50 + s * 30, 16),
                             (50 + s * 18, 21), (50 + s * 11, 17), (50 + s * 11, 40)])
            fill(ctx, wing, rgb(0.12, 0.13, 0.17, 0.35))
        }

        // Dorsal spine
        let spine = path([(50, 93), (54, 78), (55, 30), (52, 19), (48, 19), (45, 30), (46, 78)])
        linear(ctx, spine, [rgb(0.93, 0.94, 0.97), rgb(0.5, 0.53, 0.6)], CGPoint(x: 46, y: 90), CGPoint(x: 56, y: 22))
        stroke(ctx, spine, rgb(0.1, 0.11, 0.14, 0.6), 0.7)

        // Amber chevrons on the wings
        for s: CGFloat in [-1, 1] {
            let stripe = path([(50 + s * 17, 44), (50 + s * 21, 46), (50 + s * 36, 29), (50 + s * 32, 27)])
            fill(ctx, stripe, amber)
            let stripe2 = path([(50 + s * 23, 38), (50 + s * 26, 40), (50 + s * 38, 26), (50 + s * 35, 24.5)])
            fill(ctx, stripe2, rgb(0.85, 0.3, 0.08))
        }

        // Panel seams
        let seam = rgb(0.08, 0.09, 0.12, 0.55)
        line(ctx, (39, 56), (61, 56), seam, 0.7)
        line(ctx, (36, 34), (64, 34), seam, 0.7)
        line(ctx, (42, 70), (58, 70), seam, 0.6)
        for s: CGFloat in [-1, 1] {
            line(ctx, (50 + s * 12, 52), (50 + s * 12, 20), seam, 0.6)
            line(ctx, (50 + s * 25, 40), (50 + s * 33, 17), seam, 0.6)
        }
        rivets(ctx, [(40, 30), (60, 30), (44, 62), (56, 62), (30, 24), (70, 24)], r: 1.2)

        // Cockpit canopy
        let canopy = path([(50, 88), (54, 82), (54.5, 71), (50, 65), (45.5, 71), (46, 82)])
        linear(ctx, canopy, [rgb(0.55, 0.9, 1.0), rgb(0.08, 0.35, 0.55), rgb(0.02, 0.06, 0.12)],
               CGPoint(x: 47, y: 87), CGPoint(x: 53, y: 66), locations: [0, 0.4, 1])
        stroke(ctx, canopy, rgb(0.1, 0.12, 0.15), 1.1)
        fill(ctx, path([(47.5, 83), (49.5, 85.5), (49.5, 78), (47.3, 76)]), rgb(1, 1, 1, 0.75))

        // Outline and leading-edge highlight
        stroke(ctx, hull, rgb(0.06, 0.07, 0.09), 1.6)
        stroke(ctx, path([(50, 96), (45, 84), (42, 70), (39, 60), (33, 52), (20, 38), (10, 24)], close: false),
               rgb(1, 1, 1, 0.55), 0.9)

        // Wingtip light housings
        for s: CGFloat in [-1, 1] {
            fill(ctx, circle(50 + s * 39.5, 20, 2.2), rgb(0.15, 0.15, 0.18))
        }
    }

    static func drawShipLights(_ ctx: CGContext) {
        // Emissive mask: canopy glow and engine throats (tinted at draw time)
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0)], center: CGPoint(x: 50, y: 76), radius: 7)
        for s: CGFloat in [-1, 1] {
            radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0)], center: CGPoint(x: 50 + s * 7, y: 8), radius: 6)
        }
    }

    // MARK: The core and its cradle

    static func octagon(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> CGPath {
        var pts: [(CGFloat, CGFloat)] = []
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4 + .pi / 8
            pts.append((cx + cos(a) * r, cy + sin(a) * r))
        }
        return path(pts)
    }

    static func drawPod(_ ctx: CGContext) {
        let outer = octagon(50, 48, 41)
        linear(ctx, outer, [rgb(0.62, 0.64, 0.7), rgb(0.3, 0.32, 0.38), rgb(0.12, 0.12, 0.16)],
               CGPoint(x: 18, y: 84), CGPoint(x: 82, y: 12), locations: [0, 0.5, 1])
        stroke(ctx, outer, ink, 2)
        // Armour plates
        let inner = octagon(50, 48, 31)
        linear(ctx, inner, [rgb(0.35, 0.37, 0.43), rgb(0.16, 0.17, 0.21)], CGPoint(x: 26, y: 74), CGPoint(x: 74, y: 22))
        stroke(ctx, inner, rgb(0.75, 0.78, 0.85, 0.5), 1.2)
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4 + .pi / 8
            line(ctx, (50 + cos(a) * 31, 48 + sin(a) * 31), (50 + cos(a) * 41, 48 + sin(a) * 41), rgb(0.05, 0.05, 0.07, 0.8), 1.2)
        }
        // Clamps at the four compass points
        for (dx, dy) in [(0.0, 1.0), (1.0, 0.0), (0.0, -1.0), (-1.0, 0.0)] as [(CGFloat, CGFloat)] {
            let cx = 50 + dx * 36, cy = 48 + dy * 36
            let w: CGFloat = dx == 0 ? 14 : 7, h: CGFloat = dx == 0 ? 7 : 14
            let r = rect(cx - w / 2, cy - h / 2, w, h, r: 1.5)
            hazard(ctx, r, from: cx - w / 2, to: cx + w / 2, y0: cy - h / 2, y1: cy + h / 2, width: 2.5, a: amber, b: hazardDark)
            stroke(ctx, r, ink, 0.8)
        }
        // Core window
        let window = circle(50, 48, 17)
        radial(ctx, [rgb(0.25, 0.7, 0.85), rgb(0.03, 0.15, 0.22), rgb(0.01, 0.03, 0.06)], center: CGPoint(x: 50, y: 48), radius: 17,
               locations: [0, 0.6, 1], clip: window)
        stroke(ctx, window, rgb(0.8, 0.85, 0.9), 2)
        stroke(ctx, circle(50, 48, 19.5), ink, 1.5)
        // Window cage bars
        for a in stride(from: CGFloat(0), to: .pi, by: .pi / 3) {
            line(ctx, (50 - cos(a) * 16, 48 - sin(a) * 16), (50 + cos(a) * 16, 48 + sin(a) * 16), rgb(0.07, 0.08, 0.1, 0.9), 1.4)
        }
        rivets(ctx, (0..<8).map { i in
            let a = CGFloat(i) * .pi / 4
            return (50 + cos(a) * 25, 48 + sin(a) * 25)
        }, r: 1.6)
        // Lifting eye
        stroke(ctx, circle(50, 93, 4.5), steelMid, 2.6)
        fill(ctx, rect(46, 86, 8, 4), steelDark)
        // Specular
        fill(ctx, path([(24, 70), (36, 82), (44, 84), (28, 66)]), rgb(1, 1, 1, 0.18))
    }

    static func drawPodCore(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 1, 1, 1), rgb(0.6, 1, 1, 0.8), rgb(0.2, 0.8, 1, 0)], center: CGPoint(x: 50, y: 48), radius: 26,
               locations: [0, 0.35, 1])
        for i in 0..<4 {
            let a = CGFloat(i) * .pi / 2 + .pi / 4
            line(ctx, (50 + cos(a) * 20, 48 + sin(a) * 20), (50 + cos(a) * 30, 48 + sin(a) * 30), rgb(0.6, 1, 1, 0.8), 1.4)
        }
    }

    static func drawCradle(_ ctx: CGContext) {
        // Base plate
        let plate = path([(4, 0), (116, 0), (108, 12), (12, 12)])
        linear(ctx, plate, [rgb(0.45, 0.47, 0.52), rgb(0.15, 0.16, 0.19)], CGPoint(x: 0, y: 12), CGPoint(x: 0, y: 0))
        hazard(ctx, path([(12, 2), (108, 2), (106, 6), (14, 6)]), from: 10, to: 110, y0: 2, y1: 6, width: 4, a: amber, b: hazardDark)
        stroke(ctx, plate, ink, 1.2)
        // Pylon
        let pylon = path([(50, 12), (70, 12), (66, 22), (54, 22)])
        linear(ctx, pylon, [steelLight, steelDark], CGPoint(x: 50, y: 22), CGPoint(x: 70, y: 12))
        stroke(ctx, pylon, ink, 1)
        // Arms
        for s: CGFloat in [-1, 1] {
            let arm = path([(60 + s * 16, 12), (60 + s * 24, 12), (60 + s * 34, 34), (60 + s * 30, 50), (60 + s * 24, 48),
                            (60 + s * 26, 34)])
            linear(ctx, arm, [steelLight, steelMid, steelDark], CGPoint(x: 60 + s * 34, y: 50), CGPoint(x: 60 + s * 16, y: 12))
            stroke(ctx, arm, ink, 1.2)
            fill(ctx, circle(60 + s * 28, 30, 2), rgb(0.1, 0.1, 0.12))
            // Status lamps
            fill(ctx, rect(60 + s * 40 - 3, 13, 6, 3, r: 1), rgb(0.2, 1, 0.5))
        }
    }

    // MARK: Gun emplacement

    static func drawTurretBase(_ ctx: CGContext) {
        // Bunker
        let bunker = path([(3, 0), (97, 0), (84, 26), (16, 26)])
        linear(ctx, bunker, [rgb(0.55, 0.52, 0.48), rgb(0.3, 0.28, 0.27), rgb(0.14, 0.13, 0.13)],
               CGPoint(x: 10, y: 26), CGPoint(x: 90, y: 0), locations: [0, 0.5, 1])
        hazard(ctx, path([(5, 1), (95, 1), (92, 7), (8, 7)]), from: 0, to: 100, y0: 1, y1: 7, width: 5, a: amber, b: hazardDark)
        stroke(ctx, bunker, ink, 1.5)
        line(ctx, (14, 16), (86, 16), rgb(0, 0, 0, 0.35), 0.8)
        rivets(ctx, [(20, 11), (34, 11), (50, 11), (66, 11), (80, 11)], r: 1.4)
        // Rotating dome
        let dome = CGMutablePath()
        dome.addArc(center: CGPoint(x: 50, y: 26), radius: 24, startAngle: 0, endAngle: .pi, clockwise: false)
        dome.closeSubpath()
        linear(ctx, dome, [rgb(0.78, 0.76, 0.72), rgb(0.38, 0.36, 0.35), rgb(0.16, 0.15, 0.15)],
               CGPoint(x: 34, y: 48), CGPoint(x: 66, y: 26), locations: [0, 0.5, 1])
        stroke(ctx, dome, ink, 1.4)
        // Armour bands
        let band = CGMutablePath()
        band.addArc(center: CGPoint(x: 50, y: 26), radius: 17, startAngle: 0.15, endAngle: .pi - 0.15, clockwise: false)
        stroke(ctx, band, rgb(0, 0, 0, 0.4), 1)
        // Sensor slit
        fill(ctx, rect(39, 31, 22, 5, r: 2), rgb(0.06, 0.02, 0.02))
    }

    static func drawTurretEye(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0)], center: CGPoint(x: 50, y: 33.5), radius: 12)
    }

    static func drawTurretBarrel(_ ctx: CGContext) {
        for y: CGFloat in [8, 18] {
            let b = rect(14, y, 72, 4.5, r: 1.5)
            linear(ctx, b, [rgb(0.7, 0.7, 0.72), rgb(0.2, 0.2, 0.22)], CGPoint(x: 0, y: y + 4.5), CGPoint(x: 0, y: y))
            stroke(ctx, b, ink, 0.8)
            let brake = rect(80, y - 1.5, 12, 7.5, r: 1.5)
            linear(ctx, brake, [rgb(0.55, 0.55, 0.58), rgb(0.12, 0.12, 0.14)], CGPoint(x: 0, y: y + 6), CGPoint(x: 0, y: y - 1.5))
            stroke(ctx, brake, ink, 0.8)
        }
        let breech = rect(2, 3, 30, 24, r: 5)
        linear(ctx, breech, [rgb(0.62, 0.6, 0.56), rgb(0.22, 0.21, 0.2)], CGPoint(x: 0, y: 27), CGPoint(x: 0, y: 3))
        stroke(ctx, breech, ink, 1)
        rivets(ctx, [(9, 9), (9, 21), (25, 9), (25, 21)], r: 1.2)
    }

    static func drawTurretWreck(_ ctx: CGContext) {
        let bunker = path([(3, 0), (97, 0), (90, 10), (78, 16), (70, 12), (58, 20), (44, 14), (30, 19), (20, 12), (10, 13)])
        linear(ctx, bunker, [rgb(0.25, 0.22, 0.2), rgb(0.08, 0.07, 0.07)], CGPoint(x: 0, y: 20), CGPoint(x: 0, y: 0))
        stroke(ctx, bunker, ink, 1.5)
        fill(ctx, path([(40, 0), (60, 0), (56, 9), (44, 9)]), rgb(0.02, 0.02, 0.02))
        radial(ctx, [rgb(1, 0.4, 0.1, 0.8), rgb(1, 0.3, 0.05, 0)], center: CGPoint(x: 50, y: 8), radius: 9)
    }

    // MARK: Reactor — fission plant with twin cooling stacks

    static func drawReactor(_ ctx: CGContext) {
        // Cooling stacks (behind the building)
        for s: CGFloat in [-1, 1] {
            let cx = 100 + s * 64
            let tower = path([(cx - 16, 56), (cx + 16, 56), (cx + 11, 96), (cx + 13, 132), (cx - 13, 132), (cx - 11, 96)])
            linear(ctx, tower, [rgb(0.72, 0.7, 0.66), rgb(0.42, 0.4, 0.38), rgb(0.2, 0.19, 0.19)],
                   CGPoint(x: cx - 16, y: 120), CGPoint(x: cx + 16, y: 60), locations: [0, 0.5, 1])
            for k in 0..<3 {
                let y = 128 - CGFloat(k) * 6
                let stripe = path([(cx - 13, y - 3), (cx + 13, y - 3), (cx + 13, y), (cx - 13, y)])
                fill(ctx, stripe, k % 2 == 0 ? rgb(0.75, 0.15, 0.1) : rgb(0.9, 0.88, 0.85))
            }
            stroke(ctx, tower, ink, 1.5)
            for k in 0..<5 { line(ctx, (cx - 10, 66 + CGFloat(k) * 6), (cx + 10, 66 + CGFloat(k) * 6), rgb(0, 0, 0, 0.18), 0.8) }
            fill(ctx, CGPath(ellipseIn: CGRect(x: cx - 13, y: 129, width: 26, height: 6), transform: nil), rgb(0.05, 0.05, 0.05))
        }
        // Main hall
        let hall = rect(18, 12, 164, 58, r: 3)
        linear(ctx, hall, [rgb(0.6, 0.62, 0.66), rgb(0.32, 0.34, 0.38), rgb(0.16, 0.17, 0.2)],
               CGPoint(x: 18, y: 70), CGPoint(x: 182, y: 12), locations: [0, 0.5, 1])
        for i in 0..<11 {
            let x = 26 + CGFloat(i) * 15
            line(ctx, (x, 16), (x, 66), rgb(0, 0, 0, 0.25), 1.2)
            line(ctx, (x + 1.5, 16), (x + 1.5, 66), rgb(1, 1, 1, 0.12), 0.8)
        }
        // Window strip
        for i in 0..<10 {
            fill(ctx, rect(28 + CGFloat(i) * 15, 52, 8, 7, r: 1), rgb(0.08, 0.07, 0.06))
        }
        stroke(ctx, hall, ink, 1.6)
        // Pipes to the stacks
        for s: CGFloat in [-1, 1] {
            let p = rect(s < 0 ? 46 : 140, 74, 14, 7, r: 3)
            linear(ctx, p, [steelLight, steelDark], CGPoint(x: 0, y: 81), CGPoint(x: 0, y: 74))
            stroke(ctx, p, ink, 0.8)
        }
        // Containment dome
        let dome = CGMutablePath()
        dome.addArc(center: CGPoint(x: 100, y: 68), radius: 44, startAngle: 0, endAngle: .pi, clockwise: false)
        dome.closeSubpath()
        linear(ctx, dome, [rgb(0.88, 0.9, 0.93), rgb(0.5, 0.53, 0.58), rgb(0.2, 0.21, 0.25)],
               CGPoint(x: 72, y: 108), CGPoint(x: 132, y: 68), locations: [0, 0.5, 1])
        for k in 1..<4 {
            let arc = CGMutablePath()
            arc.addArc(center: CGPoint(x: 100, y: 68), radius: 44 - CGFloat(k) * 9, startAngle: 0.1, endAngle: .pi - 0.1, clockwise: false)
            stroke(ctx, arc, rgb(0, 0, 0, 0.22), 1)
        }
        for k in 0..<7 {
            let a = CGFloat(k + 1) * .pi / 8
            line(ctx, (100 + cos(a) * 20, 68 + sin(a) * 20), (100 + cos(a) * 44, 68 + sin(a) * 44), rgb(0, 0, 0, 0.18), 0.9)
        }
        stroke(ctx, dome, ink, 1.6)
        // Core viewport
        let slot = rect(91, 72, 18, 32, r: 8)
        linear(ctx, slot, [rgb(0.2, 0.12, 0.05), rgb(0.03, 0.02, 0.02)], CGPoint(x: 0, y: 104), CGPoint(x: 0, y: 72))
        stroke(ctx, slot, rgb(0.85, 0.85, 0.88), 1.6)
        for y: CGFloat in [80, 88, 96] { line(ctx, (91, y), (109, y), rgb(0.1, 0.1, 0.12), 1.2) }
        // Trefoil warning plate
        fill(ctx, rect(88, 22, 24, 22, r: 2), rgb(0.95, 0.78, 0.1))
        stroke(ctx, rect(88, 22, 24, 22, r: 2), ink, 1)
        for k in 0..<3 {
            let a0 = CGFloat(k) * 2 * .pi / 3 + .pi / 2 - .pi / 6
            let sector = CGMutablePath()
            sector.move(to: CGPoint(x: 100, y: 33))
            sector.addArc(center: CGPoint(x: 100, y: 33), radius: 8.5, startAngle: a0, endAngle: a0 + .pi / 3, clockwise: false)
            sector.closeSubpath()
            fill(ctx, sector, ink)
        }
        fill(ctx, circle(100, 33, 3.4), rgb(0.95, 0.78, 0.1))
        fill(ctx, circle(100, 33, 2.2), ink)
        // Foundation slab with hazard edge
        let slab = path([(0, 0), (200, 0), (194, 13), (6, 13)])
        linear(ctx, slab, [rgb(0.4, 0.38, 0.36), rgb(0.14, 0.13, 0.13)], CGPoint(x: 0, y: 13), CGPoint(x: 0, y: 0))
        hazard(ctx, path([(6, 3), (194, 3), (192, 8), (8, 8)]), from: 0, to: 200, y0: 3, y1: 8, width: 6, a: amber, b: hazardDark)
        stroke(ctx, slab, ink, 1.4)
        // Lamp housings on the stacks
        for s: CGFloat in [-1, 1] { fill(ctx, circle(100 + s * 64, 138, 2.6), rgb(0.2, 0.05, 0.05)) }
    }

    static func drawReactorGlow(_ ctx: CGContext) {
        // Emissive parts only, tinted by heat at draw time.
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0.55), rgb(1, 1, 1, 0)], center: CGPoint(x: 100, y: 88), radius: 30,
               locations: [0, 0.35, 1])
        fill(ctx, rect(93, 74, 14, 28, r: 7), rgb(1, 1, 1, 1))
        for i in 0..<10 {
            fill(ctx, rect(29 + CGFloat(i) * 15, 53, 6, 5, r: 1), rgb(1, 1, 1, 0.55))
        }
        for s: CGFloat in [-1, 1] {
            radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0)], center: CGPoint(x: 100 + s * 64, y: 138), radius: 7)
        }
    }

    static func drawReactorRuin(_ ctx: CGContext) {
        let rubble = path([(0, 0), (200, 0), (192, 14), (170, 30), (160, 22), (140, 40), (118, 26), (100, 44), (84, 24),
                           (62, 36), (44, 22), (30, 30), (10, 16)])
        linear(ctx, rubble, [rgb(0.22, 0.2, 0.19), rgb(0.06, 0.05, 0.05)], CGPoint(x: 0, y: 44), CGPoint(x: 0, y: 0))
        stroke(ctx, rubble, ink, 1.5)
        radial(ctx, [rgb(1, 0.45, 0.1, 0.9), rgb(1, 0.2, 0.05, 0)], center: CGPoint(x: 100, y: 12), radius: 26)
    }

    // MARK: Fuel cell

    static func drawFuel(_ ctx: CGContext) {
        // Frame legs
        for s: CGFloat in [-1, 1] {
            line(ctx, (40 + s * 22, 16), (40 + s * 32, 1), steelDark, 4)
            line(ctx, (40 + s * 36, 1.5), (40 + s * 26, 1.5), steelMid, 3)
        }
        fill(ctx, rect(14, 10, 52, 6, r: 2), steelDark)
        // Faceted tank: three vertical faces
        let body = path([(14, 16), (66, 16), (73, 26), (73, 88), (66, 98), (14, 98), (7, 88), (7, 26)])
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        ctx.setFillColor(rgb(0.36, 0.42, 0.44)); ctx.fill(CGRect(x: 0, y: 0, width: 24, height: 110))
        ctx.setFillColor(rgb(0.62, 0.7, 0.72)); ctx.fill(CGRect(x: 24, y: 0, width: 32, height: 110))
        ctx.setFillColor(rgb(0.24, 0.28, 0.3)); ctx.fill(CGRect(x: 56, y: 0, width: 30, height: 110))
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                           colors: [rgb(1, 1, 1, 0.18), rgb(0, 0, 0, 0.25)] as CFArray, locations: nil)!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 98), end: CGPoint(x: 0, y: 16), options: [])
        ctx.restoreGState()
        // Bands
        for y: CGFloat in [26, 84] {
            hazard(ctx, rect(7, y, 66, 6), from: 7, to: 73, y0: y, y1: y + 6, width: 4, a: amber, b: hazardDark)
        }
        stroke(ctx, body, ink, 1.6)
        line(ctx, (24, 18), (24, 96), rgb(0, 0, 0, 0.35), 0.8)
        line(ctx, (56, 18), (56, 96), rgb(0, 0, 0, 0.35), 0.8)
        // Gauge window
        let gauge = rect(34, 36, 12, 42, r: 3)
        fill(ctx, gauge, rgb(0.03, 0.05, 0.05))
        stroke(ctx, gauge, rgb(0.85, 0.9, 0.9), 1.2)
        // Stencil
        ctx.saveGState()
        ctx.translateBy(x: 17, y: 57)
        ctx.rotate(by: .pi / 2)
        text(ctx, "FUEL", at: CGPoint(x: 0, y: -3), size: 9, color: rgb(0.1, 0.1, 0.1, 0.85))
        ctx.restoreGState()
        // Valve cap
        let cap = rect(32, 98, 16, 8, r: 2)
        linear(ctx, cap, [steelLight, steelDark], CGPoint(x: 0, y: 106), CGPoint(x: 0, y: 98))
        stroke(ctx, cap, ink, 1)
        fill(ctx, rect(26, 104, 28, 3, r: 1.5), rgb(0.75, 0.15, 0.1))
    }

    // MARK: Gate switch and gate emitter

    static func drawSwitch(_ ctx: CGContext) {
        let plate = path([(4, 0), (56, 0), (49, 12), (11, 12)])
        linear(ctx, plate, [steelMid, steelDark], CGPoint(x: 0, y: 12), CGPoint(x: 0, y: 0))
        stroke(ctx, plate, ink, 1.2)
        let housing = rect(13, 11, 34, 36, r: 6)
        linear(ctx, housing, [rgb(0.6, 0.62, 0.66), rgb(0.2, 0.21, 0.24)], CGPoint(x: 13, y: 47), CGPoint(x: 47, y: 11))
        stroke(ctx, housing, ink, 1.2)
        fill(ctx, circle(30, 30, 12), rgb(0.06, 0.06, 0.07))
        stroke(ctx, circle(30, 30, 12), rgb(0.85, 0.85, 0.88), 1.4)
        radial(ctx, [rgb(0.5, 0.5, 0.55), rgb(0.1, 0.1, 0.12)], center: CGPoint(x: 27, y: 33), radius: 10, clip: circle(30, 30, 9.5))
        hazard(ctx, rect(13, 11, 34, 5), from: 13, to: 47, y0: 11, y1: 16, width: 3, a: amber, b: hazardDark)
    }

    static func drawSwitchLens(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0.6), rgb(1, 1, 1, 0)], center: CGPoint(x: 30, y: 30), radius: 15,
               locations: [0, 0.5, 1])
    }

    static func drawEmitter(_ ctx: CGContext) {
        let body = rect(4, 18, 56, 28, r: 5)
        linear(ctx, body, [rgb(0.6, 0.62, 0.68), rgb(0.18, 0.19, 0.23)], CGPoint(x: 0, y: 46), CGPoint(x: 0, y: 18))
        stroke(ctx, body, ink, 1.4)
        fill(ctx, rect(10, 28, 44, 8, r: 3), rgb(0.85, 0.95, 1.0))
        rivets(ctx, [(10, 41), (54, 41), (10, 23), (54, 23)], r: 1.6)
    }

    // MARK: Effects

    static func drawDot(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0.5), rgb(1, 1, 1, 0.12), rgb(1, 1, 1, 0)], center: CGPoint(x: 0.5, y: 0.5),
               radius: 0.5, locations: [0, 0.2, 0.55, 1])
    }

    static func drawSpark(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.scaleBy(x: 1, y: 0.25)
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0.4), rgb(1, 1, 1, 0)], center: CGPoint(x: 2, y: 2), radius: 2, locations: [0, 0.3, 1])
        ctx.restoreGState()
    }

    static func drawSmoke(_ ctx: CGContext) {
        var r = SplitMix(seed: 7)
        for _ in 0..<26 {
            let x = 0.5 + (r.unit() - 0.5) * 0.4, y = 0.5 + (r.unit() - 0.5) * 0.4
            let rad = 0.12 + r.unit() * 0.22
            radial(ctx, [rgb(1, 1, 1, 0.22), rgb(1, 1, 1, 0)], center: CGPoint(x: x, y: y), radius: rad)
        }
    }

    static func drawRing(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 1, 1, 0), rgb(1, 1, 1, 0), rgb(1, 1, 1, 0.3), rgb(1, 1, 1, 1), rgb(1, 1, 1, 0)],
               center: CGPoint(x: 0.5, y: 0.5), radius: 0.5, locations: [0, 0.6, 0.82, 0.9, 1])
    }

    static func drawFlare(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0)], center: CGPoint(x: 0.5, y: 0.5), radius: 0.18)
        for a in [0.0, CGFloat.pi / 2] {
            ctx.saveGState()
            ctx.translateBy(x: 0.5, y: 0.5)
            ctx.rotate(by: a)
            ctx.scaleBy(x: 1, y: 0.04)
            radial(ctx, [rgb(1, 1, 1, 0.9), rgb(1, 1, 1, 0)], center: .zero, radius: 0.5)
            ctx.restoreGState()
        }
    }

    static func drawBeam(_ ctx: CGContext) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                           colors: [rgb(1, 1, 1, 0), rgb(1, 1, 1, 0.35), rgb(1, 1, 1, 1), rgb(1, 1, 1, 0.35), rgb(1, 1, 1, 0)] as CFArray,
                           locations: [0, 0.3, 0.5, 0.7, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 1), options: [])
    }

    static func drawBolt(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.scaleBy(x: 1, y: 3.0 / 8.0)
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0.6), rgb(1, 1, 1, 0)], center: CGPoint(x: 4, y: 4), radius: 4, locations: [0, 0.35, 1])
        ctx.restoreGState()
    }

    static func drawShield(_ ctx: CGContext) {
        // Honeycomb bubble: bright rim, faint hex lattice fading to the centre.
        let c = CGPoint(x: 50, y: 50)
        radial(ctx, [rgb(1, 1, 1, 0.0), rgb(1, 1, 1, 0.05), rgb(1, 1, 1, 0.35), rgb(1, 1, 1, 0.95), rgb(1, 1, 1, 0)],
               center: c, radius: 48, locations: [0, 0.55, 0.85, 0.95, 1])
        ctx.saveGState()
        ctx.addPath(circle(50, 50, 46))
        ctx.clip()
        let hexR: CGFloat = 6
        let dx = hexR * 1.5, dy = hexR * sqrt(3)
        var col = 0
        var x: CGFloat = 0
        while x < 104 {
            var y: CGFloat = col % 2 == 0 ? 0 : dy / 2
            while y < 104 {
                let dist = hypot(x - 50, y - 50) / 46
                let p = CGMutablePath()
                for k in 0..<6 {
                    let a = CGFloat(k) * .pi / 3
                    let pt = CGPoint(x: x + cos(a) * hexR * 0.9, y: y + sin(a) * hexR * 0.9)
                    if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                p.closeSubpath()
                stroke(ctx, p, rgb(1, 1, 1, 0.08 + 0.45 * pow(dist, 3)), 0.6)
                y += dy
            }
            x += dx
            col += 1
        }
        ctx.restoreGState()
    }

    static func drawReticle(_ ctx: CGContext) {
        stroke(ctx, circle(50, 50, 30), rgb(1, 1, 1, 0.9), 3)
        for k in 0..<4 {
            let a = CGFloat(k) * .pi / 2
            line(ctx, (50 + cos(a) * 36, 50 + sin(a) * 36), (50 + cos(a) * 46, 50 + sin(a) * 46), rgb(1, 1, 1, 0.9), 4)
        }
        fill(ctx, circle(50, 50, 3), rgb(1, 1, 1))
    }

    static func drawChainLink(_ ctx: CGContext) {
        // A segment of the tether: braided cable with a bright filament.
        let body = rect(0, 5, 16, 6, r: 3)
        linear(ctx, body, [rgb(0.8, 0.82, 0.86), rgb(0.25, 0.26, 0.3)], CGPoint(x: 0, y: 11), CGPoint(x: 0, y: 5))
        line(ctx, (1, 8), (15, 8), rgb(1, 1, 1, 0.45), 0.8)
        for x in stride(from: CGFloat(2), to: 16, by: 4) { line(ctx, (x, 5.5), (x + 2, 10.5), rgb(0, 0, 0, 0.35), 0.7) }
    }

    static func drawDebris(_ ctx: CGContext, seed: Int) {
        var r = SplitMix(seed: UInt64(seed + 11))
        var pts: [(CGFloat, CGFloat)] = []
        let n = 5 + seed % 3
        for k in 0..<n {
            let a = CGFloat(k) / CGFloat(n) * 2 * .pi + CGFloat(r.unit()) * 0.5
            let rad = 4 + CGFloat(r.unit()) * 5.5
            pts.append((10 + cos(a) * rad, 10 + sin(a) * rad))
        }
        let p = path(pts)
        linear(ctx, p, [steelLight, steelMid, steelDark], CGPoint(x: 3, y: 17), CGPoint(x: 17, y: 3))
        stroke(ctx, p, ink, 0.8)
        if seed % 2 == 0 {
            hazard(ctx, p, from: 2, to: 18, y0: 9, y1: 12, width: 1.5, a: amber, b: hazardDark)
        }
    }

    static func drawBar(_ ctx: CGContext) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                           colors: [rgb(1, 1, 1, 0), rgb(1, 1, 1, 1), rgb(1, 1, 1, 1), rgb(1, 1, 1, 0)] as CFArray,
                           locations: [0, 0.18, 0.82, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 1, y: 0), options: [])
    }

    // MARK: Logo

    static func drawLogo(_ ctx: CGContext) {
        let title = "THRUST"
        let font = CTFontCreateWithName("AvenirNextCondensed-Heavy" as CFString, 230, nil)
        let attr = NSAttributedString(string: title, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): 34
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        let origin = CGPoint(x: (1100 - CGFloat(w)) / 2 + 17, y: 62)

        // Outer glow stroke
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.setLineJoin(.round)
        ctx.setTextDrawingMode(.stroke)
        ctx.setLineWidth(18)
        ctx.setStrokeColor(rgb(0.1, 0.55, 0.9, 0.35))
        ctx.textPosition = origin
        CTLineDraw(line, ctx)
        ctx.setLineWidth(8)
        ctx.setStrokeColor(rgb(0.02, 0.05, 0.1, 1))
        ctx.textPosition = origin
        CTLineDraw(line, ctx)
        ctx.restoreGState()

        // Chrome gradient fill
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.setTextDrawingMode(.clip)
        ctx.textPosition = origin
        CTLineDraw(line, ctx)
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                           colors: [rgb(1, 1, 1), rgb(0.75, 0.92, 1.0), rgb(0.25, 0.55, 0.85), rgb(0.95, 0.75, 0.35), rgb(1.0, 0.95, 0.8)] as CFArray,
                           locations: [0, 0.38, 0.5, 0.62, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 230), end: CGPoint(x: 0, y: 62), options: [])
        // Horizontal scan cuts across the letters
        ctx.setFillColor(rgb(0.02, 0.05, 0.1, 0.55))
        for k in 0..<5 { ctx.fill(CGRect(x: 0, y: 92 + CGFloat(k) * 9, width: 1100, height: 2.2)) }
        ctx.restoreGState()

        // Fine highlight
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.setTextDrawingMode(.stroke)
        ctx.setLineWidth(1.6)
        ctx.setStrokeColor(rgb(1, 1, 1, 0.7))
        ctx.textPosition = origin
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}

/// Tiny deterministic generator for art.
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
