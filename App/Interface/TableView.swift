import EngineCore
import SwiftUI
import simd

/// Where a place of the lake lies in the picture of the carved table.
struct TableSpots {
    let eye: EyeFrame
    let size: CGSize

    /// `above` is in metres over the lake, `lift` in metres over the table.
    func callAsFunction(_ place: SIMD2<Float>, above: Float = 0, lift: Float = 0.004) -> CGPoint {
        let spot = eye.spot(Boathouse.onTable(place, above: above, lift: lift)) ?? [-1, -1]
        return CGPoint(x: Double(spot.x) * size.width, y: Double(spot.y) * size.height)
    }

    /// The edge of a print on the wall by the doors. `half` is its size across and up.
    func outline(_ middle: V3, half: SIMD2<Float>) -> Path {
        let corners = [SIMD2<Float>(-1, 1), [1, 1], [1, -1], [-1, -1]].compactMap { corner in
            eye.spot(Boathouse.world(middle + V3(corner.x * half.x, 0, corner.y * half.y)))
        }
        return Path { path in
            path.addLines(corners.map { CGPoint(x: Double($0.x) * size.width, y: Double($0.y) * size.height) })
            path.closeSubpath()
        }
    }

    /// A way over the water, rounded at its corners as a thread is.
    func thread(_ way: [SIMD2<Float>]) -> Path {
        let points = way.map { self($0) }
        var path = Path()
        guard points.count > 1 else { return path }
        path.move(to: points[0])
        for (now, next) in zip(points.dropFirst(), points.dropFirst(2)) {
            path.addQuadCurve(to: CGPoint(x: (now.x + next.x) / 2, y: (now.y + next.y) / 2), control: now)
        }
        path.addLine(to: points[points.count - 1])
        return path
    }
}

/// What lies on the carved lake. It shows once the camera stands over the table.
struct TableView<Content: View>: View {
    let interface: Interface
    let view: Boathouse.View
    @ViewBuilder let content: (TableSpots) -> Content

    private var isThere: Bool {
        interface.eye.map { distance($0.position, Boathouse.world(view.camera.from)) < 0.15 } ?? false
    }

    var body: some View {
        GeometryReader { space in
            if let eye = interface.eye, isThere {
                content(TableSpots(eye: eye, size: space.size)).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: interface.isStill ? 0 : 0.35), value: isThere)
    }
}

/// Where a trip can begin: a brass pin for each shore, or a thread with the chapters of the guided day.
struct TripTable: View {
    let director: Director
    let kind: Interface.Trip
    @Environment(\.textScale) private var scale
    @State private var over: Int?
    @State private var pinOver: Int?
    private var interface: Interface { director.interface }

    var body: some View {
        TableView(interface: interface, view: .table) { spots in
            switch kind {
            case .free: pins(spots)
            case .guided: day(spots)
            }
        }
    }

    private func pins(_ spots: TableSpots) -> some View {
        let heads = heads(spots)
        return ForEach(Array(Start.all.enumerated()), id: \.offset) { index, start in
            if start.way.isEmpty {
                pin(index, start, heads)
            } else if start == interface.start {
                Thread(path: spots.thread(start.way)).transition(.opacity)
            }
        }
    }

    private func heads(_ spots: TableSpots) -> [CGPoint] {
        Start.all.map { spots($0.place, lift: Boathouse.pin) }
    }

    private func pin(_ index: Int, _ start: Start, _ heads: [CGPoint]) -> some View {
        // Two pins that stand close send their names to either side.
        let isCrowded = zip(heads, Start.all).contains {
            $1.way.isEmpty && $0.x > heads[index].x && $0.x < heads[index].x + 170 * scale
        }
        return PinName(
            name: start.name, isChosen: start == interface.start, isOver: over == index, isLeft: isCrowded
        )
        .onHover { over = $0 ? index : nil }
        .onTapGesture { director.press(0, choice: index) }
        .position(heads[index])
    }

