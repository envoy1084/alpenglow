import SwiftUI
import simd

/// Where the player has been: the lake with every trip on it, and what came together over time.
struct JournalView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale

    var body: some View {
        let progress = interface.progress
        let units = interface.settings.ride.units
        VStack(alignment: .leading, spacing: 22 * scale) {
            if let lake = interface.lakeShape {
                LakeMap(shape: lake, tracks: progress.tracks, marks: interface.marks, been: progress.places)
                    .aspectRatio(
                        CGFloat((lake.high.x - lake.low.x) / (lake.high.y - lake.low.y)), contentMode: .fit)
            }
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3),
                alignment: .leading, spacing: 18 * scale
            ) {
                figure("Paddled", units.distance(progress.distance))
                figure("Trips", "\(progress.trips)")
                figure("Longest trip", units.distance(progress.longest))
                figure("On the water", time(progress.time))
                figure("Rolled up", progress.rolls == 1 ? "Once" : "\(progress.rolls) times")
                figure("Places met", "\(progress.places.count) of \(villages.count)")
            }
            if progress.trips == 0 {
                Text("Every trip draws its line on this map.").font(Typeface.plain(19 * scale))
            } else if !missing.isEmpty {
                Text("Still to find: \(missing.formatted())").font(Typeface.plain(19 * scale))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 6 * scale)
    }

    private var villages: [String] { interface.marks.filter { !$0.isPeak }.map(\.name) }
    private var missing: [String] { villages.filter { !interface.progress.places.contains($0) } }

    private func time(_ seconds: Float) -> String {
        let minutes = Int(seconds / 60)
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1 * scale) {
            Text(value).font(Typeface.plain(28 * scale)).monospacedDigit()
            Text(title).font(Typeface.plain(17 * scale)).foregroundStyle(Palette.shade)
        }
    }
}

struct LakeMap: View {
    let shape: LakeShape
    let tracks: [[SIMD2<Float>]]
    let marks: [Interface.Mark]
    let been: Set<String>
    @Environment(\.textScale) private var scale

    var body: some View {
        Canvas { context, size in
            let unit = Double(size.width) / Double(shape.high.x - shape.low.x)
            func spot(_ place: SIMD2<Float>) -> CGPoint {
                CGPoint(x: Double(place.x - shape.low.x) * unit, y: Double(place.y - shape.low.y) * unit)
            }
            var shore = Path()
            for index in stride(from: 0, to: shape.shore.count - 1, by: 2) {
                shore.move(to: spot(shape.shore[index]))
                shore.addLine(to: spot(shape.shore[index + 1]))
            }
            context.stroke(shore, with: .color(Palette.snow.opacity(0.85)), lineWidth: 1.4 * scale)
            for (index, track) in tracks.enumerated() where track.count > 1 {
                var way = Path()
                way.addLines(track.map(spot))
                let isLast = index == tracks.count - 1
                context.stroke(
                    way, with: .color(Palette.glow.opacity(isLast ? 1 : 0.55)),
                    style: StrokeStyle(lineWidth: (isLast ? 2.6 : 1.6) * scale, lineCap: .round, lineJoin: .round))
            }
            for mark in marks where !mark.isPeak {
                let place = spot(SIMD2(mark.place.x, mark.place.z))
                let isKnown = been.contains(mark.name)
                let dot = CGRect(
                    x: place.x - 3.5 * scale, y: place.y - 3.5 * scale, width: 7 * scale, height: 7 * scale)
                if isKnown {
                    context.fill(Path(ellipseIn: dot), with: .color(Palette.glow))
                } else {
                    context.stroke(Path(ellipseIn: dot), with: .color(Palette.snow), lineWidth: 1.3 * scale)
                }
            }
        }
        .accessibilityLabel("Map of the lake with your trips")
    }
}
