import EngineCore
import Foundation
import simd

/// How a species flies.
struct WingHabit {
    /// Metres per second.
    let speed: Float
    /// Wing beats per second and half the swing in radians.
    let beat: Float
    let swing: Float
    /// Share of the time the wings beat. The rest is a glide.
    let flapping: Float
    /// Tightest turn in metres.
    let turn: Float
    var raise: Float = 0.06
    /// Neck stretched ahead. Herons fold theirs.
    var stretch: Float = 1
    var climbBeat: Float?

    static let mallard = WingHabit(speed: 16, beat: 8.5, swing: 0.62, flapping: 1, turn: 24)
    static let goosander = WingHabit(speed: 17, beat: 8, swing: 0.62, flapping: 1, turn: 28)
    static let tufted = WingHabit(speed: 15, beat: 9, swing: 0.65, flapping: 1, turn: 21)
    static let cormorant = WingHabit(speed: 14, beat: 4.6, swing: 0.55, flapping: 0.8, turn: 21)
    static let coot = WingHabit(speed: 13, beat: 5.8, swing: 0.6, flapping: 1, turn: 22)
    static let grebe = WingHabit(speed: 15, beat: 8.8, swing: 0.5, flapping: 1, turn: 28)
    static let swan = WingHabit(speed: 15, beat: 2.7, swing: 0.55, flapping: 1, turn: 40)
    static let heron = WingHabit(speed: 10, beat: 2.0, swing: 0.55, flapping: 0.9, turn: 20, stretch: 0)
    static let gull = WingHabit(
        speed: 8.5, beat: 3.1, swing: 0.55, flapping: 0.55, turn: 11, raise: 0.12, stretch: 0.35)
    static let kite = WingHabit(
        speed: 8, beat: 2.7, swing: 0.42, flapping: 0.10, turn: 20, raise: 0.02, stretch: 0.45)
    static let swallow = WingHabit(
        speed: 10.5, beat: 7.5, swing: 0.8, flapping: 0.6, turn: 6, raise: 0.05, stretch: 0.6)
    static let chough = WingHabit(
        speed: 9, beat: 4.1, swing: 0.5, flapping: 0.25, turn: 14, raise: 0.08, stretch: 0.5)
    static let raven = WingHabit(
        speed: 12, beat: 3.8, swing: 0.52, flapping: 0.3, turn: 16, raise: 0.04, stretch: 0.68)
    static let eagle = WingHabit(
        speed: 13, beat: 2.2, swing: 0.48, flapping: 0.07, turn: 32, raise: 0.10, stretch: 0.68)
    static let martin = WingHabit(
        speed: 9, beat: 9.7, swing: 0.75, flapping: 0.52, turn: 5, stretch: 0.80)
    // Cornuet's alpine swifts glided for 81 of 105 seconds and beat faster on the climb to prey.
    static let swift = WingHabit(
        speed: 15, beat: 5.7, swing: 0.62, flapping: 0.23, turn: 12, raise: 0.01, stretch: 0.85, climbBeat: 8.2)
    static let kingfisher = WingHabit(
        speed: 13, beat: 17, swing: 0.72, flapping: 1, turn: 8, stretch: 0.9)
    static let wagtail = WingHabit(speed: 8, beat: 13, swing: 0.8, flapping: 0.6, turn: 5, stretch: 0.5)
    static let finch = WingHabit(speed: 9, beat: 17, swing: 0.8, flapping: 0.55, turn: 6, stretch: 0.5)
}

/// A bird on the wing: it banks to turn and beats or glides as its kind does.
struct Flight {
    var place: V3
    var yaw: Float
    var speed: Float
    var climb: Float = 0
    var roll: Float = 0
    var beat: Float = 0
    /// Eased between glide and full beat.
    var effort: Float = 1
    private var mood: Float = 0
    private var beating = true

    init(place: V3, yaw: Float, speed: Float) {
        self.place = place
        self.yaw = yaw
        self.speed = speed
    }

    /// Fly towards a place for one step.
    mutating func fly(_ dt: Float, to goal: V3, _ habit: WingHabit, seed: inout Seed, speed wanted: Float? = nil) {
        let d = goal - place
        let turn = angleDelta(heading(SIMD2(d.x, d.z)) - yaw)
        let limit = speed / habit.turn
        let rate = min(limit, max(-limit, turn * 1.4))
        // A level turn at this rate needs exactly this bank.
        follow(&roll, atan(speed * rate / 9.81), 3.5, dt)
        yaw += 9.81 * tan(min(1.2, max(-1.2, roll))) / max(3, speed) * dt
        follow(&speed, wanted ?? habit.speed, 0.9, dt)
        let far = max(4, length(SIMD2(d.x, d.z)))
        let slope = min(0.45, max(-0.5, d.y / far))
        follow(&climb, slope * speed, 1.6, dt)
        let way = ahead(yaw)
        place += V3(way.x * speed, climb, way.y * speed) * dt
        mood -= dt
        if mood < 0 {
            beating = seed.chance(habit.flapping) || climb > 0.8
            mood = seed.between(0.6, 2.4) * (3.5 / habit.beat + 0.25)
        }
        let need: Float = climb > 0.8 ? 1.15 : beating ? 1 : 0
        follow(&effort, need, 7, dt)
        let cadence = habit.beat * (0.55 + 0.45 * effort)
        let frequency = climb > 0.8 ? habit.climbBeat ?? cadence : cadence
        if effort > 0.04 { beat += frequency * 2 * .pi * dt }
    }

    var attitude: simd_quatf {
        bodyAttitude(yaw: yaw, pitch: atan2(climb, max(1, speed)) * 0.8 + 0.03, roll: roll)
    }

    func gesture(_ habit: WingHabit) -> BirdGesture {
        var g = BirdGesture(open: 1, beat: beat, swing: habit.swing * effort)
        g.raise = habit.raise * (1.4 - effort)
        g.sweep = 0.12 + 0.12 * (1 - effort)
        g.stretch = habit.stretch
        g.trail = 1
        // The head stays level while the body banks.
        g.glance = [min(0.4, max(-0.4, roll * 0.3)), 0]
        g.tail = -roll * 0.05
        return g
    }
}
