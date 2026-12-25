/// One line of the settings: its name, what it does, and how it is changed. How it looks is up to the menu.
struct SettingRow {
    enum Kind {
        case flag(WritableKeyPath<Settings, Bool>)
        /// Moves in steps from the least to the most.
        case amount(WritableKeyPath<Settings, Float>, ClosedRange<Float>, step: Float, label: (Float) -> String)
        /// Names of what can be chosen, which one is, and how to choose another. -1 is none of them.
        case choice([String], get: (Settings) -> Int, set: (inout Settings, Int) -> Void)
    }

    let title: String
    let note: String
    /// Rows of one heading follow each other.
    let heading: String
    let kind: Kind
    /// What each choice means, where one note cannot say it.
    var notes: [String] = []
    /// A wrong choice could leave the player without a picture, so it goes back unless they keep it.
    var risky = false
    /// Read when the game starts.
    var needsRestart = false
    /// Whether the choice may be too much for the Mac.
    var isPace = false
    /// Says why this row does nothing on this Mac. Nil when it works.
    var missing: (Machine) -> String? = { _ in nil }

    /// What the Mac and its screen can do.
    struct Machine: Equatable {
        var highRange = false
        var refresh = 60
        /// See `FrameLimit.rate`.
        var refreshStep: Double?
        /// Whether it can make the picture between two frames.
        var canSmooth = false
        var hasPad = false
    }

    func label(_ settings: Settings) -> String {
        switch kind {
        case .flag(let path): settings[keyPath: path] ? "On" : "Off"
        case .amount(let path, _, _, let label): label(settings[keyPath: path])
        case .choice(let names, let get, _):
            names.indices.contains(get(settings)) ? names[get(settings)] : "Your own"
        }
    }

    /// What to say about the row as it stands.
    func words(_ settings: Settings) -> String {
        if case .choice(_, let get, _) = kind, notes.indices.contains(get(settings)) {
            return notes[get(settings)]
        }
        return note
    }

    /// One step up or down. Choices go round, amounts stop at their ends.
    func step(_ settings: inout Settings, _ by: Int) {
        switch kind {
        case .flag(let path): settings[keyPath: path].toggle()
        case .amount(let path, let range, let step, _):
            let steps = ((settings[keyPath: path] - range.lowerBound) / step).rounded() + Float(by)
            settings[keyPath: path] = min(range.upperBound, max(range.lowerBound, range.lowerBound + steps * step))
        case .choice(let names, let get, let set):
            let now = get(settings)
            set(&settings, now < 0 ? 0 : (now + by + names.count) % names.count)
        }
    }

    /// Puts this row back to what it was in `usual`.
    func reset(_ settings: inout Settings, to usual: Settings = Settings()) {
        switch kind {
        case .flag(let path): settings[keyPath: path] = usual[keyPath: path]
        case .amount(let path, _, _, _): settings[keyPath: path] = usual[keyPath: path]
        case .choice(_, let get, let set): if get(usual) >= 0 { set(&settings, get(usual)) }
        }
    }

    func isChanged(_ settings: Settings, from usual: Settings = Settings()) -> Bool {
        var back = settings
        reset(&back, to: usual)
        return back != settings
    }

    // MARK: Making rows

    static func pick<Value: CaseIterable & Equatable>(
        _ title: String, _ note: String, _ heading: String, _ path: WritableKeyPath<Settings, Value>,
        _ names: [String], risky: Bool = false, needsRestart: Bool = false, isPace: Bool = false,
        missing: @escaping (Machine) -> String? = { _ in nil }
    ) -> SettingRow {
        let all = Array(Value.allCases)
        precondition(names.count == all.count, "\(title) needs a name for each choice")
        return SettingRow(
            title: title, note: note, heading: heading,
            kind: .choice(
                names, get: { all.firstIndex(of: $0[keyPath: path]) ?? -1 },
                set: { $0[keyPath: path] = all[$1] }), risky: risky, needsRestart: needsRestart, isPace: isPace,
            missing: missing)
    }

    static func level(
        _ title: String, _ note: String, _ heading: String,
        _ path: WritableKeyPath<Settings, Settings.Graphics.Level>, needsRestart: Bool = false
    ) -> SettingRow {
        pick(title, note, heading, path, ["Low", "Medium", "High", "Highest"], needsRestart: needsRestart)
    }

    static func percent(
        _ title: String, _ note: String, _ heading: String, _ path: WritableKeyPath<Settings, Float>,
        in range: ClosedRange<Float> = 0...1, step: Float = 0.05,
        missing: @escaping (Machine) -> String? = { _ in nil }
    ) -> SettingRow {
        amount(title, note, heading, path, in: range, step: step, missing: missing) {
            "\(Int(($0 * 100).rounded()))%"
        }
    }

    static func amount(
        _ title: String, _ note: String, _ heading: String, _ path: WritableKeyPath<Settings, Float>,
        in range: ClosedRange<Float>, step: Float, missing: @escaping (Machine) -> String? = { _ in nil },
        label: @escaping (Float) -> String
    ) -> SettingRow {
        SettingRow(
            title: title, note: note, heading: heading, kind: .amount(path, range, step: step, label: label),
            missing: missing)
    }

    static func flag(
        _ title: String, _ note: String, _ heading: String, _ path: WritableKeyPath<Settings, Bool>,
        risky: Bool = false, missing: @escaping (Machine) -> String? = { _ in nil }
    ) -> SettingRow {
        SettingRow(title: title, note: note, heading: heading, kind: .flag(path), risky: risky, missing: missing)
    }
}
