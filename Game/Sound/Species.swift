/// An animal that is heard on this shore, and when.
struct Species {
    enum Place { case tree, rocks, shallows, sky, meadow }

    var clip: String
    var place: Place
    /// First and last day of the year it is heard.
    var days: ClosedRange<Float>
    /// How often it speaks at dawn, by day, at dusk and at night, relative to the others.
    var dawn: Float
    var day: Float
    var dusk: Float
    var night: Float = 0
    /// Seconds between phrases, and phrases before it falls silent.
    var pause: ClosedRange<Float>
    var bout: ClosedRange<Float>
    /// Metres at which it is as loud as the recording.
    var near: Float

    static let all = [
        Species(
            clip: "Chaffinch", place: .tree, days: 60...205, dawn: 1.2, day: 1, dusk: 0.5, pause: 7...14,
            bout: 4...10,
            near: 7),
        Species(
            clip: "ChaffinchCall", place: .tree, days: 80...300, dawn: 0.3, day: 0.6, dusk: 0.4, pause: 1.6...4,
            bout: 3...9, near: 5),
        Species(
            clip: "Blackbird", place: .tree, days: 62...208, dawn: 2.2, day: 0.25, dusk: 2.4, pause: 4...9,
            bout: 6...14, near: 8),
        Species(
            clip: "Redstart", place: .rocks, days: 78...285, dawn: 1.1, day: 0.5, dusk: 0.5, pause: 7...15,
            bout: 3...8, near: 6),
        Species(
            clip: "RedstartCall", place: .rocks, days: 78...290, dawn: 0.2, day: 0.35, dusk: 0.3, pause: 3...8,
            bout: 2...4, near: 4),
        Species(
            clip: "Kite", place: .sky, days: 82...225, dawn: 0.2, day: 0.8, dusk: 0.3, pause: 9...26, bout: 2...4,
            near: 16),
        Species(
            clip: "Coot", place: .shallows, days: 1...365, dawn: 0.5, day: 0.5, dusk: 0.6, night: 0.12,
            pause: 6...22,
            bout: 1...4, near: 4.5),
        Species(
            clip: "Grebe", place: .shallows, days: 50...240, dawn: 0.35, day: 0.25, dusk: 0.35, pause: 12...30,
            bout: 1...2, near: 7),
        Species(
            clip: "Mallard", place: .shallows, days: 1...365, dawn: 0.4, day: 0.35, dusk: 0.6, night: 0.1,
            pause: 18...50, bout: 1...2, near: 8),
        Species(
            clip: "Wagtail", place: .rocks, days: 60...310, dawn: 0.5, day: 0.7, dusk: 0.5, pause: 1.5...5,
            bout: 3...8, near: 5),
        Species(
            clip: "Raven", place: .sky, days: 1...365, dawn: 0.1, day: 0.3, dusk: 0.1, pause: 6...20, bout: 1...3,
            near: 26),
        Species(
            clip: "Owl", place: .tree, days: 1...365, dawn: 0, day: 0, dusk: 0.15, night: 0.9, pause: 9...26,
            bout: 3...7, near: 14),
    ]
}
