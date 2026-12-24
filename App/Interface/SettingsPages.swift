import Foundation

/// The settings as menu rows. What there is to set stands in `SettingPage`.
extension MenuBook {
    func settings(_ page: SettingPage) -> [MenuRow] { page.rows.map { menuRow($0) } + [usual(page)] }

    func usual(_ page: SettingPage) -> MenuRow {
        .act(
            "Usual values", "Everything on this page as it was when the game was new", heading: "This page"
        ) { page.reset(&director.settings) }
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
        case .flag(let path): kind = .flag(now[keyPath: path]) { director.change(row) { row.step(&$0, 1) } }
        case .choice(let names, let get, _):
            let index = get(now)
            kind = .choice(
                value: row.label(now), index: names.indices.contains(index) ? index : nil, count: names.count
            ) { by in director.change(row) { row.step(&$0, by) } }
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
        return MenuRow(
            title: row.title,
            note: missing ?? (row.needsRestart ? row.note + " Counts from the next start." : row.note), kind: kind,
            heading: row.heading, isChanged: row.isChanged(now), isIdle: missing != nil,
            reset: { director.change(row) { row.reset(&$0) } })
    }
}
