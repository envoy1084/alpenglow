import SwiftUI

/// What stands over the parts that play by themselves: a few words, the way of the day as a thread of light, and the
/// pictures the trip brought home.
struct ReelView: View {
    struct Words: Equatable {
        var card: String?
        var thread: Thread?
        /// Which of the day's pictures fills the screen.
        var memory: Int?
        var canSkip = false
        /// The day is over: one may paddle home from here.
        var canGoHome = false
    }

    /// Places as shares of the picture.
    struct Thread: Equatable {
        struct Name: Equatable, Identifiable {
            let text: String
            let at: CGPoint
            var id: String { text }
        }

        let points: [CGPoint]
        /// How much of it is drawn.
        let share: Double
        let names: [Name]
    }

    let interface: Interface
    @Environment(\.textScale) private var scale

    var body: some View {
        let (words, fit) = (interface.reelWords, interface.layout.fit)
        ZStack {
            if let thread = words.thread { ThreadView(thread: thread).transition(.opacity) }
            if let memory = words.memory, interface.memories.indices.contains(memory) {
                MemoryView(picture: interface.memories[memory], isStill: interface.settings.reading.reduceMotion)
                    .id(memory).transition(.opacity)
            }
            if let card = words.card {
                Text(card).font(Typeface.words(64 * fit, 420)).foregroundStyle(Palette.words).legible()
                    .padding(.leading, interface.layout.margin)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).transition(.opacity)
            }
            SkipHint(interface: interface).opacity(words.canSkip ? 0.7 : 0)
            WayHome(interface: interface).opacity(words.canGoHome ? 0.9 : 0)
        }
        .animation(.easeInOut(duration: 1.2), value: words.memory)
        .animation(.easeInOut(duration: 1.0), value: words.card)
        .animation(.easeInOut(duration: 1.0), value: words.canGoHome)
        .animation(.easeInOut(duration: 1.0), value: words.thread == nil)
        .allowsHitTesting(false)
    }
}

/// How to get past what plays by itself.
struct SkipHint: View {
    let interface: Interface
    @Environment(\.textScale) private var scale

    var body: some View {
        LegendButton(glyphs: interface.pad == nil ? [.key("Esc")] : interface.symbols(.east), label: "Skip")
            .legible()
            .padding(.trailing, interface.layout.margin).padding(.bottom, 40 * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .allowsHitTesting(false)
    }
}

/// Two ways on after the last picture of the day.
private struct WayHome: View {
    let interface: Interface
    @Environment(\.textScale) private var scale

    var body: some View {
        let hasPad = interface.pad != nil
        HStack(spacing: 34 * scale) {
            LegendButton(glyphs: hasPad ? interface.symbols(.east) : [.key("Esc")], label: "Stay on the lake")
            LegendButton(glyphs: hasPad ? interface.symbols(.south) : [.key("Return")], label: "Paddle home")
        }
        .legible()
        .padding(.trailing, interface.layout.margin).padding(.bottom, 40 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}

private struct ThreadView: View {
    let thread: ReelView.Thread
    @Environment(\.windowScale) private var window

    var body: some View {
        GeometryReader { space in
            let size = space.size
            let line = Path { path in
                path.addLines(thread.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) })
            }.trimmedPath(from: 0, to: thread.share)
            ZStack {
                line.stroke(
                    Color(hex: 0xFF9A4A).opacity(0.5), style: .init(lineWidth: 9 * window, lineCap: .round)
                )
                .blur(radius: 7 * window)
                line.stroke(
                    Color(hex: 0xFFE3B8), style: .init(lineWidth: 2 * window, lineCap: .round, lineJoin: .round))
                ForEach(thread.names) { name in
                    Text(name.text).font(Typeface.words(19 * window, 540)).foregroundStyle(Palette.words).legible()
                        .fixedSize().frame(width: 0, alignment: .leading)
                        .position(
                            x: name.at.x * size.width + 14 * window, y: name.at.y * size.height - 16 * window
                        )
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.9), value: thread.names.map(\.id))
        }
    }
}

/// One picture of the day over the whole screen, coming slowly nearer.
private struct MemoryView: View {
    let picture: CGImage
    let isStill: Bool
    @State private var isNear = false

    var body: some View {
        GeometryReader { space in
            Image(decorative: picture, scale: 1).resizable().scaledToFill()
                .frame(width: space.size.width, height: space.size.height)
                .scaleEffect(isNear && !isStill ? 1.05 : 1).clipped()
        }
        .onAppear { withAnimation(.linear(duration: 6)) { isNear = true } }
    }
}
