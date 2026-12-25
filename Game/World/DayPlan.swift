import EngineCore

/// What the weather of a day does from morning to night. The mountains around the lake set the hours: still until
/// late morning, wind once the slopes are warm, thunder in the afternoon if at all, and a quiet evening.
struct DayPlan {
    enum Character: CaseIterable { case fine, windy, thundery, dull }

    struct Turn {
        let hour: Float
        let kind: Weather.Kind
        /// Metres per second. Nil leaves the wind of the kind.
        var wind: Float?
    }

    let turns: [Turn]

    init(_ character: Character) {
        turns =
            switch character {
            case .fine:
                [
                    Turn(hour: 4.4, kind: .mist), Turn(hour: 9, kind: .clear, wind: 1.4),
                    Turn(hour: 12.3, kind: .fair, wind: 4.4), Turn(hour: 17.6, kind: .fair, wind: 1.8),
                    Turn(hour: 20, kind: .clear, wind: 1),
                ]
            case .windy:
                [
                    Turn(hour: 4.4, kind: .clear, wind: 1.6), Turn(hour: 9.5, kind: .fair, wind: 3.4),
                    Turn(hour: 12, kind: .breezy, wind: 6.8), Turn(hour: 18, kind: .fair, wind: 2.6),
                    Turn(hour: 20.5, kind: .clear, wind: 1.2),
                ]
            // The air stands still and the sky closes before the rain.
            case .thundery:
                [
                    Turn(hour: 4.4, kind: .clear, wind: 1), Turn(hour: 11.8, kind: .fair, wind: 3.2),
                    Turn(hour: 15.2, kind: .overcast, wind: 1.6), Turn(hour: 16.4, kind: .rain, wind: 6.4),
                    Turn(hour: 18, kind: .fair, wind: 1.4), Turn(hour: 20.4, kind: .clear, wind: 0.8),
                ]
            case .dull:
                [
                    Turn(hour: 4.4, kind: .overcast, wind: 1.8), Turn(hour: 10, kind: .rain, wind: 3),
                    Turn(hour: 13.6, kind: .overcast, wind: 2.8), Turn(hour: 17.8, kind: .fair, wind: 2),
                    Turn(hour: 21, kind: .clear, wind: 1),
                ]
            }
    }

    /// A day that can have begun with this weather. `roll` is from 0 to 1.
    static func character(after kind: Weather.Kind, roll: Float) -> Character {
        switch kind {
        case .breezy: .windy
        case .overcast, .rain: roll < 0.75 ? .dull : .thundery
        case .clear, .fair, .mist: roll < 0.5 ? .fine : roll < 0.75 ? .windy : .thundery
        }
    }
}
