import AppKit
import ImageIO
import Metal
import ThrustCore
import UniformTypeIdentifiers

/// Renders staged scenes to PNG files without opening a window (`ThrustApp --snapshot <dir>`).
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

        // Title in BBC Micro mode
        scene.displayMode = .micro
        scene.debugAdvanceTitle(1.8)
        shoot("00_title")

        // Level 0 active gameplay in BBC Micro, Arcade CRT, and Modern HD
        scene.startGame(at: 0)
        scene.currentGame?.debugSkipTeleport()
        scene.debugPump(input: InputState(rotate: 1, thrust: false), seconds: 0.35)
        scene.displayMode = .micro
        shoot("01_level0_bbc")

        scene.displayMode = .crt
        shoot("02_level0_crt")

        scene.displayMode = .modern
        shoot("03_level0_hd")

        // Level 3 showing sliding blast door, switches, and turrets in BBC Micro and Modern HD
        scene.startGame(at: 3)
        scene.currentGame?.debugSkipTeleport()
        scene.currentGame?.debugPlaceShip(at: Vec2(160, 610), angle: 0)
        scene.debugPump(input: InputState(), seconds: 0.05)
        scene.displayMode = .micro
        shoot("04_level3_door_bbc")
        scene.displayMode = .modern
        shoot("06_level3_door_hd")

        // Level 0 pod towing in BBC Micro and Modern HD
        scene.startGame(at: 0)
        if let g = scene.currentGame {
            g.debugPlaceShip(at: Vec2(143, 412), angle: 3)
            g.debugAttachPod()
            scene.debugPump(input: InputState(thrust: true), seconds: 0.3)
        }
        scene.displayMode = .micro
        shoot("05_pod_towing_bbc")
        scene.displayMode = .modern
        shoot("07_pod_towing_hd")
    }
}
