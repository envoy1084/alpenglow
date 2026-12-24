import EngineCore

/// One stroke of the stroke school: what it is for, and how to call for it.
struct StrokeLesson: Equatable {
    /// Where the free hand says the blade should go in advanced controls. The columns of the stroke table.
    enum Place: Int, CaseIterable {
        case beside, bow, stern, wide, support, supportWide, still

        var title: String {
            switch self {
            case .beside: "Beside you"
            case .bow: "Bow"
            case .stern: "Stern"
            case .wide: "Far out"
            case .support: "Lean on it"
            case .supportWide: "Lean, far out"
            case .still: "Hold still"
            }
        }

        var actions: [Action] {
            switch self {
            case .beside: []
            case .bow: [.placeAhead]
            case .stern: [.placeBehind]
            case .wide: [.placeWide]
            case .support: [.placeSupport]
            case .supportWide: [.placeSupport, .placeWide]
            case .still: [.placeAhead, .placeBehind]
            }
        }
    }

    let stroke: Paddler.Stroke
    let title: String
    let note: String
    let row: DirectWish.Row
    let place: Place
    /// Keys in simple controls for the left and the right side. Nil when only the paddler decides on it.
    var simple: (left: [Action], right: [Action])?
    /// It only works on a boat that moves.
    var needsSpeed = false

    static func == (a: StrokeLesson, b: StrokeLesson) -> Bool { a.stroke == b.stroke }

    /// Keys in the controls in use.
    func keys(_ side: Side, _ mode: Settings.ControlMode) -> [Action] {
        guard mode == .advanced else { return (side == .left ? simple?.left : simple?.right) ?? [] }
        let hand: Action =
            switch row {
            case .pull: side == .left ? .pullLeft : .pullRight
            case .push: side == .left ? .pushLeft : .pushRight
            case .side: side == .left ? .sideLeft : .sideRight
            }
        return place.actions + [hand]
    }

    /// What the hands do in advanced controls.
    func wish(_ side: Side) -> DirectWish {
        var wish = DirectWish()
        wish[row, side] = 1
        wish.ahead = place == .bow || place == .still
        wish.behind = place == .stern || place == .still
        wish.wide = place == .wide || place == .supportWide
        wish.support = place == .support || place == .supportWide
        return wish
    }

    static func all(in mode: Settings.ControlMode) -> [StrokeLesson] {
        mode == .advanced ? all : all.filter { $0.simple != nil }
    }

