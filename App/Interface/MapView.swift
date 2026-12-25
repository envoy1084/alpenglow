import EngineCore
import SwiftUI
import simd

/// The carved lake with the way of this trip. It opens on the water.
struct MapView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TableView(interface: interface, view: .map) { spots in
                ZStack {
                    if let journey = director.journey { way(journey, spots) }
                    names(spots)
                }
            }
            LinearGradient(colors: [Palette.ink.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 170 * scale).allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 2 * scale) {
                Text(title).font(Typeface.words(44 * scale, 480)).accessibilityAddTraits(.isHeader)
                Text(note).font(Typeface.words(20 * scale, 480)).foregroundStyle(Palette.words.opacity(0.84))
            }
            .padding(.leading, interface.layout.margin).padding(.top, 38 * interface.layout.fit)
        }
    }

    private var title: String {
        let boat = interface.readout.place
        let near = interface.marks.filter { !$0.isPeak }.min { away($0, boat) < away($1, boat) }
        return near.map { away($0, boat) < 1200 ? "Off \($0.name)" : "Far out on the lake" } ?? ""
    }

    private var note: String {
        let units = interface.settings.ride.units
        if let goal = interface.goal, goal.way.count > 1 {
            let far = units.distance(TripWay(goal.way).total)
            let key = director.bindings.triggers(.map, .hands).first?.label
            return "\(far) to \(goal.name)." + (key.map { " Hold \($0) on the water to see the way." } ?? "")
        }
        return "\(units.distance(interface.readout.distance)) so far. \(MenuBook.clock(interface.readout.hour))"
    }

    private func away(_ mark: Interface.Mark, _ boat: SIMD2<Float>) -> Float {
        simd_distance(SIMD2(mark.place.x, mark.place.z), boat)
    }

    private func way(_ journey: Journey, _ spots: TableSpots) -> some View {
        let boat = interface.readout.place
        return ZStack {
            Thread(path: spots.thread(journey.track + [boat]))
            if let goal = interface.goal { Course(path: spots.thread(goal.way)) }
            if let next = journey.guide?.next { Bead(isOpen: true, isLit: true).position(spots(next.at)) }
            BoatMark().rotationEffect(bow(boat, spots)).position(spots(boat))
        }
    }

    /// Which way the bow points on the table.
    private func bow(_ boat: SIMD2<Float>, _ spots: TableSpots) -> Angle {
        let heading = interface.readout.heading
        let from = spots(boat)
        let to = spots(boat + SIMD2(sin(heading), -cos(heading)) * 200)
        return .radians(atan2(to.x - from.x, from.y - to.y))
    }

    private func names(_ spots: TableSpots) -> some View {
        ForEach(shown(spots), id: \.mark.name) { name in
            let isGoal = name.mark.name == interface.goal?.name
            let goal = director.rows.isEmpty ? nil : director.goals.firstIndex { $0.name == name.mark.name }
            Circle().fill(isGoal ? Palette.warm : Palette.words)
                .frame(width: (isGoal ? 9 : 5) * scale, height: (isGoal ? 9 : 5) * scale)
                .shadow(color: .black.opacity(0.7), radius: 1.5 * scale, y: scale)
                .shadow(color: Palette.warm.opacity(isGoal ? 0.95 : 0), radius: 10 * scale)
                .frame(width: 34 * scale, height: 34 * scale)
                .overlay(alignment: .bottom) {
                    Text(name.mark.name).font(Typeface.words(size(name.mark), 580))
                        .foregroundStyle(Palette.chosen).legible().fixedSize()
                        .padding(.vertical, 4 * scale).contentShape(Rectangle()).offset(y: -18 * scale)
                }
                .contentShape(Rectangle())
                .onTapGesture { if let goal { director.pick(goal) } }
                .allowsHitTesting(goal != nil)
                .accessibilityAddTraits(goal == nil ? [] : isGoal ? [.isButton, .isSelected] : .isButton)
                .position(name.spot)
        }
    }

    private func size(_ mark: Interface.Mark) -> Double { (mark.isPeak ? 16 : 19) * scale }

    /// The places on the table, but no name over another one.
    private func shown(_ spots: TableSpots) -> [(mark: Interface.Mark, spot: CGPoint)] {
        var taken: [CGRect] = []
        return interface.marks.compactMap { mark in
            let place = SIMD2(mark.place.x, mark.place.z)
            guard Boathouse.isOnTable(place) else { return nil }
            let spot = spots(place, above: mark.isPeak ? mark.place.y : 0)
            let wide = Typeface.width(mark.name, size(mark), 580) + 14 * scale
            let room = CGRect(x: spot.x - wide / 2, y: spot.y - 32 * scale, width: wide, height: 36 * scale)
            guard !taken.contains(where: room.intersects) else { return nil }
            taken.append(room)
            return (mark, spot)
        }
    }
}

/// The way that lies ahead, drawn on the water in chalk.
private struct Course: View {
    let path: Path
    @Environment(\.textScale) private var scale

    var body: some View {
        path.stroke(
            Palette.chosen.opacity(0.85),
            style: StrokeStyle(lineWidth: 2.2 * scale, lineCap: .round, dash: [1 * scale, 7 * scale])
        )
        .shadow(color: .black.opacity(0.6), radius: 1.5 * scale, y: scale)
        .allowsHitTesting(false)
    }
}

/// The boat from above, bow up.
private struct BoatMark: View {
    @Environment(\.textScale) private var scale

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 5, y: 0))
            path.addQuadCurve(to: CGPoint(x: 5, y: 30), control: CGPoint(x: 12, y: 16))
            path.addQuadCurve(to: CGPoint(x: 5, y: 0), control: CGPoint(x: -2, y: 16))
        }
        .fill(Palette.chosen)
        .frame(width: 10, height: 30).scaleEffect(scale)
        .shadow(color: .black.opacity(0.7), radius: 2 * scale, x: 1.5 * scale, y: 2.5 * scale)
        .shadow(color: Palette.warm.opacity(0.9), radius: 10 * scale)
    }
}