    private func day(_ spots: TableSpots) -> some View {
        let trip = director.world?.trip
        let stops = trip?.chapters ?? []
        let reached = director.progress.chapter ?? 0
        let evening = trip.map { $0.end(of: 0) + 1 } ?? 0
        let heads = heads(spots)
        return ZStack {
            // The pins stand in the wood on this page too.
            ForEach(Array(Start.all.enumerated()), id: \.offset) { index, start in
                if start.way.isEmpty {
                    let isOver = pinOver == index
                    PinName(name: isOver ? start.name : "", isChosen: false, isOver: isOver, isLeft: false)
                        .onHover { pinOver = $0 ? index : nil }
                        .onTapGesture { director.pick(start) }
                        .accessibilityLabel(start.name)
                        .position(heads[index])
                }
            }
            Thread(path: spots.thread(stops.prefix(evening).map(\.at)))
            Thread(path: spots.thread(stops.dropFirst(evening).map(\.at)))
            ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                let isNamed = over.map { $0 == index } ?? (index == interface.chapter)
                Bead(isOpen: index <= reached, isLit: index == interface.chapter || over == index)
                    .overlay(alignment: .top) {
                        if isNamed {
                            VStack(spacing: 0) {
                                Text(stop.title).font(Typeface.words(19 * scale, 560))
                                if index > reached {
                                    Text("Still to come").font(Typeface.words(15 * scale, 480)).opacity(0.8)
                                }
                            }
                            .legible().fixedSize().frame(height: 0, alignment: .bottom)
                            .offset(y: 6 * scale)
                        }
                    }
                    .onHover { over = $0 ? index : nil }
                    .onTapGesture { if index <= reached { director.press(0, choice: index) } }
                    .accessibilityElement(children: .ignore).accessibilityLabel(stop.title)
                    .accessibilityAddTraits(index <= reached ? .isButton : [])
                    .position(spots(stop.at))
            }
        }
    }
}

/// The name beside the head of a pin, and the lamplight on the chosen one.
private struct PinName: View {
    let name: String
    let isChosen: Bool
    let isOver: Bool
    let isLeft: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        ZStack {
            Circle().fill(
                RadialGradient(
                    colors: [Palette.warm.opacity(isChosen ? 0.95 : 0.5), Palette.warm.opacity(0)],
                    center: .center,
                    startRadius: 3 * scale, endRadius: 26 * scale)
            )
            .opacity(isChosen || isOver ? 1 : 0)
        }
        .frame(width: 52 * scale, height: 52 * scale).contentShape(Rectangle())
        .overlay(alignment: isLeft ? .trailing : .leading) {
            Text(name).font(Typeface.words(20 * scale, isChosen ? 660 : 520))
                .foregroundStyle(isChosen || isOver ? Palette.chosen : Palette.words.opacity(0.9))
                .legible().fixedSize().padding(.vertical, 8 * scale).contentShape(Rectangle())
                .offset(x: (isLeft ? -40 : 40) * scale)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}

/// Red wool on the carved water, with the shadow it throws.
struct Thread: View {
    let path: Path
    @Environment(\.textScale) private var scale

    var body: some View {
        ZStack {
            path.offsetBy(dx: 2 * scale, dy: 3 * scale)
                .stroke(.black.opacity(0.4), style: StrokeStyle(lineWidth: 3.4 * scale, lineCap: .round))
                .blur(radius: 1.6 * scale)
            path.stroke(Color(hex: 0x9E2B1E), style: StrokeStyle(lineWidth: 3.4 * scale, lineCap: .round))
            // The twist of the yarn.
            path.stroke(
                Color(hex: 0xE4664C), style: StrokeStyle(lineWidth: 1.5 * scale, dash: [2.2 * scale, 2 * scale]))
        }
        .allowsHitTesting(false)
    }
}

/// A lantern of the guided day. The ones still to come are dark.
struct Bead: View {
    let isOpen: Bool
    let isLit: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: isOpen
                        ? [Color(hex: 0xFFF3DC), Color(hex: 0xE9A54E)]
                        : [Color(hex: 0x6B5A47), Color(hex: 0x2E241B)],
                    center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: 8 * scale)
            )
            .frame(width: 13 * scale, height: 13 * scale)
            .shadow(color: .black.opacity(0.6), radius: 2 * scale, x: 1.5 * scale, y: 2.5 * scale)
            .shadow(color: Palette.warm.opacity(isLit ? 0.95 : 0), radius: 13 * scale)
            .frame(width: 34 * scale, height: 34 * scale).contentShape(Rectangle())
    }
}
