import EngineCore
import SwiftUI

/// What stands beside the pages of the boat: names on the gear, and what the outfit does to the boat.
struct BoatView: View {
    let director: Director
    let page: OutfitPage
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        let book = MenuBook(director: director)
        GeometryReader { space in
            let room = space.size.width * (1 - interface.layout.share)
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [.clear, Palette.ink.opacity(page == .clothes || page == .colours ? 0.5 : 0.86)],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: (page == .clothes || page == .colours ? 180 : 430) * scale)
                .frame(maxHeight: .infinity, alignment: .bottom)
                if page == .gear, let eye = interface.eye {
                    ForEach(names(eye, space.size, room, in: book.piece), id: \.piece) { one in
                        Callout(
                            name: one.piece.title, spot: one.spot, rise: one.rise, lit: one.piece == book.piece)
                    }
                }
                if Interface.Page.boat(page).hasFigures {
                    OutfitFigures(
                        worn: interface.outfits.worn, considered: book.considered, book: book, page: page,
                        room: room + 60 * interface.layout.fit - 64 * scale
                    )
                    .padding(.leading, 64 * scale).padding(.bottom, 92 * scale)
                    .frame(maxWidth: room + 60 * scale, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
        }
    }

    private struct Name {
        let piece: Gear
        let spot: CGPoint
        let rise: Double
    }

    /// The piece in focus always has its name. The others get theirs where there is room.
    private func names(_ eye: EyeFrame, _ size: CGSize, _ room: Double, in focus: Gear?) -> [Name] {
        guard let kayak = director.scene?.kayak else { return [] }
        let worn = interface.outfits.worn.gear
        var found: [Name] = []
        for piece in [focus].compactMap({ $0 }) + Gear.allCases.filter({ $0 != focus && worn.contains($0) }) {
            guard piece != .deckLines || piece == focus else { continue }
            guard let spot = eye.spot(kayak.point(piece.load.moment / piece.load.mass)) else { continue }
            let place = CGPoint(x: Double(spot.x) * size.width, y: Double(spot.y) * size.height)
            guard place.x > 30 * scale, place.x < room - 20 * scale, place.y > 190 * scale,
                place.y < size.height - 260 * scale
            else { continue }
            // The names are slanted, so what counts is the gap between their lines.
            let isClose = found.contains {
                let (across, down) = (Double($0.spot.x - place.x), Double($0.spot.y - place.y))
                return abs(across * sin(Callout.slant) + down * cos(Callout.slant)) < 38 * scale
                    || abs(across) < 20 * scale
            }
            guard !isClose else { continue }
            found.append(Name(piece: piece, spot: place, rise: 96 * scale))
        }
        return found
    }
}

/// Figures of the outfit. The one a press would give stands beside the one in use.
struct OutfitFigures: View {
    let worn: Outfit
    let considered: Outfit?
    let book: MenuBook
    let page: OutfitPage
    /// Points that the picture leaves beside the page.
    let room: Double
    /// With large text only the first two figures have room.
    private var isNarrow: Bool { room < 440 * scale }
    @Environment(\.textScale) private var scale

    var body: some View {
        let now = Handling(worn)
        let next = considered.map(Handling.init) ?? now
        VStack(alignment: .leading, spacing: 16 * scale) {
            if page != .paddle, !isNarrow {
                BoatProfile(outfit: worn, handling: now).frame(width: 330 * scale, height: 74 * scale)
            }
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.fixed(min(212 * scale, room)), spacing: 24 * scale, alignment: .leading),
                    count: isNarrow ? 1 : 2), alignment: .leading, spacing: 13 * scale
            ) {
                figure("On board", \.carried, now, next, in: 0...75) { book.kilograms($0) }
                figure("Cruising speed", \.speed, now, next, in: 1.2...2.0) {
                    let speed = book.director.settings.ride.units.speed
                    return String(format: "%.1f %@", $0 * speed.scale, speed.name)
                }
                if page == .load, !isNarrow {
                    figure("Bow and stern", \.trim, now, next, in: -1.5...1.5) {
                        abs($0) < 0.05
                            ? "Level" : String(format: "%.1f° by the %@", abs($0), $0 > 0 ? "stern" : "bow")
                    }
                }
                if !isNarrow {
                    figure("Height of the weight", \.rise, now, next, in: -4...4) {
                        abs($0) < 0.05
                            ? "Usual" : String(format: "%.1f cm %@", abs($0), $0 > 0 ? "higher" : "lower")
                    }
                }
                if page != .load, !isNarrow {
                    figure("Side wind on it", \.windage, now, next, in: 0...0.35) {
                        String(format: "%.2f m²", $0)
                    }
                }
            }
        }
        .legible()
    }

    private func figure(
        _ title: String, _ path: KeyPath<Handling, Float>, _ now: Handling, _ next: Handling,
        in range: ClosedRange<Float>, _ label: (Float) -> String
    ) -> some View {
        func share(_ value: Float) -> Double {
            Double(min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound))))
        }
        let (a, b) = (now[keyPath: path], next[keyPath: path])
        let differs = label(a) != label(b)
        return VStack(alignment: .leading, spacing: 5 * scale) {
            Text(title).font(Typeface.plain(16.5 * scale)).opacity(0.9)
            HStack(spacing: 7 * scale) {
                Text(label(a))
                if differs {
                    Image(systemName: "arrow.right").font(.system(size: 12 * scale, weight: .semibold))
                    Text(label(b)).foregroundStyle(Palette.glow)
                }
            }
            .font(Typeface.plain(19 * scale, .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.snow.opacity(0.3))
                    Capsule().fill(Palette.snow).frame(width: max(3, space.size.width * share(a)))
                }
                .overlay(alignment: .leading) {
                    if differs {
                        Rectangle().fill(Palette.glow).frame(width: 3 * scale, height: 13 * scale)
                            .offset(x: space.size.width * share(b) - scale)
                    }
                }
            }
            .frame(height: 3.4 * scale)
        }
    }
}

