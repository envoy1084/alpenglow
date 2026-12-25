import SwiftUI

/// Everyone and everything this game was made from. The list runs upward by itself, and by hand as well.
struct CreditsView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale
    @State private var began = Date()

    /// Points of the list that pass in a second, and in one step by hand.
    private static let pace = 34.0
    private static let step = 90.0

    var body: some View {
        GeometryReader { space in
            TimelineView(.animation(paused: interface.isStill || interface.settings.reading.reduceMotion)) {
                time in
                let passed = interface.isStill ? 0 : time.date.timeIntervalSince(began)
                let own = interface.settings.reading.reduceMotion ? 0 : passed * Self.pace
                let way = own + Double(interface.tops.last ?? 0) * Self.step
                list.frame(width: 760 * scale)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: space.size.height * 0.2 - way * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.03), .init(color: .black, location: 0.16),
                        .init(color: .black, location: 0.8), .init(color: .clear, location: 0.93),
                    ], startPoint: .top, endPoint: .bottom)
            }
        }
        .background { Palette.ink.opacity(0.74) }
    }

    private var list: some View {
        VStack(spacing: 46 * scale) {
            Wordmark(size: 84 * scale)
            ForEach(interface.credits) { section in
                VStack(spacing: 7 * scale) {
                    Text(section.title).font(Typeface.words(27 * scale, 600)).foregroundStyle(Palette.warm)
                        .padding(.bottom, 4 * scale)
                    ForEach(section.lines, id: \.self) { line in
                        Text(line).font(Typeface.words(18.5 * scale, 480)).multilineTextAlignment(.center)
                            .lineSpacing(3 * scale).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text("Thank you for paddling.").font(Typeface.words(27 * scale, 500))
        }
        .foregroundStyle(Palette.words)
    }
}
