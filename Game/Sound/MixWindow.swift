import Foundation

/// The paddler and the event in front of them make room for themselves. Distant sounds never drive the gain.
struct MixWindow {
    enum Rank { case body, event, life, place, bed }

    private var body: Float = 0
    private var event: Float = 0
    private var hush: Float = 0
    private var place: Float = 1
    private var bed: Float = 1

    mutating func follow(
        body: (Samples, Samples), event: (Samples, Samples), hush: Float, count: Int
    ) {
        let dt = Float(count) / soundRate
        // Measure after the volume controls. A muted paddle must not leave holes in the lake.
        func pressure(_ pair: (Samples, Samples), _ last: Float) -> Float {
            var energy: Float = 0
            for n in 0..<count {
                energy += pair.0[n] * pair.0[n] + pair.1[n] * pair.1[n]
            }
            let rms = sqrt(energy / Float(count * 2))
            return last + (rms - last) * (1 - exp(-dt / (rms > last ? 0.03 : 0.9)))
        }
        self.body = pressure(body, self.body)
        self.event = pressure(event, self.event)
        // Leave the bed steady between ordinary strokes. A hard catch or a strike can move it.
        let share = min(1, max(0, (max(self.body, self.event) - 0.045) / 0.095))
        place = pow(10, -6 * share / 20)
        self.hush += min(dt / 6, max(-dt / 6, min(1, max(0, hush)) - self.hush))
        bed = place * pow(10, -12 * self.hush / 20)
    }

    subscript(rank: Rank) -> Float {
        switch rank {
        case .body, .event: 1
        case .life: sqrt(place)
        case .place: place
        case .bed: bed
        }
    }
}
