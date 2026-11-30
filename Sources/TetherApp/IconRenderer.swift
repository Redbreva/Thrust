import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Draws the 1024px app icon from the game's own art (`TetherApp --icon <file.png>`).
enum IconRenderer {
    static func write(to path: String) {
        let size = 1024
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let S = CGFloat(size)
        let inset: CGFloat = 100
        let tile = CGRect(x: inset, y: inset, width: S - inset * 2, height: S - inset * 2)
        let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

        // Shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: Art.rgb(0, 0, 0, 0.5))
        ctx.addPath(shape)
        ctx.setFillColor(Art.rgb(0.02, 0.03, 0.08))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        // Space backdrop
        Art.linear(ctx, shape, [Art.rgb(0.01, 0.02, 0.07), Art.rgb(0.05, 0.1, 0.24)], CGPoint(x: 0, y: S - inset), CGPoint(x: 0, y: inset))
        var r = SplitMix(seed: 3)
        for _ in 0..<70 {
            let x = inset + CGFloat(r.unit()) * tile.width, y = inset + CGFloat(r.unit()) * tile.height
            let rad = 1.5 + CGFloat(r.unit()) * 2.5
            ctx.setFillColor(Art.rgb(1, 1, 1, 0.4 + CGFloat(r.unit()) * 0.6))
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: rad, height: rad))
        }
        // Ringed giant
        Art.radial(ctx, [Art.rgb(0.95, 0.66, 0.42), Art.rgb(0.55, 0.3, 0.18), Art.rgb(0.2, 0.1, 0.08)],
                   center: CGPoint(x: 690, y: 700), radius: 170, locations: [0, 0.6, 1], clip: Art.circle(720, 690, 120))
        ctx.saveGState()
        ctx.translateBy(x: 720, y: 690)
        ctx.rotate(by: 0.3)
        ctx.scaleBy(x: 1, y: 0.28)
        Art.stroke(ctx, Art.circle(0, 0, 195), Art.rgb(0.95, 0.85, 0.7, 0.6), 26)
        ctx.restoreGState()

        // Cave rock with glowing rim
        let rock = Art.path([(inset, inset), (S - inset, inset), (S - inset, 330), (760, 330), (680, 250), (420, 250), (330, 380),
                             (inset, 380)])
        Art.linear(ctx, rock, [Art.rgb(0.32, 0.38, 0.5), Art.rgb(0.1, 0.12, 0.18)], CGPoint(x: 0, y: 380), CGPoint(x: 0, y: inset))
        let rim = Art.path([(inset, 380), (330, 380), (420, 250), (680, 250), (760, 330), (S - inset, 330)], close: false)
        Art.stroke(ctx, rim, Art.rgb(0.25, 0.92, 1, 0.25), 34)
        Art.stroke(ctx, rim, Art.rgb(0.25, 0.92, 1, 0.6), 14)
        Art.stroke(ctx, rim, Art.rgb(0.8, 1, 1, 1), 5)

        // Ship towing the core
        let shipC = CGPoint(x: 470, y: 640), podC = CGPoint(x: 560, y: 430)
        Art.stroke(ctx, Art.path([(shipC.x, shipC.y), (podC.x, podC.y)], close: false), Art.rgb(0.4, 0.95, 1, 0.35), 22)
        Art.stroke(ctx, Art.path([(shipC.x, shipC.y), (podC.x, podC.y)], close: false), Art.rgb(0.85, 1, 1, 1), 6)
        Art.radial(ctx, [Art.rgb(0.4, 0.95, 1, 0.7), Art.rgb(0.4, 0.95, 1, 0)], center: podC, radius: 130)
        ctx.saveGState()
        ctx.translateBy(x: podC.x - 80, y: podC.y - 80)
        ctx.scaleBy(x: 1.6, y: 1.6)
        Art.drawPod(ctx)
        ctx.restoreGState()
        // Engine plume
        ctx.saveGState()
        ctx.translateBy(x: shipC.x, y: shipC.y)
        ctx.rotate(by: 0.42)
        Art.radial(ctx, [Art.rgb(1, 1, 1, 1), Art.rgb(0.5, 0.85, 1, 0.8), Art.rgb(1, 0.5, 0.2, 0)], center: CGPoint(x: 0, y: -150),
                   radius: 110, locations: [0, 0.3, 1])
        ctx.translateBy(x: -150, y: -150)
        ctx.scaleBy(x: 3, y: 3)
        Art.drawShip(ctx)
        ctx.restoreGState()
        ctx.restoreGState()

        // Bezel highlight
        Art.stroke(ctx, shape, Art.rgb(1, 1, 1, 0.12), 4)

        guard let img = ctx.makeImage() else { return }
        let url = URL(fileURLWithPath: path)
        if let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
        }
    }
}
