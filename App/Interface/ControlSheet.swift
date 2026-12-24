import SwiftUI

/// Every control for the device in the player's hands.
struct ControlSheet: View {
    let interface: Interface
    @Environment(\.textScale) private var scale

    private struct Line: Identifiable {
        let actions: [Action]
        let label: String
        var id: String { label }
    }

    private static let groups: [(title: String, lines: [Line])] = [
        (
            "Paddling",
            [
                Line(actions: [.forward], label: "Paddle. Tap for one stroke"),
                Line(actions: [.back], label: "Stop, then paddle back"),
                Line(actions: [.left, .right], label: "Turn, or sweep at rest"),
                Line(actions: [.drawLeft, .drawRight], label: "Draw sideways"),
                Line(actions: [.sprint], label: "Paddle hard"),
            ]
        ),
        (
            "Balance and steering",
            [
                Line(actions: [.leanLeft, .leanRight], label: "Lean the boat on its edge"),
                Line(actions: [.brace], label: "Brace on the falling side"),
                Line(actions: [.braceLeft], label: "Brace left"),
                Line(actions: [.braceRight], label: "Brace right"),
                Line(actions: [.sternRudder], label: "Trail the blade and steer"),
                Line(actions: [.bowRudder], label: "Plant the bow rudder"),
                Line(actions: [.skeg], label: "Skeg up or down"),
                Line(actions: [.roll], label: "Hold to roll up"),
            ]
        ),
        (
            "View",
            [
                Line(actions: [.lookLeft, .lookRight], label: "Look around"),
                Line(actions: [.ahead], label: "Look ahead"),
                Line(actions: [.camera], label: "Change camera"),
                Line(actions: [.photo], label: "Photo mode"),
                Line(actions: [.readouts], label: "Show readouts"),
                Line(actions: [.restart], label: "Hold to start again"),
            ]
        ),
    ]

    private static let advanced: [(title: String, lines: [Line])] = [
        (
            "Strokes",
            [
                Line(actions: [.pullLeft, .pullRight], label: "Pull: forward, sweeps, high brace"),
                Line(actions: [.pushLeft, .pushRight], label: "Push: back, stop, low brace"),
                Line(actions: [.sideLeft, .sideRight], label: "Sideways: draw, rudders, pry"),
                Line(actions: [.easier, .harder], label: "Easier or harder"),
                Line(actions: [.shaft], label: "Low or high shaft"),
            ]
        ),
        (
            "Where the blade goes",
            [
                Line(actions: [.placeAhead], label: "At the bow"),
                Line(actions: [.placeBehind], label: "At the stern"),
                Line(actions: [.placeWide], label: "Far out"),
                Line(actions: [.placeSupport], label: "Lean on it. Upside down: roll"),
                Line(actions: [.edgeLeft, .edgeRight], label: "Edge the boat"),
                Line(actions: [.openBlade, .closeBlade], label: "Open or close the blade"),
                Line(actions: [.skeg], label: "Skeg up or down"),
                Line(actions: [.roll], label: "Hold to roll"),
            ]
        ),
        (
            "View",
            [
                Line(actions: [.ahead], label: "Look ahead"),
                Line(actions: [.camera], label: "Change camera"),
                Line(actions: [.photo], label: "Photo mode"),
                Line(actions: [.readouts], label: "Show readouts"),
                Line(actions: [.restart], label: "Hold to start again"),
            ]
        ),
    ]

    private var groups: [(title: String, lines: [Line])] {
        interface.settings.controlMode == .advanced ? Self.advanced : Self.groups
    }

    /// What each button does now, by the player's own keys.
    private var mouseLines: [(symbol: String, label: String)] {
        let bindings = interface.bindings
        let symbols: [(Trigger.Mouse, String)] = [
            (.left, "magicmouse.fill"), (.right, "magicmouse"), (.middle, "circle.circle"), (.wheelUp, "arrow.up"),
            (.wheelDown, "arrow.down"),
        ]
        let bound = symbols.compactMap { button, symbol in
            bindings.actions(.mouse(button)).first.map { (symbol, "\(button.label): \($0.title.lowercased())") }
        }
        return [("computermouse", "Look around")] + bound
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24 * scale) {
            VStack(alignment: .leading, spacing: 30 * scale) {
                group(groups[0])
                if interface.pad == nil { mouse } else { group(groups[2]) }
            }
            VStack(alignment: .leading, spacing: 30 * scale) {
                group(groups[1])
            }
            if interface.pad == nil { group(groups[2]) }
        }
        .padding(.top, 104 * scale)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(Typeface.plain(18 * scale)).fixedSize().padding(.bottom, 5 * scale)
    }

    private func group(_ group: (title: String, lines: [Line])) -> some View {
        VStack(alignment: .leading, spacing: 9 * scale) {
            heading(group.title)
            ForEach(group.lines) { line in
                let hint = interface.hint(line.actions, line.label)
                if !(interface.pad != nil && line.actions.allSatisfy { $0 == .restart || $0 == .readouts }) {
                    HStack(spacing: 6 * scale) {
                        HStack(spacing: 4 * scale) {
                            ForEach(hint.glyphs, id: \.self) { GlyphView(glyph: $0, size: 12 * scale) }
                        }
                        .frame(minWidth: 52 * scale, alignment: .leading)
                        label(hint.label)
                    }
                    .frame(minHeight: 24 * scale)
                }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Typeface.plain(15 * scale)).foregroundStyle(Palette.snow.opacity(0.86)).fixedSize()
    }

    private var mouse: some View {
        VStack(alignment: .leading, spacing: 9 * scale) {
            heading("Mouse or trackpad")
            ForEach(mouseLines, id: \.label) { line in
                HStack(spacing: 6 * scale) {
                    Image(systemName: line.symbol).font(.system(size: 16 * scale, weight: .light))
                        .frame(width: 52 * scale, alignment: .leading)
                    label(line.label)
                }
                .frame(minHeight: 24 * scale)
            }
        }
    }
}
