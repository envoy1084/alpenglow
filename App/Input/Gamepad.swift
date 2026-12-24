import EngineCore
import GameController

/// Reads the controller in use after any remapping in System Settings.
@MainActor
final class Gamepad: NSObject {
    private(set) var pad: GCExtendedGamepad?
    /// A part of the controller went down. The menu button has a call of its own, because nobody can rebind it.
    var pressed: ((Trigger.Pad) -> Void)?
    var menuPressed: (() -> Void)?
    var changed: (() -> Void)?
    private var held: Set<Trigger.Pad> = []
    private var menuHeld = false

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(refresh), name: .GCControllerDidConnect, object: nil)
        center.addObserver(self, selector: #selector(refresh), name: .GCControllerDidDisconnect, object: nil)
        center.addObserver(self, selector: #selector(refresh), name: .GCControllerDidBecomeCurrent, object: nil)
        refresh()
    }

    @objc private func refresh() {
        let current = GCController.current ?? GCController.controllers().first
        guard current?.extendedGamepad !== pad else { return }
        pad = current?.extendedGamepad
        held = []
        changed?()
    }

    var reading: PadReading {
        guard let pad else { return PadReading() }
        func place(_ stick: GCControllerDirectionPad) -> SIMD2<Float> {
            SIMD2(stick.xAxis.value, stick.yAxis.value)
        }
        var reading = PadReading(
            leftStick: place(pad.leftThumbstick), rightStick: place(pad.rightThumbstick),
            leftTrigger: pad.leftTrigger.value, rightTrigger: pad.rightTrigger.value)
        for part in Trigger.Pad.allCases where !part.isStick {
            if (part.element(pad) as? GCControllerButtonInput)?.isPressed ?? false { reading.buttons.insert(part) }
        }
        return reading
    }

    /// Reports each press once. Returns what is down now.
    @discardableResult
    func poll() -> Set<Trigger.Pad> {
        guard let pad else { return [] }
        let now = reading.pressed
        let fresh = now.subtracting(held)
        held = now
        let menu = pad.buttonMenu.isPressed
        if menu, !menuHeld { menuPressed?() }
        menuHeld = menu
        for part in Trigger.Pad.allCases where fresh.contains(part) { pressed?(part) }
        return now
    }
}

extension Trigger.Pad {
    func element(_ pad: GCExtendedGamepad) -> GCControllerElement? {
        switch self {
        case .south: pad.buttonA
        case .east: pad.buttonB
        case .west: pad.buttonX
        case .north: pad.buttonY
        case .leftShoulder: pad.leftShoulder
        case .rightShoulder: pad.rightShoulder
        case .leftTrigger: pad.leftTrigger
        case .rightTrigger: pad.rightTrigger
        case .padUp: pad.dpad.up
        case .padDown: pad.dpad.down
        case .padLeft: pad.dpad.left
        case .padRight: pad.dpad.right
        case .leftStickUp, .leftStickDown, .leftStickLeft, .leftStickRight: pad.leftThumbstick
        case .rightStickUp, .rightStickDown, .rightStickLeft, .rightStickRight: pad.rightThumbstick
        case .leftStickPress: pad.leftThumbstickButton
        case .rightStickPress: pad.rightThumbstickButton
        case .options: pad.buttonOptions
        }
    }
}
