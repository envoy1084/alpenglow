/// The strokes, and which key does what.
extension MenuBook {
    private var mode: Settings.ControlMode { director.settings.controlMode }

    func keys(_ page: Interface.KeyPage) -> [MenuRow] {
        switch page {
        case .strokes: strokes
        case .hands: triggers(.hands)
        case .pad: triggers(.pad)
        }
    }

    // MARK: Strokes

    private var strokes: [MenuRow] {
        StrokeLesson.all(in: mode).map { lesson in
            MenuRow(
                title: lesson.title, note: lesson.note,
                kind: .choice(["Left", "Right"], index: interface.side.rawValue) {
                    interface.side = Side(rawValue: $0) ?? .right
                }, heading: heading(lesson))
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
        guard interface.page == .keys(.strokes) else { return nil }
        let all = StrokeLesson.all(in: mode)
        return all.indices.contains(interface.row) ? all[interface.row] : nil
    }

    // MARK: Keys

    private func triggers(_ device: Bindings.Device) -> [MenuRow] {
        let now = director.bindings
        let usual = Bindings(mode, now.layout ?? .both)
        let isIdle = device == .pad && interface.pad == nil
        var rows: [MenuRow] = []
        if device == .hands {
            let all = Layout.allCases
            rows.append(
                MenuRow(
                    title: "Ready made", note: "Sets every key at once, for two hands or for one.",
                    kind: .choice(all.map(\.title), index: now.layout.flatMap(all.firstIndex(of:))) { index in
                        guard all[index] != now.layout else { return }
                        // Keys the player set by hand are gone afterwards.
                        guard now.layout == nil else { return director.bindings.reset(.hands, to: all[index]) }
                        director.ask(
                            Interface.Question(
                                title: "Replace your own keys?",
                                note: "All of them go back to the ready made ones.",
                                no: "Keep mine", yes: "Replace"
                            ) { director.bindings.reset(.hands, to: all[index]) })
                    }))
        }
        for group in Action.Group.allCases {
            rows += now.actions.filter { $0.group == group }.map { action in
                MenuRow(
                    title: action.title,
                    note: isIdle ? "Connect a controller to change its buttons." : "",
                    kind: .key(action, device), heading: group.rawValue,
                    isChanged: now[action, device] != usual[action, device], isIdle: isIdle,
                    verb: isIdle ? "" : "New key")
            }
        }
        rows.append(
            .act(
                "As they were at first", "All keys on this page go back.", heading: "This page", verb: "Put back"
            ) {
                director.ask(
                    Interface.Question(
                        title: "Put all keys back?", note: "Your own ones are gone then.", no: "Keep mine",
                        yes: "Put back"
                    ) { director.bindings.reset(device) })
            })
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
