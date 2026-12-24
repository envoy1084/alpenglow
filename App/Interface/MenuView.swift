import SwiftUI

/// A page of the menu over the lake, which drifts out of focus behind it.
struct MenuView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        let book = MenuBook(director: director)
        ZStack(alignment: .leading) {
            LinearGradient(
                stops: [
                    .init(color: Palette.ink.opacity(0.80), location: 0),
                    .init(color: Palette.ink.opacity(0.52), location: 0.42),
                    .init(color: Palette.ink.opacity(wide ? 0.52 : 0.08), location: 1),
                ], startPoint: .leading, endPoint: .trailing)
            if let page = interface.page {
                HStack(alignment: .top, spacing: 40 * scale) {
                    VStack(alignment: .leading, spacing: 0) {
                        heading(book, page)
                        if page == .credits {
                            CreditsView(sections: interface.credits)
                        } else {
                            RowList(director: director, rows: book.rows(page), size: 25, most: most)
                                .frame(width: width(page) * scale)
                        }
                        Spacer(minLength: 20 * scale)
                        footer(book, page)
                    }
                    // Beside it stands the sheet, which needs the room.
                    .frame(width: page == .controls ? 400 * scale : nil, alignment: .leading)
                    if page == .controls { ControlSheet(interface: interface) }
                }
                .padding(.leading, 84 * scale).padding(.vertical, 72 * scale)
                .id(page)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.28), value: interface.page)
    }

    private func width(_ page: Interface.Page) -> Double {
        switch page {
        case .main, .pause: 400
        case .controls: 240
        default: 560
        }
    }

    /// Rows that fit between the heading and the note.
    private var most: Int { max(4, Int(10 / interface.settings.reading.text)) }

    private var wide: Bool { interface.page == .controls || interface.page == .credits }

    @ViewBuilder private func heading(_ book: MenuBook, _ page: Interface.Page) -> some View {
        if page == .main {
            Spacer(minLength: 0)
            Wordmark(size: 92 * scale).padding(.bottom, 40 * scale)
        } else {
            Text(book.title(page)).font(Typeface.plain(50 * scale, .light)).tracking(-0.9 * scale)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 38 * scale)
        }
    }

    private func footer(_ book: MenuBook, _ page: Interface.Page) -> some View {
        let rows = book.rows(page)
        let note = rows.indices.contains(interface.row) ? rows[interface.row].note : ""
        return VStack(alignment: .leading, spacing: 16 * scale) {
            Text(prompt ?? note)
                .font(Typeface.plain(17 * scale)).foregroundStyle(Palette.snow.opacity(0.86))
                .frame(maxWidth: 520 * scale, minHeight: 44 * scale, alignment: .bottomLeading)
            if page != .main {
                Button {
                    director.back()
                } label: {
                    HStack(spacing: 9 * scale) {
                        ForEach(backGlyphs, id: \.self) { GlyphView(glyph: $0, size: 12 * scale) }
                        Text("Back").font(Typeface.plain(15 * scale))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Palette.snow.opacity(0.8))
            }
        }
    }

    private var prompt: String? {
        if let left = interface.trialLeft { return "Return keeps this. It goes back in \(left) seconds" }
        return interface.binding.map {
            let part = $0.device == .pad ? "button" : "key or mouse button"
            return "Press the new \(part) for “\($0.action.title.lowercased())”"
        }
    }

    private var backGlyphs: [Interface.Hint.Glyph] {
        interface.pad == nil ? [.key("Esc")] : interface.glyphs(.brace)
    }
}

struct RowList: View {
    let director: Director
    let rows: [MenuRow]
    let size: Double
    /// Longer lists show the rows around the one in focus.
    var most = Int.max
    @Environment(\.textScale) private var scale

    private var shown: Range<Int> {
        guard rows.count > most else { return 0..<rows.count }
        let first = min(rows.count - most, max(0, director.interface.row - most / 2))
        return first..<first + most
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated())[shown], id: \.element.id) { index, row in
                RowView(director: director, row: row, lit: director.interface.row == index, size: size * scale)
                    .padding(.top, row.apart ? size * 0.72 * scale : 0)
                    .onHover { inside in if inside { director.interface.point(at: index) } }
            }
        }
    }
}

struct RowView: View {
    let director: Director
    let row: MenuRow
    let lit: Bool
    let size: Double

