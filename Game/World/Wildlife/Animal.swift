import EngineCore
import simd

/// Every kind of animal around the lake in July.
enum AnimalKind: String, CaseIterable, Decodable {
    case whitefish, brienzlig, perch, roach, bleak, dace, bullhead, trout, pike, burbot, minnow, char, chub
    case mallard, duckling, coot, grebe, swan, goosander, sawbillChick, tufted, heron, cormorant
    case gull, kite, swallow, wagtail, finch, chough, raven, goldenEagle, cragMartin, alpineSwift, kingfisher
    case cow, goat, chamois
    case dragonfly, butterfly
}

/// What the sound of the world needs to know about an animal.
struct Animal {
    let kind: AnimalKind
    let position: V3
    /// True while it calls, sings or rings its bell.
    let calling: Bool
}

/// How a bird holds itself. Zero is at rest: wings folded, neck as modelled.
struct BirdGesture {
    /// 0 folded, 1 open.
    var open: Float = 0
    /// Radians of the wing beat, and how far the wings swing.
    var beat: Float = 0
    var swing: Float = 0
    /// Held angle of the wings above level, and how far the hands sweep back.
    var raise: Float = 0
    var sweep: Float = 0
    /// A drying cormorant turns the trailing edge down and lets the wrist droop.
    var dry: Float = 0
    /// Shares of three neck poses: stretched ahead, reaching down, laid on the back.
    var stretch: Float = 0
    var reach: Float = 0
    var tuck: Float = 0
    /// Right and up, in radians.
    var glance = SIMD2<Float>.zero
    var gape: Float = 0
    /// Radians of the step or paddle stroke, and how far the legs swing.
    var step: Float = 0
    var stride: Float = 0
    /// Legs folded back against the tail, as in flight.
    var trail: Float = 0
    var tail: Float = 0
}

struct GrazerGesture {
    /// 0 head up, 1 muzzle on the grass.
    var graze: Float = 0
    var glance: Float = 0
    var step: Float = 0
    var stride: Float = 0
    var tail: Float = 0
    var chew: Float = 0
}

struct SwimGesture {
    /// Radians of the body wave, its share of full strength, sideways bend, and how far the pectorals stand off.
    var phase: Float = 0
    var strength: Float = 0
    var bend: Float = 0
    var fins: Float = 0
}

enum Gesture {
    case bird(BirdGesture)
    case grazer(GrazerGesture)
    case fish(SwimGesture)
    case insect(beat: Float, swing: Float)
}

/// One animal as it is to be drawn.
struct Creature {
    /// Stays with the animal, so its last pose can be found.
    let id: Int
    let kind: AnimalKind
    /// File in Assets/Wildlife.
    let model: String
    var position: V3
    var attitude: simd_quatf
    var scale: Float = 1
    /// Brightness and warmth of its coat against the average.
    var look = SIMD2<Float>(1, 0)
    var gesture: Gesture
    var calling = false
}

/// Yaw 0 looks along -Z and turns clockwise, as a compass does. Pitch lifts the nose. Roll lowers the right side.
func bodyAttitude(yaw: Float, pitch: Float = 0, roll: Float = 0) -> simd_quatf {
    simd_quatf(angle: -yaw, axis: [0, 1, 0]) * simd_quatf(angle: pitch, axis: [1, 0, 0])
        * simd_quatf(angle: -roll, axis: [0, 0, 1])
}

func heading(_ way: SIMD2<Float>) -> Float { atan2(way.x, -way.y) }

func ahead(_ yaw: Float) -> SIMD2<Float> { [sin(yaw), -cos(yaw)] }
