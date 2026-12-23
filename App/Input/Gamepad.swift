import EngineCore
import GameController

/// A press on the controller, named by what it means to the game.
enum PadButton: CaseIterable {
    case menu, options, choose, back, up, down, left, right, camera, ahead, skeg, effort
}

/// Reads the controller in use after any remapping in System Settings.
@MainActor
final class Gamepad: NSObject {
    /// Sticks closer to the middle than this are at rest.
    private static let dead: Float = 0.12

    private(set) var pad: GCExtendedGamepad?
    var pressed: ((PadButton) -> Void)?
    private var held: Set<PadButton> = []
    var changed: (() -> Void)?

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

    private static func shaped(_ value: Float) -> Float {
        let reach = max(0, (abs(value) - dead) / (1 - dead))
        // Finer control near the middle.
        return copysign(pow(reach, 1.35), value)
    }

    var look: SIMD2<Float> {
        guard let stick = pad?.rightThumbstick else { return .zero }
        return SIMD2(Self.shaped(stick.xAxis.value), Self.shaped(stick.yAxis.value))
    }

    /// Triggers raise and lower the photo camera.
    var lift: Float { (pad?.rightTrigger.value ?? 0) - (pad?.leftTrigger.value ?? 0) }
    var move: SIMD2<Float> {
        guard let stick = pad?.leftThumbstick else { return .zero }
        return SIMD2(Self.shaped(stick.xAxis.value), Self.shaped(stick.yAxis.value))
    }

    /// Right trigger paddles, left trigger backs up, the left stick steers.
    var wish: Wish {
        guard let pad else { return Wish() }
        let stick = move
        let trigger = Self.shaped(pad.rightTrigger.value) - Self.shaped(pad.leftTrigger.value)
        var wish = Wish()
        wish.drive = trigger != 0 ? trigger : (abs(stick.y) > 0.25 ? stick.y : 0)
        wish.turn = stick.x
        wish.lean = pad.rightShoulder.value - pad.leftShoulder.value
        wish.slide = pad.dpad.right.value - pad.dpad.left.value
        wish.sternRudder = pad.buttonX.isPressed
        wish.bowRudder = pad.leftThumbstickButton?.isPressed ?? false
        wish.brace = pad.buttonB.isPressed
        wish.roll = pad.leftShoulder.isPressed && pad.rightShoulder.isPressed
        wish.exit = pad.buttonOptions?.isPressed ?? false
        wish.sprint = pad.buttonA.isPressed
        return wish
    }

    /// Each trigger pulls its own blade, each shoulder pushes it. The left stick says where the blade goes, ahead or
    /// behind, and tips the boat. A holds the blade far out, B leans on it, X turns the triggers sideways.
    var direct: DirectWish {
        guard let pad else { return DirectWish() }
        let stick = move
        let sideways = pad.buttonX.isPressed
        var wish = DirectWish()
        wish[sideways ? .side : .pull, .left] = Self.shaped(pad.leftTrigger.value)
        wish[sideways ? .side : .pull, .right] = Self.shaped(pad.rightTrigger.value)
        wish[.push, .left] = pad.leftShoulder.value
        wish[.push, .right] = pad.rightShoulder.value
        wish.ahead = stick.y > 0.45
        wish.behind = stick.y < -0.45
        wish.edge = stick.x
        wish.wide = pad.buttonA.isPressed
        wish.support = pad.buttonB.isPressed
        wish.pitch = pad.dpad.up.value - pad.dpad.down.value
        wish.roll = pad.leftThumbstickButton?.isPressed ?? false
        wish.exit = pad.buttonOptions?.isPressed ?? false
        return wish
    }

    /// Reports each press once. `menus` lets the stick step through lists.
    func poll(menus: Bool, direct: Bool) {
        guard let pad else { return }
        var now: Set<PadButton> = []
        func check(_ button: PadButton, _ down: Bool?) { if down == true { now.insert(button) } }
        let stick = pad.leftThumbstick
        check(.menu, pad.buttonMenu.isPressed)
        check(.options, pad.buttonOptions?.isPressed)
        check(.choose, menus && pad.buttonA.isPressed)
        check(.back, menus && pad.buttonB.isPressed)
        check(.up, menus && (pad.dpad.up.isPressed || stick.yAxis.value > 0.6))
        check(.down, menus && (pad.dpad.down.isPressed || stick.yAxis.value < -0.6))
        check(.left, menus && (pad.dpad.left.isPressed || stick.xAxis.value < -0.6))
        check(.right, menus && (pad.dpad.right.isPressed || stick.xAxis.value > 0.6))
        check(.camera, pad.buttonY.isPressed)
        check(.ahead, pad.rightThumbstickButton?.isPressed)
        check(.skeg, !menus && (direct ? pad.dpad.left : pad.dpad.down).isPressed)
        check(.effort, !menus && direct && pad.dpad.right.isPressed)
        let fresh = now.subtracting(held)
        held = now
        for button in PadButton.allCases where fresh.contains(button) { pressed?(button) }
    }
}

extension Action {
    /// Symbols for the controller in the player's hands.
    @MainActor func symbols(_ pad: GCExtendedGamepad, _ mode: Settings.ControlMode) -> [String] {
        func name(_ element: GCControllerElement?) -> [String] {
            element?.sfSymbolsName.map { [$0] } ?? []
        }
        return switch self {
        case .forward: name(pad.rightTrigger)
        case .back: name(pad.leftTrigger)
        case .left, .right: name(pad.leftThumbstick)
        case .leanLeft: name(pad.leftShoulder)
        case .leanRight: name(pad.rightShoulder)
        case .drawLeft: name(pad.dpad.left)
        case .drawRight: name(pad.dpad.right)
        case .sternRudder: name(pad.buttonX)
        case .bowRudder: name(pad.leftThumbstickButton)
        case .brace: name(pad.buttonB)
        case .braceLeft: name(pad.buttonB) + name(pad.leftShoulder)
        case .braceRight: name(pad.buttonB) + name(pad.rightShoulder)
        case .roll where mode == .advanced: name(pad.leftThumbstickButton)
        case .roll: name(pad.leftShoulder) + name(pad.rightShoulder)
        case .exit: name(pad.buttonOptions)
        case .sprint: name(pad.buttonA)
        case .skeg: name(mode == .advanced ? pad.dpad.left : pad.dpad.down)
        case .pullLeft: name(pad.leftTrigger)
        case .pullRight: name(pad.rightTrigger)
        case .pushLeft: name(pad.leftShoulder)
        case .pushRight: name(pad.rightShoulder)
        case .sideLeft: name(pad.buttonX) + name(pad.leftTrigger)
        case .sideRight: name(pad.buttonX) + name(pad.rightTrigger)
        case .placeAhead, .placeBehind, .edgeLeft, .edgeRight: name(pad.leftThumbstick)
        case .placeWide: name(pad.buttonA)
        case .placeSupport: name(pad.buttonB)
        case .openBlade: name(pad.dpad.up)
        case .closeBlade: name(pad.dpad.down)
        case .harder: name(pad.dpad.right)
        case .easier, .shaft: []
        case .lookLeft, .lookRight, .lookUp, .lookDown: name(pad.rightThumbstick)
        case .ahead: name(pad.rightThumbstickButton)
        case .camera: name(pad.buttonY)
        case .photo: name(pad.buttonOptions)
        case .readouts, .restart: []
        }
    }
}
