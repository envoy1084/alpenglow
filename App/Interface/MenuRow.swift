import SwiftUI

/// One line of a menu.
struct MenuRow: Identifiable {
    enum Kind {
        case action(() -> Void)
        /// The one thing the page is for.
        case go(() -> Void)
        /// A place on the lake. It is chosen by resting on it.
        case place(() -> Void)
        case flag(Bool, () -> Void)
        /// Steps through named choices. `index` is nil when none of them is set.
        case choice(value: String, index: Int?, count: Int, step: (Int) -> Void)
        /// A value from 0 to 1 with its label and its usual place. A press of a key moves it by `step`.
        case amount(value: Float, label: String, step: Float, usual: Float?, set: (Float) -> Void)
        case swatches([Paint], index: Int, set: (Int) -> Void)
        case icons([Icon], index: Int, set: (Int) -> Void)
        /// The hour of the day, on the sun's own way over the lake.
        case hour(Float, dayOfYear: Float, set: (Float) -> Void)
        /// The keys of an action, which can be changed.
        case key(Action, Bindings.Device)
    }

    struct Icon: Equatable {
        let symbol: String
        let title: String
    }

    let title: String
    /// Shown while the row is in focus.
    var note = ""
    let kind: Kind
    /// Rows of one heading follow each other.
    var heading = ""
    /// Extra space above, to set a group apart.
    var apart = false
    /// Not as it was when the game was new.
    var isChanged = false
    /// What counts now, among rows of which one counts.
    var isChosen = false
    /// Does nothing on this Mac. The note says why.
    var isIdle = false
    /// Puts back the usual value.
    var reset: (() -> Void)?
    /// Tells apart rows of the same name.
    var key = ""
    var id: String { heading + title + key }

    /// Points at a text scale of 1.
    var height: Double {
        switch kind {
        case .place: 62
        case .swatches: 88
        case .icons: 88
        case .hour: 158
        case .go: 58
        default: 40
        }
    }

    static func act(
        _ title: String, _ note: String = "", heading: String = "", apart: Bool = false,
        _ run: @escaping () -> Void
    ) -> MenuRow { MenuRow(title: title, note: note, kind: .action(run), heading: heading, apart: apart) }

    /// Steps through every case of a value and goes round.
    static func pick<Value: Equatable>(
        _ title: String, _ note: String = "", _ value: Value, from all: [Value], heading: String = "",
        name: (Value) -> String, set: @escaping (Value) -> Void
    ) -> MenuRow {
        let index = all.firstIndex(of: value)
        return MenuRow(
            title: title, note: note,
            kind: .choice(value: name(value), index: index, count: all.count) {
                set(all[((index ?? 0) + $0 + all.count) % all.count])
            }, heading: heading)
    }

    static func slide(
        _ title: String, _ value: Float, in range: ClosedRange<Float> = 0...1, heading: String = "",
        label: (Float) -> String, set: @escaping (Float) -> Void
    ) -> MenuRow {
        let span = range.upperBound - range.lowerBound
        return MenuRow(
            title: title,
            kind: .amount(
                value: (value - range.lowerBound) / span, label: label(value), step: 0.02, usual: nil
            ) {
                set(range.lowerBound + min(1, max(0, $0)) * span)
            }, heading: heading)
    }
}

/// Which rows of a long page show, worked out from their heights so that keys, mouse and pictures agree.
struct PanelLayout {
    static let headingHeight = 40.0
    static let gap = 16.0

    let size: CGSize
    /// The size of the window against the one that the pages were drawn for.
    let fit: Double
    let textSize: Double
    var isWide = false
    /// Words about the row in focus stand under the list.
    var hasNote = true

    var scale: Double { fit * textSize }
    /// Large text grows out of the empty space first, and out of the picture last.
    var width: Double {
        let content = isWide ? max(524, 572 - 96 * max(0, textSize - 1)) : 512
        return min(size.width * 0.9, content * scale + 168 * fit)
    }
    /// Share of the picture's width that the page takes.
    var share: Double { size.width > 0 ? width / size.width : 0 }
    var listHeight: Double {
        max(180 * scale, size.height - 118 * fit - 52 * scale - (hasNote ? 126 : 0) * scale - 68 * fit)
    }

    static func height(_ rows: [MenuRow], _ index: Int, first: Int) -> Double {
        let row = rows[index]
        guard index > first else { return row.height + (row.heading.isEmpty ? 0 : headingHeight) }
        if row.heading != rows[index - 1].heading, !row.heading.isEmpty { return row.height + headingHeight }
        return row.height + (row.apart ? gap : 0)
    }

    /// The rows that fit from `first` on.
    func shown(_ rows: [MenuRow], from first: Int) -> Range<Int> {
        guard !rows.isEmpty else { return 0..<0 }
        let first = min(max(0, first), rows.count - 1)
        var room = listHeight / scale
        var end = first
        while end < rows.count {
            room -= Self.height(rows, end, first: first)
            if room < 0, end > first { break }
            end += 1
        }
        return first..<end
    }

    /// The least scrolling that brings `focus` into view.
    func first(_ rows: [MenuRow], now: Int, focus: Int) -> Int {
        var first = min(max(0, now), last(rows))
        if focus < first { first = focus }
        while first < focus, !shown(rows, from: first).contains(focus) { first += 1 }
        return first
    }

    /// As far as the page scrolls.
    func last(_ rows: [MenuRow]) -> Int {
        var first = max(0, rows.count - 1)
        while first > 0, shown(rows, from: first - 1).upperBound == rows.count { first -= 1 }
        return first
    }
}
