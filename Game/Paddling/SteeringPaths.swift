import EngineCore

/// Strokes that turn the boat or move it sideways, right side. Same rules as the paths in `StrokePath`.
extension StrokePath {
    /// The sweep's first half: pushes the bow away, for a turn that costs no way.
    static let bowSweep = StrokePath(
        keys: [
            Key(at: 0, blade: [0.61, 0.27, -0.83], up: [-0.79, 0.38, 0.49], face: [0.7, 0, 0.6], trunk: -35),
            Key(at: 0.17, blade: [0.51, 0.03, -0.81], up: [-0.56, 0.69, 0.46], face: [0.8, 0, 0.5], trunk: -35),
            Key(
                at: 0.45, blade: [0.73, -0.06, -0.60], up: [-0.75, 0.63, 0.21], face: [0.5, 0, 0.8], trunk: -17),
            Key(at: 0.72, blade: [0.97, -0.04, -0.21], up: [-0.85, 0.50, -0.16], face: [0, 0.1, 1], trunk: 6),
            Key(
                at: 0.85, blade: [0.99, 0.16, -0.12], up: [-0.94, 0.29, -0.19], face: [-0.2, 0.3, 0.9], trunk: 12),
            Key(at: 1, blade: [0.92, 0.42, -0.10], up: [-0.99, 0.05, -0.16], face: [0, 0.1, 1], trunk: 15),
        ], wet: 0.17...0.77, seconds: 1.15)

    /// The sweep's last half: draws the stern in, the strongest turn at speed.
    static let sternSweep = StrokePath(
        keys: [
            Key(at: 0, blade: [1.00, 0.24, -0.06], up: [-0.94, 0.29, -0.19], face: [0, 0, 1], trunk: 6),
            Key(at: 0.17, blade: [1.02, 0.00, -0.04], up: [-0.83, 0.50, -0.26], face: [0, 0, 1], trunk: 12),
            Key(
                at: 0.48, blade: [0.93, -0.09, 0.43], up: [-0.60, 0.49, -0.64], face: [-0.5, 0, 0.8], trunk: 39),
            Key(
                at: 0.71, blade: [0.68, -0.05, 0.75], up: [-0.34, 0.47, -0.81], face: [-0.8, 0, 0.5], trunk: 53),
            Key(
                at: 0.84, blade: [0.74, 0.20, 0.72], up: [-0.49, 0.27, -0.83], face: [-0.4, 0.2, 0.8], trunk: 48),
            Key(at: 1, blade: [0.92, 0.46, 0.14], up: [-0.91, 0.04, -0.41], face: [0, 0, 1], trunk: 28),
        ], wet: 0.15...0.75, seconds: 1.15)

    static let reverseBowSweep = bowSweep.reversed
    static let reverseSternSweep = sternSweep.reversed

    /// Reaches out beside the knee and pulls the bow over to the blade.
    static let bowDraw = StrokePath(
        keys: [
            Key(at: 0, blade: [0.96, 0.16, -0.39], up: [-0.94, 0.34, 0.01], face: [-0.8, -0.2, -0.6], trunk: 7),
            Key(
                at: 0.18, blade: [0.84, -0.16, -0.37], up: [-0.74, 0.67, -0.01], face: [-0.8, -0.1, -0.6], trunk: 4
            ),
            Key(
                at: 0.50, blade: [0.63, -0.24, -0.55], up: [-0.54, 0.83, 0.14], face: [-0.8, 0, -0.6], trunk: -10),
            Key(
                at: 0.70, blade: [0.53, -0.19, -0.68], up: [-0.43, 0.86, 0.28], face: [-0.9, 0, -0.4], trunk: -18),
            Key(
                at: 0.84, blade: [0.59, 0.05, -0.75], up: [-0.65, 0.64, 0.40], face: [-0.4, 0, 0.9], trunk: -20),
            Key(at: 1, blade: [0.77, 0.36, -0.55], up: [-0.95, 0.09, 0.29], face: [0, 0, 1], trunk: -22),
        ], wet: 0.15...0.76, seconds: 1.25)

    /// Starts close beside the hip and pushes the boat away on the back of the blade.
    static let pry = StrokePath(
        keys: [
            Key(at: 0, blade: [0.65, 0.09, 0.01], up: [-0.74, 0.58, -0.33], face: [-1, 0, 0.1], trunk: 33),
            Key(at: 0.14, blade: [0.51, -0.30, 0.02], up: [-0.26, 0.93, -0.26], face: [-1, 0, 0.1], trunk: 38),
            Key(at: 0.30, blade: [0.60, -0.31, 0.00], up: [-0.35, 0.91, -0.22], face: [-1, 0, 0], trunk: 39),
            Key(
                at: 0.56, blade: [0.84, -0.22, -0.01], up: [-0.59, 0.77, -0.25], face: [-1, -0.2, 0], trunk: 35),
            // A quarter turn, and the blade slices back in under water.
            Key(at: 0.67, blade: [0.83, -0.23, -0.01], up: [-0.58, 0.77, -0.26], face: [-0.1, 0, 1], trunk: 34),
            Key(at: 0.90, blade: [0.54, -0.31, 0.02], up: [-0.28, 0.93, -0.24], face: [-0.1, 0, 1], trunk: 38),
            Key(at: 1, blade: [0.51, -0.30, 0.02], up: [-0.26, 0.93, -0.26], face: [-1, 0, 0.1], trunk: 38),
        ], wet: 0.08...1, seconds: 1.6, again: 0.14)
}
