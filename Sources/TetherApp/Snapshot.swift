import AppKit
import ImageIO
import Metal
import TetherCore
import UniformTypeIdentifiers

/// Renders staged scenes to PNG files without opening a window (`TetherApp --snapshot <dir>`).
enum Snapshot {
    static func run(outputDirectory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else {
            print("snapshot: no Metal device")
            return
        }
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let audio = AudioEngine()
        audio.masterMuted = true
        let input = InputManager()
        let scene = GameScene(renderer: renderer, audio: audio, input: input)
        let points = CGSize(width: 1440, height: 900)
        let px = (w: 1920, h: 1200)
        scene.debugSetView(points, pixelHeight: CGFloat(px.h))
        let frame = FrameData()

        func shoot(_ name: String) {
            scene.buildFrame(frame)
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: renderer.outputFormat, width: px.w, height: px.h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .shared
            guard let tex = device.makeTexture(descriptor: d), let cb = renderer.queue.makeCommandBuffer() else { return }
            renderer.render(frame, to: tex, commandBuffer: cb)
            cb.commit()
            cb.waitUntilCompleted()
            var bytes = [UInt8](repeating: 0, count: px.w * px.h * 4)
            tex.getBytes(&bytes, bytesPerRow: px.w * 4, from: MTLRegionMake2D(0, 0, px.w, px.h), mipmapLevel: 0)
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
            guard let ctx = CGContext(data: &bytes, width: px.w, height: px.h, bitsPerComponent: 8, bytesPerRow: px.w * 4, space: cs,
                                      bitmapInfo: info), let img = ctx.makeImage() else { return }
            let url = dir.appendingPathComponent(name + ".png")
            if let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, img, nil)
                CGImageDestinationFinalize(dest)
            }
            print("wrote \(url.path)")
        }

        // Title
        scene.debugAdvanceTitle(2.5)
        shoot("00_title")

        // Each planet shortly after arrival
        for i in 0..<LevelLibrary.all.count {
            scene.startGame(at: i)
            scene.debugPump(input: InputState(thrust: 0.55), seconds: 1.2)
            shoot(String(format: "%02d_planet_%d", i + 1, i + 1))
        }

        // Planet 1: tractor on the core, then towing it with the engine lit
        scene.startGame(at: 0)
        if let g = scene.currentGame {
            let above = g.pod.position + Vec2(0, Game.rodLength + 4)
            g.debugPlaceShip(at: above)
            scene.debugPump(input: InputState(thrust: 0.0, shield: true), seconds: 0.2)
            shoot("10_tractor")
            g.debugPlaceShip(at: g.pod.restPosition + Vec2(30, 160), velocity: Vec2(20, 30), angle: .pi / 2 + 0.3)
            g.debugAttachPod()
            scene.debugPump(input: InputState(thrust: 0.9), seconds: 0.6)
            shoot("11_towing")
        }

        // Planet 1 surface: reactor, guns and an explosion
        scene.startGame(at: 0)
        if let g = scene.currentGame, let r = g.reactor {
            g.debugPlaceShip(at: r.center + Vec2(150, 170), angle: .pi * 0.85)
            scene.debugPump(input: InputState(fire: true), seconds: 0.5)
            scene.debugExplosion(at: r.center + Vec2(260, 20))
            shoot("12_reactor_fight")
        }

        // Dark planet, inside the cave
        scene.startGame(at: 4)
        if let g = scene.currentGame {
            g.debugPlaceShip(at: Vec2(64 * 8, 64 * 14.5), velocity: Vec2(10, 0), angle: .pi / 2)
            scene.debugPump(input: InputState(thrust: 0.6), seconds: 0.4)
            shoot("13_dark_cave")
        }

        // Gate planet with the gate closed
        scene.startGame(at: 2)
        if let g = scene.currentGame {
            g.debugPlaceShip(at: Vec2(64 * 13.5, 64 * 8.5))
            scene.debugPump(input: InputState(thrust: 0.62, shield: true), seconds: 0.3)
            shoot("14_gate")
            scene.displayMode = .crt
            shoot("15_crt")
            scene.displayMode = .micro
            shoot("16_micro")
            scene.displayMode = .modern
            scene.debugSetScreen(.paused)
            shoot("17_pause")
        }
    }
}
