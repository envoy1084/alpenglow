import Foundation

/// The settings as menu rows. What there is to set stands in `SettingPage`.
extension MenuBook {
    func settings(_ page: SettingPage) -> [MenuRow] {
        var rows = page.rows.map { menuRow($0) }
        switch page {
        case .picture:
            rows.append(
                open("Everything one by one", .settings(.finer), "Trees, water, light and lens, each by itself."))
        case .controls:
            // The keys belong to who picks the strokes, so they follow that choice.
            let index = rows.firstIndex { $0.heading == "Hold or press" } ?? rows.count
            rows.insert(
                contentsOf: [
                    open(
                        "All strokes", .keys(.strokes), "The paddler shows each one, with its keys.",
                        heading: "Paddling"),
                    open("Keys and mouse", .keys(.hands), "Every key can be changed.", heading: "Paddling"),
                    open("Controller", .keys(.pad), "Every button can be changed.", heading: "Paddling"),
                ], at: index)
        default: break
        }
        return rows + [usual(page)]
    }

    private func usual(_ page: SettingPage) -> MenuRow {
        .act("As it was at first", "Everything on this page goes back.", apart: true, verb: "Put back") {
            director.ask(
                Interface.Question(
                    title: "Put it all back?",
                    note: "Everything under \(page.title) goes back to how the game came.",
                    no: "Keep mine", yes: "Put back"
                ) { page.reset(&director.settings) })
        }
    }

    /// Settings of any page that hold the words the player typed.
    var found: [MenuRow] {
        SettingPage.search(interface.query).map { page, row in
            var line = menuRow(row)
            line.heading = page.title
            return line
        }
    }

    func menuRow(_ row: SettingRow) -> MenuRow {
        let now = director.settings
        let missing = row.missing(director.machine)
        let kind: MenuRow.Kind
        switch row.kind {
        case .flag(let path):
            kind = .choice(["Off", "On"], index: now[keyPath: path] ? 1 : 0) { index in
                director.change(row) { $0[keyPath: path] = index == 1 }
            }
        case .choice(let names, let get, let set):
            let index = get(now)
            kind = .choice(names, index: names.indices.contains(index) ? index : nil) { index in
                director.change(row) { set(&$0, index) }
            }
        case .amount(let path, let range, let step, _):
            let span = range.upperBound - range.lowerBound
            func share(_ settings: Settings) -> Float { (settings[keyPath: path] - range.lowerBound) / span }
            kind = .amount(
                value: share(now), label: row.label(now), step: step / span, usual: share(Settings())
            ) { share in
                let steps = (min(1, max(0, share)) * span / step).rounded()
                director.change(row) { $0[keyPath: path] = min(range.upperBound, range.lowerBound + steps * step) }
            }
        }
        let slow = row.isPace && now.stutters(on: director.machine.refresh, step: director.machine.refreshStep)
        let note = row.words(now) + (slow ? " May stutter on this Mac." : "")
        return MenuRow(
            title: row.title,
            note: missing ?? (row.needsRestart ? note + " Counts from the next start." : note), kind: kind,
            heading: row.heading, isChanged: row.isChanged(now), isIdle: missing != nil,
            reset: { director.change(row) { row.reset(&$0) } })
    }
}
