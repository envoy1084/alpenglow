/// One line of a menu.
struct MenuRow: Identifiable {
    enum Kind {
        case action(() -> Void)
        /// Steps through named choices.
        case choice(value: String, step: (Int) -> Void)
        /// A value from 0 to 1 with its label.
        case amount(value: Float, label: String, set: (Float) -> Void)
        /// A key that can be changed.
        case key(Action)
    }

    let title: String
    /// Shown while the row is in focus.
    var note = ""
    let kind: Kind
    /// Extra space above, to set a group apart.
    var apart = false
    var id: String { title }

    static func act(_ title: String, _ note: String = "", apart: Bool = false, _ run: @escaping () -> Void)
        -> MenuRow
    {
        MenuRow(title: title, note: note, kind: .action(run), apart: apart)
    }

    /// Steps through every case of a setting and wraps around.
    static func pick<Value: CaseIterable & Equatable>(
        _ title: String, _ note: String = "", _ value: Value, apart: Bool = false, name: (Value) -> String,
        set: @escaping (Value) -> Void
    ) -> MenuRow {
        let all = Array(Value.allCases)
        let index = all.firstIndex(of: value) ?? 0
        return MenuRow(
            title: title, note: note,
            kind: .choice(value: name(value)) { set(all[(index + $0 + all.count) % all.count]) }, apart: apart)
    }

    static func flag(
        _ title: String, _ note: String = "", _ value: Bool, apart: Bool = false, set: @escaping (Bool) -> Void
    ) -> MenuRow {
        MenuRow(
            title: title, note: note, kind: .choice(value: value ? "On" : "Off") { _ in set(!value) }, apart: apart
        )
    }

    static func slide(
        _ title: String, _ note: String = "", _ value: Float, in range: ClosedRange<Float> = 0...1,
        apart: Bool = false, label: (Float) -> String, set: @escaping (Float) -> Void
    ) -> MenuRow {
        let span = range.upperBound - range.lowerBound
        return MenuRow(
            title: title, note: note,
            kind: .amount(value: (value - range.lowerBound) / span, label: label(value)) {
                set(range.lowerBound + min(1, max(0, $0)) * span)
            }, apart: apart)
    }
}
