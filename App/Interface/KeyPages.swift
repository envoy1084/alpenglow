/// The rows that say which key does what.
extension MenuBook {
    private var mode: Settings.ControlMode { director.settings.controlMode }

    var controls: [MenuRow] {
        [
            .pick(
                "Strokes",
                mode == .simple
                    ? "You say where to go. The paddler picks the stroke"
                    : "You call every stroke: which side, what it does and where the blade goes",
                mode, name: Self.named
            ) { director.settings.controlMode = $0 },
            open("Keys and mouse", .bindings(.hands), "Two keys or mouse buttons for everything", apart: true),
            open("Controller", .bindings(.pad), "Two buttons for everything"),
            open("Feel", .page(.controls), "Hold or press once, dead zones, curves, rumble"),
        ]
    }

    func bindings(_ device: Bindings.Device) -> [MenuRow] {
        let now = director.bindings
        let groups = Action.Group.allCases.filter { group in now.actions.contains { $0.group == group } }
        var rows = groups.map { open($0.rawValue, .keys($0, device), "Change the keys") }
        if device == .hands {
            let all = Layout.allCases
            let index = now.layout.flatMap(all.firstIndex(of:))
            rows.append(
                MenuRow(
                    title: "Ready made", note: "Sets every key for two hands or for one",
                    kind: .choice(value: now.layout?.title ?? "Your own") { by in
                        let next = index.map { ($0 + by + all.count) % all.count } ?? 0
                        director.bindings.reset(.hands, to: all[next])
                    }, apart: true))
        }
        rows.append(
            .act("Usual keys", "All keys and buttons here as they were when the game was new", apart: true) {
                director.bindings.reset(device)
            })
        return rows
    }

    func keys(_ group: Action.Group, _ device: Bindings.Device) -> [MenuRow] {
        let now = director.bindings
        let usual = Bindings(mode, now.layout ?? .both)
        return now.actions.filter { $0.group == group }.map { action in
            MenuRow(
                title: action.title, note: "Return waits for a new key. Delete empties the place",
                kind: .key(action, device), isChanged: now[action, device] != usual[action, device])
        }
    }
}

extension Layout {
    var title: String {
        switch self {
        case .both: "Two hands"
        case .leftHand: "Left hand"
        case .rightHand: "Right hand"
        }
    }
}
