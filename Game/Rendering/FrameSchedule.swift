import EngineCore
import simd

/// Owns the turns of all slow work, so that two heavy pieces never meet in one frame. The mirror is the heaviest, so
/// the rest waits for the frames between. Mirror and bank shade have fixed turns. The wide shadows, the sky and the
/// shade of the ridges follow a sun that hardly moves, so they take what is left.
struct FrameSchedule {
    /// Radians the sun covers in a frame before slow work doubles: 18 times the real clock at 60 frames a second.
    private static let quick: Float = 2.2e-5
    /// The sun was put elsewhere if it covers more than this in one frame.
    private static let jump: Float = 0.006

    /// Everything is made anew at once, for stills and after a cut in time or weather.
    private(set) var whole = true
    /// Draws the lake's mirror.
    private(set) var mirrors = true
    /// Draws the shade on the bank.
    private(set) var bank = true
    /// Radians the sun covered since the last frame.
    private(set) var sunStep: Float = 0
    /// Neither the mirror nor, where there are frames without it, the bank.
    private var isLight = true
    private var isTaken = false
    private var isStripped = false
    private var pace: Float = 0
    private var sun: V3?

    var isQuick: Bool { pace > Self.quick }
    /// How many steps of slow work the sun's pace asks for.
    private var haste: Int { isQuick ? 2 : 1 }

    /// `anew` says that no earlier picture can be kept, `whole` that no earlier light can. `relief` frames more go
    /// by from one mirror and one shade of the bank to the next.
    mutating func begin(
        _ frame: Frame, number: Int, anew: Bool, whole: Bool, quality: GraphicsQuality, relief: Int
    ) {
        let now = simd_make_float3(frame.sun)
        let step = sun.map { distance($0, now) } ?? 0
        sun = now
        // The moon takes over from the sun in the darkest minute, when neither gives light to see it by.
        self.whole = whole || (step > Self.jump && frame.sunlight.w > 0.01)
        sunStep = step
        if step < Self.jump { pace += (step - pace) * 0.1 }
        let (mirror, shade) = (quality.mirrorInterval + relief, quality.bankShadowInterval + relief)
        mirrors = anew || self.whole || number % mirror == mirror - 1
        bank = anew || self.whole || number % shade == 0
        isLight = !(mirrors && mirror > 1) && !(bank && shade > 2)
        isTaken = false
        isStripped = false
    }

    /// Whether a wide square of shadow may be drawn now. It takes the turn of the bank.
    mutating func claimShadow() -> Bool {
        guard isLight, !isTaken else { return false }
        isTaken = true
        bank = false
        return true
    }

    /// Whether a strip of the ridges' shade may be traced now. Clouds wait for a frame.
    mutating func claimStrip() -> Bool {
        guard isLight || isQuick, !isTaken else { return false }
        isStripped = true
        return true
    }

    /// Steps of the sky's round for this frame.
    var skySteps: Int { isLight ? (isTaken ? 0 : haste) : haste - 1 }

    /// Slices of cloud and of its shade for this frame.
    var cloudSlices: Int { isTaken || isStripped ? 0 : haste }
}
