import AppKit
import CoreHaptics
import GameController
import ThrustCore
import simd

enum InputDevice {
    case keyboard, mouse, playstation, xbox, gamepad

    var isController: Bool { self == .playstation || self == .xbox || self == .gamepad }
}

/// Edge-triggered menu commands.
struct MenuInput {
    var up = false, down = false, left = false, right = false
    var confirm = false, back = false, pause = false
}

/// Merges keyboard, mouse/trackpad and game controllers into one InputState each frame.
final class InputManager {
    private(set) var lastDevice: InputDevice = .keyboard
    private(set) var controllerName: String?

    // Keyboard
    private var keys = Set<UInt16>()
    private var pressedThisFrame = Set<UInt16>()
    var typedCharacters: [Character] = []

    // Mouse / trackpad (view points, origin bottom-left)
    var mousePoint: CGPoint?
    var mouseLeft = false
    var mouseRight = false
    var mouseMiddle = false
    var forceClick = false
    private var mouseClicked = false
    private var mouseAimActive = false

    // Controller
    private weak var controller: GCController?
    private var prevButtons: [String: Bool] = [:]
    private var haptics: CHHapticEngine?
    private var thrustPlayer: CHHapticAdvancedPatternPlayer?
    private var lastLight = SIMD3<Float>(-1, -1, -1)
    private var lastTriggerMode = -1

