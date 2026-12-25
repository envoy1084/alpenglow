/// Everything a key, a mouse button or a part of the controller can do on the water.
enum Action: String, CaseIterable, Codable {
    case forward, back, left, right, leanLeft, leanRight, drawLeft, drawRight
    case sternRudder, bowRudder, brace, braceLeft, braceRight, roll, exit, sprint, skeg
    /// One hand on the strokes, the other on where the blade goes. Only in advanced controls.
    case pullLeft, pullRight, pushLeft, pushRight, sideLeft, sideRight, sideways
    case placeAhead, placeBehind, placeWide, placeSupport
    case edgeLeft, edgeRight, openBlade, closeBlade, harder, easier, shaft
    case lookLeft, lookRight, lookUp, lookDown, glance, ahead, camera, nearer, farther, map, photo, readouts,
        restart

    enum Group: String, CaseIterable {
        case paddling = "Paddling"
        case steering = "Balance and steering"
        case strokes = "Strokes"
        case blade = "Where the blade goes"
        case view = "View"
    }

    /// The controls an action belongs to. Nil belongs to both.
    var mode: Settings.ControlMode? {
        switch self {
        case .forward, .back, .left, .right, .leanLeft, .leanRight, .drawLeft, .drawRight, .sternRudder,
            .bowRudder, .brace, .braceLeft, .braceRight, .sprint:
            .simple
        case .pullLeft, .pullRight, .pushLeft, .pushRight, .sideLeft, .sideRight, .sideways, .placeAhead,
            .placeBehind, .placeWide, .placeSupport, .edgeLeft, .edgeRight, .openBlade, .closeBlade, .harder,
            .easier, .shaft:
            .advanced
        default: nil
        }
    }

    static func all(in mode: Settings.ControlMode) -> [Action] { allCases.filter { ($0.mode ?? mode) == mode } }

    /// It only turns another action into a third one, which has a key of its own.
    var isExtra: Bool { self == .sideways }

    var group: Group {
        switch self {
        case .forward, .back, .left, .right, .drawLeft, .drawRight, .sprint: .paddling
        case .leanLeft, .leanRight, .sternRudder, .bowRudder, .brace, .braceLeft, .braceRight, .roll, .exit, .skeg:
            .steering
        case .pullLeft, .pullRight, .pushLeft, .pushRight, .sideLeft, .sideRight, .sideways, .harder, .easier,
            .shaft:
            .strokes
        case .placeAhead, .placeBehind, .placeWide, .placeSupport, .edgeLeft, .edgeRight, .openBlade, .closeBlade:
            .blade
        default: .view
        }
    }

    var title: String {
        switch self {
        case .forward: "Paddle forward"
        case .back: "Paddle back"
        case .left: "Turn left"
        case .right: "Turn right"
        case .leanLeft: "Lean left"
        case .leanRight: "Lean right"
        case .drawLeft: "Draw left"
        case .drawRight: "Draw right"
        case .sternRudder: "Stern rudder"
        case .bowRudder: "Bow rudder"
        case .brace: "Brace"
        case .braceLeft: "Brace left"
        case .braceRight: "Brace right"
        case .roll: "Roll up (hold)"
        case .exit: "Leave the boat"
        case .sprint: "Paddle hard"
        case .skeg: "Skeg up or down"
        case .pullLeft: "Pull left"
        case .pullRight: "Pull right"
        case .pushLeft: "Push left"
        case .pushRight: "Push right"
        case .sideLeft: "Sideways left"
        case .sideRight: "Sideways right"
        case .sideways: "Pull goes sideways (hold)"
        case .placeAhead: "Blade at the bow"
        case .placeBehind: "Blade at the stern"
        case .placeWide: "Blade far out"
        case .placeSupport: "Lean on the blade"
        case .edgeLeft: "Edge left"
        case .edgeRight: "Edge right"
        case .openBlade: "Open the blade"
        case .closeBlade: "Close the blade"
        case .harder: "Pull harder"
        case .easier: "Pull easier"
        case .shaft: "Low or high shaft"
        case .lookLeft: "Look left"
        case .lookRight: "Look right"
        case .lookUp: "Look up"
        case .lookDown: "Look down"
        case .glance: "Look at the deck (hold)"
        case .ahead: "Look ahead"
        case .camera: "Change camera"
        case .nearer: "Camera closer"
        case .farther: "Camera farther"
        case .map: "Map"
        case .photo: "Photo mode"
        case .readouts: "Speed and compass"
        case .restart: "Start again (hold)"
        }
    }
}
