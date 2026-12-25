import SwiftUI

/// The first page: a few words on the dark side of the room. The lamp stands over what is chosen.
struct MainMenuView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        let fit = interface.layout.fit
        VStack(alignment: .leading, spacing: 0) {
            Wordmark(size: 96 * fit).padding(.leading, -4 * fit).padding(.bottom, 44 * fit)
            WordList(director: director, rows: MenuBook(director: director).rows(.main))
        }
        .padding(.leading, interface.layout.margin).padding(.top, 78 * fit)
        .padding(.bottom, (PageLayout.foot + 3) * fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { SideShade(reach: 0.46 * max(1, scale / fit)) }
    }
}

/// The trip stands still and stays in sight. Everything else is one step away.
struct PauseView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        let fit = interface.layout.fit
        VStack(alignment: .leading, spacing: 0) {
            Text("Paused").font(Typeface.words(58 * fit, 460)).accessibilityAddTraits(.isHeader)
            Text(trip).font(Typeface.words(20 * scale, 480)).foregroundStyle(Palette.quiet)
                .padding(.top, 4 * scale).padding(.bottom, 36 * fit)
            WordList(director: director, rows: MenuBook(director: director).rows(.pause))
        }
        .padding(.leading, interface.layout.margin).padding(.top, 84 * fit)
        .padding(.bottom, (PageLayout.foot + 3) * fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { SideShade(reach: 0.5 * max(1, scale / fit)) }
    }

    private var trip: String {
        let readout = interface.readout
        return
            "\(interface.settings.ride.units.distance(readout.distance)) on this trip, \(MenuBook.clock(readout.hour))"
    }
}

/// Dark enough on the left for words, and gone before the middle of the picture.
struct SideShade: View {
    /// Share of the picture's width.
    let reach: Double
    @Environment(\.solidGround) private var solid

    var body: some View {
        LinearGradient(
            // Falls off as light does. A straight ramp shows where it ends.
            stops: (0...10).map {
                let share = Double($0) / 10
                let fall = (1 + cos(share * .pi)) / 2
                return .init(
                    color: Palette.ink.opacity((solid ? 0.95 : 0.84) * fall),
                    location: share * min(1, reach * 1.15))
            }, startPoint: .leading, endPoint: .trailing
        )
        .allowsHitTesting(false)
    }
}

/// Large words under each other. The chosen one stands out and says what it is for. Rows that stand apart lie small at
/// the foot of the page.
struct WordList: View {
    let director: Director
    let rows: [MenuRow]
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        ViewThatFits(in: .vertical) {
            list(row: 80)
            list(row: 66)
        }
        .animation(isCalm ? nil : .easeOut(duration: 0.16), value: interface.row)
    }

    private func list(row height: Double) -> some View {
        let foot = rows.firstIndex(where: \.apart) ?? rows.count
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<foot, id: \.self) { index in line(index, height) }
            Spacer(minLength: 12 * scale)
            HStack(spacing: 34 * scale) { ForEach(foot..<rows.count, id: \.self) { index in small(index) } }
        }
    }

    private var isCalm: Bool { interface.settings.reading.reduceMotion || interface.isStill }

    /// Every word has room for its note, so nothing moves under a pointer that goes down the list.
    private func line(_ index: Int, _ height: Double) -> some View {
        let isLit = interface.row == index
        return VStack(alignment: .leading, spacing: 0) {
            Text(rows[index].title).font(Typeface.words(42 * scale, isLit ? 610 : 440)).fixedSize()
                .foregroundStyle(isLit ? Palette.chosen : Palette.words.opacity(0.64))
                .shadow(color: isLit ? Color(hex: 0xFFAA5A).opacity(0.45) : .clear, radius: 17 * scale)
                .scaleEffect(isLit ? 1 : 0.77, anchor: .leading)
                .frame(height: 49 * scale)
            if isLit, !rows[index].note.isEmpty {
                Text(rows[index].note).font(Typeface.words(20 * scale, 490))
                    .foregroundStyle(Palette.words.opacity(0.84)).lineLimit(1).fixedSize()
                    .frame(height: 22 * scale, alignment: .top).transition(.opacity)
            }
        }
        .frame(width: 470 * scale, height: height * scale, alignment: .topLeading)
        .contentShape(Rectangle())
        .onHover { if $0 { director.hover(index) } }
        .onTapGesture { director.press(index) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isLit ? [.isButton, .isSelected] : .isButton)
    }

    private func small(_ index: Int) -> some View {
        let isLit = interface.row == index
        return Text(rows[index].title).font(Typeface.words(24 * scale, 640)).hidden()
            .overlay(alignment: .leading) {
                Text(rows[index].title).fixedSize().font(Typeface.words(24 * scale, isLit ? 640 : 460))
                    .foregroundStyle(isLit ? Palette.chosen : Palette.words.opacity(0.64))
            }
            .fixedSize().frame(height: 42 * scale)
            .contentShape(Rectangle())
            .onHover { if $0 { director.hover(index) } }
            .onTapGesture { director.press(index) }
            .accessibilityAddTraits(isLit ? [.isButton, .isSelected] : .isButton)
    }
}
