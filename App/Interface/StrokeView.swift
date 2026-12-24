import SwiftUI
import simd

/// Beside the pages of the strokes: the keys for the one in focus, and the table of all strokes in advanced controls.
struct StrokeView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        let book = MenuBook(director: director)
        let mode = interface.settings.controlMode
        GeometryReader { space in
            let room = space.size.width * (1 - interface.layout.share)
            let isNarrow = room < 490 * scale
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [.clear, Palette.ink.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 400 * scale).frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 20 * scale) {
                    if let lesson = book.lesson {
                        HStack(spacing: 8 * scale) {
                            let keys = interface.hint(lesson.keys(interface.side, mode), "").glyphs
                            ForEach(keys.indices, id: \.self) { index in
                                if index > 0 { Text("and").font(Typeface.plain((isNarrow ? 14 : 18) * scale)) }
                                GlyphView(glyph: keys[index], size: (isNarrow ? 13 : 20) * scale)
                            }
                            if !isNarrow { name(lesson).padding(.leading, 8 * scale) }
                        }
                        .legible()
                        if isNarrow {
                            // With large text the table has no room. The stroke in focus still shows its way.
                            name(lesson).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: room - 50 * scale, alignment: .leading)
                            StrokeFigure(lesson: lesson, side: interface.side, lit: true)
                                .frame(width: 150 * scale, height: 150 * scale)
                        }
                    }
                    if mode == .advanced, !isNarrow {
                        StrokeTable(lesson: book.lesson, side: interface.side) { lesson in
                            if let index = StrokeLesson.all.firstIndex(of: lesson) {
                                director.focus(on: index + 1)
                            }
                        }
                        .frame(width: min(660 * scale, room + 60 * interface.layout.fit - 64 * scale))
                    }
                }
                .padding(.leading, 64 * scale).padding(.bottom, 92 * scale)
            }
        }
    }
}

extension StrokeView {
    private func name(_ lesson: StrokeLesson) -> some View {
        Text("\(lesson.title), \(interface.side == .left ? "left" : "right")").font(Typeface.plain(25 * scale))
            .legible()
    }
}

/// One hand picks the row, the other the column. A small boat seen from above shows where the blade goes.
struct StrokeTable: View {
    let lesson: StrokeLesson?
    let side: Side
    let choose: (StrokeLesson) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        Grid(horizontalSpacing: 5 * scale, verticalSpacing: 5 * scale) {
            GridRow {
                Text("").frame(width: 78 * scale)
                ForEach(StrokeLesson.Place.allCases, id: \.self) { place in
                    Text(place.title).font(Typeface.plain(14.5 * scale)).lineLimit(2).multilineTextAlignment(
                        .center
                    )
                    .lineSpacing(-3 * scale).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(place == lesson?.place ? Palette.glow : Palette.snow)
                    .frame(maxWidth: .infinity)
                }
            }
            ForEach(DirectWish.Row.allCases, id: \.self) { row in
                GridRow {
                    Text(row == .pull ? "Pull" : row == .push ? "Push" : "Sideways")
                        .font(Typeface.plain(17 * scale))
                        .foregroundStyle(row == lesson?.row ? Palette.glow : Palette.snow)
                        .frame(width: 78 * scale, alignment: .leading)
                    ForEach(StrokeLesson.Place.allCases, id: \.self) { place in cell(row, place) }
                }
            }
        }
        .legible()
    }

    @ViewBuilder private func cell(_ row: DirectWish.Row, _ place: StrokeLesson.Place) -> some View {
        let here = StrokeLesson.all.first { $0.row == row && $0.place == place }
        let lit = here != nil && here == lesson
        RoundedRectangle(cornerRadius: 6 * scale)
            .fill(lit ? Palette.glow.opacity(0.24) : Palette.ink.opacity(here == nil ? 0.15 : 0.45))
            .overlay {
                if let here { StrokeFigure(lesson: here, side: side, lit: lit).padding(5 * scale) }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6 * scale)
                    .strokeBorder(
                        lit ? Palette.glow : Palette.snow.opacity(here == nil ? 0.12 : 0.3), lineWidth: 1)
            }
            .frame(height: 62 * scale)
            .contentShape(Rectangle())
            .onTapGesture { if let here { choose(here) } }
            .accessibilityLabel(here?.title ?? "")
    }
}

