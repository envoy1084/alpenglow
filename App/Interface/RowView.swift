import SwiftUI

/// One row of a page: its name, and beside it all that it can be. The lamp shines on the one in focus.
struct RowView: View {
    let director: Director
    let row: MenuRow
    let index: Int
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }
    private var lit: Bool { interface.row == index }
    private var layout: PageLayout { interface.layout }

    var body: some View {
        HStack(spacing: 0) {
            name.frame(width: nameWidth, alignment: .leading)
            value.opacity(row.isIdle ? 0.5 : 1)
            Spacer(minLength: 0)
        }
        .padding(.leading, layout.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background { if lit { LampBand() } }
        .contentShape(Rectangle())
        .onTapGesture { director.press(index) }
        .onHover { if $0 { director.hover(index) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.title).accessibilityValue(row.spoken(interface))
        .accessibilityAction { director.press(index) }
        .accessibilityAdjustableAction { way in
            director.focus(on: index)
            director.step(way == .increment ? .right : .left)
        }
        .accessibilityAddTraits(lit ? [.isButton, .isSelected] : .isButton)
    }

    /// A name without anything beside it may take the whole row.
    private var nameWidth: Double {
        switch row.kind {
        case .action, .go, .drawer, .piece: layout.column + layout.room
        default: layout.column
        }
    }

    @ViewBuilder private var name: some View {
        switch row.kind {
        case .drawer(let isOpen, _):
            word(27, isOpen || lit ? 640 : 470, lit ? Palette.warm : isOpen ? Palette.chosen : Palette.quiet)
        case .piece(let isOn, _):
            HStack(spacing: 11 * scale) {
                Circle().fill(isOn ? Palette.warm : .clear)
                    .overlay { Circle().strokeBorder(isOn ? .clear : Palette.quiet, lineWidth: 1.3) }
                    .frame(width: 8 * scale, height: 8 * scale)
                word(21, lit ? 660 : 500, lit ? Palette.warm : isOn ? Palette.words : Palette.quiet)
            }
            .padding(.leading, 6 * scale)
            .accessibilityValue(isOn ? "On board" : "Ashore")
        case .go: word(30, 640, Palette.warm)
        case .action:
            HStack(spacing: 12 * scale) {
                // A way to another page is lit like a door left open.
                word(
                    22, lit ? 660 : 520,
                    lit ? Palette.chosen : row.isChosen || row.verb == "Open" ? Palette.warm : Palette.words)
                if row.isChosen { mark }
            }
        default:
            HStack(spacing: 10 * scale) {
                word(22, lit ? 660 : 500, lit ? Palette.chosen : Palette.words)
                if row.isChanged { mark }
            }
        }
    }

    private var mark: some View { Circle().fill(Palette.warm).frame(width: 6 * scale, height: 6 * scale) }

    private func word(_ size: Double, _ weight: Double, _ colour: Color) -> some View {
        Text(row.title).font(Typeface.words(size * scale, weight)).foregroundStyle(colour).lineLimit(1)
            .minimumScaleFactor(0.7).opacity(row.isIdle ? 0.6 : 1)
    }

    @ViewBuilder private var value: some View {
        switch row.kind {
        case .choice(let names, let now, _):
            ChoiceView(names: names, now: now, room: layout.room) { director.press(index, choice: $0) }
        case .amount(let value, let label, _, let usual, let set):
            HStack(spacing: 20 * scale) {
                AmountBar(value: value, usual: usual) {
                    interface.point(at: index)
                    set($0)
                }
                .frame(width: min(300 * scale, layout.room - 90 * scale))
                Text(label).font(Typeface.words(19 * scale, 560)).lineLimit(1).fixedSize()
            }
        case .swatches(let paints, let now, _):
            Swatches(paints: paints, now: now, room: layout.room) { director.press(index, choice: $0) }
        case .key(let action, let device):
            HStack(spacing: 10 * scale) {
                ForEach(0..<Bindings.places, id: \.self) { place($0, action, device) }
            }
        case .hour(let hour, let day, let set): DayArc(hour: hour, dayOfYear: day, set: set)
        default: EmptyView()
        }
    }

    @ViewBuilder private func place(_ at: Int, _ action: Action, _ device: Bindings.Device) -> some View {
        let slot = Interface.Slot(action: action, device: device, place: at)
        let isHere = lit && interface.place == at
        Group {
            if interface.binding == slot {
                Text("Press").font(Typeface.words(18 * scale, 640)).foregroundStyle(Palette.warm)
            } else if let trigger = interface.bindings[action, device][at] {
                GlyphView(glyph: trigger.glyph(interface.pad), size: 15 * scale)
            } else {
                Rectangle().fill(Palette.quiet).frame(width: 16 * scale, height: 1.5)
            }
        }
        .frame(width: 116 * scale, height: 36 * scale)
        .overlay(alignment: .bottom) {
            if isHere { Rectangle().fill(Palette.warm).frame(height: 2 * scale) }
        }
        .contentShape(Rectangle())
        .onHover { if $0, interface.binding == nil { interface.place = at } }
        .onTapGesture {
            // The left button itself can be the new key, when it is pressed on the place that waits.
            if interface.binding == slot {
                _ = director.catchTrigger(.mouse(.left))
            } else {
                director.press(index, choice: at)
            }
        }
    }
}

/// Lamplight along the wall.
struct LampBand: View {
    @Environment(\.solidGround) private var solid

    var body: some View {
        let lamp = Color(hex: 0xFFB062)
        LinearGradient(
            stops: [
                .init(color: lamp.opacity(0.05), location: 0),
                .init(color: lamp.opacity(solid ? 0.36 : 0.28), location: 0.14),
                .init(color: lamp.opacity(solid ? 0.24 : 0.15), location: 0.6),
                .init(color: lamp.opacity(0), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
    }
}

/// All choices beside each other. Where they have no room, one at a time between two arrows.
struct ChoiceView: View {
    let names: [String]
    let now: Int?
    let room: Double
    var size = 21.0
    let choose: (Int) -> Void
    @Environment(\.textScale) private var scale
    private static let gap = 24.0

    var body: some View {
        if fits {
            HStack(spacing: 0) {
                ForEach(names.indices, id: \.self) { index in
                    let isChosen = index == now
                    // The bold word holds its place from the start, so nothing moves when it is chosen.
                    Text(names[index]).font(Typeface.words(size * scale, 670)).hidden()
                        .overlay(alignment: .leading) {
                            Text(names[index]).fixedSize()
                                .font(Typeface.words(size * scale, isChosen ? 670 : 480))
                                .foregroundStyle(isChosen ? Palette.chosen : Palette.quiet)
                        }
                        .fixedSize().padding(.trailing, Self.gap * scale).frame(maxHeight: .infinity)
                        .contentShape(Rectangle()).onTapGesture { choose(index) }
                        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
                }
            }
        } else {
            HStack(spacing: 4 * scale) {
                arrow("chevron.left", -1)
                Text(now.map { names[$0] } ?? "Your own").font(Typeface.words(size * scale, 670))
                    .foregroundStyle(Palette.chosen).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: min(room - 90 * scale, widest + 12 * scale))
                arrow("chevron.right", 1)
            }
        }
    }

    private var widths: [Double] { names.map { Typeface.width($0, size * scale, 670) } }
    private var widest: Double { widths.max() ?? 0 }
    private var fits: Bool { widths.reduce(0, +) + Self.gap * scale * Double(names.count - 1) <= room }

    private func arrow(_ name: String, _ by: Int) -> some View {
        Image(systemName: name).font(.system(size: 14 * scale, weight: .semibold)).foregroundStyle(Palette.words)
            .frame(width: 38 * scale).frame(maxHeight: .infinity).contentShape(Rectangle())
            .onTapGesture { choose(((now ?? 0) + by + names.count) % names.count) }
            .accessibilityLabel(by < 0 ? "Before" : "Next").accessibilityAddTraits(.isButton)
    }
}

/// A line with a small lamp on it.
struct AmountBar: View {
    let value: Float
    var usual: Float?
    let set: (Float) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            ZStack(alignment: .leading) {
                Rectangle().fill(Palette.words.opacity(0.36)).frame(height: 2 * scale)
                if let usual {
                    Rectangle().fill(Palette.words.opacity(0.6)).frame(width: 2 * scale, height: 10 * scale)
                        .offset(x: width * Double(usual) - scale)
                }
                LampDot(size: 16 * scale).offset(x: width * Double(value) - 8 * scale)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -8))
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(Float($0.location.x / max(1, width))) })
        }
        .frame(height: 36 * scale)
    }
}

