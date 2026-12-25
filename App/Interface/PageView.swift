import EngineMac
import SwiftUI

/// The open page and what stands beside it.
struct PageView: View {
    let director: Director
    let page: Interface.Page
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if page.turnsBoat { TurningView(director: director) }
            Group {
                switch page {
                case .main: MainMenuView(director: director)
                case .pause: PauseView(director: director)
                case .trip: TripView(director: director, page: page)
                case .map: MapView(director: director)
                case .journal: JournalView(director: director)
                case .day(let id): if let day = director.day(id) { DayView(director: director, day: day) }
                case .credits: CreditsView(interface: interface)
                case .question: QuestionView(director: director)
                default:
                    beside
                    ListPage(director: director, page: page)
                }
            }
            .opacity(interface.isPeeking ? 0 : 1)
            KeyLegend(director: director, page: page)
                .padding(.leading, interface.layout.margin)
                .padding(.trailing, PageLayout.margin * interface.layout.fit)
                .padding(.bottom, PageLayout.foot * interface.layout.fit)
                .frame(
                    maxWidth: .infinity, maxHeight: .infinity,
                    alignment: page.isList ? .bottomLeading : .bottomTrailing)
        }
        .animation(.easeOut(duration: 0.2), value: interface.isPeeking)
        .animation(.easeOut(duration: interface.settings.reading.reduceMotion ? 0.12 : 0.22), value: page)
    }

    @ViewBuilder private var beside: some View {
        switch page {
        case .boat: BoatView(director: director)
        case .keys(.strokes): StrokeView(director: director)
        default: Color.clear.allowsHitTesting(false)
        }
    }
}

/// Rows on the dark wall. The lake or the boat stays in clear view beside them.
struct ListPage: View {
    let director: Director
    let page: Interface.Page
    @Environment(\.textScale) private var scale
    @Environment(\.solidGround) private var solid
    private var interface: Interface { director.interface }

    var body: some View {
        let book = MenuBook(director: director)
        let layout = interface.layout
        VStack(alignment: .leading, spacing: 0) {
            head(book).frame(height: layout.headHeight, alignment: .topLeading).padding(.leading, layout.margin)
            content(book, layout).frame(height: layout.listHeight, alignment: .top)
            if page == .boat {
                FeelLines(worn: interface.outfits.worn, considered: book.considered)
                    .frame(height: layout.extra * scale, alignment: .bottomLeading)
                    .padding(.leading, layout.margin)
            }
            if layout.hasNote {
                NoteView(director: director, rows: book.rows(page))
                    .frame(height: layout.noteHeight, alignment: .bottomLeading)
                    .padding(.leading, layout.margin)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, PageLayout.top * layout.fit)
        .frame(width: layout.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(alignment: .leading) { WallShade(reach: layout.width).allowsHitTesting(false) }
    }

    @ViewBuilder private func head(_ book: MenuBook) -> some View {
        if page == .find {
            HStack(spacing: 14 * scale) {
                Text(interface.query.isEmpty ? "Type what you look for" : interface.query)
                    .font(Typeface.words(27 * scale, 560))
                    .foregroundStyle(interface.query.isEmpty ? Palette.quiet : Palette.chosen)
                if !interface.query.isEmpty {
                    Rectangle().fill(Palette.warm).frame(width: 2 * scale, height: 28 * scale)
                }
            }
        } else if page.tabs.isEmpty {
            Text(book.title(page)).font(Typeface.words(44 * scale, 480)).foregroundStyle(Palette.words)
                .lineLimit(1).minimumScaleFactor(0.6).offset(y: -8 * scale)
                .accessibilityAddTraits(.isHeader)
        } else {
            TabRow(director: director, page: page, size: 23)
        }
    }

    @ViewBuilder private func content(_ book: MenuBook, _ layout: PageLayout) -> some View {
        if page == .find, interface.query.count > 1, book.found.isEmpty {
            Text("Nothing is called that.").font(Typeface.words(22 * scale)).padding(.leading, layout.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            RowList(director: director, rows: book.rows(page), layout: layout)
        }
    }
}

/// Asks before something is lost.
struct QuestionView: View {
    let director: Director
    @Environment(\.textScale) private var scale

    var body: some View {
        let layout = director.interface.layout
        VStack(alignment: .leading, spacing: 0) {
            Text(director.interface.question?.title ?? "").font(Typeface.words(58 * layout.fit, 470))
                .accessibilityAddTraits(.isHeader)
            Text(director.interface.question?.note ?? "").font(Typeface.words(21 * scale, 480))
                .lineSpacing(4 * scale).foregroundStyle(Palette.words.opacity(0.84))
                .fixedSize(horizontal: false, vertical: true).frame(width: 460 * scale, alignment: .leading)
                .padding(.top, 10 * scale).padding(.bottom, 40 * scale)
            WordList(director: director, rows: MenuBook(director: director).rows(.question))
        }
        .padding(.leading, layout.margin).padding(.top, 254 * layout.fit)
        .padding(.bottom, PageLayout.foot * layout.fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { SideShade(reach: 0.62 * max(1, scale / layout.fit)) }
    }
}

/// The dark of the wall behind the words. It ends softly, so that the picture has no edge.
struct WallShade: View {
    /// Points over which words stand.
    let reach: Double
    @Environment(\.solidGround) private var solid

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: Palette.ink.opacity(solid ? 0.97 : 0.90), location: 0),
                .init(color: Palette.ink.opacity(solid ? 0.96 : 0.82), location: 0.66),
                .init(color: Palette.ink.opacity(solid ? 0.9 : 0.52), location: 0.85),
                .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing
        )
        .frame(width: reach * 1.16)
    }
}

/// The pages that belong together, by name.
struct TabRow: View {
    let director: Director
    let page: Interface.Page
    let size: Double
    @Environment(\.textScale) private var scale

