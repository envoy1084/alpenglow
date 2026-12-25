import EngineCore
import ImageIO
import SwiftUI
import simd

/// One trip on the table: its way as a thread, what it was, and its pictures.
struct DayView: View {
    let director: Director
    let day: Day
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        let layout = interface.layout
        let prints = printScale(layout)
        ZStack(alignment: .topLeading) {
            TableView(interface: interface, view: .table) { spots in
                ZStack {
                    Thread(path: spots.thread(day.track))
                    if let first = day.track.first, let last = day.track.last {
                        Bead(isOpen: true, isLit: false).position(spots(first))
                        Bead(isOpen: true, isLit: true).position(spots(last))
                    }
                }
            }
            .allowsHitTesting(false)
            TableShade()
            HStack(alignment: .top, spacing: 0) {
                story.frame(width: 400 * scale, alignment: .leading)
                Spacer(minLength: 20 * scale)
                HStack(spacing: 20 * prints) {
                    ForEach(Array(day.pictures.enumerated()), id: \.element) { index, name in
                        PrintView(url: director.album.url(name), isStill: interface.isStill)
                            .frame(width: (index == 0 ? 330 : 210) * prints)
                            .rotationEffect(.degrees([-1.4, 1.1, -0.7][index % 3]))
                    }
                }
                Spacer(minLength: 20 * scale)
                WordList(director: director, rows: director.rows).frame(
                    width: 300 * scale, height: 250 * scale, alignment: .leading)
            }
            .padding(.horizontal, layout.margin)
            .padding(.bottom, (PageLayout.foot + 40) * layout.fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    /// The prints take what the words and the list leave them.
    private func printScale(_ layout: PageLayout) -> Double {
        let room = layout.size.width - 2 * layout.margin - (400 + 300 + 40) * scale
        let wide = 330 + 230 * Double(max(0, day.pictures.count - 1))
        return max(0.35 * scale, min(scale, room / wide))
    }

    private var story: some View {
        VStack(alignment: .leading, spacing: 7 * scale) {
            Text(day.from.prefix(1).uppercased() + day.from.dropFirst()).font(Typeface.words(54 * scale, 500))
                .lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
            Text(Self.date(day)).font(Typeface.words(20 * scale, 480)).foregroundStyle(Palette.quiet)
            Text(day.words).font(Typeface.words(21 * scale, 480)).lineSpacing(4 * scale)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12 * scale)
            Text(
                "\(interface.settings.ride.units.distance(day.distance)), \(Self.time(day.time)), \(day.weather.name.lowercased())"
            )
            .font(Typeface.words(21 * scale, 480)).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "A morning in July, paddled on 25 December"
    static func date(_ day: Day) -> String {
        let words = DateFormatter()
        words.locale = Locale(identifier: "en_GB")
        words.dateFormat = "d MMMM"
        return
            "\(Outing.part(day.begun, on: day.season.dayOfYear)) in \(MenuBook.named(day.season)), paddled on \(words.string(from: day.when))"
    }

    static func time(_ seconds: Float) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        let hours = minutes / 60
        let rest = minutes % 60 == 0 ? "" : minutes % 60 == 1 ? "1 minute" : "\(minutes % 60) minutes"
        guard hours > 0 else { return rest }
        return "\(hours == 1 ? "1 hour" : "\(hours) hours")\(rest.isEmpty ? "" : " ")\(rest)"
    }
}

/// Dark enough under the table for words.
struct TableShade: View {
    @Environment(\.textScale) private var scale
    @Environment(\.solidGround) private var solid

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Palette.ink.opacity(0.62), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 150 * scale)
            Spacer(minLength: 0)
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: Palette.ink.opacity(solid ? 0.94 : 0.80), location: 0.36),
                    .init(color: Palette.ink.opacity(solid ? 0.96 : 0.90), location: 1),
                ], startPoint: .top, endPoint: .bottom
            )
            .frame(height: 470 * scale)
        }
        .allowsHitTesting(false)
    }
}

/// A photograph on paper with a white edge.
struct PrintView: View {
    let url: URL
    let isStill: Bool
    @Environment(\.textScale) private var scale
    @State private var image: CGImage?

    var body: some View {
        // A capture draws once and cannot wait for the file.
        let shown = image ?? (isStill ? Self.load(url) : nil)
        Color(hex: 0x2A2118).aspectRatio(1.5, contentMode: .fit)
            .overlay {
                if let shown { Image(decorative: shown, scale: 2).resizable().aspectRatio(contentMode: .fill) }
            }
            .clipped().padding(7 * scale).background(Color(hex: 0xE9E1D2))
            .shadow(color: .black.opacity(0.65), radius: 12 * scale, x: 4 * scale, y: 8 * scale)
            .task(id: url) { image = await Task.detached { Self.load(url) }.value }
    }

    private nonisolated static func load(_ url: URL) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
}
