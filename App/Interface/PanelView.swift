import EngineMac
import SwiftUI

/// A page on the right side. The lake or the boat stays in clear view beside it.
struct PanelView: View {
    let director: Director
    let page: Interface.Page
    @Environment(\.textScale) private var scale
    @Environment(\.solidGround) private var solid
    private var interface: Interface { director.interface }

    var body: some View {
        let book = MenuBook(director: director)
        let layout = interface.layout
        VStack(alignment: .leading, spacing: 0) {
            Text(book.title(page)).font(Typeface.plain(46 * layout.fit, .light)).tracking(-0.8 * layout.fit)
                .accessibilityAddTraits(.isHeader)
                .frame(height: 50 * layout.fit).padding(.bottom, 16 * layout.fit)
            tabs(book)
            content(book, layout).frame(height: layout.listHeight, alignment: .top)
            if layout.hasNote { NoteView(director: director, rows: book.rows(page)).padding(.top, 16 * scale) }
            Spacer(minLength: 0)
        }
        .padding(.top, 52 * layout.fit).padding(.leading, 116 * layout.fit).padding(.trailing, 52 * layout.fit)
        .frame(width: layout.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { ground }
    }

    /// Shade that starts softly, so that the picture has no edge.
    private var ground: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: Palette.ink.opacity(solid ? 0.94 : 0.60), location: 0.09),
                .init(color: Palette.ink.opacity(solid ? 0.97 : 0.86), location: 0.20),
                .init(color: Palette.ink.opacity(solid ? 0.98 : 0.90), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
    }

    @ViewBuilder private func tabs(_ book: MenuBook) -> some View {
        if page == .find {
            HStack(spacing: 10 * scale) {
                Image(systemName: "magnifyingglass").font(.system(size: 17 * scale))
                Text(interface.query.isEmpty ? "Type a word, such as trees" : interface.query)
                    .opacity(interface.query.isEmpty ? 0.7 : 1)
                Rectangle().fill(Palette.glow).frame(width: 2, height: 22 * scale)
                Spacer()
            }
            .font(Typeface.plain(21 * scale)).frame(height: 38 * scale)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.glow).frame(height: 2) }
            .padding(.bottom, 14 * scale)
        } else if page.tabs.isEmpty {
            Rectangle().fill(Palette.snow.opacity(0.25)).frame(height: 1).padding(.bottom, 14 * scale)
                .frame(height: 52 * scale, alignment: .bottom)
        } else {
            HStack(spacing: 0) {
                ForEach(page.tabs, id: \.self) { tab in
                    if tab != page.tabs.first { Spacer(minLength: 6 * scale) }
                    TabView(title: book.tab(tab), lit: tab == page) { director.show(tab) }
                }
            }
            .frame(height: 38 * scale)
            .background(alignment: .bottom) { Rectangle().fill(Palette.snow.opacity(0.25)).frame(height: 1) }
            .padding(.bottom, 14 * scale)
        }
    }

    @ViewBuilder private func content(_ book: MenuBook, _ layout: PanelLayout) -> some View {
        switch page {
        case .credits: CreditsView(sections: interface.credits, first: interface.tops.last ?? 0)
        case .journal: JournalView(interface: interface)
        case .find where interface.query.count > 1 && book.found.isEmpty:
            Text("Nothing is called that.").font(Typeface.plain(20 * scale)).padding(.top, 14 * scale)
        default: RowList(director: director, rows: book.rows(page), layout: layout)
        }
    }

    private struct TabView: View {
        let title: String
        let lit: Bool
        let run: () -> Void
        @Environment(\.textScale) private var scale
        @State private var over = false

        var body: some View {
            Text(title).font(Typeface.plain(19.5 * scale, lit ? .medium : .regular)).fixedSize()
                .foregroundStyle(lit || over ? Palette.glow : Palette.snow.opacity(0.88))
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Palette.glow).frame(height: lit ? 3 : 0)
                }
                .contentShape(Rectangle()).onHover { over = $0 }.onTapGesture(perform: run)
                .accessibilityAddTraits(lit ? [.isButton, .isSelected] : .isButton)
        }
    }
}

/// The rows of a page, as many as fit, and how far down they are.
struct RowList: View {
    let director: Director
    let rows: [MenuRow]
    let layout: PanelLayout
    @Environment(\.textScale) private var scale

    var body: some View {
        let shown = layout.shown(rows, from: director.interface.tops.last ?? 0)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated())[shown], id: \.element.id) { index, row in
                line(index, row, first: shown.lowerBound)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if shown.count < rows.count { ScrollMark(shown: shown, count: rows.count).offset(x: 26 * scale) }
        }
    }

    @ViewBuilder private func line(_ index: Int, _ row: MenuRow, first: Int) -> some View {
        let isNew = index == first || rows[index - 1].heading != row.heading
        if isNew, !row.heading.isEmpty {
            Text(row.heading).font(Typeface.plain(17.5 * scale, .medium)).foregroundStyle(Palette.shade)
                .frame(height: PanelLayout.headingHeight * scale - 5 * scale, alignment: .bottomLeading)
                .padding(.bottom, 5 * scale)
        } else if row.apart, index > first {
            Color.clear.frame(height: PanelLayout.gap * scale)
        }
        RowView(director: director, row: row, lit: director.interface.row == index)
            .frame(height: row.height * scale)
            .onHover { inside in if inside { director.interface.point(at: index) } }
    }
}

