import SwiftUI
import simd

/// The last light creeps along the ridge while the world loads. It is the ridge of the first picture, seen from where
/// that picture will be taken, so the mountains then appear behind their own outline.
struct LoadingView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale
    @State private var lit = 0.0

    var body: some View {
        ZStack(alignment: .topLeading) {
            Palette.ink
            if let skyline = interface.skyline {
                let ridge = OpeningCamera.frame(aspect: interface.aspect).ridge(skyline)
                RidgeLine(points: ridge).stroke(Palette.shade.opacity(0.4), lineWidth: 1.2 * scale)
                RidgeLine(points: ridge, to: lit)
                    .stroke(
                        Palette.glow, style: StrokeStyle(lineWidth: 2.6 * scale, lineCap: .round, lineJoin: .round)
                    )
                    .shadow(color: Palette.glow.opacity(0.7), radius: 9)
            }
            NameBlock(fit: interface.layout.fit) {
                Text(interface.failure ?? "Carrying the boat to the water")
            }
        }
        .onAppear {
            // As a picture it has to stand still.
            if interface.isStill { lit = 0.6 } else { withAnimation(.easeOut(duration: 6)) { lit = 0.96 } }
        }
    }
}

struct TitleView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale
    @State private var outline = 1.0

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [.clear, Palette.ink.opacity(0.66)], startPoint: .center, endPoint: .bottom)
                if let skyline = interface.skyline, let eye = interface.eye {
                    if outline > 0 {
                        RidgeLine(points: eye.ridge(skyline))
                            .stroke(
                                Palette.glow,
                                style: StrokeStyle(lineWidth: 2.6 * scale, lineCap: .round, lineJoin: .round)
                            )
                            .shadow(color: Palette.glow.opacity(0.7), radius: 9).opacity(outline)
                    }
                    ForEach(names(eye, skyline, space.size), id: \.name) { one in
                        Callout(name: one.name, spot: one.spot, rise: one.rise)
                            .opacity(one.strength).transition(.opacity)
                    }
                }
                NameBlock(fit: interface.layout.fit) {
                    HStack(spacing: 9 * scale) {
                        if interface.pad != nil {
                            ForEach(interface.symbols(.south), id: \.self) {
                                GlyphView(glyph: $0, size: 15 * scale)
                            }
                            Text("to begin")
                        } else {
                            Text("Press any key")
                        }
                    }
                }
            }
        }
        .onAppear { withAnimation(.easeInOut(duration: 3.4).delay(1.4)) { outline = 0 } }
    }

    private struct Name {
        let name: String
        let spot: CGPoint
        let rise: Double
        let strength: Double
    }

    /// Places and peaks that the picture shows, with room between them.
    private func names(_ eye: EyeFrame, _ skyline: Skyline, _ size: CGSize) -> [Name] {
        var found: [Name] = []
        for mark in interface.marks {
            let way = mark.place - eye.position
            let flat = simd_length(SIMD2(way.x, way.z))
            guard flat > 60, flat < (mark.isPeak ? 16000 : 3200) else { continue }
            if mark.isPeak {
                // A nearer ridge may hide the summit.
                guard way.y / flat > skyline.slope(atan2(way.x, -way.z)) * 0.94 else { continue }
            }
            guard let spot = eye.spot(mark.place), spot.y > 0.16, spot.y < 0.72 else { continue }
            let edge = min(Double(spot.x) - 0.06, 0.88 - Double(spot.x)) / 0.05
            guard edge > 0 else { continue }
            let place = CGPoint(x: Double(spot.x) * size.width, y: Double(spot.y) * size.height)
            guard !found.contains(where: { abs($0.spot.x - place.x) < 120 * scale }) else { continue }
            found.append(
                Name(
                    name: mark.name, spot: place, rise: (mark.isPeak ? 34 : 74) * scale, strength: min(1, edge)))
        }
        return found
    }
}

/// The name of the game with a line under it, in the same place on the first two screens.
private struct NameBlock<Line: View>: View {
    /// The name keeps its size. Only what must be read grows.
    let fit: Double
    @ViewBuilder let line: Line
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * scale) {
            Wordmark(size: 132 * fit)
            line.font(Typeface.plain(20 * scale)).padding(.leading, 7 * scale)
        }
        .frame(maxWidth: 900 * scale, maxHeight: .infinity, alignment: .bottomLeading)
        .padding(.leading, 84 * scale).padding(.bottom, 78 * scale)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
