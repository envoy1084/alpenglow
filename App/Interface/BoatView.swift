import EngineCore
import SwiftUI

/// A thin line from the thing in focus to its name.
struct BoatView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        GeometryReader { space in
            if let piece = MenuBook(director: director).piece, let spot = spot(piece, space.size) {
                Callout(name: piece.title, spot: spot, isOn: interface.outfits.worn.gear.contains(piece))
                    .id(piece).transition(.opacity)
            }
        }
    }

    /// Where the piece lies in the picture, if the page leaves it in sight.
    private func spot(_ piece: Gear, _ size: CGSize) -> CGPoint? {
        guard let kayak = director.scene?.kayak, let eye = interface.eye, piece != .deckLines,
            let spot = eye.spot(kayak.point(piece.load.moment / piece.load.mass))
        else { return nil }
        let place = CGPoint(x: Double(spot.x) * size.width, y: Double(spot.y) * size.height)
        let isClear =
            place.x > interface.layout.width && place.x < size.width * 0.86 && place.y > size.height * 0.16
            && place.y < size.height * 0.9
        return isClear ? place : nil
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
        }
        .font(Typeface.words(20 * scale, 520)).foregroundStyle(Palette.words.opacity(0.84))
    }

    static func weight(_ outfit: Outfit) -> Double { min(1, max(0, Double(Handling(outfit).carried) / 60)) }

    /// Weight low in the boat holds it up, weight on deck tips it.
    static func calm(_ outfit: Outfit) -> Double {
        let handling = Handling(outfit)
        return min(1, max(0, 0.36 - Double(handling.rise) * 0.16 + Double(handling.carried) * 0.004))
    }

    private func line(_ least: String, _ most: String, _ share: (Outfit) -> Double) -> some View {
        let long = 300 * scale
        let now = share(worn)
        let next = considered.map(share)
        return HStack(spacing: 14 * scale) {
            Text(least).frame(width: 56 * scale, alignment: .leading)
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
