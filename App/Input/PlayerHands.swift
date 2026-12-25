import EngineCore
import EngineMac
import simd

/// Gathers keys, mouse and controller, once a frame, and turns them into what the player wants.
@MainActor
final class PlayerHands {
    private let director: Director
    private var actions = ActionReader()
    /// Mouse buttons that are down.
    private var buttons: Set<Trigger.Mouse> = []
    private var travelled = SIMD2<Float>.zero
    /// Seconds a direction has been held in a menu, for lists that run on.
    private var pressing: (step: Director.Step, time: Float)?

    /// Radians for each point the mouse moves.
    private static let mouseTurn: Float = 0.0021
    /// Radians a second that a held key and a full stick turn the view.
    private static let turning: (keys: Float, stick: Float) = (1.5, 2.6)

    init(_ director: Director) { self.director = director }

    func move(_ change: SIMD2<Float>) { travelled += change }
    func press(_ button: Trigger.Mouse) { buttons.insert(button) }
    func lift(_ button: Trigger.Mouse) { buttons.remove(button) }

    func release() {
        actions.release()
        buttons = []
        travelled = .zero
        pressing = nil
    }

    func gather(_ dt: Float, _ keyboard: Keyboard) {
        let stage = director.interface.stage
        let held = director.gamepad.poll()
        var turn = travelled * Self.mouseTurn
        travelled = .zero
        guard stage == .playing || stage == .photo else {
            actions.release()
            runOn(dt, keyboard, held)
            let pad = director.gamepad.reading.shaped(director.settings.hands)
            turn += pad.rightStick * 2.2 * dt
            // The right stick walks round the boat, the triggers step up to it and back.
            if stage == .menu || stage == .paused {
                director.scene?.camera.menu.turn(turn)
                director.scene?.camera.menu.zoom((pad.rightTrigger - pad.leftTrigger) * dt * 14)
            }
            return
        }
        actions.read(
            { trigger in
                switch trigger {
                // In photo mode the arrows walk through the list.
                case .key(let key): keyboard.down(key) && (stage == .playing || !key.isArrow)
                // In photo mode the mouse drags the picture and presses rows.
                case .mouse(let button): stage == .playing && buttons.contains(button)
                case .pad: false
                }
            }, director.gamepad.reading, director.bindings, director.settings.hands)
        let keys = SIMD2(
            actions.axis(.lookRight, .lookLeft, .hands), actions.axis(.lookUp, .lookDown, .hands))
        let stick = SIMD2(actions.axis(.lookRight, .lookLeft, .pad), actions.axis(.lookUp, .lookDown, .pad))
        if stage == .playing {
            if director.settings.controlMode == .advanced {
                director.direct = DirectWish(actions)
            } else {
                director.wish = Wish(actions)
            }
            director.restartHeldDown = actions.on(.restart)
            director.cameraHeldDown = actions.on(.camera)
            director.mapHeldDown = actions.on(.map)
            director.scene?.camera.glancing = actions.on(.glance)
            turn += (keys * Self.turning.keys + stick * Self.turning.stick) * dt
            let nearer = actions.axis(.nearer, .farther)
            if nearer != 0 { director.zoom(nearer * dt * 14) }
        } else {
            let quick: Float = actions.on(.sprint) ? 9 : 2.6
            // Triggers paddle on the water. Here they raise and lower the camera, and the stick moves it.
            let pad = director.gamepad.reading.shaped(director.settings.hands)
            let lift = actions.axis(.leanRight, .leanLeft, .hands) + pad.rightTrigger - pad.leftTrigger
            director.carry =
                V3(
                    actions.axis(.right, .left, .hands) + pad.leftStick.x, lift,
                    actions.axis(.forward, .back, .hands) + pad.leftStick.y) * quick
            turn += pad.rightStick * 1.7 * dt
            runOn(dt, keyboard, held.filter { !$0.isStick })
        }
        director.look(turn)
    }

    static func step(_ key: Key) -> Director.Step? {
        switch key {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .enter: .choose
        case .escape: .back
        case .delete: .usual
        case .q, .leftBracket: .before
        case .e, .rightBracket, .tab: .after
        default: nil
        }
    }

    static func step(_ part: Trigger.Pad) -> Director.Step? {
        switch part {
        case .padUp, .leftStickUp: .up
        case .padDown, .leftStickDown: .down
        case .padLeft, .leftStickLeft: .left
        case .padRight, .leftStickRight: .right
        case .south: .choose
        case .east: .back
        case .north: .usual
        case .west: .other
        case .leftShoulder: .before
        case .rightShoulder: .after
        default: nil
        }
    }

    /// A direction that stays down goes on by itself after a moment, faster with time.
    private func runOn(_ dt: Float, _ keyboard: Keyboard, _ pad: Set<Trigger.Pad>) {
        let keys = [Key.up, .down, .left, .right].filter(keyboard.down).compactMap(Self.step)
        let parts = pad.compactMap(Self.step).filter { [.up, .down, .left, .right].contains($0) }
        guard let step = (keys + parts).first else { return pressing = nil }
        guard let before = pressing, before.step == step else { return pressing = (step, 0) }
        let time = before.time + dt
        pressing = (step, time)
        let pace: Float = time < 1.6 ? 0.11 : 0.045
        if time > 0.42, Int(time / pace) > Int(before.time / pace) { director.step(step) }
    }
}

extension Key {
    fileprivate var isArrow: Bool { [.up, .down, .left, .right].contains(self) }
}
