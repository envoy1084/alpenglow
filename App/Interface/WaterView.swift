import EngineCore
import SwiftUI

/// The few things shown while paddling. They come when something changes and leave again.
struct WaterView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale

    var body: some View { GeometryReader { screen(width: $0.size.width) } }

    private func screen(width: Double) -> some View {
        ZStack {
            // Just enough shade at the edges for white on snow and cloud.
            VStack {
                shade(from: .top).frame(height: 170 * scale)
                Spacer()
                shade(from: .bottom).frame(height: 190 * scale)
            }
            .opacity(interface.readoutsShown ? 1 : 0)
            VStack {
                CompassView(interface: interface).padding(.top, 26 * scale)
                    .opacity(interface.readoutsShown ? 1 : 0)
                Spacer()
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 14 * scale) {
                        // Quiet, and always there: who steers the blade needs to see it.
                        if let blade = interface.readout.blade {
                            BladeView(blade: blade, stroke: interface.readout.stroke)
                        }
                        ReadoutView(readout: interface.readout, units: interface.settings.ride.units)
                            .opacity(interface.readoutsShown ? 1 : 0)
                    }
                    Spacer()
                }
                .padding(.horizontal, 44 * scale).padding(.bottom, 34 * scale)
            }
            VStack {
                if let name = interface.name { NameView(name: name).transition(.opacity) }
                Spacer()
            }
            .padding(.top, 150 * scale)
            VStack(spacing: 20 * scale) {
                Spacer()
                if let caption = interface.caption {
                    // The readouts stand beside it.
                    CaptionView(text: caption, room: width - 400 * scale).transition(.opacity)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 30 * scale) { hints(interface.hints) }.padding(.horizontal, 210 * scale)
                    VStack(spacing: 10 * scale) {
                        let half = (interface.hints.count + 1) / 2
                        HStack(spacing: 26 * scale) { hints(Array(interface.hints.prefix(half))) }
                        HStack(spacing: 26 * scale) { hints(Array(interface.hints.dropFirst(half))) }
                    }
                    // Beside the readouts instead of over them.
                    .padding(.leading, 230 * scale)
                }
                .frame(maxWidth: width - 40 * scale)
            }
            .padding(.bottom, 46 * scale)
        }
        .animation(.easeInOut(duration: 0.9), value: interface.readoutsShown)
        .animation(.easeInOut(duration: 1.1), value: interface.name)
        .animation(.easeInOut(duration: 0.5), value: interface.caption)
        .animation(.easeInOut(duration: 0.4), value: interface.hints)
    }

    private func hints(_ all: [Interface.Hint]) -> some View {
        ForEach(all) { HintView(hint: $0).fixedSize().transition(.opacity) }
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
                Ridge(skyline: skyline, centre: readout.heading, span: Self.span, rise: 0.75)
                    .stroke(Palette.snow.opacity(1), style: StrokeStyle(lineWidth: 1.8 * scale, lineJoin: .round))
                    .frame(width: width, height: 34 * scale)
            }
            ForEach(Self.points.indices, id: \.self) { index in
                let bearing = Float(index) * .pi / 4
                if let x = offset(bearing, readout.heading, width) {
                    Text(Self.points[index])
                        .font(
                            Typeface.plain((index % 2 == 0 ? 15 : 12) * scale, index % 2 == 0 ? .medium : .regular)
                        )
                        .offset(x: x, y: 40 * scale)
                }
            }
            if let next = readout.next {
                let x = offset(next.x, readout.heading, width, held: true) ?? 0
                let slope = interface.skyline?.slope(next.x) ?? 0
                Circle().fill(Palette.glow).frame(width: 7 * scale, height: 7 * scale)
                    .shadow(color: Palette.glow, radius: 6)
                    .offset(x: x, y: (34 - 34 * Double(min(1, slope / 0.75)) - 3.5) * scale)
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
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 7 * scale) {
                Text(String(format: "%.1f", readout.speed * units.speed.scale))
                    .font(Typeface.plain(46 * scale, .light)).monospacedDigit()
                Text(units.speed.name).font(Typeface.plain(17 * scale))
            }
            HStack(spacing: 16 * scale) {
                Text(units.distance(readout.distance))
                Text(String(format: "%d:%02d", Int(readout.hour), Int(readout.hour * 60) % 60))
                if readout.skegDown { Text("Skeg down") }
            }
            .font(Typeface.plain(16 * scale)).monospacedDigit().foregroundStyle(Palette.snow.opacity(0.9))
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
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(spacing: 4 * scale) {
            Text(name.title).font(Typeface.plain(60 * scale, .light)).tracking(-1.1 * scale)
            Text(name.note).font(Typeface.plain(18 * scale)).foregroundStyle(Palette.snow.opacity(0.9))
        }
        .legible()
    }
}

struct CaptionView: View {
    let text: String
    let room: Double
    @Environment(\.textScale) private var scale
    @Environment(\.captionScale) private var captionScale
    @Environment(\.captionGround) private var ground

    var body: some View {
        Text(text).font(Typeface.spoken(27 * scale * captionScale)).lineSpacing(4 * scale)
            .multilineTextAlignment(.center)
            .frame(maxWidth: min(780 * scale * captionScale, room - 80 * scale))
            .fixedSize(horizontal: false, vertical: true)
            .legible()
            // The ground below is the caption's own.
            .environment(\.captionGround, .soft)
            .padding(.horizontal, 40 * scale).padding(.vertical, 22 * scale)
            .background {
                if ground == .solid {
                    RoundedRectangle(cornerRadius: 6 * scale).fill(Palette.ink.opacity(0.88))
                } else {
                    softGround
                }
            }
    }

    /// A pool of shade, so white words hold over bright water.
    private var softGround: some View {
        EllipticalGradient(
            stops: [
                .init(color: Palette.ink.opacity(0.34), location: 0),
                .init(color: Palette.ink.opacity(0.24), location: 0.4),
                .init(color: Palette.ink.opacity(0.07), location: 0.75), .init(color: .clear, location: 1),
            ], center: .center
        )
        .padding(.vertical, -34 * scale)
    }
}

struct HintView: View {
    let hint: Interface.Hint
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 7 * scale) {
            ForEach(hint.glyphs, id: \.self) { GlyphView(glyph: $0, size: 15 * scale) }
            Text(hint.label).font(Typeface.plain(18 * scale)).padding(.leading, 4 * scale)
        }
        .legible()
    }
}

private struct CaptionGroundKey: EnvironmentKey { static let defaultValue = Settings.Reading.Backing.soft }

private struct CaptionScaleKey: EnvironmentKey { static let defaultValue = 1.0 }

extension EnvironmentValues {
    /// Caption size apart from the rest of the text.
    var captionScale: Double {
        get { self[CaptionScaleKey.self] }
        set { self[CaptionScaleKey.self] = newValue }
    }

    var captionGround: Settings.Reading.Backing {
        get { self[CaptionGroundKey.self] }
        set { self[CaptionGroundKey.self] = newValue }
    }
}
