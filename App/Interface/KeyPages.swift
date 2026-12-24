/// The strokes, and which key does what.
extension MenuBook {
    private var mode: Settings.ControlMode { director.settings.controlMode }

    func controls(_ page: Interface.ControlPage) -> [MenuRow] {
        switch page {
        case .strokes: strokes
        case .keys: keys(.hands)
        case .buttons: keys(.pad)
        case .feel: settings(.controls)
        }
    }

    // MARK: Strokes

    private var strokes: [MenuRow] {
        let all = Settings.ControlMode.allCases
        let modes = MenuRow.pick(
            "Who calls the strokes",
            mode == .simple
                ? "You say where to go, and the paddler picks the stroke"
                : "You call every stroke: which side, what it does and where the blade goes",
            mode, from: all, heading: "Strokes", name: { $0 == .simple ? "The paddler" : "You" }
        ) { director.settings.controlMode = $0 }
        return [modes]
            + StrokeLesson.all(in: mode).map { lesson in
                MenuRow(
                    title: lesson.title, note: lesson.note,
                    kind: .choice(
                        value: interface.side == .left ? "Left" : "Right", index: interface.side.rawValue, count: 2
                    ) { _ in interface.side = interface.side.other }, heading: heading(lesson))
            }
    }

    private func heading(_ lesson: StrokeLesson) -> String {
        switch lesson.row {
        case .pull: "Pull"
        case .push: "Push"
        case .side: "Sideways"
        }
    }

    /// The stroke in focus on the page of strokes.
    var lesson: StrokeLesson? {
        guard interface.page == .controls(.strokes) else { return nil }
        let all = StrokeLesson.all(in: mode)
        let index = interface.row - 1
        return all.indices.contains(index) ? all[index] : nil
    }

    // MARK: Keys

    private func keys(_ device: Bindings.Device) -> [MenuRow] {
        let now = director.bindings
        let usual = Bindings(mode, now.layout ?? .both)
        var rows: [MenuRow] = []
        if device == .hands {
            let all = Layout.allCases
            let index = now.layout.flatMap(all.firstIndex(of:))
            rows.append(
                MenuRow(
                    title: "Ready made", note: "Sets every key for two hands or for one",
                    kind: .choice(value: now.layout?.title ?? "Your own", index: index, count: all.count) { by in
                        let next = index.map { ($0 + by + all.count) % all.count } ?? 0
                        director.bindings.reset(.hands, to: all[next])
                    }))
        }
        for group in Action.Group.allCases {
            rows += now.actions.filter { $0.group == group }.map { action in
                MenuRow(
                    title: action.title, note: "Return waits for a new key. Delete empties the place",
                    kind: .key(action, device), heading: group.rawValue,
                    isChanged: now[action, device] != usual[action, device])
            }
        }
        rows.append(
            .act(
                "Usual keys", "All keys and buttons here as they were when the game was new", heading: "This page"
            ) { director.bindings.reset(device) })
        return rows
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
