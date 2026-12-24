import EngineCore
import Foundation
import simd

/// Where the weight of boat and paddler sits, and what the water does to the paddler's trunk.
/// Lower part: 26 kg boat, 5 kg gear, 25 kg pelvis and legs. Upper part: 50 kg trunk, arms and head
/// (68% of a 75 kg person, de Leva 1996).
struct CrewBody {
    static let hips = V3(0, 0.02, 0.12)
    /// Hips to the trunk's centre of mass.
    private static let reach: Float = 0.31
    static let leanLimit: Float = 1.25

    /// Side lean of the trunk against the hull in radians, positive towards the left.
    var lean: Float = 0
    /// Radians from upright, positive back over the rear deck.
    var layback: Float = -0.08
    /// 0 after a wet exit, when boat and gear float alone.
    var aboard: Float = 1

    /// Kilograms of water in the cockpit.
    var bilge: Float = 0

    /// What the player put on or took off the boat, against the gear counted above.
    var load = Load()
    /// Places and areas of that in the wind.
    var windage: [(at: V3, area: V3)] = []

    private var usualMass: Float { 31 + 25 * aboard }
    /// Legs lie forward of the seat, which levels the boat under an upright trunk.
    private var usualCentre: V3 { V3(0, 0.02, -0.07 * aboard) }
    /// Boat, gear and legs without the water in the cockpit, and their middle.
    var dryMass: Float { usualMass + load.mass }
    var dryCentre: V3 { (usualCentre * usualMass + load.moment) / dryMass }

    var lowerMass: Float { dryMass + bilge }
    var trunkMass: Float { max(0.5, 50 * aboard) }
    var mass: Float { lowerMass + trunkMass }
    var lowerCentre: V3 { (usualCentre * (usualMass + bilge) + load.moment) / lowerMass }
    /// About `lowerCentre`.
    var lowerInertia: V3 {
        guard load != Load() else { return Self.usualInertia }
        return Self.usualInertia + Load.square(usualCentre) * (usualMass + bilge) + load.spread
            - Load.square(lowerCentre) * lowerMass
    }
    private static let usualInertia = V3(32, 33, 2.8)
    let trunkInertia = V3(2.6, 1.1, 2.4)
    var trunkCentre: V3 { along(Self.reach) }

    /// A place on the spine, `distance` from the hips.
    func along(_ distance: Float) -> V3 {
        let up = distance * cos(layback)
        return Self.hips + V3(-sin(lean) * up, cos(lean) * up, distance * sin(layback))
    }

    /// Belly, chest with its buoyancy vest, shoulders with arms, head: cubic metres and square metres.
    private static let parts: [(distance: Float, volume: Float, area: Float, radius: Float)] = [
        (0.10, 0.013, 0.050, 0.13), (0.32, 0.030, 0.120, 0.14), (0.46, 0.008, 0.070, 0.10),
        (0.68, 0.0047, 0.030, 0.10),
    ]

    /// Lift, drag and weight on the trunk. Returns how much of it is under water, 0 to 1.
    func immerse(
        kayak: Kayak, water: WaterPatch, _ push: (_ world: V3, _ local: V3) -> Void
    ) -> Float {
        guard aboard > 0.5 else { return 0 }
        var under: Float = 0
        for part in Self.parts {
            let local = along(part.distance)
            let offset = kayak.attitude.act(local)
            let depth = water.height(offset) - offset.y - kayak.position.y
            let share = min(1, max(0, depth / (2 * part.radius) + 0.5))
            guard share > 0 else { continue }
            under += share * part.volume / 0.0557
            let motion = kayak.attitude.act(kayak.motion.trunkVelocity(at: local)) - water.flow(offset)
            let drag = motion * (-0.5 * HullShape.water * 1.0 * part.area * length(motion))
            push((drag + V3(0, HullShape.water * HullShape.gravity * part.volume, 0)) * share, local)
        }
        return under
    }

    /// Air pushes on hull, trunk and arms. Lengths and heights from the kayak's side view.
    func blow(
        _ weather: Weather, kayak: Kayak, onHull: (_ world: V3, _ local: V3) -> Void,
        onTrunk: (_ world: V3, _ local: V3) -> Void
    ) {
        let way = weather.windDirection
        // Wind speed falls towards the water: a power law of 1/7 from the ten metre value.
        func air(_ height: Float) -> V3 {
            V3(way.x, 0, way.y) * weather.windSpeed * pow(max(0.05, min(10, height)) / 10, 1.0 / 7)
        }
        // Side, top and front areas in square metres.
        let hull: [(at: V3, area: V3)] = [
            (V3(0, 0.13, -1.45), V3(0.21, 0, 0.02)), (V3(0, 0.12, 0), V3(0.20, 0, 0.03)),
            (V3(0, 0.10, 1.40), V3(0.15, 0, 0.02)),
        ]
        func pressure(_ at: V3, _ area: V3) -> V3? {
            let place = kayak.point(at)
            guard place.y > 0 else { return nil }
            let relative = kayak.attitude.inverse.act(air(place.y) - kayak.pointVelocity(at))
            return kayak.attitude.act(relative * abs(relative) * area * (0.5 * 1.24 * 1.05))
        }
        for piece in hull + windage { if let push = pressure(piece.at, piece.area) { onHull(push, piece.at) } }
        let chest = along(0.36)
        if let push = pressure(chest, V3(0.27, 0.1, 0.36) * aboard) { onTrunk(push, chest) }
    }
}
