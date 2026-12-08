// Ported from James Randall's MIT-licensed ts-thrust (`src/rendering.ts`, `src/main.ts`, `src/fuelCollection.ts`)
// derived from Kieran Connell's 6502 disassembly of Jeremy C. Smith's 1986 BBC Micro Thrust.

import Foundation

/// Software rasterizer producing the authentic 320x256 8-colour BBC Micro framebuffer.
public final class BBCRenderer {
    public let width = Level.internalWidth
    public let height = Level.internalHeight
    public var pixels: [UInt8]
    private var intersections: [Double] = []

    public init() {
        pixels = [UInt8](repeating: 0, count: Level.internalWidth * Level.internalHeight * 4)
        intersections.reserveCapacity(32)
    }

    @inline(__always)
    private func putPixel(_ x: Int, _ y: Int, _ c: BBCColor) {
        guard x >= 0, x < width, y >= 0, y < height else { return }
        let idx = (y * width + x) * 4
        pixels[idx] = c.r
        pixels[idx + 1] = c.g
        pixels[idx + 2] = c.b
        pixels[idx + 3] = 255
    }

    private func fillRect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: BBCColor) {
        let x0 = max(0, x), y0 = max(0, y)
        let x1 = min(width, x + w), y1 = min(height, y + h)
        guard x0 < x1, y0 < y1 else { return }
        for py in y0..<y1 {
            let row = py * width * 4
            for px in x0..<x1 {
                let idx = row + px * 4
                pixels[idx] = c.r
                pixels[idx + 1] = c.g
                pixels[idx + 2] = c.b
                pixels[idx + 3] = 255
            }
        }
    }

    private func clear(_ c: BBCColor) {
        for i in stride(from: 0, to: pixels.count, by: 4) {
            pixels[i] = c.r
            pixels[i + 1] = c.g
            pixels[i + 2] = c.b
            pixels[i + 3] = 255
        }
    }

    private func drawLine(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ c: BBCColor) {
        var cx = x0, cy = y0
        let dx = abs(x1 - x0), dy = abs(y1 - y0)
        let sx = x0 < x1 ? 1 : -1
        let sy = y0 < y1 ? 1 : -1
        var err = dx - dy
        while true {
            putPixel(cx, cy, c)
            if cx == x1 && cy == y1 { break }
            let e2 = 2 * err
            if e2 > -dy { err -= dy; cx += sx }
            if e2 < dx { err += dx; cy += sy }
        }
    }

    private func fillPolygon(_ points: [Vec2], color c: BBCColor, camY: Int) {
        guard points.count >= 3 else { return }
        var minY = Double.infinity, maxY = -Double.infinity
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
                let a = points[i], b = points[(i + 1) % points.count]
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
                    let row = y * width * 4
                    for x in x1...x2 {
                        let idx = row + x * 4
                        pixels[idx] = c.r
                        pixels[idx + 1] = c.g
                        pixels[idx + 2] = c.b
                        pixels[idx + 3] = 255
                    }
                }
                i += 2
            }
        }
    }

    private func drawRemappedSprite(_ sprite: BBCSprite, x: Int, y: Int, objectColor: BBCColor, terrainColor: BBCColor) {
        for sy in 0..<sprite.height {
            let py = y + sy
            if py < 0 || py >= height { continue }
            for sx in 0..<sprite.width {
                let px = x + sx
                if px < 0 || px >= width { continue }
                let code = sprite.pixels[sy * sprite.width + sx]
                let col: BBCColor
                switch code {
                case 0: continue
                case 1: col = .yellow
                case 2: col = terrainColor
                default: col = objectColor
                }
                putPixel(px, py, col)
            }
        }
    }

    private func drawMonoSprite(_ sprite: BBCSprite, x: Int, y: Int, color: BBCColor) {
        for sy in 0..<sprite.height {
            let py = y + sy
            if py < 0 || py >= height { continue }
            for sx in 0..<sprite.width {
                let px = x + sx
                if px < 0 || px >= width { continue }
                if sprite.pixels[sy * sprite.width + sx] != 0 {
                    putPixel(px, py, color)
                }
            }
        }
    }

    public func drawText(_ text: String, x: Int, y: Int, color: BBCColor, scale: Int = 1) {
        var cursorX = x
        for ch in text {
            if ch == " " {
                cursorX += BBCFont.charW * scale
                continue
            }
            let rows = BBCFont.glyphs[BBCFont.glyphIndex(for: ch)]
            for row in 0..<BBCFont.charH {
                let byte = rows[row]
                for col in 0..<BBCFont.charW where (byte & (0x80 >> col)) != 0 {
                    if scale == 1 {
                        putPixel(cursorX + col, y + row, color)
                    } else {
                        fillRect(cursorX + col * scale, y + row * scale, scale, scale, color)
                    }
                }
            }
            cursorX += BBCFont.charW * scale
        }
    }

    private func drawCenteredMessage(_ text: String) {
        let cx = (width - text.count * 8) / 2
        drawText(text, x: cx, y: 128, color: .white)
    }

    public func drawStatusBar(fuel: Int, lives: Int, score: Int) {
        let charW = BBCFont.charW
        let charH = BBCFont.charH
        let barHeight = 15

        fillRect(0, 0, width, barHeight + 1, .black)

        let bL = 2, bR = width - 3, bT = 0, bB = barHeight, corner = 5
        fillRect(bL, bT, bR - bL + 1, 1, .yellow)
        fillRect(bL, bT, 1, bB - bT - corner, .yellow)
        fillRect(bR, bT, 1, bB - bT - corner, .yellow)
        fillRect(bL + corner, bB, bR - bL - corner * 2 + 1, 1, .yellow)
        for i in 0...corner {
            putPixel(bL + i, bB - corner + i, .yellow)
            putPixel(bR - i, bB - corner + i, .yellow)
        }

        let labelY = 2
        let fuelX = 9 + 2 * charW
        let livesX = (width - 5 * charW) / 2
        let scoreX = width - 9 - 5 * charW - 2 * charW

        let rl1 = labelY + 1, rl2 = labelY + 3, gap = 1
        let segments: [(Int, Int)] = [
            (bL + 2, fuelX - gap - 1),
            (fuelX + 4 * charW + gap + 1, livesX - gap - 1),
            (livesX + 5 * charW + gap + 1, scoreX - gap - 1),
            (scoreX + 5 * charW + gap + 1, bR - 1),
        ]
        for (x1, x2) in segments where x2 > x1 {
            fillRect(x1, rl1, x2 - x1, 1, .red)
            fillRect(x1, rl2, x2 - x1, 1, .red)
        }

        drawText("FUEL", x: fuelX, y: labelY, color: .green)
        drawText("LIVES", x: livesX, y: labelY, color: .green)
        drawText("SCORE", x: scoreX, y: labelY, color: .green)

        let valueY = labelY + charH + 2
        let fuelStr = String(fuel)
        drawText(fuelStr, x: fuelX + 4 * charW - fuelStr.count * charW, y: valueY, color: .yellow)
        let livesStr = String(lives)
        drawText(livesStr, x: livesX + (5 * charW - livesStr.count * charW) / 2, y: valueY, color: .yellow)
        let scoreStr = String(score)
        drawText(scoreStr, x: scoreX + 5 * charW - scoreStr.count * charW, y: valueY, color: .yellow)
    }

    private func drawTeleportEffect(cx: Int, cy: Int, currentSize: Int, color: BBCColor) {
        let ox = cx - 4, oy = cy - 4
        for s in 1...currentSize {
            for i in 0..<s {
                let offset = s + i * 8
                fillRect(ox + 8 - 1 + offset, oy, 1, 8, color)
                fillRect(ox - offset, oy, 1, 8, color)
                fillRect(ox, oy + 8 - 1 + offset, 8, 1, color)
                fillRect(ox, oy - offset, 8, 1, color)
            }
        }
    }

    /// Renders a title background preview of any level without ship or status bar.
    public func renderTitlePreview(level: LevelDef, camXUnits: Double, camYUnits: Double) {
        clear(.black)
        let camX = Int((camXUnits * Level.worldScaleX).rounded())
        let camY = Int((camYUnits * Level.worldScaleY).rounded())
        drawTerrainAndObjects(level: level, camX: camX, camY: camY, terrainColor: level.terrainColor,
                              destroyedTurrets: [], destroyedFuel: [],
                              generatorDestroyed: false, generatorVisible: true, podDetached: false, doorPolygon: nil)
    }

    /// Renders the complete active 320x256 BBC Micro frame for `game`.
    public func render(game: Game, paused: Bool = false) {
        if game.gameOver {
            clear(.black)
            drawStatusBar(fuel: game.fuel, lives: game.lives, score: game.score)
            drawCenteredMessage("GAME OVER")
            return
        }

        if game.messageTimer > 0 {
            clear(.black)
            drawStatusBar(fuel: game.fuel, lives: game.lives, score: game.score)
            if let txt = game.messageText {
                drawCenteredMessage(txt)
            }
            return
        }

        var hideShip = false
        var tpOverlay: (shipCX: Int, shipCY: Int, podCX: Int, podCY: Int, hasPod: Bool, size: Int)?
        if let tp = game.teleport {
            let step = tp.step
            let size = step < 6 ? step + 1 : 12 - step
            let isExpansion = step < 6
            let shipVisible = size >= 3 || (tp.isDisappearing ? isExpansion : !isExpansion)
            hideShip = !shipVisible
            tpOverlay = (tp.shipCX, tp.shipCY, tp.podCX, tp.podCY, tp.hasPod, max(1, min(6, size)))
        }

        let camX = Int((game.scroll.windowPos.x * Level.worldScaleX).rounded())
        let camY = Int((game.scroll.windowPos.y * Level.worldScaleY).rounded())
        let podDetached = game.physics.state.podAttached
        let shouldHideShip = hideShip || (game.deathSequence?.shipDestroyed == true)

        let landscapeHidden = game.invisibleLandscape && !game.shieldKeyHeld
        let planetExploding = game.planetExplodeAnim > 0
        let lineColor = game.invisibleLandscape ? BBCColor.white : game.level.def.terrainColor
        let terrainBlack = landscapeHidden || planetExploding
        let effectiveTerrainColor = terrainBlack ? BBCColor.black : game.level.def.terrainColor

        if let explodeBg = game.planetExplodeBackgroundColor {
            clear(explodeBg)
        } else {
            clear(.black)
        }

        // Starfield
        for star in game.starField.stars {
            let sx = Int((star.x * Level.worldScaleX).rounded()) - camX
            let sy = Int((star.y * Level.worldScaleY).rounded()) - camY
            fillRect(sx, sy, 2, 2, star.color)
        }

        let doorPoly = game.doorState.polygon(config: game.level.def.doorConfig, camX: camX, camY: camY)
        drawTerrainAndObjects(
            level: game.level.def,
            camX: camX,
            camY: camY,
            terrainColor: effectiveTerrainColor,
            destroyedTurrets: game.destroyedTurrets,
            destroyedFuel: game.destroyedFuel,
            generatorDestroyed: game.generator.destroyed,
            generatorVisible: game.generator.visible,
            podDetached: podDetached,
            doorPolygon: doorPoly
        )

        // Player ship + shield
        let spriteIdx = game.rotationToSpriteIndex(game.playerRotation)
        let shipSprite = BBCSprites.ships[spriteIdx]
        let screenX = Int((game.playerX * Level.worldScaleX).rounded()) - camX
        let screenY = Int((game.playerY * Level.worldScaleY).rounded()) - camY
        let shipDrawX = Int((Double(screenX) - shipSprite.centerX).rounded())
        let shipDrawY = Int((Double(screenY) - shipSprite.centerY).rounded())

        if !shouldHideShip {
            drawMonoSprite(shipSprite.sprite, x: shipDrawX, y: shipDrawY, color: .yellow)
            if game.shieldActive {
                let sX = screenX - BBCSprites.shield.width / 2
                let sY = screenY - BBCSprites.shield.height / 2
                drawMonoSprite(BBCSprites.shield, x: sX, y: sY, color: .green)
            }
        }

        // Bullets & explosion particles
        for b in game.turretFiring.bullets {
            let sx = Int((b.x * Level.worldScaleX - Double(camX)).rounded())
            let sy = Int((b.y * Level.worldScaleY - Double(camY)).rounded())
            fillRect(sx, sy, 2, 2, lineColor)
        }
        for b in game.playerShooting.bullets where b.active {
            let sx = Int((b.x * Level.worldScaleX - Double(camX)).rounded())
            let sy = Int((b.y * Level.worldScaleY - Double(camY)).rounded())
            fillRect(sx, sy, 2, 2, lineColor)
        }
        for p in game.explosions {
            let sx = Int((p.x * Level.worldScaleX - Double(camX)).rounded())
            let sy = Int((p.y * Level.worldScaleY - Double(camY)).rounded())
            fillRect(sx, sy, 2, 2, p.color)
        }

        // Fuel tractor beams
        if game.fuelCollection.collectingFuelIndex >= 0 && (game.fuelCollection.tickCounter & 1) == 0 {
            let beamX = shipDrawX - 6
            let beamY = shipDrawY + 20
            drawLine(beamX, beamY + 30, beamX + 10, beamY, .yellow)
            let line2EndX = beamX + 10 + 12
            let line2StartX = line2EndX + 8
            drawLine(line2StartX, beamY + 30, line2EndX, beamY, .yellow)
        }

        // Pod tractor beam / tether + attached pod
        if game.teleport == nil && (game.podLineExists || podDetached) {
            let podCX: Int
            let podCY: Int
            if podDetached {
                podCX = Int((game.physics.state.podX * Level.worldScaleX).rounded()) - camX
                podCY = Int((game.physics.state.podY * Level.worldScaleY).rounded()) - camY
            } else {
                var psx = game.level.def.podPedestal.x * Level.worldScaleX - Double(camX)
                while psx < -Level.hdWorldWidth / 2 { psx += Level.hdWorldWidth }
                while psx > Level.hdWorldWidth / 2 { psx -= Level.hdWorldWidth }
                podCX = Int(psx.rounded()) + BBCSprites.podStand.width / 2
                podCY = Int((game.level.def.podPedestal.y * Level.worldScaleY).rounded()) - camY - 1 + BBCSprites.pod.height / 2
            }
            drawLine(screenX, screenY, podCX, podCY, lineColor)
            if podDetached {
                drawRemappedSprite(
                    BBCSprites.pod,
                    x: podCX - BBCSprites.pod.width / 2,
                    y: podCY - BBCSprites.pod.height / 2,
                    objectColor: game.level.def.objectColor,
                    terrainColor: effectiveTerrainColor
                )
            }
        }

        if let tp = tpOverlay {
            drawTeleportEffect(cx: tp.shipCX, cy: tp.shipCY, currentSize: tp.size, color: .yellow)
            if tp.hasPod {
                drawTeleportEffect(cx: tp.podCX, cy: tp.podCY, currentSize: tp.size, color: .white)
            }
        }

        drawStatusBar(fuel: game.fuel, lives: game.lives, score: game.score)

        if game.generator.planetCountdown >= 0 {
            let str = String(game.generator.planetCountdown)
            drawText(str, x: (width - str.count * 8) / 2, y: height / 2, color: .white)
        }
        if paused {
            drawCenteredMessage("PAUSED")
        }
    }

    private func drawTerrainAndObjects(
        level: LevelDef,
        camX: Int,
        camY: Int,
        terrainColor: BBCColor,
        destroyedTurrets: Set<Int>,
        destroyedFuel: Set<Int>,
        generatorDestroyed: Bool,
        generatorVisible: Bool,
        podDetached: Bool,
        doorPolygon: [Vec2]?
    ) {
        let ww = Level.hdWorldWidth
        let sx = Level.worldScaleX
        let sy = Level.worldScaleY
        let fx = Double(camX), fy = Double(camY)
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
                fillPolygon(pts, color: terrainColor, camY: camY)
            }
        }

        if let doorPolygon {
            for offset in offsets {
                fillPolygon(doorPolygon.map { Vec2($0.x + offset, $0.y) }, color: terrainColor, camY: camY)
            }
        }

        @inline(__always)
        func toScreenX(_ worldX: Double) -> Double {
            var x = worldX * sx - fx
            while x < -ww / 2.0 { x += ww }
            while x > ww / 2.0 { x -= ww }
            return x
        }

        if !generatorDestroyed && generatorVisible {
            let gx = Int(toScreenX(level.powerPlant.x).rounded())
            let gy = Int((level.powerPlant.y * sy - fy).rounded())
            drawRemappedSprite(BBCSprites.powerPlant, x: gx, y: gy - 2, objectColor: level.objectColor, terrainColor: terrainColor)
        }
        if !podDetached {
            let px = Int(toScreenX(level.podPedestal.x).rounded())
            let py = Int((level.podPedestal.y * sy - fy).rounded())
            drawRemappedSprite(BBCSprites.podStand, x: px, y: py - 1, objectColor: level.objectColor, terrainColor: terrainColor)
        }
        for i in 0..<level.fuel.count where !destroyedFuel.contains(i) {
            let f = level.fuel[i]
            let x = Int(toScreenX(f.x).rounded())
            let y = Int((f.y * sy - fy).rounded())
            drawRemappedSprite(BBCSprites.fuel, x: x, y: y - 2, objectColor: level.objectColor, terrainColor: terrainColor)
        }
        for i in 0..<level.turrets.count where !destroyedTurrets.contains(i) {
            let t = level.turrets[i]
            let sp: BBCSprite
            switch t.direction {
            case .upLeft: sp = BBCSprites.gunUpLeft
            case .upRight: sp = BBCSprites.gunUpRight
            case .downLeft: sp = BBCSprites.gunDownLeft
            case .downRight: sp = BBCSprites.gunDownRight
            }
            let x = Int(toScreenX(t.x).rounded())
            let y = Int((t.y * sy - fy).rounded())
            drawRemappedSprite(sp, x: x, y: y - 1, objectColor: level.objectColor, terrainColor: terrainColor)
        }
        for sw in level.switches {
            let sp = sw.direction == .left ? BBCSprites.switchLeft : BBCSprites.switchRight
            let x = Int(toScreenX(sw.x).rounded())
            let y = Int((sw.y * sy - fy).rounded())
            drawRemappedSprite(sp, x: x, y: y - 1, objectColor: level.objectColor, terrainColor: terrainColor)
        }
    }
}
