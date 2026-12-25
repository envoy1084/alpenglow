import EngineCore
import Foundation
import simd

/// Lena, who paddles ahead: the same boat, body and strokes as the player's, and a head of her own.
final class Lead {
    /// Closer than this she looks at the lake, not at the player, and closer than that she makes room.
    private static let shyness: Float = 12
    private static let room: Float = 11
    /// Her half of the hull: wide, high and long.
    private static let half = V3(0.28, 0.27, 2.15)

    let kayak: Kayak
    private(set) var body: Body
    /// Where she should be. Without one she stays where she is.
    var post: SIMD2<Float>?
    /// How far her voice opens her mouth now, 0 to 1.
    var speaking: Float = 0
    /// She says something to the player, and looks round for it.
    var isTalking = false {
        didSet { if isTalking, !oldValue { (isGlancing, untilGlance) = (true, 1.8) } }
    }
    private var controls = Controls()
    private var isUnderWay = false
    private var isTurning = false
    /// Seconds since she stopped or set off.
    private var since: Float = 0
    private var untilGlance: Float = 2
    private var isGlancing = false
    private var seed = Seed(value: 77)

    init(_ shape: HullShape, _ skeleton: Skeleton, at place: SIMD2<Float>, heading: Float) {
        kayak = Kayak(shape, at: place, heading: heading)
        kayak.meetsThings = false
        kayak.staysUpright = true
        kayak.tires = false
        kayak.outfit = Self.outfit
        body = Body(skeleton)
    }

    static let outfit = Outfit(
        gear: [.dryBag, .deckLines, .compass, .sparePaddle], hull: .white, deck: .amber, accent: .white,
        pattern: .stripe, blades: .white, bags: .red, shirt: .red, vest: .graphite, cap: .sand)

    var spot: SIMD2<Float> { SIMD2(kayak.position.x, kayak.position.z) }
    private var heading: Float { atan2(kayak.forward.x, -kayak.forward.z) }
    var isResting: Bool { !isUnderWay }

    func move(to place: SIMD2<Float>, heading: Float, speed: Float = 0) {
        kayak.reset(at: place, heading: heading, speed: speed)
        post = place
        (isUnderWay, since) = (speed > 0, 0)
    }

    /// Something said with the paddle, towards a place where that matters.
    func ask(_ kind: Pastime.Kind, towards place: SIMD2<Float>? = nil) {
        let isLeft = place.map { angleDelta(bearing(to: $0) - heading) < 0 } ?? false
        body.habits.ask(kind, mirrored: kind == .point ? !isLeft : false)
    }

    // MARK: Water

    /// At the rate of the physics.
    func paddle(_ dt: Float, scene: Scene) { kayak.update(dt, controls, scene: scene) }

    func obstacles(body: Int) -> [Obstacle] {
        let way = kayak.pointVelocity(.zero)
        return Obstacle.hull(
            at: kayak.position, half: Self.half, heading: heading, velocity: way, mass: 100, body: body)
    }

    var pushes: [WakeField.Push] {
        let ahead = SIMD2(sin(heading), -cos(heading))
        let hull = WakeField.Push.hull(at: spot, ahead: ahead, long: 2.15, section: 0.050, speed: kayak.speed)
        return hull
            + Side.allCases.filter { kayak.bladeDepth[$0.rawValue] > 0.05 }.map {
                let push = kayak.bladeForce[$0.rawValue]
                return .blade(at: kayak.point(kayak.blade($0)), push: SIMD2(push.x, push.z) / -160)
            }
    }

    // MARK: Wits

