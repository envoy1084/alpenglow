import SwiftUI

/// What the keys do on this page. Each of them can be clicked, too.
struct KeyLegend: View {
    let director: Director
    let page: Interface.Page
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    struct Entry: Identifiable {
        let glyphs: [Interface.Hint.Glyph]
        let label: String
        let step: Director.Step?
        var id: String { label }
    }

    var body: some View {
        let entries = entries
        // With large words the last ones give way, never the way back.
        return ViewThatFits(in: .horizontal) {
            ForEach(Array(stride(from: entries.count, through: 1, by: -1)), id: \.self) { count in
                HStack(spacing: 26 * scale) { ForEach(entries.prefix(count)) { line($0) } }
            }
        }
        .legible()
    }

    private func line(_ entry: Entry) -> some View {
        LegendButton(
            glyphs: entry.glyphs, label: entry.label,
            run: entry.step.map { step in { director.step(step) } })
    }

    private var entries: [Entry] {
        let pad = interface.pad != nil
        var all: [Entry] = []
        func add(_ keys: [String], _ parts: [Trigger.Pad], _ label: String, _ step: Director.Step?) {
            let glyphs = pad ? parts.flatMap(interface.symbols) : keys.map(Interface.Hint.Glyph.key)
            if !glyphs.isEmpty { all.append(Entry(glyphs: glyphs, label: label, step: step)) }
        }
        let rows = director.rows
        let row = rows.indices.contains(interface.row) ? rows[interface.row] : nil
        if interface.pages.count > 1 || interface.stage != .menu { add(["Esc"], [.east], "Back", .back) }
        if page == .main { add(["↑", "↓"], [.padUp, .padDown], "Choose", nil) }
        if page == .map, !rows.isEmpty { add(["←", "→"], [.padLeft, .padRight], "Choose where to go", nil) }
        if case .trip = page {
            add(["Return"], [.south], row?.verb == "Open" ? "Open" : "Go out", .choose)
        } else if let row, !row.verb.isEmpty, !row.isIdle {
            add(["Return"], [.south], row.verb, .choose)
        }
        if page == .trip(.free) { add(["S"], [.west], "Surprise me", .surprise) }
        if row?.isChanged == true || row?.key.hasPrefix("own") == true {
            add(["⌫"], [.north], row?.isChanged == true ? "Undo this one" : "Throw away", .usual)
        }
        if page.canPeek { add(["H"], [.west], page == .boat ? "Just the boat" : "Just the lake", .peek) }
        if !page.tabs.isEmpty { add(["Q", "E"], [.leftShoulder, .rightShoulder], "Page", .after) }
        if case .settings = page, !page.tabs.isEmpty { add(["/"], [], "Find", .find) }
        if page.turnsBoat, !pad {
            all.append(Entry(glyphs: [.symbol("computermouse")], label: "Drag to walk round", step: nil))
        }
        return all
    }
}

/// A key with what it does.
struct LegendButton: View {
    let glyphs: [Interface.Hint.Glyph]
    let label: String
    var run: (() -> Void)?
    @Environment(\.textScale) private var scale
    @State private var isOver = false

    var body: some View {
        HStack(spacing: 6 * scale) {
            ForEach(glyphs, id: \.self) { GlyphView(glyph: $0, size: 15 * scale) }
            Text(label).font(Typeface.words(17.5 * scale, 540)).fixedSize().padding(.leading, 3 * scale)
                .foregroundStyle(isOver ? Palette.warm : Palette.words.opacity(0.82))
        }
        .frame(minHeight: 40 * scale)
        .contentShape(Rectangle()).onHover { isOver = $0 && run != nil }.onTapGesture { run?() }
        .accessibilityElement(children: .combine).accessibilityAddTraits(run == nil ? [] : .isButton)
    }
}
