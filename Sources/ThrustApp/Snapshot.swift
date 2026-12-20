import AppKit
import BBCFrame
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
        // The BBC frame at 2x: a 2048 x 1536 picture over the 128-pixel strip.
        let points = FrameLayout.logical
        let px = (w: 2048, h: 1664)
        let layout = FrameLayout.fit(points)
        scene.debugSetView(layout.picture.size, pixelHeight: layout.picture.height * 2)
        scene.stripRect = layout.strip
        scene.hostViewSize = points
        let frame = FrameData()

        func shoot(_ name: String) {
            scene.buildFrame(frame)
            frame.picturePx = layout.picturePixels(viewSize: points, targetWidth: px.w, targetHeight: px.h)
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

        // The title page in both pictures, and its F5-F7 pages
        scene.displayMode = .modern
        scene.debugAdvanceTitle(3)
        shoot("00_title")
        scene.displayMode = .micro
        shoot("01_title_micro")
        scene.displayMode = .modern
        scene.pressKey(5)
        shoot("02_high_scores")
        scene.pressKey(6)
        shoot("03_controls")
        scene.pressKey(7)
        shoot("04_scoring")
        scene.displayMode = .micro
        shoot("05_scoring_micro")
        scene.pressKey(7)
        scene.displayMode = .modern

        // Planet 1 in play, in Hi-Res and the BBC Micro picture
        scene.startGame(at: 0)
        scene.currentGame?.debugSkipTeleport()
        scene.debugPump(input: InputState(rotate: 1, thrust: false), seconds: 0.35)
        shoot("06_level0_hd")
        scene.displayMode = .micro
        shoot("07_level0_bbc")

        // Planet 4: the sliding blast door, switches and turrets
        scene.startGame(at: 3)
        scene.currentGame?.debugSkipTeleport()
        scene.currentGame?.debugPlaceShip(at: Vec2(160, 610), angle: 0)
        scene.debugPump(input: InputState(), seconds: 0.05)
        scene.displayMode = .modern
        shoot("08_level3_door_hd")
        scene.displayMode = .micro
        shoot("09_level3_door_bbc")

        // Planet 1, towing the pod
        scene.startGame(at: 0)
        if let g = scene.currentGame {
            g.debugPlaceShip(at: Vec2(143, 412), angle: 3)
            g.debugAttachPod()
            scene.debugPump(input: InputState(thrust: true), seconds: 0.3)
        }
        scene.displayMode = .modern
        shoot("10_pod_towing_hd")
        scene.displayMode = .micro
        shoot("11_pod_towing_bbc")

        // The pause screen in both pictures
        scene.debugPause()
        shoot("12_pause_bbc")
        scene.displayMode = .modern
        shoot("13_pause")

        // F11 with a score that makes the table: the initials
        scene.currentGame?.addScore(30_000)
        scene.pressKey(11)
        shoot("14_initials")
    }
}