private struct ScrollMark: View {
    let shown: Range<Int>
    let count: Int
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { space in
            let part = space.size.height / Double(count)
            ZStack(alignment: .top) {
                Capsule().fill(Palette.snow.opacity(0.16))
                Capsule().fill(Palette.snow.opacity(0.65)).frame(height: part * Double(shown.count))
                    .offset(y: part * Double(shown.lowerBound))
            }
        }
        .frame(width: 3 * scale)
    }
}

/// What the row in focus does, what it costs, and what the game waits for.
struct NoteView: View {
    let director: Director
    let rows: [MenuRow]
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        VStack(alignment: .leading, spacing: 9 * scale) {
            if let left = interface.trialLeft {
                Text("Can you see this? It goes back in \(left) seconds.").foregroundStyle(Palette.glow)
                HStack(spacing: 22 * scale) {
                    button("Keep it", interface.pad == nil ? [.key("Return")] : interface.symbols(.south)) {
                        director.keepTrial()
                    }
                    button("Go back", interface.pad == nil ? [.key("Esc")] : interface.symbols(.east)) {
                        director.undoTrial()
                    }
                }
            } else {
                Text(prompt ?? row?.note ?? "").foregroundStyle(prompt == nil ? Palette.snow : Palette.glow)
                    .fixedSize(horizontal: false, vertical: true)
                if interface.page == .settings(.graphics), let chip = interface.chip { cost(chip) }
            }
        }
        .font(Typeface.plain(18.5 * scale)).lineSpacing(2 * scale)
        .frame(maxWidth: .infinity, minHeight: 84 * scale, alignment: .topLeading)
        .padding(.top, 13 * scale)
        .overlay(alignment: .top) { Rectangle().fill(Palette.snow.opacity(0.25)).frame(height: 1) }
    }

    private var row: MenuRow? { rows.indices.contains(interface.row) ? rows[interface.row] : nil }

    private var prompt: String? {
        interface.binding.map {
            let part = $0.device == .pad ? "button" : "key or mouse button"
            return "Press the new \(part) for “\($0.action.title.lowercased())”. Delete empties the place."
        }
    }

    private func cost(_ chip: (now: Double, before: Double)) -> some View {
        let change = chip.now - chip.before
        let words =
            abs(change) < 0.3
            ? "" : String(format: ", %.1f %@ than when you came", abs(change), change > 0 ? "more" : "less")
        return Text(String(format: "The graphics chip takes %.1f ms a frame%@.", chip.now, words))
            .monospacedDigit().foregroundStyle(Palette.shade)
    }

    private func button(_ title: String, _ glyphs: [Interface.Hint.Glyph], _ run: @escaping () -> Void)
        -> some View
    {
        HStack(spacing: 8 * scale) {
            ForEach(glyphs, id: \.self) { GlyphView(glyph: $0, size: 13 * scale) }
            Text(title)
        }
        .contentShape(Rectangle()).onTapGesture(perform: run).accessibilityAddTraits(.isButton)
    }
}

/// What the keys do on this page, at the lower left edge.
struct FootView: View {
    let director: Director
    let page: Interface.Page
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        HStack(spacing: 24 * scale) {
            ForEach(hints) { hint in
                HStack(spacing: 6 * scale) {
                    ForEach(hint.glyphs, id: \.self) { GlyphView(glyph: $0, size: 12.5 * scale) }
                    Text(hint.label).font(Typeface.plain(17 * scale)).fixedSize()
                }
                .contentShape(Rectangle())
                .onTapGesture { if hint.label == "Back" { director.back() } }
            }
        }
        .legible()
    }

    private var hints: [Interface.Hint] {
        let pad = interface.pad != nil
        func hint(_ keys: [String], _ parts: [Trigger.Pad], _ label: String) -> Interface.Hint {
            Interface.Hint(
                glyphs: pad ? parts.flatMap(interface.symbols) : keys.map(Interface.Hint.Glyph.key), label: label)
        }
        var all = [hint(["Esc"], [.east], "Back")]
        if page == .places || page == .tour, goes { all.append(hint(["Return"], [.south], "Go out from here")) }
        if !page.tabs.isEmpty, page != .find {
            all.append(hint([Key.q.label, Key.e.label], [.leftShoulder, .rightShoulder], "Page"))
        }
        if page.turnsBoat {
            all.append(
                pad
                    ? hint([], [.rightStickLeft], "Walk round the boat")
                    : Interface.Hint(glyphs: [.symbol("computermouse")], label: "Drag to walk round"))
        }
        switch page {
        case .settings, .controls(.feel), .boat, .find: all.append(hint(["Delete"], [.north], "Usual value"))
        default: break
        }
        if case .settings = page { all.append(hint(["/"], [], "Find")) }
        return all.filter { !$0.glyphs.isEmpty }
    }

    private var goes: Bool {
        let rows = director.rows
        guard rows.indices.contains(interface.row), !rows[interface.row].isIdle else { return false }
        switch rows[interface.row].kind {
        case .place, .go: return true
        default: return false
        }
    }

}

struct CreditsView: View {
    let sections: [CreditSection]
    /// The section at the top. The page moves by whole sections.
    let first: Int
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 15 * scale) {
            ForEach(sections.dropFirst(first)) { section in
                VStack(alignment: .leading, spacing: 2 * scale) {
                    Text(section.title).font(Typeface.plain(18 * scale, .medium)).foregroundStyle(Palette.shade)
                    ForEach(section.lines, id: \.self) { line in
                        Text(line).font(Typeface.plain(16 * scale)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .mask {
            LinearGradient(
                stops: [.init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top,
                endPoint: .bottom)
        }
        .overlay(alignment: .topTrailing) {
            ScrollMark(shown: first..<min(sections.count, first + 2), count: sections.count).offset(x: 26 * scale)
        }
    }
}
