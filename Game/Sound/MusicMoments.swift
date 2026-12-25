import simd

/// Crossing a threshold can invite music. Waiting out a pause cannot.
struct MusicMoments {
    enum Cue { case arrival, storm, firstLight, lastLight, openWater, stillness }

    private var last: Mood?
    private var quiet: Float = 0
    private var moving = false

    mutating func update(_ mood: Mood, _ dt: Float) -> Cue? {
        defer { last = mood }
        if abs(mood.speed) > 0.8 { moving = true }
        let before = quiet
        quiet = abs(mood.speed) < 0.25 ? quiet + dt : 0
        guard let last else { return nil }
        if mood.storm > 0.5 {
            return mood.flash != last.flash || last.storm <= 0.5 ? .storm : nil
        }
        if let goal = mood.goal, goal.distance <= 300,
            last.goal?.spot != goal.spot || (last.goal?.distance ?? .infinity) > 300
        {
            return .arrival
        }
        if mood.clear > 0.5 {
            if mood.morning, last.sun < 0, mood.sun >= 0 { return .firstLight }
            if !mood.morning, last.sun > 0.09, mood.sun <= 0.09 { return .lastLight }
        }
        if last.open < 0.9, mood.open >= 0.9, moving { return .openWater }
        if before < 18, quiet >= 18, moving {
            moving = false
            return .stillness
        }
        return nil
    }
}