/// The boat from its right side, as deep and as level as it lies, with its load where it is.
struct BoatProfile: View {
    let outfit: Outfit
    let handling: Handling
    @Environment(\.textScale) private var scale

    var body: some View {
        Canvas { context, size in
            // Metres to points. The bow is on the right.
            let unit = size.width / 4.5
            let water = size.height * 0.62
            func spot(_ along: Double, _ up: Double) -> CGPoint {
                CGPoint(x: size.width / 2 + along * unit, y: water - up * unit)
            }
            var boat = context
            boat.translateBy(x: size.width / 2, y: water + Double(handling.sinkage) * 0.01 * unit)
            // Drawn three times as strong, since a degree is hard to see.
            boat.rotate(by: .degrees(-Double(handling.trim) * 3))
            boat.translateBy(x: -size.width / 2, y: -water)
            var hull = Path()
            hull.move(to: spot(-2.12, 0.27))
            hull.addCurve(to: spot(0.35, 0.23), control1: spot(-1.4, 0.15), control2: spot(-0.5, 0.16))
            hull.addCurve(to: spot(2.18, 0.37), control1: spot(0.9, 0.30), control2: spot(1.7, 0.27))
            hull.addCurve(to: spot(1.35, -0.09), control1: spot(2.05, 0.12), control2: spot(1.85, -0.03))
            hull.addLine(to: spot(-1.45, -0.09))
            hull.addCurve(to: spot(-2.12, 0.27), control1: spot(-1.9, -0.05), control2: spot(-2.1, 0.1))
            boat.fill(hull, with: .color(Color(hex: outfit.hull.hex).opacity(0.9)))
            var deck = boat
            deck.clip(to: hull)
            deck.fill(
                Path(CGRect(x: 0, y: 0, width: size.width, height: water - 0.13 * unit)),
                with: .color(Color(hex: outfit.deck.hex)))
            boat.stroke(hull, with: .color(Palette.snow), lineWidth: 1.3 * scale)
            for piece in outfit.gear where ![.deckLines, .towLine].contains(piece) {
                let place = piece.load.moment / piece.load.mass
                let long = piece == .sparePaddle ? 0.8 : piece == .fishingRod ? 0.5 : 0.24
                let box = CGRect(
                    x: size.width / 2 - Double(place.z) * unit - long / 2 * unit,
                    y: water - Double(place.y) * unit - 3,
                    width: long * unit, height: 0.09 * unit)
                boat.fill(Path(roundedRect: box, cornerRadius: 2), with: .color(Palette.snow))
            }
            for (at, load, most) in [(1.25, outfit.front, 25), (-0.70, outfit.day, 8), (-1.25, outfit.rear, 30)]
                as [(Double, Float, Float)]
            where load > 0 {
                let wide = 0.62 * Double(load / most).squareRoot()
                let box = CGRect(
                    x: size.width / 2 + (at - wide / 2) * unit, y: water - 0.10 * unit, width: wide * unit,
                    height: 0.13 * unit)
                boat.fill(Path(roundedRect: box, cornerRadius: 2), with: .color(Palette.glow))
            }
            var line = Path()
            line.move(to: CGPoint(x: 0, y: water))
            line.addLine(to: CGPoint(x: size.width, y: water))
            context.stroke(
                line, with: .color(Color(red: 0.62, green: 0.84, blue: 0.93)),
                style: StrokeStyle(lineWidth: 1.6 * scale, dash: [6, 5]))
        }
        .accessibilityLabel(
            String(format: "The boat lies %.1f centimetres deeper than usual", handling.sinkage))
    }
}