    var body: some View {
        let book = MenuBook(director: director)
        // Large words move closer together before they leave the picture.
        let names = page.tabs.map(book.title)
        let wide = names.reduce(0) { $0 + Typeface.width($1, size * scale, 660) }
        let room = director.interface.size.width * 0.95 - director.interface.layout.margin
        let gap = min(27 * scale, max(8, (room - wide) / Double(max(1, names.count - 1))))
        HStack(spacing: 0) {
            ForEach(page.tabs, id: \.self) { tab in
                let isHere = tab == page
                Text(book.title(tab)).font(Typeface.words(size * scale, 660)).hidden()
                    .overlay(alignment: .leading) {
                        Text(book.title(tab)).fixedSize()
                            .font(Typeface.words(size * scale, isHere ? 660 : 470))
                            .foregroundStyle(isHere ? Palette.chosen : Palette.quiet)
                    }
                    .fixedSize().padding(.trailing, gap).frame(minHeight: 44 * scale, alignment: .top)
                    .contentShape(Rectangle()).onTapGesture { director.show(tab) }
                    .accessibilityAddTraits(isHere ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

/// The rows of a page, as many as fit, and how far down they are.
struct RowList: View {
    let director: Director
    let rows: [MenuRow]
    let layout: PageLayout
    @Environment(\.textScale) private var scale

    var body: some View {
        let shown = layout.shown(rows, from: director.interface.tops.last ?? 0)
        let airy = layout.isAiry(rows)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated())[shown], id: \.element.id) { index, row in
                line(index, row, first: shown.lowerBound, airy: airy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topLeading) {
            if shown.count < rows.count {
                ScrollMark(shown: shown, count: rows.count).padding(.leading, layout.margin - 26 * scale)
            }
        }
    }

    @ViewBuilder private func line(_ index: Int, _ row: MenuRow, first: Int, airy: Bool) -> some View {
        let isNew = index == first || rows[index - 1].heading != row.heading
        if isNew, !row.heading.isEmpty {
            Text(row.heading).font(Typeface.words(18 * scale, 560)).foregroundStyle(Palette.quiet)
                .padding(.leading, layout.margin).padding(.bottom, 5 * scale)
                .frame(height: PageLayout.headingHeight * scale, alignment: .bottomLeading)
        } else if row.apart, index > first {
            Color.clear.frame(height: PageLayout.gap * scale)
        }
        RowView(director: director, row: row, index: index)
            .frame(height: row.height(airy: airy) * scale)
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
                Rectangle().fill(Palette.words.opacity(0.16))
                Rectangle().fill(Palette.words.opacity(0.62)).frame(height: part * Double(shown.count))
                    .offset(y: part * Double(shown.lowerBound))
            }
        }
        .frame(width: 2 * scale)
    }
}

/// What the row in focus does, and what the game waits for.
struct NoteView: View {
    let director: Director
    let rows: [MenuRow]
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        VStack(alignment: .leading, spacing: 9 * scale) {
            if let left = interface.trialLeft {
                Text("Can you see this? It goes back in \(left) seconds.").foregroundStyle(Palette.warm)
                HStack(spacing: 26 * scale) {
                    LegendButton(
                        glyphs: interface.pad == nil ? [.key("Return")] : interface.symbols(.south),
                        label: "Keep it"
                    ) { director.keepTrial() }
                    LegendButton(
                        glyphs: interface.pad == nil ? [.key("Esc")] : interface.symbols(.east), label: "Go back"
                    ) { director.undoTrial() }
                }
            } else {
                Text(prompt ?? note).foregroundStyle(prompt == nil ? Palette.words.opacity(0.86) : Palette.warm)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(Typeface.words(21 * scale, 480)).lineSpacing(3 * scale)
        .frame(maxWidth: 560 * scale, alignment: .topLeading)
        .frame(maxHeight: 76 * scale, alignment: .topLeading)
    }

    private var note: String {
        rows.indices.contains(interface.row) ? rows[interface.row].note : ""
    }

    private var prompt: String? {
        interface.binding.map {
            let part = $0.device == .pad ? "button" : "key or mouse button"
            return "Press the new \(part) for “\($0.action.title.lowercased())”. Delete leaves it empty."
        }
    }
}
