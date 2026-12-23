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
    /// Hold to roll up. Upright it tips the boat over first. Letting go early gives up.
    var roll = false
    /// Leave the boat after a capsize, then climb back in.
    var exit = false
    /// 1 gives quick balance and a timed roll. 0 leaves the hip flick to `edge`, and the blade angle wavers.
    var assist: Float = 1
}