    var body: some View {
        HStack(spacing: size * 0.6) {
            Text(row.title).font(Typeface.plain(size, lit ? .medium : .regular)).lineLimit(1)
                .minimumScaleFactor(0.7).layoutPriority(1)
            if row.isChanged {
                Circle().fill(Palette.glow).frame(width: size * 0.24).accessibilityLabel("Changed")
            }
            Spacer(minLength: size * 0.4)
            value.opacity(row.isIdle ? 0.4 : 1)
        }
        .foregroundStyle(Palette.snow.opacity(lit ? 1 : 0.78))
        .padding(.vertical, size * 0.24)
        .overlay(alignment: .leading) {
            // The row in focus catches the light.
            Capsule().fill(Palette.glow).frame(width: lit ? size * 1.15 : 0, height: 2)
                .shadow(color: Palette.glow.opacity(0.8), radius: 6).offset(x: -size * 1.75)
        }
        .contentShape(Rectangle())
        .onTapGesture { if case .action = row.kind { director.step(.choose) } else { director.step(.right) } }
        .animation(.easeOut(duration: 0.16), value: lit)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var value: some View {
        switch row.kind {
        case .action: EmptyView()
        case .choice(let value, let step):
            HStack(spacing: size * 0.45) {
                arrow("chevron.left") { step(-1) }
                Text(value).font(Typeface.plain(size * 0.82)).lineLimit(1).fixedSize()
                arrow("chevron.right") { step(1) }
            }
        case .amount(let value, let label, _, let set):
            HStack(spacing: size * 0.6) {
                AmountBar(value: value, lit: lit, set: set).frame(width: size * 6, height: size)
                Text(label).font(Typeface.plain(size * 0.76)).monospacedDigit().lineLimit(1)
                    .frame(width: size * 2.7, alignment: .trailing)
            }
        case .key(let action, let device):
            HStack(spacing: size * 0.4) {
                ForEach(0..<Bindings.places, id: \.self) { place($0, action, device) }
            }
        }
    }

    @ViewBuilder private func place(_ index: Int, _ action: Action, _ device: Bindings.Device) -> some View {
        let interface = director.interface
        let slot = Interface.Slot(action: action, device: device, place: index)
        Group {
            if interface.binding == slot {
                Text("Press").font(Typeface.plain(size * 0.7)).foregroundStyle(Palette.glow)
            } else if let trigger = interface.bindings[action, device][index] {
                GlyphView(glyph: trigger.glyph(interface.pad), size: size * 0.66)
            } else {
                Text("–").font(Typeface.plain(size * 0.7)).opacity(0.5)
            }
        }
        .frame(minWidth: size * 2.6)
        .overlay(alignment: .bottom) {
            if lit, interface.place == index { Capsule().fill(Palette.glow).frame(height: 1.5).offset(y: 5) }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            interface.place = index
            interface.binding = slot
        }
    }

    private func arrow(_ name: String, _ run: @escaping () -> Void) -> some View {
        Image(systemName: name).font(.system(size: size * 0.52, weight: .medium)).opacity(lit ? 0.95 : 0.35)
            .frame(width: size * 1.1, height: size * 1.2).contentShape(Rectangle()).onTapGesture(perform: run)
    }
}

struct AmountBar: View {
    let value: Float
    let lit: Bool
    let set: (Float) -> Void

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.snow.opacity(0.28)).frame(height: 2)
                Capsule().fill(lit ? Palette.glow : Palette.snow.opacity(0.8))
                    .frame(width: max(2, width * Double(value)), height: 2)
                Circle().fill(lit ? Palette.glow : Palette.snow).frame(width: 9, height: 9)
                    .offset(x: width * Double(value) - 4.5)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -8))
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(Float($0.location.x / max(1, width))) })
        }
    }
}

struct CreditsView: View {
    let sections: [CreditSection]
    @Environment(\.textScale) private var scale

    var body: some View {
        LazyVGrid(
            columns: [
                GridItem(.fixed(480 * scale), spacing: 60 * scale, alignment: .topLeading),
                GridItem(.fixed(480 * scale), alignment: .topLeading),
            ], alignment: .leading, spacing: 30 * scale
        ) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 5 * scale) {
                    Text(section.title).font(Typeface.plain(21 * scale)).padding(.bottom, 2 * scale)
                    ForEach(section.lines, id: \.self) { line in
                        Text(line).font(Typeface.plain(15.5 * scale)).foregroundStyle(Palette.snow.opacity(0.78))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
