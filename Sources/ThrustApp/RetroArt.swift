import CoreGraphics

/// Authentic 1986 Superior Software BBC Micro *Thrust* Mode 1 pixel-art sprites.
enum RetroArt {
    private static let palette: [Character: (UInt8, UInt8, UInt8, UInt8)] = [
        ".": (0, 0, 0, 0),
        "K": (12, 12, 16, 255),
        "W": (255, 255, 255, 255),
        "R": (255, 42, 42, 255),
        "r": (176, 24, 24, 255),
        "G": (40, 255, 76, 255),
        "g": (22, 164, 44, 255),
        "Y": (255, 234, 48, 255),
        "y": (212, 140, 22, 255),
        "B": (42, 132, 255, 255),
        "b": (24, 72, 196, 255),
        "C": (44, 246, 255, 255),
        "c": (20, 164, 200, 255),
        "M": (255, 64, 242, 255),
        "m": (184, 34, 174, 255),
        "O": (255, 146, 36, 255),
    ]

    private static func drawPixels(_ ctx: CGContext, rows: [String], canvasW: Int, canvasH: Int) {
        ctx.setAllowsAntialiasing(false)
        ctx.setShouldAntialias(false)
        ctx.interpolationQuality = .none
        let h = rows.count
        let w = rows.first?.count ?? 0
        guard w > 0, h > 0 else { return }
        let cw = CGFloat(canvasW) / CGFloat(w)
        let ch = CGFloat(canvasH) / CGFloat(h)
        for (ry, row) in rows.enumerated() {
            let y = CGFloat(h - 1 - ry) * ch
            for (rx, chCode) in row.enumerated() {
                guard let px = palette[chCode], px.3 > 0 else { continue }
                ctx.setFillColor(CGColor(
                    srgbRed: CGFloat(px.0) / 255.0,
                    green: CGFloat(px.1) / 255.0,
                    blue: CGFloat(px.2) / 255.0,
                    alpha: CGFloat(px.3) / 255.0
                ))
                ctx.fill(CGRect(x: CGFloat(rx) * cw, y: y, width: cw + 0.02, height: ch + 0.02))
            }
        }
    }

