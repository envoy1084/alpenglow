import SwiftUI

/// The main menu stands in the sky. Each word hangs on a line from the ridge, and the ridge glows under the one in focus.
struct MainMenuView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    /// The first rows stand in the sky, the last two at the foot of the page.
    static let inSky = 6

    var body: some View {
        let rows = MenuBook(director: director).rows(.main)
        GeometryReader { space in
            let size = space.size
            let ridge = interface.skyline.flatMap { skyline in interface.eye?.ridge(skyline) } ?? []
            let words = places(rows, size)
            ZStack(alignment: .topLeading) {
                shades(size)
                RidgeLine(points: ridge).stroke(Palette.snow.opacity(0.42), lineWidth: 1.2 * scale)
                if words.indices.contains(interface.row) {
                    let word = words[interface.row]
                    let half = word.width / 2 + word.gap / 2
                    let line = RidgeLine(
                        points: ridge, from: (word.x - half) / size.width, to: (word.x + half) / size.width)
                    line.stroke(
                        Palette.glow, style: StrokeStyle(lineWidth: 3.2 * scale, lineCap: .round, lineJoin: .round)
                    )
                    .shadow(color: Palette.glow.opacity(0.85), radius: 7 * scale)
                    .animation(motion, value: interface.row)
                }
                ForEach(words.indices, id: \.self) { index in
                    item(index, rows[index], words[index], ridge, size)
                }
                foot(rows).padding(.horizontal, 84 * scale).padding(.bottom, 52 * scale)
                    .frame(width: size.width, height: size.height, alignment: .bottom)
            }
        }
    }

    private var motion: Animation? {
        interface.settings.reading.reduceMotion ? nil : .spring(duration: 0.34, bounce: 0)
    }

    private struct Word {
        let x: Double
        let width: Double
        let gap: Double
        let size: Double
    }

    /// Words across the whole sky with even gaps. They get smaller before they touch.
    private func places(_ rows: [MenuRow], _ size: CGSize) -> [Word] {
        let titles = rows.prefix(Self.inSky).map(\.title)
        let room = size.width - 2 * 96 * scale
        let wide = titles.reduce(0) { $0 + Typeface.width($1, 1000) } / 1000
        let least = 1.5 * Double(titles.count - 1)
        let type = min(28 * scale, room / (wide + least))
        let gap = (room - wide * type) / Double(titles.count - 1)
        var x = 96 * scale
        return titles.map { title in
            let width = Typeface.width(title, type)
            defer { x += width + gap }
            return Word(x: x + width / 2, width: width, gap: gap, size: type)
        }
    }

    @ViewBuilder private func item(
        _ index: Int, _ row: MenuRow, _ word: Word, _ ridge: [SIMD2<Float>], _ size: CGSize
    ) -> some View {
        let lit = interface.row == index
        let base = 92 * scale
        let end = max(base + 34 * scale, (RidgeLine.height(ridge, at: word.x / size.width) ?? 0.2) * size.height)
        Path { path in
            path.move(to: CGPoint(x: word.x, y: base + 6 * scale))
            path.addLine(to: CGPoint(x: word.x, y: end))
        }
        .stroke(lit ? Palette.glow : Palette.snow.opacity(0.7), lineWidth: (lit ? 2.2 : 1.2) * scale)
        Circle().fill(lit ? Palette.glow : Palette.snow)
            .frame(width: (lit ? 9 : 5) * scale, height: (lit ? 9 : 5) * scale).position(x: word.x, y: end)
        Text(row.title).font(Typeface.plain(word.size, lit ? .medium : .regular)).fixedSize()
            .foregroundStyle(lit ? Palette.glow : Palette.snow)
            .scaleEffect(lit ? 1.28 : 1, anchor: .bottom)
            .legible()
            .padding(.horizontal, 14 * scale).padding(.vertical, 12 * scale)
            .contentShape(Rectangle())
            .onHover { if $0 { interface.point(at: index) } }
            .onTapGesture { director.step(.choose) }
            .accessibilityAddTraits(lit ? [.isButton, .isSelected] : .isButton)
            .position(x: word.x, y: base - word.size * 0.55)
            .animation(motion, value: lit)
    }

    private func shades(_ size: CGSize) -> some View {
        VStack(spacing: 0) {
            // Dark enough behind the words for white on the brightest sky, and gone before the mountains.
            LinearGradient(
                stops: [
                    .init(color: Palette.ink.opacity(0.64), location: 0),
                    .init(color: Palette.ink.opacity(0.62), location: 0.32),
                    .init(color: Palette.ink.opacity(0.28), location: 0.62), .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom
            )
            .frame(height: 340 * scale)
            Spacer()
            LinearGradient(colors: [.clear, Palette.ink.opacity(0.74)], startPoint: .top, endPoint: .bottom)
                .frame(height: 380 * scale)
        }
        .frame(width: size.width, height: size.height)
    }

    private func foot(_ rows: [MenuRow]) -> some View {
        HStack(alignment: .bottom, spacing: 40 * scale) {
            VStack(alignment: .leading, spacing: 12 * scale) {
                Wordmark(size: 92 * interface.layout.fit)
                HStack(spacing: 26 * scale) {
                    ForEach(rows.indices.dropFirst(Self.inSky), id: \.self) { index in
                        let lit = interface.row == index
                        Text(rows[index].title).font(Typeface.plain(20 * scale, lit ? .medium : .regular))
                            .foregroundStyle(lit ? Palette.glow : Palette.snow)
                            .contentShape(Rectangle())
                            .onHover { if $0 { interface.point(at: index) } }
                            .onTapGesture { director.step(.choose) }
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.leading, 5 * scale)
            }
            Spacer(minLength: 0)
            if rows.indices.contains(interface.row), !rows[interface.row].note.isEmpty {
                VStack(alignment: .trailing, spacing: 9 * scale) {
                    Text(rows[interface.row].note).font(Typeface.plain(22 * scale)).multilineTextAlignment(
                        .trailing
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    if let fact { Text(fact).font(Typeface.plain(18 * scale)).foregroundStyle(Palette.shade) }
                }
                .frame(maxWidth: 420 * scale, alignment: .trailing)
                .padding(.bottom, 2 * scale)
            }
        }
    }

    private var fact: String? {
        let (progress, settings) = (interface.progress, interface.settings)
        switch interface.row {
        case 0 where progress.trips > 0:
            return "\(settings.ride.units.distance(progress.distance)) paddled so far"
        case 1: return (progress.tourStop ?? 0) > 0 ? "Goes on from the last lantern you reached" : nil
        case 2: return "\(interface.outfits.worn.gear.count) of \(Gear.allCases.count) pieces on board"
        default: return nil
        }
    }
}