    init() {
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            self?.pickController()
        }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.pickController()
        }
        GCController.shouldMonitorBackgroundEvents = false
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        pickController()
    }

    private func pickController() {
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        let pick = GCController.current.flatMap { c in pads.contains(c) ? c : nil } ?? pads.first
        if pick !== controller {
            controller = pick
            controllerName = pick?.vendorName
            setupHaptics()
            lastLight = SIMD3(-1, -1, -1)
            lastTriggerMode = -1
            if let p = pick {
                lastDevice = Self.kind(of: p)
            }
        }
    }

    private static func kind(of c: GCController) -> InputDevice {
        if c.extendedGamepad is GCDualSenseGamepad || c.extendedGamepad is GCDualShockGamepad { return .playstation }
        if c.extendedGamepad is GCXboxGamepad { return .xbox }
        let name = (c.vendorName ?? "").lowercased()
        if name.contains("dualsense") || name.contains("dualshock") || name.contains("wireless controller") { return .playstation }
        if name.contains("xbox") { return .xbox }
        return .gamepad
    }

    // MARK: Events from the view

    func keyDown(_ code: UInt16, characters: String?) {
        if !keys.contains(code) { pressedThisFrame.insert(code) }
        keys.insert(code)
        if let c = characters { typedCharacters.append(contentsOf: c) }
        if Self.gameplayKeys.contains(code) {
            lastDevice = .keyboard
            mouseAimActive = false
        }
    }

    func keyUp(_ code: UInt16) { keys.remove(code) }

    func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        let shift = flags.contains(.shift), ctrl = flags.contains(.control)
        if shift { if !keys.contains(K.shift) { pressedThisFrame.insert(K.shift) }; keys.insert(K.shift); lastDevice = .keyboard }
        else { keys.remove(K.shift) }
        if ctrl { if !keys.contains(K.ctrl) { pressedThisFrame.insert(K.ctrl) }; keys.insert(K.ctrl) }
        else { keys.remove(K.ctrl) }
    }

    func mouseMoved(to p: CGPoint, delta: CGFloat) {
        mousePoint = p
        if delta > 2 {
            mouseAimActive = true
            lastDevice = .mouse
        }
    }

    func mouseButton(_ which: Int, down: Bool) {
        switch which {
        case 0: mouseLeft = down
        case 1: mouseRight = down
        default: mouseMiddle = down
        }
        if down {
            mouseClicked = true
            mouseAimActive = true
            lastDevice = .mouse
        }
        if !down && which == 0 { forceClick = false }
    }

    func pressure(stage: Int) { forceClick = stage >= 2 }

    func clearAll() {
        keys.removeAll()
        mouseLeft = false
        mouseRight = false
        mouseMiddle = false
        forceClick = false
    }

    // MARK: Per-frame sampling

    enum K {
        static let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126
        static let z: UInt16 = 6, x: UInt16 = 7, a: UInt16 = 0, d: UInt16 = 2, w: UInt16 = 13, s: UInt16 = 1
        static let space: UInt16 = 49, enter: UInt16 = 36, keypadEnter: UInt16 = 76, esc: UInt16 = 53, p: UInt16 = 35
        static let j: UInt16 = 38, k: UInt16 = 40, slash: UInt16 = 44
        static let m: UInt16 = 46, g: UInt16 = 5, f: UInt16 = 3, tab: UInt16 = 48, delete: UInt16 = 51
        static let shift: UInt16 = 900, ctrl: UInt16 = 901
    }

    static let gameplayKeys: Set<UInt16> = [K.left, K.right, K.up, K.down, K.z, K.x, K.a, K.d, K.w, K.s, K.space, K.enter, K.j, K.k, K.slash]

    func isDown(_ k: UInt16) -> Bool { keys.contains(k) }
    func wasPressed(_ k: UInt16) -> Bool { pressedThisFrame.contains(k) }

    /// Call once per frame after reading everything.
    func endFrame() {
        pressedThisFrame.removeAll()
        typedCharacters.removeAll()
        mouseClicked = false
    }

    /// Builds the gameplay input. `shipScreen` is the ship's position in view points.
    func gameplay(shipScreen: CGPoint?) -> InputState {
        var s = InputState()
        // Keyboard: Z/X or arrows or A/D turn, Shift/Up/W thrust, Return/J/Ctrl fire, Space/Down/S shield.
        var turn = 0.0
        if isDown(K.z) || isDown(K.left) || isDown(K.a) { turn += 1 }
        if isDown(K.x) || isDown(K.right) || isDown(K.d) { turn -= 1 }
        s.turn = turn
        if isDown(K.shift) || isDown(K.up) || isDown(K.w) { s.thrust = 1 }
        if isDown(K.enter) || isDown(K.keypadEnter) || isDown(K.j) || isDown(K.ctrl) || isDown(K.slash) { s.fire = true }
        if isDown(K.space) || isDown(K.down) || isDown(K.s) || isDown(K.k) { s.shield = true }

        // Mouse / trackpad: pointer aims, left = thrust, right (two-finger click) = fire,
        // Force Click or middle button = shield.
        if mouseAimActive, turn == 0, let m = mousePoint, let ship = shipScreen {
            let dx = Double(m.x - ship.x), dy = Double(m.y - ship.y)
            if dx * dx + dy * dy > 18 * 18 { s.aimAngle = atan2(dy, dx) }
        }
        if mouseLeft && !forceClick { s.thrust = max(s.thrust, 1) }
        if mouseRight { s.fire = true }
        if forceClick || mouseMiddle { s.shield = true }

        // Controller
        if let pad = controller?.extendedGamepad {
            let lx = Double(pad.leftThumbstick.xAxis.value), ly = Double(pad.leftThumbstick.yAxis.value)
            let mag = (lx * lx + ly * ly).squareRoot()
            var used = false
            if mag > 0.4 {
                s.aimAngle = atan2(ly, lx)
                used = true
            }
            if pad.dpad.left.isPressed { s.turn += 1; s.aimAngle = nil; used = true }
            if pad.dpad.right.isPressed { s.turn -= 1; s.aimAngle = nil; used = true }
            let rt = Double(pad.rightTrigger.value)
            if rt > 0.05 { s.thrust = max(s.thrust, min(1, (rt - 0.05) / 0.85)); used = true }
            if pad.buttonA.isPressed { s.thrust = 1; used = true }
            if pad.buttonX.isPressed || pad.rightShoulder.isPressed { s.fire = true; used = true }
            if pad.leftTrigger.value > 0.3 || pad.leftShoulder.isPressed || pad.buttonB.isPressed { s.shield = true; used = true }
            if used {
                lastDevice = controller.map(Self.kind(of:)) ?? .gamepad
                mouseAimActive = false
            }
        }
        return s
    }

    /// Edge-triggered navigation for menus.
    func menu() -> MenuInput {
        var m = MenuInput()
        m.up = wasPressed(K.up) || wasPressed(K.w)
        m.down = wasPressed(K.down) || wasPressed(K.s)
        m.left = wasPressed(K.left) || wasPressed(K.a)
        m.right = wasPressed(K.right) || wasPressed(K.d)
        m.confirm = wasPressed(K.enter) || wasPressed(K.keypadEnter) || wasPressed(K.space) || mouseClicked
        m.back = wasPressed(K.esc)
        m.pause = wasPressed(K.esc) || wasPressed(K.p)

        if let pad = controller?.extendedGamepad {
            func edge(_ key: String, _ now: Bool) -> Bool {
                let was = prevButtons[key] ?? false
                prevButtons[key] = now
                return now && !was
            }
            let ly = pad.leftThumbstick.yAxis.value, lx = pad.leftThumbstick.xAxis.value
            if edge("up", pad.dpad.up.isPressed || ly > 0.6) { m.up = true }
            if edge("down", pad.dpad.down.isPressed || ly < -0.6) { m.down = true }
            if edge("left", pad.dpad.left.isPressed || lx < -0.6) { m.left = true }
            if edge("right", pad.dpad.right.isPressed || lx > 0.6) { m.right = true }
            if edge("a", pad.buttonA.isPressed) { m.confirm = true; lastDevice = controller.map(Self.kind(of:)) ?? .gamepad }
            if edge("b", pad.buttonB.isPressed) { m.back = true }
            if edge("menu", pad.buttonMenu.isPressed) { m.pause = true; lastDevice = controller.map(Self.kind(of:)) ?? .gamepad }
            _ = edge("x", pad.buttonX.isPressed)
        }
        return m
    }

    // MARK: Controller feedback

    private func setupHaptics() {
        thrustPlayer = nil
        haptics?.stop()
        haptics = nil
        guard let c = controller, let h = c.haptics?.createEngine(withLocality: .default) else { return }
        h.isAutoShutdownEnabled = false
        h.resetHandler = { [weak h] in try? h?.start() }
        do {
            try h.start()
            haptics = h
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.2)
            ], relativeTime: 0, duration: 100)
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try h.makeAdvancedPlayer(with: pattern)
            player.loopEnabled = true
            thrustPlayer = player
            try player.start(atTime: CHHapticTimeImmediate)
            try player.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: 0, relativeTime: 0)],
                                      atTime: CHHapticTimeImmediate)
        } catch {
            haptics = nil
        }
    }

    func rumble(intensity: Float, sharpness: Float, duration: Double = 0) {
        guard let h = haptics else { return }
        let type: CHHapticEvent.EventType = duration > 0 ? .hapticContinuous : .hapticTransient
        let e = CHHapticEvent(eventType: type, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: 0, duration: duration)
        if let p = try? CHHapticPattern(events: [e], parameters: []), let player = try? h.makePlayer(with: p) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }

    private var lastThrustRumble: Float = -1

    /// Per-frame feedback: engine rumble, light bar colour, adaptive trigger resistance.
    func updateFeedback(thrust: Float, fuelFraction: Float, alarm: Bool, time: Double, active: Bool) {
        let rumble = active ? thrust * 0.35 : 0
        if abs(rumble - lastThrustRumble) > 0.02, let p = thrustPlayer {
            lastThrustRumble = rumble
            try? p.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: rumble, relativeTime: 0)],
                                  atTime: CHHapticTimeImmediate)
        }
        guard let c = controller else { return }
        // Light bar: fuel green → amber → red; flashing red during meltdown.
        var col: SIMD3<Float>
        if alarm {
            col = Int(time * 6) % 2 == 0 ? SIMD3(1, 0, 0) : SIMD3(0.2, 0, 0)
        } else if fuelFraction > 0.5 {
            col = SIMD3(0.1, 0.9, 0.6)
        } else if fuelFraction > 0.2 {
            col = SIMD3(1, 0.6, 0)
        } else {
            col = SIMD3(1, 0.05, 0)
        }
        if simd_distance(col, lastLight) > 0.05, let light = c.light {
            light.color = GCColor(red: col.x, green: col.y, blue: col.z)
            lastLight = col
        }
        // DualSense adaptive trigger: R2 pushes back like a throttle; goes slack when the tanks are dry.
        if let ds = c.extendedGamepad as? GCDualSenseGamepad {
            let mode = !active ? 0 : (fuelFraction > 0 ? 1 : 2)
            if mode != lastTriggerMode {
                lastTriggerMode = mode
                switch mode {
                case 1: ds.rightTrigger.setModeFeedbackWithStartPosition(0.05, resistiveStrength: 0.35)
                case 2: ds.rightTrigger.setModeVibrationWithStartPosition(0.1, amplitude: 0.3, frequency: 0.2)
                default: ds.rightTrigger.setModeOff()
                }
            }
        }
    }
}