    static let all: [StrokeLesson] = [
        StrokeLesson(
            stroke: .forward, title: "Forward stroke",
            note: "Plant the blade by your feet and turn your trunk. The arms only hold on.", row: .pull,
            place: .beside, simple: ([.forward], [.forward])),
        StrokeLesson(
            stroke: .bowSweep, title: "Bow sweep",
            note: "The first half of a sweep. Pushes the bow away from the blade.",
            row: .pull, place: .bow),
        StrokeLesson(
            stroke: .sternSweep, title: "Stern sweep",
            note: "The last half of a sweep. Pulls the stern in and corrects the course at speed.", row: .pull,
            place: .stern),
        StrokeLesson(
            stroke: .sweep, title: "Forward sweep",
            note: "A wide arc from bow to stern. Turns the boat away from the blade.", row: .pull, place: .wide,
            simple: ([.right], [.left])),
        StrokeLesson(
            stroke: .highBrace, title: "High brace",
            note: "Hang from the blade when a wave has you far over. Keep the elbows low.", row: .pull,
            place: .support, simple: ([.brace, .leanLeft], [.brace, .leanRight])),
        StrokeLesson(
            stroke: .scullingBrace, title: "Sculling brace",
            note: "The blade glides to and fro and carries you for as long as you like.", row: .pull,
            place: .supportWide),
        StrokeLesson(
            stroke: .reverse, title: "Reverse stroke", note: "Backwards, with the back of the blade.", row: .push,
            place: .beside, simple: ([.back], [.back])),
        StrokeLesson(
            stroke: .reverseBowSweep, title: "Reverse bow sweep", note: "Pulls the bow towards the blade.",
            row: .push, place: .bow),
        StrokeLesson(
            stroke: .reverseSternSweep, title: "Reverse stern sweep",
            note: "Pushes the stern away. A strong, short turn that costs speed.", row: .push, place: .stern),
        StrokeLesson(
            stroke: .reverseSweep, title: "Reverse sweep",
            note: "A wide arc from stern to bow. Turns the boat towards the blade.", row: .push, place: .wide),
        StrokeLesson(
            stroke: .lowBrace, title: "Low brace", note: "Push down on the back of the blade and flick the hips.",
            row: .push, place: .support, simple: ([.braceLeft], [.braceRight])),
        StrokeLesson(
            stroke: .lowBraceTurn, title: "Low brace turn",
            note: "At speed, edge into the turn and rest on the blade. The boat carves round.", row: .push,
            place: .supportWide, simple: ([.brace, .left], [.brace, .right]), needsSpeed: true),
        StrokeLesson(
            stroke: .holdWater, title: "Hold water", note: "Both the blade and the boat stand still.", row: .push,
            place: .still, needsSpeed: true),
        StrokeLesson(
            stroke: .draw, title: "Draw", note: "Reach out, pull the boat to the blade. Moves it sideways.",
            row: .side, place: .beside, simple: ([.drawLeft], [.drawRight])),
        StrokeLesson(
            stroke: .bowDraw, title: "Bow draw", note: "Draws the bow over at rest. At speed it is a bow rudder.",
            row: .side, place: .bow),
        StrokeLesson(
            stroke: .sternRudder, title: "Stern rudder", note: "Let the blade trail behind you and steer with it.",
            row: .side, place: .stern, simple: ([.sternRudder, .left], [.sternRudder, .right]), needsSpeed: true),
        StrokeLesson(
            stroke: .pry, title: "Pry", note: "Lever the boat away from the blade.", row: .side, place: .wide),
        StrokeLesson(
            stroke: .scullingDraw, title: "Sculling draw",
            note: "Figures of eight beside the hull. Slow, steady, and always supported.", row: .side,
            place: .support, simple: ([.brace, .drawLeft], [.brace, .drawRight])),
        StrokeLesson(
            stroke: .scullingPry, title: "Sculling pry", note: "The same figures, but away from the blade.",
            row: .side, place: .supportWide),
        StrokeLesson(
            stroke: .hangingDraw, title: "Hanging draw",
            note: "At speed, hold the open blade beside you. The boat slides over without turning.", row: .side,
            place: .still, needsSpeed: true),
    ]
}

/// The paddler shows one stroke over and over: up to speed if it takes speed, the stroke, a rest.
struct StrokeShow {
    private(set) var lesson: StrokeLesson?
    private var side = Side.right
    private var clock: Float = 0
    private static let runUp: Float = 5.5
    private static let stroke: Float = 2.6
    private static let rest: Float = 1.6

    mutating func turn(to lesson: StrokeLesson?, _ side: Side) {
        guard lesson != self.lesson || side != self.side else { return }
        (self.lesson, self.side, clock) = (lesson, side, 0)
    }

    mutating func update(_ dt: Float, _ kayak: Kayak) -> Controls {
        var controls = Controls()
        controls.direct = true
        guard let lesson else { return controls }
        clock += dt
        let start = lesson.needsSpeed ? Self.runUp : 0
        if clock > start + Self.stroke + Self.rest { clock = 0 }
        if clock < start {
            controls.order = StrokeOrder(choice: StrokeChoice(.forward, kayak.paddler.side.other), power: 0.62)
            // The side changes once a stroke is through.
            if let pulled = kayak.paddler.pulled, kayak.paddler.stroke == .forward, pulled < 1 {
                controls.order?.choice.side = kayak.paddler.side
            }
        } else if clock < start + Self.stroke {
            controls.order = StrokeOrder(choice: StrokeChoice(lesson.stroke, side), power: 0.62)
            if lesson.stroke == .lowBraceTurn { controls.edge = side.sign * 0.7 }
        }
        return controls
    }
}