    static func register(_ add: Art.Add) {
        // Classic BBC Micro Thrust delta lander pointing UP (16x16 -> 128x128px)
        let ship = [
            ".......WW.......",
            "......WWWW......",
            "......WCCW......",
            ".....WWCCWW.....",
            ".....WWWWWW.....",
            "....WWYYYYWW....",
            "....WWYYYYWW....",
            "...WWWYYYYWWW...",
            "...WWWRRRRWWW...",
            "..WWWWRRRRWWWW..",
            "..WW..WWWW..WW..",
            ".WW...WWWW...WW.",
            "WW...WW..WW...WW",
            "W....R....R....W",
            "................",
            "................",
        ]
        add("retroShip", 128, 128, nil) { ctx in drawPixels(ctx, rows: ship, canvasW: 128, canvasH: 128) }

        // Krellen Pod (16x16 -> 128x128px)
        let pod = [
            "......WWWW......",
            "....WWMMMMWW....",
            "...WMMCCCCMMW...",
            "..WMCCWWWWCCMW..",
            ".WMCCWWWWWWCCMW.",
            ".WMCWWCCCCWWCMW.",
            "WMCWWCWWWWCWWCMW",
            "WMCWWCWWWWCWWCMW",
            "WMCWWCWWWWCWWCMW",
            "WMCWWCWWWWCWWCMW",
            ".WMCWWCCCCWWCMW.",
            ".WMCCWWWWWWCCMW.",
            "..WMCCWWWWCCMW..",
            "...WMMCCCCMMW...",
            "....WWMMMMWW....",
            "......WWWW......",
        ]
        add("retroPod", 128, 128, nil) { ctx in drawPixels(ctx, rows: pod, canvasW: 128, canvasH: 128) }

        // Pod Cradle plinth (20x10 -> 120x60px)
        let cradle = [
            ".GG..........GG.",
            "GGG..........GGG",
            "GGGG........GGGG",
            "GGGGGGGGGGGGGGGG",
            ".CCCCCCCCCCCCCC.",
            ".CWWWWWWWWWWWWC.",
            "GGGGGGGGGGGGGGGG",
            "gggggggggggggggg",
            "YYYYYYYYYYYYYYYY",
            "GGGGGGGGGGGGGGGG",
        ]
        add("retroCradle", 120, 60, nil) { ctx in drawPixels(ctx, rows: cradle, canvasW: 120, canvasH: 60) }

        // Limpet Gun Emplacement Base (16x10 -> 128x80px)
        let turretBase = [
            ".....WWWWWW.....",
            "....WRRRRRRW....",
            "...WRRYWWYRWW...",
            "...WRRRRRRRRW...",
            "..WWWWWWWWWWWW..",
            "..YYYYYYYYYYYY..",
            ".YYRRYRYYRYRRYY.",
            ".YYYYYYYYYYYYYY.",
            "RRRRRRRRRRRRRRRR",
            "YYYYYYYYYYYYYYYY",
        ]
        add("retroTurretBase", 128, 80, nil) { ctx in drawPixels(ctx, rows: turretBase, canvasW: 128, canvasH: 80) }

        // Turret Barrel pointing +X (16x6 -> 96x36px)
        let turretBarrel = [
            "WWWW............",
            "WYYWWWWWWWWWW...",
            "WYYRWWWWWWWWWWWR",
            "WYYRWWWWWWWWWWWR",
            "WYYWWWWWWWWWW...",
            "WWWW............",
        ]
        add("retroTurretBarrel", 96, 36, nil) { ctx in drawPixels(ctx, rows: turretBarrel, canvasW: 96, canvasH: 36) }

        // Smouldering Turret Wreck (16x10 -> 128x80px)
        let turretWreck = [
            "................",
            "........rr......",
            "....rr..rR......",
            "...rRrr.rY..rr..",
            "..rrrrrrrrrrrr..",
            "..rrYYrrYYrrYY..",
            ".rrrrRRRRrrrrrr.",
            ".rrYYYYYYYYYYrr.",
            "rrrrrrrrrrrrrrrr",
            "RRRRrrrrrrrrRRRR",
        ]
        add("retroTurretWreck", 128, 80, nil) { ctx in drawPixels(ctx, rows: turretWreck, canvasW: 128, canvasH: 80) }

        // Reactor Plant (20x14 -> 160x112px)
        let reactor = [
            ".RR..........RR.",
            ".WW..........WW.",
            ".RR..........RR.",
            ".YY..........YY.",
            ".YY..CCCCCC..YY.",
            ".YY..CWWWWC..YY.",
            ".YY.CCRRRRCC.YY.",
            "YYYYCRRRRRRCYYYY",
            "RRRRCRYYYYRCRRRR",
            "YYYYCRYYYYRCRYYY",
            "RRRRCRRRRRRCRRRR",
            "YYYYCCCCCCCCYYYY",
            "RRRRRRRRRRRRRRRR",
            "YYYYYYYYYYYYYYYY",
        ]
        add("retroReactor", 160, 112, nil) { ctx in drawPixels(ctx, rows: reactor, canvasW: 160, canvasH: 112) }

        // Ruined Reactor (20x14 -> 160x112px)
        let reactorRuin = [
            "................",
            "................",
            "................",
            "......rr........",
            ".r....rR....r...",
            ".r...r..r...r...",
            ".rr..rr.r..rr...",
            ".ryr.rrrr.ryr...",
            "rrrYrrrrrrrrYrrr",
            "rrrrrrrrrrrrrrrr",
            "rrYYrrYYYYrrYYrr",
            "rrrrrrrrrrrrrrrr",
            "rrrrrrrrrrrrrrrr",
            "RRRRrrrrrrrrRRRR",
        ]
        add("retroReactorRuin", 160, 112, nil) { ctx in drawPixels(ctx, rows: reactorRuin, canvasW: 160, canvasH: 112) }

        // Fuel Canister Tank (14x16 -> 112x128px)
        let fuel = [
            "....WWWWWW....",
            "....YYYYYY....",
            "..WWWWWWWWWW..",
            ".WWWWWWWWWWWW.",
            ".WYYYYYYYYYYW.",
            ".WYRRWYYWWRYW.",
            ".WYRWWWWWWYYW.",
            ".WYRRWYYWWRYW.",
            ".WYRWWYYWWYYW.",
            ".WYYYYYYYYYYW.",
            ".WRRRRRRRRRRW.",
            ".WYYYYYYYYYYW.",
            ".WRRRRRRRRRRW.",
            ".WWWWWWWWWWWW.",
            "..YYYYYYYYYY..",
            "..RRRRRRRRRR..",
        ]
        add("retroFuel", 112, 128, nil) { ctx in drawPixels(ctx, rows: fuel, canvasW: 112, canvasH: 128) }

        // Gate Switch Box (12x10 -> 96x80px)
        let switchBase = [
            "....CCCC....",
            "...CWWWWC...",
            "..CCCCCCCC..",
            "..CYYYYYYC..",
            ".CCCCCCCCCC.",
            ".CRRRRRRRRC.",
            ".CCCCCCCCCC.",
            "YYYYYYYYYYYY",
            "RRRRRRRRRRRR",
            "CCCCCCCCCCCC",
        ]
        add("retroSwitchBase", 96, 80, nil) { ctx in drawPixels(ctx, rows: switchBase, canvasW: 96, canvasH: 80) }

        // Laser Gate Emitter (8x10 -> 64x80px)
        let emitter = [
            "..WWWW..",
            ".WYYYYW.",
            "WYYRRYYW",
            "WRRRRRRW",
            "WYYRRYYW",
            "WRRRRRRW",
            "WYYRRYYW",
            "WYYRRYYW",
            ".WYYYYW.",
            "..WWWW..",
        ]
        add("retroEmitter", 64, 80, nil) { ctx in drawPixels(ctx, rows: emitter, canvasW: 64, canvasH: 80) }

        // Dotted Cyan Shield Circle (16x16 -> 128x128px)
        let shield = [
            ".....CCCCCC.....",
            "...CC......CC...",
            "..C..........C..",
            ".C............C.",
            ".C............C.",
            "C..............C",
            "C..............C",
            "C..............C",
            "C..............C",
            "C..............C",
            "C..............C",
            ".C............C.",
            ".C............C.",
            "..C..........C..",
            "...CC......CC...",
            ".....CCCCCC.....",
        ]
        add("retroShield", 128, 128, nil) { ctx in drawPixels(ctx, rows: shield, canvasW: 128, canvasH: 128) }

        // Tow Bar Link (4x8 -> 32x64px)
        let chain = [
            ".CC.",
            "CWWC",
            "CWWC",
            ".CC.",
            ".CC.",
            "CWWC",
            "CWWC",
            ".CC.",
        ]
        add("retroChain", 32, 64, nil) { ctx in drawPixels(ctx, rows: chain, canvasW: 32, canvasH: 64) }
    }
}
