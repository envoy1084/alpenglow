import SwiftUI

/// One row of a page with what changes it.
struct RowView: View {
    let director: Director
    let row: MenuRow
    let lit: Bool
    @Environment(\.textScale) private var scale
    private static let size = 21.0
    private var size: Double { Self.size * scale }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 14 * scale)
            .background {
                RoundedRectangle(cornerRadius: 7 * scale).fill(lit ? Palette.lit : .clear)
            }
            .padding(.horizontal, -14 * scale)
            .contentShape(Rectangle())
            .onTapGesture(perform: tap)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(lit ? [.isButton, .isSelected] : .isButton)
    }

    private func tap() {
        switch row.kind {
        case .action, .go, .place, .key: director.step(.choose)
        case .flag, .choice: director.step(.right)
        case .amount, .swatches, .icons, .hour: break
        }
    }

    @ViewBuilder private var content: some View {
        switch row.kind {
        case .place:
            HStack(spacing: 12 * scale) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.title).font(Typeface.plain(25 * scale, lit ? .medium : .regular))
                        .foregroundStyle(lit ? Palette.glow : Palette.snow)
                    Text(row.note).font(Typeface.plain(17 * scale)).opacity(0.85)
                }
                .lineLimit(1).minimumScaleFactor(0.7).opacity(row.isIdle ? 0.62 : 1)
                Spacer(minLength: 0)
                if row.isChosen { chosen }
            }
        case .go:
            HStack {
                Text(row.title).font(Typeface.plain(23 * scale, .medium))
                Spacer()
                Image(systemName: "arrow.right").font(.system(size: 18 * scale, weight: .medium))
            }
            .foregroundStyle(lit ? Palette.ink : Palette.snow)
            .padding(.horizontal, 18 * scale).padding(.vertical, 9 * scale)
            .background(
                RoundedRectangle(cornerRadius: 7 * scale).fill(lit ? Palette.glow : Palette.snow.opacity(0.14))
            )
            .padding(.horizontal, -14 * scale)
        case .swatches(let paints, let index, let set):
            VStack(alignment: .leading, spacing: 9 * scale) {
                head(paints[index].title)
                Swatches(paints: paints, index: index, lit: lit, set: set)
            }
        case .icons(let icons, let index, let set): Icons(icons: icons, index: index, lit: lit, set: set)
        case .hour(let hour, let day, let set):
            DayArc(hour: hour, dayOfYear: day, lit: lit, set: set)
        default:
            HStack(spacing: 12 * scale) {
                title
                Spacer(minLength: 8 * scale)
                value.opacity(row.isIdle ? 0.45 : 1)
            }
        }
    }

    private var chosen: some View {
        Image(systemName: "checkmark").font(.system(size: 16 * scale, weight: .semibold))
            .foregroundStyle(Palette.glow).accessibilityLabel("Chosen")
    }

    private var title: some View {
        HStack(spacing: 9 * scale) {
            Text(row.title).font(Typeface.plain(size, lit ? .medium : .regular)).lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(lit ? Palette.glow : Palette.snow)
            if row.isChanged {
                Circle().fill(Palette.glow).frame(width: 7 * scale, height: 7 * scale).accessibilityLabel(
                    "Changed")
            }
        }
        .layoutPriority(1)
    }

    private func head(_ value: String) -> some View {
        HStack(spacing: 12 * scale) {
            title
            Spacer(minLength: 0)
            Text(value).font(Typeface.plain(18.5 * scale)).opacity(0.9)
        }
    }

    @ViewBuilder private var value: some View {
        switch row.kind {
        case .action where row.isChosen: chosen
        case .flag(let isOn, _): Switch(isOn: isOn, lit: lit)
        case .choice(let value, let index, let count, let step):
            HStack(spacing: 5 * scale) {
                arrow("chevron.left") { step(-1) }
                VStack(spacing: 3 * scale) {
                    Text(value).font(Typeface.plain(19 * scale)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(lit ? Palette.glow : Palette.snow)
                    if count > 2, count < 9 { Pips(index: index, count: count) }
                }
                .frame(minWidth: 128 * scale)
                arrow("chevron.right") { step(1) }
            }
        case .amount(let value, let label, _, let usual, let set):
            HStack(spacing: 12 * scale) {
                AmountBar(value: value, usual: usual, lit: lit, set: set).frame(width: 168 * scale)
                Text(label).font(Typeface.plain(18.5 * scale)).monospacedDigit().lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 74 * scale, alignment: .trailing)
            }
        case .key(let action, let device):
            HStack(spacing: 6 * scale) {
                ForEach(0..<Bindings.places, id: \.self) { place($0, action, device) }
            }
        default: EmptyView()
        }
    }

    @ViewBuilder private func place(_ index: Int, _ action: Action, _ device: Bindings.Device) -> some View {
        let interface = director.interface
        let slot = Interface.Slot(action: action, device: device, place: index)
        let isHere = lit && interface.place == index
        Group {
            if interface.binding == slot {
                Text("Press").font(Typeface.plain(17 * scale, .medium)).foregroundStyle(Palette.glow)
            } else if let trigger = interface.bindings[action, device][index] {
                GlyphView(glyph: trigger.glyph(interface.pad), size: 14 * scale)
            } else {
                Rectangle().fill(Palette.snow.opacity(0.4)).frame(width: 16 * scale, height: 1.5)
            }
        }
        .frame(width: 104 * scale, height: 33 * scale)
        .overlay {
            RoundedRectangle(cornerRadius: 6 * scale)
                .strokeBorder(isHere ? Palette.glow : .clear, lineWidth: 1.5)
        }
        .contentShape(Rectangle())
        .onHover { if $0 { interface.place = index } }
        .onTapGesture {
            interface.place = index
            interface.binding = slot
        }
    }

    private func arrow(_ name: String, _ run: @escaping () -> Void) -> some View {
        Image(systemName: name).font(.system(size: 13 * scale, weight: .semibold)).opacity(lit ? 1 : 0.5)
            .frame(width: 26 * scale, height: 34 * scale).contentShape(Rectangle()).onTapGesture(perform: run)
    }
}

