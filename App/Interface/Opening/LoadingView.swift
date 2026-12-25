import AppKit
import SwiftUI

/// The boathouse at dusk. Its lamps come on and its doors open as far as the game has loaded, and the first live
/// picture goes on from there.
struct LoadingView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale
    @State private var tip = Int.random(in: 0..<Self.tips.count)

    /// How far the doors stand open when everything is loaded, and how bright the lamps are.
    static let ajar: Float = 0.3
    static let lamps = SIMD4<Float>(1, 0.35, 0.5, 0.5)
    /// Taken in the game by Art/Boathouse/doors.sh, from shut to ajar.
    private static let pictures: [NSImage] = (0..<9).compactMap {
        Bundle.main.url(forResource: "Doors\($0)", withExtension: "jpg", subdirectory: "Pictures")
            .flatMap(NSImage.init(contentsOf:))
    }
    /// What gets ready, by the share that has to be done before it.
    private static let parts: [(from: Double, words: String)] = [
        (0, "Filling the lake"), (0.12, "Waking the birds and the fish"), (0.3, "Raising the mountains"),
        (0.5, "Planting the forest"), (0.7, "Lighting the houses"), (0.86, "Laying out the paddle"),
        (0.99, "The doors open"),
    ]
    private static let tips = [
        "To turn right, paddle on the left. To turn left, paddle on the right.",
        "Turn from the hips. The arms only hold the paddle.",
        "Put the blade in by your feet, and take it out by your hip.",
        "Let the boat glide between two strokes.",
        "Hold the paddle flat on the water when the boat tips. It carries you.",
        "In the morning the lake is still. The wind comes after noon.",
        "Meet the steamer’s waves with the bow.",
        "The water is green from rock dust that the glaciers send down.",
        "A small fin under the stern, the skeg, keeps the boat straight in wind.",
    ]
    private static let turn: Duration = .seconds(5)

    var body: some View {
        let share = max(0, min(1, interface.loaded)) * Double(max(1, Self.pictures.count - 1))
        ZStack {
            Palette.ink
            // Always as tall as the window, as the lens of the live picture is.
            GeometryReader { space in
                ForEach(Array(Self.pictures.enumerated()), id: \.offset) { index, picture in
                    Image(nsImage: picture).resizable().scaledToFill()
                        .frame(width: space.size.width, height: space.size.height).clipped()
                        .opacity(index == 0 ? 1 : max(0, min(1, share - Double(index) + 1)))
                }
            }
            .animation(interface.isStill ? nil : .easeInOut(duration: 1.1), value: interface.loaded)
            LinearGradient(colors: [.clear, Palette.ink.opacity(0.88)], startPoint: .center, endPoint: .bottom)
            words.padding(.horizontal, interface.layout.margin).padding(.bottom, 54 * interface.layout.fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .task {
            while !interface.isStill, (try? await Task.sleep(for: Self.turn)) != nil {
                withAnimation(.easeInOut(duration: 0.6)) { tip = (tip + 1) % Self.tips.count }
            }
        }
    }

    @ViewBuilder private var words: some View {
        if let failure = interface.failure {
            Text(failure).font(Typeface.words(22 * scale, 480)).legible()
        } else {
            VStack(alignment: .leading, spacing: 20 * scale) {
                Text(Self.tips[tip]).font(Typeface.words(25 * scale, 480)).foregroundStyle(Palette.words)
                    .legible().id(tip).transition(.opacity)
                Waterline(share: interface.loaded, isStill: interface.isStill)
                Text(Self.parts.last { $0.from <= interface.loaded }?.words ?? "")
                    .font(Typeface.words(17 * scale, 520)).foregroundStyle(Palette.warm).legible()
                    .contentTransition(.opacity).animation(.easeInOut(duration: 0.4), value: interface.loaded)
            }
        }
    }
}

/// A kayak on its way across: the line behind it is the part that is done. It never stands quite still, so that
/// nobody takes a long part for a stop.
private struct Waterline: View {
    let share: Double
    let isStill: Bool
    @Environment(\.textScale) private var scale
    /// Where the boat is on the line. It follows the share and creeps on while a part takes long.
    @State private var place = 0.0
    @State private var before: Date?

    var body: some View {
        TimelineView(.animation(paused: isStill)) { time in
            Canvas { canvas, size in
                let shown = isStill ? share : place
                let boat = size.width * (0.03 + 0.95 * shown)
                let level = size.height * 0.62
                func ripple(_ x: Double) -> Double {
                    guard !isStill else { return level }
                    let now = time.date.timeIntervalSinceReferenceDate
                    let wake = exp(-max(0, boat - x) / (90 * scale))
                    return level + sin(x / (13 * scale) + now * 3.1) * 2.6 * scale * wake
                }
                var done = Path()
                done.move(to: CGPoint(x: 0, y: ripple(0)))
                for x in stride(from: 3, through: boat, by: 3) { done.addLine(to: CGPoint(x: x, y: ripple(x))) }
                var ahead = Path()
                ahead.move(to: CGPoint(x: boat, y: level))
                ahead.addLine(to: CGPoint(x: size.width, y: level))
                canvas.stroke(ahead, with: .color(Palette.words.opacity(0.24)), lineWidth: 1.5 * scale)
                canvas.stroke(done, with: .color(Palette.warm), lineWidth: 2.4 * scale)
                canvas.translateBy(x: boat, y: level)
                canvas.scaleBy(x: scale, y: scale)
                canvas.fill(Self.hull, with: .color(Palette.chosen))
                canvas.fill(Self.paddler, with: .color(Palette.chosen))
                let swing = isStill ? 0.35 : sin(time.date.timeIntervalSinceReferenceDate * 2.6) * 0.5
                canvas.translateBy(x: -1, y: -12)
                canvas.rotate(by: .radians(swing))
                canvas.stroke(Self.paddle, with: .color(Palette.warm), lineWidth: 1.7)
            }
            .onChange(of: time.date) { _, now in
                let step = min(0.1, now.timeIntervalSince(before ?? now))
                before = now
                // Never beyond what comes next, and never quite there before everything is.
                let creep = min(share + 0.14, share < 1 ? 0.97 : 1)
                place += max(0, share - place) * (1 - exp(-step * 3.5))
                place += max(0, creep - place) * (1 - exp(-step * 0.16))
            }
        }
        .frame(maxWidth: 620 * scale).frame(height: 44 * scale)
        .accessibilityElement().accessibilityLabel("Loading").accessibilityValue("\(Int(share * 100)) percent")
    }

    /// Points round the middle of the boat, bow to the right.
    private static let hull = Path { path in
        path.move(to: CGPoint(x: -30, y: -5))
        path.addQuadCurve(to: CGPoint(x: 32, y: -6), control: CGPoint(x: 0, y: -1))
        path.addQuadCurve(to: CGPoint(x: -30, y: -5), control: CGPoint(x: 2, y: 9))
    }
    private static let paddler = Path { path in
        path.addRoundedRect(
            in: CGRect(x: -6, y: -15, width: 9, height: 13), cornerSize: CGSize(width: 4, height: 4))
        path.addEllipse(in: CGRect(x: -4.5, y: -23, width: 7, height: 7))
    }
    private static let paddle = Path { path in
        path.move(to: CGPoint(x: -17, y: 0))
        path.addLine(to: CGPoint(x: 17, y: 0))
        path.addEllipse(in: CGRect(x: 15, y: -1.6, width: 8, height: 3.2))
        path.addEllipse(in: CGRect(x: -23, y: -1.6, width: 8, height: 3.2))
    }
}