    /// Once a picture: where to go, how to move, what to look at.
    func update(_ dt: Float, scene: Scene) {
        since += dt
        let player = SIMD2(scene.kayak.position.x, scene.kayak.position.z)
        controls = Controls()
        let gap = post.map { distance($0, spot) } ?? 0
        let isClose = distance(player, spot) < Self.room
        let sets = isClose || gap > (isUnderWay ? 2.5 : body.habits.isSaying ? 14 : 7)
        if sets != isUnderWay { (isUnderWay, since) = (sets, 0) }
        if isUnderWay, let post {
            // Whoever comes too close is given way to, wherever she wanted to be.
            let away = spot + normalize(spot - player + SIMD2(0, 1e-3)) * 20
            steer(to: course(to: isClose ? mix(away, post, t: 0.3) : post, scene, player))
            // Keeps the player's pace, hurries when she fell behind, and strolls the last metres.
            let pace = max(0, scene.kayak.speed) / 1.7
            controls.drive = isClose ? 1 : min(1, max(0.35, 0.7 * pace + gap / 14))
            controls.sprint = gap > (pace > 0.7 ? 7 : 30)
        } else if since > 1.5, !body.habits.isSaying, distance(player, spot) < 60 {
            // Lies across, so that both can see each other without a stiff neck.
            let across = bearing(to: player) + (angleDelta(bearing(to: player) - heading) > 0 ? -1 : 1) * 1.25
            let off = angleDelta(across - heading)
            isTurning = abs(off) > (isTurning ? 0.25 : 0.7)
            if isTurning { controls.turn = off > 0 ? 0.7 : -0.7 }
        }
        body.habits.attention = attention(dt, scene, player)
        body.speaking = speaking
        body.update(dt, kayak, scene.weather)
    }

    private func bearing(to place: SIMD2<Float>) -> Float { atan2(place.x - spot.x, -(place.y - spot.y)) }

    private func steer(to bearing: Float) {
        let off = angleDelta(bearing - heading)
        // The boat turns late, so she stops turning early.
        let turn = 1.6 * off + 0.8 * kayak.spin.y
        controls.turn = min(1, max(-1, turn))
        if abs(controls.turn) < 0.18 { controls.turn = 0 }
        controls.helm = 45 * min(1, max(-1, turn))
    }

    /// To the goal, but round boats and shallow water.
    private func course(to goal: SIMD2<Float>, _ scene: Scene, _ player: SIMD2<Float>) -> Float {
        var way = normalize(goal - spot + SIMD2(0, 1e-4))
        func shun(_ other: SIMD2<Float>, within reach: Float) {
            let off = spot - other
            let away = max(0.1, length(off))
            if away < reach { way += off / away * (1 - away / reach) * 2.4 }
        }
        shun(player, within: 14)
        shun(scene.steamer.place, within: 90)
        for boat in scene.crowd.afloat { shun(scene.crowd.boats[boat].spot, within: 9) }
        for body in scene.moorings.bodies { shun(SIMD2(body.position.x, body.position.z), within: 7) }
        let ahead = SIMD2(sin(heading), -cos(heading))
        for (angle, side) in [(Float(-0.6), Float(1)), (0.6, -1)] {
            let look = SIMD2(sin(heading + angle), -cos(heading + angle)) * 16 + spot
            if scene.lake.height(look.x, look.y) > -0.9 { way += SIMD2(-ahead.y, ahead.x) * side * 1.5 }
        }
        return atan2(way.x, -way.y)
    }

    /// She looks round for the player now and then, longer at rest. Nobody likes to be stared at from a paddle's length.
    private func attention(_ dt: Float, _ scene: Scene, _ player: SIMD2<Float>) -> SIMD2<Float>? {
        let away = distance(player, spot)
        untilGlance -= dt
        if untilGlance < 0 {
            isGlancing.toggle()
            untilGlance =
                isGlancing
                ? (isUnderWay ? 1.3 : 3) * (1 + seed.next()) : (isUnderWay ? 8 : 2.5) * (1 + seed.next())
        }
        guard isGlancing, away < 90, isTalking || away > Self.shyness || !isUnderWay && away > Self.room else {
            return nil
        }
        let target = kayak.attitude.inverse.act(scene.eye.position - kayak.point([0, 0.8, 0]))
        // Who is right behind is looked for over the nearer shoulder, and only just seen.
        return SIMD2(atan2(-target.x, -target.z), atan2(target.y, length(SIMD2(target.x, target.z))))
    }
}
