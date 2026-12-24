import AppKit
import BBCController
import CoreHaptics
import GameController
import ThrustCore
import simd

enum InputDevice {
    case keyboard, playstation, xbox, gamepad

    var isController: Bool { self == .playstation || self == .xbox || self == .gamepad }
}

/// How the player plays besides the keyboard, chosen with F8: keyboard only (the default), or a joystick / game
/// controller as well. The keyboard always works. Thrust offers no MOUSE: rotating the ship needs keys or a stick.
typealias ControlMode = BBCControlMode

/// Edge-triggered menu commands.
struct MenuInput {
    var up = false, down = false, left = false, right = false
    var confirm = false, back = false, pause = false
}

/// Merges the keyboard and (when chosen with F8) a game controller into one InputState each frame.
final class InputManager {
    private(set) var lastDevice: InputDevice = .keyboard
    private(set) var controllerName: String?

    // Keyboard
    private var keys = Set<UInt16>()
    private var pressedThisFrame = Set<UInt16>()
    var typedCharacters: [Character] = []

    /// The controller only counts when the player has switched it on (F8).
    private(set) var controllerEnabled = false

    var invertSteer: Bool {
        get { UserDefaults.standard.bool(forKey: "Thrust.invertSteer") }
        set { UserDefaults.standard.set(newValue, forKey: "Thrust.invertSteer") }
    }

    // Controller
    let controllerMonitor = BBCControllerMonitor()
    var hasController: Bool { controllerMonitor.hasController }
    var controllerBattery: BBCControllerBattery? { controllerMonitor.battery }
    private weak var controller: GCController?
    private var prevButtons: [String: Bool] = [:]
    private var haptics: CHHapticEngine?
    private var lastEnginePulseTime: Double = -10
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
        controllerMonitor.refreshController()
        let pick = controllerMonitor.controller
        if pick !== controller {
            controller = pick
            controllerName = pick?.vendorName
            setupHaptics()
            lastLight = SIMD3(-1, -1, -1)
            lastTriggerMode = -1
            if controllerEnabled, let p = pick {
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
        if Self.gameplayKeys.contains(code) { lastDevice = .keyboard }
    }

    func keyUp(_ code: UInt16) { keys.remove(code) }

    func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        let shift = flags.contains(.shift), ctrl = flags.contains(.control)
        if shift { if !keys.contains(K.shift) { pressedThisFrame.insert(K.shift) }; keys.insert(K.shift); lastDevice = .keyboard }
        else { keys.remove(K.shift) }
        if ctrl { if !keys.contains(K.ctrl) { pressedThisFrame.insert(K.ctrl) }; keys.insert(K.ctrl) }
        else { keys.remove(K.ctrl) }
    }

    /// Switches the controller on or off (F8); the keyboard always works.
    func setDevices(controller enable: Bool) {
        guard enable != controllerEnabled else { return }
        controllerEnabled = enable
        clearAll()
        lastDevice = enable ? (controller.map(Self.kind(of:)) ?? .gamepad) : .keyboard
        if !enable {
            // Let go of the DualSense trigger's throttle feel; the light bar is left as it was.
            (controllerMonitor.extendedGamepad as? GCDualSenseGamepad)?.rightTrigger.setModeOff()
            lastTriggerMode = -1
        }
    }

    /// Space, Return or A has just started the game, and must be let go before it does anything in it.
    func dropStartKeys() {
        for k in [K.space, K.enter, K.keypadEnter] {
            keys.remove(k)
            pressedThisFrame.remove(k)
        }
        startHeld = true
    }

    private var startHeld = false
    private func padA(_ pad: GCExtendedGamepad) -> Bool {
        if !pad.buttonA.isPressed { startHeld = false }
        return pad.buttonA.isPressed && !startHeld
    }

    func clearAll() {
        keys.removeAll()
    }

    // MARK: Per-frame sampling

    enum K {
        static let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126
        static let z: UInt16 = 6, x: UInt16 = 7, a: UInt16 = 0, d: UInt16 = 2, w: UInt16 = 13, s: UInt16 = 1
        static let space: UInt16 = 49, enter: UInt16 = 36, keypadEnter: UInt16 = 76, esc: UInt16 = 53, p: UInt16 = 35
        static let j: UInt16 = 38, k: UInt16 = 40, slash: UInt16 = 44
        static let m: UInt16 = 46, g: UInt16 = 5, f: UInt16 = 3, tab: UInt16 = 48, delete: UInt16 = 51
        static let one: UInt16 = 18, two: UInt16 = 19, three: UInt16 = 20, four: UInt16 = 21
        static let five: UInt16 = 23, six: UInt16 = 22, zero: UInt16 = 29
        static let shift: UInt16 = 900, ctrl: UInt16 = 901
    }

    static let gameplayKeys: Set<UInt16> = [K.left, K.right, K.up, K.down, K.z, K.x, K.a, K.d, K.w, K.s, K.space, K.enter, K.j, K.k, K.slash]