/// The way of the blade through the water, taken from the stroke itself.
struct StrokeFigure: View {
    let lesson: StrokeLesson
    let side: Side
    let lit: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        Canvas { context, size in
            // The bow is on top. The boat stands a little aside to leave room for the blade.
            let unit = size.height / 3.5
            let middle = CGPoint(x: size.width / 2 - Double(side.sign) * size.width * 0.14, y: size.height / 2)
            func spot(_ right: Double, _ ahead: Double) -> CGPoint {
                CGPoint(x: middle.x + right * unit, y: middle.y - ahead * unit)
            }
            var hull = Path()
            hull.move(to: spot(0, 1.7))
            hull.addQuadCurve(to: spot(0, -1.7), control: spot(0.62, 0))
            hull.addQuadCurve(to: spot(0, 1.7), control: spot(-0.62, 0))
            context.stroke(hull, with: .color(Palette.snow.opacity(0.85)), lineWidth: 1.2 * scale)
            let way = Self.way(lesson.stroke).map { spot(Double($0.x * side.sign), Double($0.y)) }
            guard let last = way.last else { return }
            let colour = lit ? Palette.glow : Palette.snow
            if way.count > 1 {
                var path = Path()
                path.addLines(way)
                context.stroke(
                    path, with: .color(colour),
                    style: StrokeStyle(lineWidth: 2.2 * scale, lineCap: .round, lineJoin: .round))
                let before = way[max(0, way.count - 4)]
                let angle = atan2(last.y - before.y, last.x - before.x)
                var tip = Path()
                for turn in [2.6, -2.6] {
                    tip.move(to: last)
                    tip.addLine(
                        to: CGPoint(
                            x: last.x + cos(angle + turn) * 6 * scale, y: last.y + sin(angle + turn) * 6 * scale))
                }
                context.stroke(
                    tip, with: .color(colour), style: StrokeStyle(lineWidth: 2.2 * scale, lineCap: .round))
            } else {
                context.fill(
                    Path(
                        ellipseIn: CGRect(
                            x: last.x - 4 * scale, y: last.y - 4 * scale, width: 8 * scale, height: 8 * scale)),
                    with: .color(colour))
            }
        }
    }

    /// Metres right and ahead of the cockpit for a stroke on the right. One point is a blade that is held.
    static func way(_ stroke: Paddler.Stroke) -> [SIMD2<Float>] {
        let path: StrokePath? =
            switch stroke {
            case .forward: .touring
            case .reverse, .stop: .reverse
            case .sweep: .sweep
            case .reverseSweep: .reverseSweep
            case .bowSweep: .bowSweep
            case .sternSweep: .sternSweep
            case .reverseBowSweep: .reverseBowSweep
            case .reverseSternSweep: .reverseSternSweep
            case .draw: .draw
            case .bowDraw: .bowDraw
            case .pry: .pry
            default: nil
            }
        if let path {
            return (0...16).map {
                let share = path.wet.lowerBound + (path.wet.upperBound - path.wet.lowerBound) * Float($0) / 16
                let blade = path.pose(share).paddle.blade(.right)
                return SIMD2(blade.x, -blade.z)
            }
        }
        switch stroke {
        case .scullingDraw, .scullingPry, .scullingBrace:
            let out: Float = stroke == .scullingBrace ? 1.15 : 0.72
            return (0...16).map {
                let turn = Float($0) / 16 * 2 * .pi
                return SIMD2(out + 0.13 * sin(2 * turn), 0.62 * cos(turn))
            }
        case .sternRudder: return [SIMD2(0.42, -1.25)]
        case .bowRudder: return [SIMD2(0.5, 0.95)]
        case .hangingDraw: return [SIMD2(0.62, -0.05)]
        case .holdWater: return [SIMD2(0.62, 0.1)]
        case .lowBrace: return [SIMD2(1.05, -0.15)]
        case .highBrace: return [SIMD2(1.1, 0.15)]
        case .lowBraceTurn: return [SIMD2(1.05, -0.55)]
        default: return []
        }
    }
}