struct LampDot: View {
    let size: Double

    var body: some View {
        Circle().fill(Color(hex: 0xFFD9A6)).frame(width: size, height: size)
            .shadow(color: Color(hex: 0xFFAA5A).opacity(0.6), radius: size * 0.6)
    }
}

/// Chips of painted wood. The first of the clothes and blades is the cloth as it came.
private struct Swatches: View {
    let paints: [Paint]
    let now: Int
    let room: Double
    let choose: (Int) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        let gap = 5 * scale
        let name = 112 * scale
        let chip = min(26 * scale, (room - name) / Double(paints.count) - gap)
        HStack(spacing: gap) {
            ForEach(paints.indices, id: \.self) { at in
                let shape = RoundedRectangle(cornerRadius: 3 * scale)
                shape.fill(paints[at] == .asMade ? Color.clear : Color(hex: paints[at].hex))
                    .overlay { shape.strokeBorder(Palette.words.opacity(0.35), lineWidth: 1) }
                    .overlay {
                        // Left as it came: nothing painted over.
                        if paints[at] == .asMade {
                            Rectangle().fill(Palette.quiet).frame(width: chip * 0.9, height: 1)
                                .rotationEffect(.degrees(-45))
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if at == now {
                            Rectangle().fill(Palette.warm).frame(height: 3 * scale).offset(y: 8 * scale)
                        }
                    }
                    .frame(width: chip, height: 26 * scale)
                    .frame(maxHeight: .infinity).contentShape(Rectangle()).onTapGesture { choose(at) }
                    .accessibilityLabel(paints[at].title)
            }
            Text(paints[now].title).font(Typeface.words(19 * scale, 560)).lineLimit(1).fixedSize()
                .padding(.leading, 9 * scale)
        }
    }
}
