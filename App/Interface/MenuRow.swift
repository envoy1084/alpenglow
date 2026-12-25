import SwiftUI

/// One control of the game: what it is called, what it does, and why it may not work now.
/// Drawing, mouse, keys and controller all read this, so what one of them can do the others can too.
struct MenuRow: Identifiable {
    enum Kind {
        case action(() -> Void)
        /// The one thing the page is for.
        case go(() -> Void)
        /// Opens and closes the rows under it.
        case drawer(isOpen: Bool, () -> Void)
        /// A thing that lies on the boat or stays ashore.
        case piece(isOn: Bool, () -> Void)
        /// All that can be chosen, beside each other. `index` is nil when none of them is set.
        case choice([String], index: Int?, set: (Int) -> Void)
        /// A value from 0 to 1 with its label and its usual place. A press of a key moves it by `step`.
        case amount(value: Float, label: String, step: Float, usual: Float?, set: (Float) -> Void)
        case swatches([Paint], index: Int, set: (Int) -> Void)
        /// The hour of the day, on the sun's own way over the lake.
        case hour(Float, dayOfYear: Float, set: (Float) -> Void)
        /// The keys of an action, which can be changed.
        case key(Action, Bindings.Device)
    }

    let title: String
    /// Shown while the row is in focus.
    var note = ""
    let kind: Kind
    /// Rows of one heading follow each other.
    var heading = ""
    /// Extra space above, to set a group apart.
    var apart = false
    /// Not as it was when the game was new.
    var isChanged = false
    /// What counts now, among rows of which one counts.
    var isChosen = false
    /// Cannot be used now. The note says why.
    var isIdle = false
    /// Puts back the usual value.
    var reset: (() -> Void)?
    /// What a press of Return does, in a word or two.
    var verb = ""
    /// Tells apart rows of the same name.
    var key = ""
    var id: String { heading + title + key }

    /// Points at a text scale of 1. A page with few rows has room for `air`.
    func height(airy: Bool) -> Double {
        switch kind {
        case .hour: 158
        case .drawer: 44
        case .piece: 36
        case .swatches: 50
        default: airy ? 58 : 45
        }
    }

    /// What the row says beside its name, for those who listen to the page.
    @MainActor func spoken(_ interface: Interface) -> String {
        let value: String =
            switch kind {
            case .action, .go: isChosen ? "Chosen" : ""
            case .drawer(let isOpen, _): isOpen ? "Open" : ""
            case .piece(let isOn, _): isOn ? "On the boat" : "Ashore"
            case .choice(let names, let now, _): now.map { names[$0] } ?? "Your own"
            case .amount(_, let label, _, _, _): label
            case .swatches(let paints, let now, _): paints[now].title
            case .hour(let hour, _, _): String(format: "%d:%02d", Int(hour), Int(hour * 60) % 60)
            case .key(let action, let device):
                interface.bindings[action, device].compactMap { $0?.label }.joined(separator: ", ")
            }
        return isChanged ? [value, "Changed"].filter { !$0.isEmpty }.joined(separator: ", ") : value
    }

    static func act(
        _ title: String, _ note: String = "", heading: String = "", apart: Bool = false, verb: String = "",
        _ run: @escaping () -> Void
    ) -> MenuRow {
        MenuRow(title: title, note: note, kind: .action(run), heading: heading, apart: apart, verb: verb)
    }

    static func flag(
        _ title: String, _ note: String = "", _ isOn: Bool, names: [String] = ["Off", "On"], heading: String = "",
        set: @escaping (Bool) -> Void
    ) -> MenuRow {
        MenuRow(
            title: title, note: note, kind: .choice(names, index: isOn ? 1 : 0) { set($0 == 1) }, heading: heading)
    }

    static func pick<Value: Equatable>(
        _ title: String, _ note: String = "", _ value: Value, from all: [Value], heading: String = "",
        name: (Value) -> String, set: @escaping (Value) -> Void
    ) -> MenuRow {
        MenuRow(
            title: title, note: note,
            kind: .choice(all.map(name), index: all.firstIndex(of: value)) { set(all[$0]) }, heading: heading)
    }

    static func slide(
        _ title: String, _ value: Float, in range: ClosedRange<Float> = 0...1, heading: String = "",
        usual: Float? = nil, label: (Float) -> String, set: @escaping (Float) -> Void
    ) -> MenuRow {
        let span = range.upperBound - range.lowerBound
        return MenuRow(
            title: title,
            kind: .amount(
                value: (value - range.lowerBound) / span, label: label(value), step: 0.02,
                usual: usual.map { ($0 - range.lowerBound) / span }
            ) {
                set(range.lowerBound + min(1, max(0, $0)) * span)
            }, heading: heading,
            reset: usual.map { usual in { set(usual) } })
    }
}
