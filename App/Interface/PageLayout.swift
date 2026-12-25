import Foundation

/// Where a page of rows stands, and which of its rows show. Worked out from their heights, so that keys, mouse and
/// pictures agree. Lengths are points of a window of 1512 by 982.
struct PageLayout {
    static let headingHeight = 46.0
    static let gap = 16.0
    static let margin = 96.0
    static let top = 84.0
    static let foot = 50.0

    let size: CGSize
    let textSize: Double
    /// Words about the row in focus stand under the list.
    var hasNote = true
    /// Points under the list that the page needs for something else.
    var extra = 0.0

    /// The size of the window against the one that the pages were drawn for.
    var fit: Double { Self.fit(size) }
    var scale: Double { fit * textSize }
    static func fit(_ window: CGSize) -> Double {
        min(1.8, max(0.6, min(window.height / 982, window.width / 1512)))
    }

    /// Where words begin.
    var margin: Double { Self.margin * fit }
    /// Points from the start of a name to the start of what it can be.
    var column: Double { 236 * scale }
    var width: Double { min(size.width * 0.97, margin + 680 * scale) }
    /// Share of the picture's width that the page takes.
    var share: Double { size.width > 0 ? width / size.width : 0 }
    /// Points for what a row can be.
    var room: Double { width - margin - column - 20 * scale }

    var headHeight: Double { 74 * scale }
    var noteHeight: Double { hasNote ? 104 * scale : 0 }
    var listHeight: Double {
        max(
            150 * scale,
            size.height - Self.top * fit - headHeight - noteHeight - extra * scale - (Self.foot + 24) * fit
                - 30 * scale)
    }

    /// Rows stand further apart where all of them fit.
    func isAiry(_ rows: [MenuRow]) -> Bool {
        rows.indices.reduce(0) { $0 + height(rows, $1, first: 0, airy: true) } * scale <= listHeight
    }

    func height(_ rows: [MenuRow], _ index: Int, first: Int, airy: Bool) -> Double {
        let row = rows[index]
        let own = row.height(airy: airy)
        guard index > first else { return own + (row.heading.isEmpty ? 0 : Self.headingHeight) }
        if row.heading != rows[index - 1].heading, !row.heading.isEmpty { return own + Self.headingHeight }
        return own + (row.apart ? Self.gap : 0)
    }

    /// The rows that fit from `first` on.
    func shown(_ rows: [MenuRow], from first: Int) -> Range<Int> {
        guard !rows.isEmpty else { return 0..<0 }
        let airy = isAiry(rows)
        let first = min(max(0, first), rows.count - 1)
        var room = listHeight / scale
        var end = first
        while end < rows.count {
            room -= height(rows, end, first: first, airy: airy)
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
