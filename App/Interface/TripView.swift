import SwiftUI

/// Where to go, at what hour and in what weather, all in one view. The lake behind it follows each choice.
struct TripView: View {
    let director: Director
    let page: Interface.Page
    @Environment(\.textScale) private var scale
    @Environment(\.solidGround) private var solid
    private var interface: Interface { director.interface }

    var body: some View {
        let rows = MenuBook(director: director).rows(page)
        let layout = interface.layout
        let edge = layout.margin
        ZStack(alignment: .topLeading) {
            shade
            if case .trip(let kind) = page { TripTable(director: director, kind: kind) }
            TabRow(director: director, page: page, size: 28)
                .padding(.leading, edge).padding(.top, 44 * layout.fit)
            if rows.count > 5 {
                HStack(alignment: .top, spacing: 0) {
                    place(rows).frame(width: 400 * scale, alignment: .leading)
                    Spacer(minLength: 24 * scale)
                    day(rows).frame(width: 640 * scale, alignment: .leading)
                    Spacer(minLength: 24 * scale)
                    goOut(rows)
                }
                .padding(.leading, edge).padding(.trailing, 84 * layout.fit)
                .padding(.bottom, (PageLayout.foot + 34) * layout.fit + 14 * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
    }

    private var shade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Palette.ink.opacity(0.62), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 150 * scale)
            Spacer(minLength: 0)
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: Palette.ink.opacity(solid ? 0.94 : 0.80), location: 0.36),
                    .init(color: Palette.ink.opacity(solid ? 0.96 : 0.90), location: 1),
                ], startPoint: .top, endPoint: .bottom
            )
            .frame(height: 470 * scale)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func place(_ rows: [MenuRow]) -> some View {
        if case .choice(let names, let now, _) = rows[0].kind {
            VStack(alignment: .leading, spacing: 10 * scale) {
                HStack(spacing: 2 * scale) {
                    arrow("chevron.left", names, now, -1).padding(.leading, -14 * scale)
                    Text(now.map { names[$0] } ?? "").font(Typeface.words(54 * scale, 500))
                        .foregroundStyle(interface.row == 0 ? Palette.chosen : Palette.words).lineLimit(1)
                        .minimumScaleFactor(0.5)
                    arrow("chevron.right", names, now, 1)
                }
                .frame(height: 64 * scale)
                Text(rows[0].note).font(Typeface.words(20 * scale, 480)).lineSpacing(4 * scale)
                    .foregroundStyle(Palette.words.opacity(0.84)).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 380 * scale, alignment: .leading)
            }
            .contentShape(Rectangle()).onHover { if $0 { director.hover(0) } }
            .onTapGesture { director.focus(on: 0) }
        }
    }

    private func arrow(_ name: String, _ names: [String], _ now: Int?, _ by: Int) -> some View {
        Image(systemName: name).font(.system(size: 19 * scale, weight: .medium))
            .foregroundStyle(interface.row == 0 ? Palette.warm : Palette.quiet)
            .frame(width: 38 * scale, height: 56 * scale).contentShape(Rectangle())
            .onTapGesture { director.press(0, choice: ((now ?? 0) + by + names.count) % names.count) }
            .opacity(names.count > 1 ? 1 : 0)
            .accessibilityLabel(by < 0 ? "Place before" : "Next place").accessibilityAddTraits(.isButton)
    }

    private func day(_ rows: [MenuRow]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if case .hour(let hour, let day, let set) = rows[1].kind {
                DayArc(hour: hour, dayOfYear: day, isLit: interface.row == 1) {
                    interface.point(at: 1)
                    set($0)
                }
                .frame(width: 500 * scale, height: 172 * scale)
                .onHover { if $0 { director.hover(1) } }
            }
            ForEach([2, 3], id: \.self) { index in
                if case .choice(let names, let now, _) = rows[index].kind {
                    ChoiceView(names: names, now: now, room: 620 * scale) { director.press(index, choice: $0) }
                        .frame(height: 40 * scale)
                        .modifier(LampLine(isLit: interface.row == index))
                        .contentShape(Rectangle()).onHover { if $0 { director.hover(index) } }
                }
            }
            Text(rows[4].title).font(Typeface.words(19 * scale, interface.row == 4 ? 640 : 500))
                .foregroundStyle(interface.row == 4 ? Palette.warm : Palette.quiet)
                .frame(height: 40 * scale).modifier(LampLine(isLit: interface.row == 4))
                .contentShape(Rectangle()).onHover { if $0 { director.hover(4) } }
                .onTapGesture { director.press(4) }.accessibilityAddTraits(.isButton)
        }
    }

    private func goOut(_ rows: [MenuRow]) -> some View {
        let isLit = interface.row == 5
        return Text(rows[5].title).font(Typeface.words(46 * scale, 620)).fixedSize()
            .foregroundStyle(isLit ? Palette.chosen : Color(hex: 0xFFD3A0))
            .shadow(color: Color(hex: 0xFFAA5A).opacity(isLit ? 0.8 : 0.45), radius: 17 * scale)
            .padding(.vertical, 12 * scale).contentShape(Rectangle())
            .onHover { if $0 { director.hover(5) } }
            .onTapGesture { director.press(5) }.accessibilityAddTraits(.isButton)
            .padding(.top, 34 * scale)
    }
}

/// A short stroke of light before the line in focus.
private struct LampLine: ViewModifier {
    let isLit: Bool
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        content.overlay(alignment: .leading) {
            if isLit {
                Capsule().fill(Palette.warm).frame(width: 3 * scale, height: 22 * scale).offset(x: -16 * scale)
                    .shadow(color: Color(hex: 0xFFAA5A).opacity(0.8), radius: 7 * scale)
            }
        }
    }
}