private struct Switch: View {
    let isOn: Bool
    let lit: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        let ground = lit ? Palette.glow : Palette.snow
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule().fill(isOn ? ground : .clear)
            Capsule().strokeBorder(ground.opacity(isOn ? 1 : 0.6), lineWidth: 1.5)
            Circle().fill(isOn ? Palette.ink : ground).padding(4 * scale)
        }
        .frame(width: 46 * scale, height: 24 * scale)
        .animation(.easeOut(duration: 0.14), value: isOn)
        .accessibilityLabel(isOn ? "On" : "Off")
    }
}

private struct Pips: View {
    let index: Int?
    let count: Int
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 4 * scale) {
            ForEach(0..<count, id: \.self) { at in
                Rectangle().fill(at == index ? Palette.glow : Palette.snow.opacity(0.32))
                    .frame(width: 13 * scale, height: 2.4 * scale)
            }
        }
        .accessibilityHidden(true)
    }
}

struct AmountBar: View {
    let value: Float
    var usual: Float?
    let lit: Bool
    let set: (Float) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            let colour = lit ? Palette.glow : Palette.snow
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.snow.opacity(0.30)).frame(height: 2.4 * scale)
                Capsule().fill(colour).frame(width: max(2, width * Double(value)), height: 2.4 * scale)
                if let usual {
                    Rectangle().fill(Palette.snow.opacity(0.75)).frame(width: 2 * scale, height: 11 * scale)
                        .offset(x: width * Double(usual) - scale)
                }
                Circle().fill(colour).frame(width: 14 * scale, height: 14 * scale)
                    .offset(x: width * Double(value) - 7 * scale)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -8))
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(Float($0.location.x / max(1, width))) })
        }
        .frame(height: 30 * scale)
    }
}

/// The paints as they look on the boat. The first of the clothes and blades is the cloth as it came.
private struct Swatches: View {
    let paints: [Paint]
    let index: Int
    let lit: Bool
    let set: (Int) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 6 * scale) {
            ForEach(paints.indices, id: \.self) { at in
                let shape = RoundedRectangle(cornerRadius: 6 * scale)
                shape.fill(paints[at] == .asMade ? Color.clear : Color(hex: paints[at].hex))
                    .overlay {
                        if paints[at] == .asMade {
                            Image(systemName: "tshirt").font(.system(size: 14 * scale)).opacity(0.9)
                        }
                    }
                    .overlay { shape.strokeBorder(Palette.snow.opacity(0.35), lineWidth: 1) }
                    .padding(at == index ? 0 : 2 * scale)
                    .overlay {
                        if at == index {
                            shape.inset(by: -3.5 * scale).stroke(
                                lit ? Palette.glow : Palette.snow, lineWidth: 2.2 * scale)
                        }
                    }
                    .frame(maxWidth: 38 * scale).frame(height: 30 * scale)
                    .contentShape(Rectangle()).onTapGesture { set(at) }
                    .accessibilityLabel(paints[at].title)
            }
        }
    }
}

private struct Icons: View {
    let icons: [MenuRow.Icon]
    let index: Int
    let lit: Bool
    let set: (Int) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 0) {
            ForEach(icons.indices, id: \.self) { at in
                let isHere = at == index
                VStack(spacing: 7 * scale) {
                    Image(systemName: icons[at].symbol).font(.system(size: 25 * scale, weight: .light))
                        .frame(height: 30 * scale)
                    Text(icons[at].title).font(Typeface.plain(16.5 * scale, isHere ? .medium : .regular))
                        .fixedSize()
                }
                .foregroundStyle(isHere ? Palette.glow : Palette.snow.opacity(0.9))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if isHere { Rectangle().fill(Palette.glow).frame(width: 40 * scale, height: 2.4 * scale) }
                }
                .contentShape(Rectangle()).onTapGesture { set(at) }
            }
        }
        .padding(.vertical, 5 * scale)
    }
}

extension Color {
    /// sRGB, as the paints are written.
    init(hex: UInt32) {
        self.init(
            red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
