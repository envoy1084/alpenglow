import EngineCore
import SwiftUI

/// The few things shown while paddling. Each comes when it is of use and leaves again. The bow and the middle of the
/// picture stay free: keys to press stand low on the left, speed and blade low on the right.
struct WaterView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale
    @Environment(\.windowScale) private var window

    var body: some View {
        ZStack {
            // Just enough shade at the edges for white on snow and cloud.
            VStack {
                shade(from: .top).frame(height: 170 * window).opacity(interface.compassShown ? 1 : 0)
                Spacer()
                shade(from: .bottom).frame(height: 190 * window)
                    .opacity(interface.readoutsShown || !interface.hints.isEmpty ? 1 : 0)
            }
            CompassView(interface: interface).padding(.top, 26 * window)
                .opacity(interface.compassShown ? 1 : 0)
                .frame(maxHeight: .infinity, alignment: .top)
            corner(.bottomLeading) {
                VStack(alignment: .leading, spacing: 14 * scale) {
                    ForEach(interface.hints) { HintView(hint: $0).transition(.opacity) }
                }
            }
            corner(.bottomTrailing) {
                VStack(alignment: .trailing, spacing: 16 * scale) {
                    // Quiet, and always there: who steers the blade needs to see it.
                    if let blade = interface.readout.blade, !interface.isQuiet {
                        BladeView(blade: blade, stroke: interface.readout.stroke)
                    }
                    ReadoutView(readout: interface.readout, units: interface.settings.ride.units)
                        .opacity(interface.readoutsShown ? 1 : 0)
                }
            }
            if let name = interface.name {
                NameView(name: name).frame(maxHeight: .infinity, alignment: .top).padding(.top, 150 * window)
                    .transition(.opacity)
            }
            if let card = interface.card {
                Text(card).font(Typeface.words(46 * window, 420)).foregroundStyle(Palette.words)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
            }
            if let caption = interface.caption {
                CaptionView(text: caption).frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 44 * window).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.9), value: interface.readoutsShown)
        .animation(.easeInOut(duration: 0.9), value: interface.compassShown)
        .animation(.easeInOut(duration: 1.1), value: interface.name)
        .animation(.easeInOut(duration: 0.8), value: interface.card)
        .animation(.easeOut(duration: 0.18), value: interface.caption)
        .animation(.easeInOut(duration: 0.4), value: interface.hints)
        .allowsHitTesting(false)
    }

    private func corner(_ place: Alignment, @ViewBuilder _ content: () -> some View) -> some View {
        content().padding(.horizontal, 60 * window).padding(.bottom, 46 * window)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place)
    }

    private func shade(from edge: UnitPoint) -> some View {
        LinearGradient(
            colors: [Palette.ink.opacity(0.42), .clear], startPoint: edge, endPoint: edge == .top ? .bottom : .top)
    }
}

