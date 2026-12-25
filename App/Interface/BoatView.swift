import EngineCore
import SwiftUI

/// A thin line from the thing in focus or under the pointer to its name. A click takes it off or puts it on.
struct BoatView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    @State private var over: Gear?
    private var interface: Interface { director.interface }

    var body: some View {
        GeometryReader { space in
            ForEach(Gear.allCases, id: \.self) { piece in
                if let spot = spot(piece, space.size) {
                    Color.clear.frame(width: 58 * scale, height: 58 * scale).contentShape(Circle())
                        .onHover { over = $0 ? piece : nil }
                        .onTapGesture { director.handle(piece) }
                        .position(spot).accessibilityHidden(true)
                }
            }
            if let piece = over ?? MenuBook(director: director).piece, let spot = spot(piece, space.size) {
                Callout(name: piece.title, spot: spot, isOn: interface.outfits.worn.gear.contains(piece))
                    .id(piece).transition(.opacity).allowsHitTesting(false)
            }
        }
    }

    /// Where the piece lies in the picture, if the page leaves it in sight.
    private func spot(_ piece: Gear, _ size: CGSize) -> CGPoint? {
        guard let kayak = director.scene?.kayak, let eye = interface.eye, piece != .deckLines,
            let spot = eye.spot(place(piece, on: kayak))
        else { return nil }
        let place = CGPoint(x: Double(spot.x) * size.width, y: Double(spot.y) * size.height)
        let isClear =
            place.x > interface.layout.width && place.x < size.width * 0.86 && place.y > size.height * 0.16
            && place.y < size.height * 0.9
        return isClear ? place : nil
    }
}

extension BoatView {
    /// On the boat, or on the planks while it stays ashore.
    private func place(_ piece: Gear, on kayak: Kayak) -> V3 {
        let isAshore = !interface.outfits.worn.gear.contains(piece) && director.scene?.boathouse.tied == true
        return isAshore
            ? GearAshore.place(piece)?.middle ?? kayak.point(piece.load.moment / piece.load.mass)
            : kayak.point(piece.load.moment / piece.load.mass)
    }
}

struct Callout: View {
    let name: String
    /// Points of the window.
    let spot: CGPoint
    let isOn: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        let light = Color(hex: 0xFFE2BD)
        let corner = CGPoint(x: spot.x, y: spot.y - 104 * scale)
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: spot)
                path.addLine(to: corner)
                path.addLine(to: CGPoint(x: corner.x + 36 * scale, y: corner.y))
            }
            .stroke(light, lineWidth: 1.4 * scale)
            Circle().fill(isOn ? light : .clear).overlay { Circle().strokeBorder(light, lineWidth: 1.4 * scale) }
                .frame(width: 9 * scale, height: 9 * scale).position(spot)
            Text(name).font(Typeface.words(27 * scale, 620)).foregroundStyle(Palette.chosen).fixedSize()
                .frame(width: 0, height: 0, alignment: .leading)
                .position(x: corner.x + 48 * scale, y: corner.y)
        }
        .shadow(color: Palette.ink.opacity(0.9), radius: 2).shadow(color: Palette.ink.opacity(0.7), radius: 10)
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
    }
}

/// What all of it does to the boat, as one feels it. A mark shows where a press would take it.
struct FeelLines: View {
    let worn: Outfit
    let considered: Outfit?
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            line("light", "heavy", Self.weight)
            line("lively", "steady", Self.calm)
            line("wanders", "holds its line", Self.course)
        }
        .font(Typeface.words(20 * scale, 520)).foregroundStyle(Palette.words.opacity(0.84))
    }

    static func weight(_ outfit: Outfit) -> Double { min(1, max(0, Double(Handling(outfit).carried) / 60)) }

    /// Weight low in the boat holds it up, weight on deck tips it.
    static func calm(_ outfit: Outfit) -> Double {
        let handling = Handling(outfit)
        return min(1, max(0, 0.36 - Double(handling.rise) * 0.16 + Double(handling.carried) * 0.004))
    }

    /// A deep bow keeps the course. A light one and all that stands in the wind let it go.
    static func course(_ outfit: Outfit) -> Double {
        let handling = Handling(outfit)
        let hold = 0.5 + handling.carried * 0.004 - handling.trim * 0.09 - handling.windage * 0.7
        return Double(min(1, max(0, hold)))
    }

    private func line(_ least: String, _ most: String, _ share: (Outfit) -> Double) -> some View {
        let long = 270 * scale
        let now = share(worn)
        let next = considered.map(share)
        return HStack(spacing: 14 * scale) {
            Text(least).frame(width: 74 * scale, alignment: .leading)
            ZStack(alignment: .leading) {
                Rectangle().fill(Palette.words.opacity(0.36)).frame(height: 2 * scale)
                if let next, abs(next - now) > 0.004 {
                    Rectangle().fill(Palette.warm).frame(width: 2 * scale, height: 15 * scale)
                        .offset(x: long * next - scale)
                }
                LampDot(size: 15 * scale).offset(x: long * now - 7.5 * scale)
                    .animation(.easeOut(duration: 0.35), value: now)
            }
            .frame(width: long)
            Text(most)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Between \(least) and \(most): \(Int(now * 100)) of 100")
    }
}