    func isDown(_ k: UInt16) -> Bool { keys.contains(k) }
    func wasPressed(_ k: UInt16) -> Bool { pressedThisFrame.contains(k) }

    /// Call once per frame after reading everything.
    func endFrame() {
        pressedThisFrame.removeAll()
        typedCharacters.removeAll()
    }

    /// Builds 6502 Thrust gameplay input (`rotate`: -1 anticlockwise, +1 clockwise).
    func gameplay() -> InputState {
        var s = InputState()
        // Keyboard: Z/A/← rotate left (-1), X/D/→ rotate right (+1);
        // Shift/↑/W thrust; Return/J/Ctrl// fire; Space/↓/S/K shield & tractor.
        var rot = 0
        if isDown(K.z) || isDown(K.left) || isDown(K.a) { rot -= 1 }
        if isDown(K.x) || isDown(K.right) || isDown(K.d) { rot += 1 }
        if isDown(K.shift) || isDown(K.up) || isDown(K.w) { s.thrust = true }
        if isDown(K.enter) || isDown(K.keypadEnter) || isDown(K.j) || isDown(K.ctrl) || isDown(K.slash) { s.fire = true }
        if isDown(K.space) || isDown(K.down) || isDown(K.s) || isDown(K.k) { s.shield = true }

        // Controller (when chosen with F8): left stick / D-pad left & right steer (-1/+1), triggers/buttons for thrust, fire, shield.
        if controllerEnabled, let pad = controllerMonitor.extendedGamepad {
            var used = false
            let lx = Double(pad.leftThumbstick.xAxis.value)
            if lx < -0.22 { rot = -1; used = true }
            else if lx > 0.22 { rot = 1; used = true }
            if pad.dpad.left.isPressed { rot = -1; used = true }
            if pad.dpad.right.isPressed { rot = 1; used = true }
            if pad.rightTrigger.value > 0.15 { s.thrust = true; used = true }
            if padA(pad) || pad.rightShoulder.isPressed { s.fire = true; used = true }
            if pad.leftTrigger.value > 0.2 || pad.leftShoulder.isPressed || pad.buttonB.isPressed { s.shield = true; used = true }
            if used { lastDevice = controller.map(Self.kind(of:)) ?? .gamepad }
        }
        s.rotate = invertSteer ? -rot : rot
        return s
    }

    /// Edge-triggered navigation for menus.
    func menu() -> MenuInput {
        var m = MenuInput()
        m.up = wasPressed(K.up) || wasPressed(K.w)
        m.down = wasPressed(K.down) || wasPressed(K.s)
        m.left = wasPressed(K.left) || wasPressed(K.a)
        m.right = wasPressed(K.right) || wasPressed(K.d)
        m.confirm = wasPressed(K.enter) || wasPressed(K.keypadEnter) || wasPressed(K.space)
        m.back = wasPressed(K.esc)
        m.pause = wasPressed(K.esc) || wasPressed(K.p)

        if controllerEnabled, let pad = controllerMonitor.extendedGamepad {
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
        haptics?.stop()
        haptics = nil
        guard let c = controller, let h = c.haptics?.createEngine(withLocality: .default) else { return }
        h.isAutoShutdownEnabled = false
        h.resetHandler = { [weak h] in try? h?.start() }
        do {
            try h.start()
            haptics = h
        } catch {
            haptics = nil
        }
    }

    func rumble(intensity: Float, sharpness: Float, duration: Double = 0) {
        guard controllerEnabled, let h = haptics else { return }
        let type: CHHapticEvent.EventType = duration > 0 ? .hapticContinuous : .hapticTransient
        let e = CHHapticEvent(eventType: type, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: 0, duration: duration)
        if let p = try? CHHapticPattern(events: [e], parameters: []), let player = try? h.makePlayer(with: p) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }

    /// Per-frame feedback: safe short timed engine pulses, light bar colour, and DualSense R2 throttle feel.
    func updateFeedback(thrust: Float, fuelFraction: Float, alarm: Bool, time: Double, active: Bool) {
        if active && thrust > 0.05 && time - lastEnginePulseTime >= 0.11 {
            lastEnginePulseTime = time
            rumble(intensity: thrust * 0.22, sharpness: 0.25, duration: 0.14)
        }
        guard controllerEnabled, let c = controllerMonitor.controller else { return }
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
        // DualSense adaptive trigger: R2 pushes back like a throttle during active play.
        if let ds = c.extendedGamepad as? GCDualSenseGamepad {
            let mode = (active && fuelFraction > 0) ? 1 : 0
            if mode != lastTriggerMode {
                lastTriggerMode = mode
                if mode == 1 {
                    ds.rightTrigger.setModeFeedbackWithStartPosition(0.05, resistiveStrength: 0.35)
                } else {
                    ds.rightTrigger.setModeOff()
                }
            }
        }
    }
}
