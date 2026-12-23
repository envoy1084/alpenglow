import Foundation

/// The settings as menu rows. What there is to set stands in `SettingPage`.
extension MenuBook {
    var settings: [MenuRow] {
        SettingPage.allCases.map { page in
            let row = open(page == .world ? "Day and weather" : page.title, .page(page), page.summary)
            return page == .world ? MenuRow(title: row.title, note: row.note, kind: row.kind, apart: true) : row
        }
    }

    func settings(_ page: SettingPage) -> [MenuRow] {
        let rows = page.rows
        var list = rows.enumerated().map { index, row in
            menuRow(row, apart: index > 0 && rows[index - 1].heading != row.heading)
        }
        if page == .controls {
            list.append(open("Keys and buttons", .controls, "Which key does what", apart: true))
        }
        list.append(
            .act("Usual values", "Everything on this page as it was when the game was new", apart: true) {
                page.reset(&director.settings)
            })
        return list
    }

    private func menuRow(_ row: SettingRow, apart: Bool) -> MenuRow {
        let now = director.settings
        let missing = row.missing(director.machine)
        let kind: MenuRow.Kind
        switch row.kind {
        case .flag, .choice:
            kind = .choice(value: row.label(now)) { by in director.change(row) { row.step(&$0, by) } }
        case .amount(let path, let range, let step, _):
            let span = range.upperBound - range.lowerBound
            kind = .amount(
                value: (now[keyPath: path] - range.lowerBound) / span, label: row.label(now), step: step / span
            ) { share in
                let steps = (min(1, max(0, share)) * span / step).rounded()
                director.change(row) { $0[keyPath: path] = min(range.upperBound, range.lowerBound + steps * step) }
            }
        }
        return MenuRow(
            title: row.title,
            note: missing ?? (row.needsRestart ? row.note + " Counts from the next start." : row.note), kind: kind,
            apart: apart, isChanged: row.isChanged(now), isIdle: missing != nil,
            reset: { director.change(row) { row.reset(&$0) } })
    }
}
