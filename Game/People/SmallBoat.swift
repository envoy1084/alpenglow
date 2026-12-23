import EngineCore
import Foundation
import simd

/// A kayaker or a stand-up paddler on a round near the shore. They keep to deep water and out of each other's way.
struct SmallBoat {
    let who: String
    let stands: Bool
    let shy: Float
    /// When they set out and when they are back, in hours.
    let hours: ClosedRange<Float>
    let round: [SIMD2<Float>]
    let cruise: Float

    private(set) var spot: SIMD2<Float>
    private(set) var heading: Float = 0
    private(set) var speed: Float
    /// Sideways and turning motion left over from a bump, in the world.
    var drift = SIMD2<Float>.zero
    var spin: Float = 0
    /// Seconds until the paddling goes on after a bump.
    var startled: Float = 0
    private var next = 1
    private var phase: Float = 0
    private(set) var workSide = Side.right
    private(set) var stroke = StrokePath.touring.pose(0).paddle
    /// The trunk's turn in degrees, to the left.
    private(set) var twist: Float = 0
    /// How hard the stand-up paddle pulls, 0 to 1.
    private(set) var work: Float = 0
    /// From the long paddle's top grip to the boat.
    private(set) var oar = identity
    private(set) var place = identity

    private init(
        _ who: String, stands: Bool = false, shy: Float, hours: ClosedRange<Float>, cruise: Float,
        _ round: [SIMD2<Float>]
    ) {
        (self.who, self.stands, self.shy, self.hours) = (who, stands, shy, hours)
        (self.cruise, self.round) = (cruise, round)
        spot = round[0]
        speed = cruise
        let way = round[1] - round[0]
        heading = atan2(way.x, -way.y)
    }

    static let all = [
        SmallBoat(
            "paddler", shy: 0.35, hours: 6.5...20.8, cruise: 1.35,
            [[-92, -4], [-190, 60], [-300, 190], [-240, 260], [-150, 120]]),
        SmallBoat(
            "rower", shy: 0.45, hours: 8...20.5, cruise: 1.25,
            [[-104, -14], [-205, 45], [-315, 180], [-260, 280], [-165, 100]]),
        SmallBoat(
            "paddler", shy: 0.6, hours: 9...20, cruise: 1.5,
            [[-640, 420], [-760, 380], [-900, 480], [-800, 560], [-690, 500]]),
        SmallBoat(
            "rower", stands: true, shy: 0.5, hours: 8.5...20.6, cruise: 0.95,
            [[-300, 330], [-380, 380], [-440, 420], [-360, 330], [-250, 310]]),
    ]

    /// Over the ground.
    var way: SIMD2<Float> { ahead * speed + drift }

    mutating func update(_ dt: Float, scene: Scene, others: [SmallBoat]) {
        let goal = round[next]
        if distance(goal, spot) < 12 { next = (next + 1) % round.count }
        let player = SIMD2(scene.kayak.position.x, scene.kayak.position.z)
        var course = normalize(goal - spot)
        var room: Float = 1
        func shun(_ other: SIMD2<Float>, within reach: Float) {
            let off = spot - other
            let away = max(0.1, length(off))
            guard away < reach else { return }
            course += off / away * (1 - away / reach) * 2.4
            room = min(room, 0.25 + 0.75 * away / reach)
        }
        shun(player, within: 16)
        shun(scene.steamer.place, within: 60)
        for body in scene.moorings.bodies { shun(SIMD2(body.position.x, body.position.z), within: 6) }
        for other in others where distance(other.spot, spot) > 0.01 { shun(other.spot, within: 5) }
        // Turn away from whichever side is shallower.
        for (angle, side) in [(Float(-0.6), Float(1)), (0.6, -1), (0, 1)] {
            let look = SIMD2(sin(heading + angle), -cos(heading + angle)) * 14 + spot
            if scene.lake.height(look.x, look.y) > -0.9 { course += SIMD2(-ahead.y, ahead.x) * side * 1.5 }
        }
        let turn = angleDelta(atan2(course.x, -course.y) - heading)
        heading += min(0.35, max(-0.35, turn * 0.6)) * dt
        startled = max(0, startled - dt)
        speed += ((startled > 0 ? 0 : cruise * room) - speed) * min(1, dt * 0.5)
        heading += spin * dt
        spin *= exp(-dt * 1.6)
        drift *= exp(-dt * 0.9)
        spot += way * dt
        if startled == 0 { work(dt) }

        let water = scene.swell.surface(spot.x, spot.y)
        let normal = normalize(V3(-water.slope.x * 0.65, 1, -water.slope.y * 0.65))
        let level = simd_quatf(from: [0, 1, 0], to: normal)
        place = translation([spot.x, water.height, spot.y]) * Matrix(level) * rotation(-heading, [0, 1, 0])
    }

    private mutating func work(_ dt: Float) {
        phase += dt / (stands ? 1.9 : 1.25)
        if phase >= 1 {
            phase -= 1
            if !stands || Int.random(in: 0..<6) == 0 { workSide = workSide.other }
        }
        if stands {
            // Reach ahead, pull to the feet, lift out and swing forward.
            let pulling = phase < 0.5
            let t = pulling ? ease(phase / 0.5) : ease((phase - 0.5) / 0.5)
            let along = pulling ? mix(Float(-0.85), 0.15, t: t) : mix(Float(0.15), -0.85, t: t)
            let lift: Float = pulling ? 0 : sin(.pi * t) * 0.30
            work = pulling ? sin(.pi * phase / 0.5) : 0
            let blade = V3(workSide.sign * 0.40, -0.38 + lift, along)
            let top = V3(workSide.sign * 0.14, 1.42 - 0.10 * work, along * 0.40 - 0.34)
            let up = normalize(top - blade)
            let face = normalize(V3(0, 0, 1) - up * up.z)
            oar = Matrix(V4(cross(up, face), 0), V4(up, 0), V4(face, 0), V4(blade + up * 1.75, 1))
        } else {
            let pose = StrokePath.touring.pose(phase)
            let mirrored = workSide == .left
            stroke = mirrored ? pose.paddle.mirrored : pose.paddle
            twist = mirrored ? pose.trunk : -pose.trunk
        }
    }
}