/// The real skyline ahead, with the compass points under it. The next lantern glows on the line.
struct CompassView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale
    private static let span: Float = 1.75
    private static let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

    var body: some View {
        let readout = interface.readout
        let width = 430 * scale
        ZStack(alignment: .top) {
            if let skyline = interface.skyline {
                Ridge(skyline: skyline, centre: readout.heading, span: Self.span, rise: 0.5)
                    .stroke(Palette.words.opacity(1), style: StrokeStyle(lineWidth: 1.8 * scale, lineJoin: .round))
                    .frame(width: width, height: 34 * scale)
            }
            ForEach(Self.points.indices, id: \.self) { index in
                let bearing = Float(index) * .pi / 4
                if let x = offset(bearing, readout.heading, width) {
                    Text(Self.points[index])
                        .font(
                            Typeface.words((index % 2 == 0 ? 18 : 15) * scale, index % 2 == 0 ? 700 : 600)
                        )
                        .offset(x: x, y: 40 * scale)
                }
            }
            if let next = readout.next {
                let x = offset(next.x, readout.heading, width, held: true) ?? 0
                let slope = interface.skyline?.slope(next.x) ?? 0
                Circle().fill(Palette.warm).frame(width: 7 * scale, height: 7 * scale)
                    .shadow(color: Palette.warm, radius: 6)
                    .offset(x: x, y: (34 - 34 * Double(min(1, slope / 0.5)) - 3.5) * scale)
            }
        }
        .frame(width: width, height: 60 * scale, alignment: .top)
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                    .init(color: .black, location: 0.8), .init(color: .clear, location: 1),
                ], startPoint: .leading, endPoint: .trailing)
        )
        .legible()
        // A grey sky is nearly as bright as the letters.
        .background(
            EllipticalGradient(
                stops: [
                    .init(color: Palette.ink.opacity(0.40), location: 0),
                    .init(color: Palette.ink.opacity(0.32), location: 0.3),
                    .init(color: Palette.ink.opacity(0.12), location: 0.65), .init(color: .clear, location: 1),
                ], endRadiusFraction: 0.5
            )
            .frame(width: width * 2.2, height: 280 * scale)
        )
        .accessibilityLabel("Heading \(Int(readout.heading * 180 / .pi + 360) % 360) degrees")
    }

    /// Points from the middle. `held` keeps something behind the boat at the edge of the strip.
    private func offset(_ bearing: Float, _ heading: Float, _ width: Double, held: Bool = false) -> Double? {
        let away = angleDelta(bearing - heading) / Self.span
        if abs(away) > 0.5 { return held ? Double(away > 0 ? 0.36 : -0.36) * width : nil }
        return Double(held ? max(-0.36, min(0.36, away)) : away) * width
    }
}

struct ReadoutView: View {
    let readout: Interface.Readout
    let units: Settings.Units
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 7 * scale) {
                Text(String(format: "%.1f", readout.speed * units.speed.scale))
                    .font(Typeface.words(46 * scale, 430)).monospacedDigit()
                Text(units.speed.name).font(Typeface.words(20 * scale))
            }
            HStack(spacing: 16 * scale) {
                Text(units.distance(readout.distance))
                Text(String(format: "%d:%02d", Int(readout.hour), Int(readout.hour * 60) % 60))
                if readout.skegDown { Text("Skeg down") }
            }
            .font(Typeface.words(18 * scale)).monospacedDigit().foregroundStyle(Palette.words.opacity(0.9))
        }
        .legible()
    }
}

extension Settings.Units {
    /// Metres a second in what the player reads, and its name.
    var speed: (scale: Float, name: String) {
        switch self {
        case .metric: (3.6, "km/h")
        case .imperial: (2.23694, "mph")
        case .nautical: (1.94384, "kn")
        }
    }

    func distance(_ metres: Float) -> String {
        switch self {
        case .metric:
            metres < 1000 ? "\(Int(metres / 10) * 10) m" : String(format: "%.2f km", metres / 1000)
        case .imperial:
            metres < 402 ? "\(Int(metres * 3.28084 / 20) * 20) ft" : String(format: "%.2f mi", metres / 1609.34)
        case .nautical: String(format: "%.2f nmi", metres / 1852)
        }
    }
}

struct NameView: View {
    let name: Interface.Name
    @Environment(\.textScale) private var words
    @Environment(\.windowScale) private var window

    var body: some View {
        // Large as it is, it grows less than the small print.
        let scale = min(words, window * 1.35)
        VStack(spacing: 2 * scale) {
            Text(name.title).font(Typeface.words(78 * scale, 380)).tracking(-1.2 * scale)
            Text(name.note).font(Typeface.words(max(20 * scale, 17 * words))).foregroundStyle(
                Palette.words.opacity(0.9))
        }
        .legible()
    }
}

struct HintView: View {
    let hint: Interface.Hint
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 7 * scale) {
            ForEach(hint.glyphs, id: \.self) { GlyphView(glyph: $0, size: 17 * scale) }
            Text(hint.label).font(Typeface.words(22 * scale, 540)).padding(.leading, 4 * scale)
        }
        .legible()
    }
}
