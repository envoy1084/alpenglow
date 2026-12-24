/// One stroke the player called for by name.
struct StrokeOrder: Equatable {
    var choice: StrokeChoice
    /// 0.3 easy, 1 all there is.
    var power: Float
}

/// What the player asks for, whatever the device.
struct Controls {
    /// 1 paddles forward, -1 back.
    var drive: Float = 0
    /// 1 turns right, -1 left.
    var turn: Float = 0
    /// Lean the boat: 1 drops the right edge.
    var edge: Float = 0
    /// Slide sideways: 1 to the right.
    var slide: Float = 0
    /// Hold the blade at the stern (positive turns right) while gliding.
    var rudder = false
    /// Support on the leaning side. With `turn` at speed it is a low brace turn, with `slide` a sculling draw.
    var brace = false
    /// Harder, faster strokes.
    var sprint = false
    var skeg: Float = 0
    /// Newton metres that help the bow round to the right. Help for players, not physics: see `HeadingKeeper`.
    var helm: Float = 0
    /// Hold to roll up. Upright it tips the boat over first. Letting go early gives up.
    var roll = false
    /// Leave the boat after a capsize, then climb back in.
    var exit = false
    /// 1 gives quick balance and a timed roll. 0 leaves the hip flick to `edge`, and the blade angle wavers.
    var assist: Float = 1
    /// The player calls every stroke. `order` is the one to do now, nil lifts the blade out.
    var direct = false
    var order: StrokeOrder?
    /// Blade angle while it steers: 1 opens it, -1 closes it. Only with `direct`.
    var pitch: Float = 0
    /// Forward stroke from 0, low and relaxed, to 1, high and close. Nil follows the effort.
    var steepness: Float?
    /// Off, hard strokes cost no strength.
    var tires = true
    var rollStyle = RollMotion.Style.sweep
}
