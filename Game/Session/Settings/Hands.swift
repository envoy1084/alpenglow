extension Settings {
    /// How keys, sticks and triggers feel. Which one does what is in `Bindings`.
    struct Hands: Codable, Equatable {
        enum Hold: String, Codable, CaseIterable { case hold, toggle }

        /// Sticks closer to the middle than this are at rest.
        var moveDead: Float = 0.12
        var lookDead: Float = 0.12
        var triggerDead: Float = 0.05
        /// 1 is straight. More gives finer control near the middle.
        var moveCurve: Float = 1.35
        var lookCurve: Float = 1.35
        var swapSticks = false
        var lean = Hold.hold
        var sprint = Hold.hold
        var rudder = Hold.hold
        var brace = Hold.hold
        /// Goes on paddling after one press until the same key or the other way is pressed.
        var paddle = Hold.hold
        var rumble: Float = 0.8
    }
}
