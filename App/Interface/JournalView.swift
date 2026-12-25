import SwiftUI
import simd

/// Where the player has been: what came together over time, and the lake with every trip on it.
struct JournalView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale

    var body: some View {
        let layout = interface.layout
        ZStack(alignment: .topLeading) {
            Palette.ink.opacity(0.62)
            SideShade(reach: 0.8)
            GeometryReader { space in
                if let lake = interface.lakeShape {
                    let size = SIMD2<Double>(lake.high - lake.low)
                    let room = CGSize(
                        width: space.size.width * 0.54, height: space.size.height - 260 * layout.fit)
                    let unit = min(room.width / size.x, room.height / size.y)
                    LakeMap(
                        shape: lake, tracks: interface.progress.tracks, marks: interface.marks,
                        been: interface.progress.places
                    )
                    .frame(width: size.x * unit, height: size.y * unit)
                    .position(x: space.size.width * 0.68, y: space.size.height * 0.47)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("Journal").font(Typeface.words(44 * scale, 480)).padding(.bottom, 36 * scale)
                    .accessibilityAddTraits(.isHeader)
                ForEach(lines, id: \.self) { line in
                    Text(line).font(Typeface.words(25 * scale, 480)).padding(.bottom, 13 * scale)
                }
                Text(finds).font(Typeface.words(20 * scale, 480)).lineSpacing(4 * scale)
                    .foregroundStyle(Palette.words.opacity(0.84)).padding(.top, 16 * scale)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 430 * scale, alignment: .leading)
            .padding(.leading, layout.margin).padding(.top, (PageLayout.top - 8) * layout.fit)
        }
    }

    private var lines: [String] {
        let progress = interface.progress
        let units = interface.settings.ride.units
        guard progress.trips > 0 else { return ["Nothing here yet."] }
        var all = [
            "\(units.distance(progress.distance)) on the lake",
            progress.trips == 1
                ? "One trip" : "\(progress.trips) trips, the longest \(units.distance(progress.longest))",
            "\(time(progress.time)) on the water",
        ]
        if progress.rolls > 0 {
            all.append(progress.rolls == 1 ? "Rolled up once" : "Rolled up \(progress.rolls) times")
        }
        return all
    }

    private var finds: String {
        if interface.progress.trips == 0 { return "Every trip draws its line on this map." }
        return missing.isEmpty
            ? "You have been to every place round the lake." : "Still to find: \(missing.formatted())."
    }

    private var missing: [String] {
        interface.marks.filter { !$0.isPeak && !interface.progress.places.contains($0.name) }.map(\.name)
    }

    private func time(_ seconds: Float) -> String {
        let minutes = Int(seconds / 60)
        return minutes < 60 ? "\(minutes) minutes" : "\(minutes / 60) h \(minutes % 60) min"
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
            context.stroke(shore, with: .color(Palette.words.opacity(0.85)), lineWidth: 1.4 * scale)
            for (index, track) in tracks.enumerated() where track.count > 1 {
                var way = Path()
                way.addLines(track.map(spot))
                let isLast = index == tracks.count - 1
                context.stroke(
                    way, with: .color(Palette.warm.opacity(isLast ? 1 : 0.55)),
                    style: StrokeStyle(lineWidth: (isLast ? 2.6 : 1.6) * scale, lineCap: .round, lineJoin: .round))
            }
            for mark in marks where !mark.isPeak {
                let place = spot(SIMD2(mark.place.x, mark.place.z))
                let isKnown = been.contains(mark.name)
                let dot = CGRect(
                    x: place.x - 3.5 * scale, y: place.y - 3.5 * scale, width: 7 * scale, height: 7 * scale)
                if isKnown {
                    context.fill(Path(ellipseIn: dot), with: .color(Palette.warm))
                } else {
                    context.stroke(Path(ellipseIn: dot), with: .color(Palette.words), lineWidth: 1.3 * scale)
                }
            }
        }
        .accessibilityLabel("Map of the lake with your trips")
    }
}
