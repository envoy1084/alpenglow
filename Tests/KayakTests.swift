import EngineCore
import Foundation
import simd

/// Sea trials on flat, windless water, checked against measured boats. See research/plan/001-alpenglow.md.
@main
enum Trials {
    static var failures = 0
    /// Loaded once for all trials.
    private static var place: (lake: LakeSurvey, around: FreeSpace)?

    static func check(_ name: String, _ value: Float, _ range: ClosedRange<Float>, _ unit: String) {
        let good = range.contains(value)
        if !good { failures += 1 }
        print(
            String(
                format: "%@ %@: %.3f %@ (%.3g to %.3g)", good ? "pass" : "FAIL", name, value, unit,
                range.lowerBound, range.upperBound))
    }

    static func calm() throws -> Scene {
        let assets = URL(fileURLWithPath: "Assets")
        let lake = try place?.lake ?? LakeSurvey(assets: assets)
        let scene = try Scene(lake, assets: assets, around: place?.around)
        place = (lake, scene.around)
        scene.weather.windSpeed = 0
        scene.weather.windSpeed = 0.0001
        return scene
    }

    static func run(_ scene: Scene, _ seconds: Float, _ each: (Float) -> Void = { _ in }) {
        for i in 0..<Int(seconds * 60) {
            scene.update(1.0 / 60)
            each(Float(i) / 60)
        }
    }

    /// Fastest any railcar moves over two hours, which hold a whole round of the line.
    static func topSpeed(of traffic: ValleyTraffic) -> Float {
        var traffic = traffic
        func places() -> [V3] {
            traffic.vehicles(Weather()).filter { $0.vehicle == .carriage }.map {
                simd_make_float3($0.pose.columns.3)
            }
        }
        var last = places()
        var most: Float = 0
        for _ in 0..<7200 {
            traffic.update(1, Weather())
            let now = places()
            most = max(most, zip(now, last).map { simd_distance($0, $1) }.max() ?? 0)
            last = now
        }
        return most
    }

    /// Runs the trials named in the arguments, or all of them.
    static func main() throws {
        let trials: [(name: String, run: () throws -> Void)] = [
            ("menu", menu), ("settings", settings), ("input", input), ("strokes", strokes), ("keys", keys),
            ("trip", trip), ("journal", journal),
            ("cameras", cameras),
            ("kayak", kayak), ("outfit", outfit),
            ("world", world), ("handling", handling), ("capsizes", capsizes), ("shore", shore),
            ("wildlife", wildlife), ("events", events), ("steering", steering),
        ]
        let asked = CommandLine.arguments.dropFirst()
        if let odd = asked.first(where: { name in !trials.contains { $0.name == name } }) {
            print("No trial is called \(odd). There are \(trials.map(\.name).joined(separator: ", ")).")
            exit(2)
        }
        for trial in trials where asked.isEmpty || asked.contains(trial.name) { try trial.run() }
        if failures > 0 { exit(1) }
    }

    static func kayak() throws {
        let scene = try calm()
        let boat = scene.kayak
        run(scene, 6)
        check("rests at its painted waterline", boat.position.y, -0.02...0.02, "m")
        check("floats level", abs(boat.heel), 0...0.02, "rad")

        scene.controls.drive = 1
        run(scene, 14)
        let start = boat.paddler.strokes
        var sum: Float = 0
        var low: Float = 9
        var high: Float = 0
        var yaw: [Float] = []
        run(scene, 20) { _ in
            sum += boat.speed / 1200
            low = min(low, boat.speed)
            high = max(high, boat.speed)
            yaw.append(atan2(boat.forward.x, -boat.forward.z))
        }
        check("cruises", sum, 1.5...2.0, "m/s")
        check("stroke rate", Float(boat.paddler.strokes - start) * 3, 50...76, "a minute")
        check("surges between strokes", high - low, 0.05...0.35, "m/s")
        var swing: Float = 0
        for i in stride(from: 0, to: yaw.count - 120, by: 60) {
            let part = yaw[i..<(i + 120)]
            swing = max(swing, (part.max()! - part.min()!) * 180 / .pi)
        }
        check("bow swings each stroke", swing, 1...7, "degrees")

        scene.controls.sprint = true
        run(scene, 15)
        check("sprints", boat.speed, 2.1...2.9, "m/s")
        scene.controls = Controls()
        run(scene, 1)
        while boat.speed > 1.8 { run(scene, 1.0 / 60) }
        var glide: Float = 0
        while boat.speed > 0.9, glide < 60 {
            run(scene, 1.0 / 60)
            glide += 1.0 / 60
        }
        check("glides from 1.8 to 0.9 m/s", glide, 11...24, "s")

        run(scene, 30)
        var turned: Float = 0
        var last = atan2(boat.forward.x, -boat.forward.z)
        scene.controls.turn = 1
        var time: Float = 0
        while turned < .pi, time < 40 {
            run(scene, 1.0 / 60)
            let now = atan2(boat.forward.x, -boat.forward.z)
            turned += angleDelta(now - last)
            last = now
            time += 1.0 / 60
        }
        check("spins half a turn with sweeps", time, 6...16, "s")

        scene.controls = Controls()
        run(scene, 4)
        scene.controls.edge = 1
        run(scene, 3)
        check("edges", boat.heel * 180 / .pi, 9...28, "degrees")
        scene.controls = Controls()
        run(scene, 4)
        check("comes back upright", abs(boat.heel) * 180 / .pi, 0...2, "degrees")
        try stability(boat.shape)
    }

    static func slip() throws {
        let scene = try calm()
        scene.controls.drive = 1
        func paddle(_ x: Float, _ y: Float, _ turn: Float, _ seconds: Float) -> V3 {
            let p = Boathouse.world([x, y, 0])
            scene.kayak.reset(at: [p.x, p.z], heading: Boathouse.heading + turn)
            run(scene, seconds)
            return Boathouse.local(scene.kayak.position)
        }
        check("paddles out through the open doors", paddle(0, -1, 0, 7).y, 4.2...10, "m")
        check("enters and stops at the end of the slip", paddle(0, 5, .pi, 8).y, -2.85 ... -2.1, "m")
        // The slip piles project 5 mm beyond the deck. Touch one without reaching the boards.
        let alongside = Boathouse.world([1.1725, -0.5, 0])
        scene.kayak.reset(at: [alongside.x, alongside.z], heading: Boathouse.heading)
        let pile = Contact.touches(scene.kayak, Boathouse.structure)
        let push = pile.reduce(Float.zero) { $0 - dot($1.force, Boathouse.right) }
        check("the slip pile pushes the hull back", push, 1...4200, "N")
        check("stops at the outer wall", paddle(8, -2, -.pi / 2, 5).x, 5.6...6.3, "m")
        scene.boathouse.doors = 0
        check("stops outside the shut doors", paddle(0, 6, .pi, 5).y, 3.5...4.2, "m")
        scene.boathouse.doors = 0.5
        let bow = Boathouse.world([-0.64, 4.61, 0])
        scene.kayak.reset(at: [bow.x, bow.z], heading: Boathouse.heading + .pi)
        let touches = Contact.touches(scene.kayak, scene.boathouse.leaves)
        check("the bow meets a swinging leaf", Float(touches.count), 1...3, "contacts")

        // Even from beside the table, a bird passing the far jamb must stay in the picture.
        let eye = Boathouse.View.table.camera.eye.position
        let jamb = Boathouse.world([1.5, 1.63, 1])
        let bird = eye + (jamb - eye) * 4
        let open = BoathouseOpening(eye: eye, doors: 1)
        let closed = BoathouseOpening(eye: eye, doors: 0)
        let seen = open?.sees(bird, radius: 0.2) == true
        let behind = open?.sees(bird + Boathouse.right * 4, radius: 0.2) == false
        let hidden = closed?.sees(bird, radius: 0.2) == false
        check("only the open doorway shows the bird", seen && behind && hidden ? 1 : 0, 1...1, "")

        // Photo mode can hide the paddler anywhere on the lake.
        scene.controls.drive = 0
        scene.kayak.unmanned = true
        scene.kayak.reset(at: [235, 72], heading: 0)
        let start = scene.kayak.position
        run(scene, 1)
        check("an empty kayak stays at its photo location", distance(scene.kayak.position, start), 0...0.2, "m")
    }

    static func world() throws {
        try slip()
        var swell = Swell(wind: 3, direction: [0.85, -0.53])
        let still = (0..<200).map { swell.surface(Float($0) * 3.7, 0).height }
        swell.follow(wind: 9, direction: [0.2, -0.98])
        swell.advance(1.0 / 240)
        let jump = (0..<200).map { abs(swell.surface(Float($0) * 3.7, 0).height - still[$0]) }.max()!
        check("lake keeps its shape when the wind shifts", jump * 100, 0...0.3, "cm")
        // Two frames can follow each other in microseconds after a hitch.
        let hitch = try calm()
        run(hitch, 1)
        var reading = Echo.Reading()
        reading.middle = SIMD2(hitch.kayak.position.x, hitch.kayak.position.z)
        reading.heights = [Float](repeating: 0.05, count: reading.heights.count)
        hitch.hear(reading, over: 1e-5)
        var tossed: Float = 0
        run(hitch, 1) { _ in tossed = max(tossed, abs(hitch.kayak.position.y)) }
        check("a short frame does not throw the boat", tossed * 100, 0...12, "cm")
        let traffic = try calm().farShore.traffic
        check("trains neither jump nor speed", topSpeed(of: traffic), 15...21, "m/s")
        // Ten air masses, 5.2 degrees up. NASA TM-82021, table 4, turbidity .02 to .04, as a screen shows it.
        var evening = Weather(.clear, hour: 20)
        while evening.sun.y > sin(5.2 * .pi / 180) { evening.hour += 0.005 }
        let gold = evening.sunlight / Weather.sunPower
        check("the low sun is as red as measured", gold.x / gold.y, 1.62...1.87, "red over green")
        check("and has lost as much of its blue", gold.z / gold.y, 0.23...0.30, "blue over green")
    }

    /// Righting torque of the hull with a stiff 106 kg crew, against the Seaward Chilco measured in
    /// Sea Kayaker, April 2002: most at 30 degrees (22 N m for a 68 kg paddler), still upright at 45.
    static func stability(_ hull: HullShape) throws {
        func righting(_ degrees: Float) -> Float {
            let turn = simd_float3x3(simd_quatf(angle: -degrees * .pi / 180, axis: [0, 0, 1]))
            var low: Float = -0.5
            var high: Float = 0.5
            var pressure = hull.pressure(rotation: turn) { _ in 0 }
            for _ in 0..<30 {
                let sink = (low + high) / 2
                pressure = hull.pressure(rotation: turn) { sink - $0.y }
                if pressure.force.y > 106 * 9.81 { high = sink } else { low = sink }
            }
            let centre = turn * V3(0, 0.155, 0)
            return pressure.moment.z - centre.x * 106 * 9.81
        }
        let curve = stride(from: Float(5), through: 60, by: 5).map { ($0, righting($0)) }
        let peak = curve.max { $0.1 < $1.1 }!
        check("rights hardest when heeled", peak.0, 20...35, "degrees")
        check("righting torque at its best", peak.1, 20...40, "N m")
        check("still rights itself", righting(45), 0...30, "N m at 45 degrees")
    }

    static func heading(_ boat: Kayak) -> Float { atan2(boat.forward.x, -boat.forward.z) }

    static func handling() throws {
        /// Degrees turned to the right in `seconds` after a run-up, with nothing but what `ask` sets.
        func turned(_ seconds: Float, wind: Float = 0, from side: Float = 90, _ ask: (inout Controls) -> Void)
            throws -> Float
        {
            let scene = try calm()
            if wind > 0 {
                scene.weather.windSpeed = wind
                scene.weather.windFrom = heading(scene.kayak) * 180 / .pi + side
            }
            scene.controls.drive = 1
            run(scene, 10)
            let start = heading(scene.kayak)
            ask(&scene.controls)
            run(scene, seconds)
            return angleDelta(heading(scene.kayak) - start) * 180 / .pi
        }
        // Half the difference between the edges, so the swing left by the last stroke drops out.
        let right = try turned(9) { $0 = Controls(edge: 1) }
        let left = try turned(9) { $0 = Controls(edge: -1) }
        check("glides away from its low edge", (left - right) / 2, 8...60, "degrees")
        // Wind and waves together, from the right and from the left.
        // https://paddling.com/learn/weathercocking-handling-beam-winds-in-a-sea-kayak
        func upwind(skeg: Float) throws -> Float {
            let right = try turned(15, wind: 7, from: 90) { $0.skeg = skeg }
            let left = try turned(15, wind: 7, from: -90) { $0.skeg = skeg }
            return (right - left) / 2
        }
        check("turns into a beam wind", try upwind(skeg: 0), 12...80, "degrees")
        check("falls off the wind with the skeg down", try upwind(skeg: 1), -45...5, "degrees")

        let breeze = try calm()
        breeze.weather.windSpeed = 4
        breeze.weather.windFrom = heading(breeze.kayak) * 180 / .pi + 90
        breeze.controls.drive = 1
        var heel: Float = 0
        run(breeze, 40) { _ in heel = max(heel, abs(breeze.kayak.heel) * 180 / .pi) }
        check("stays steady in a gentle breeze", heel, 1...25, "degrees")

        // Every stroke into the next: the shaft never jumps, whatever is asked.
        let scene = try calm()
        let asks: [Controls] = [
            Controls(drive: 1), Controls(turn: 1), Controls(slide: -1), Controls(drive: -1),
            Controls(slide: 1), Controls(drive: 1), Controls(turn: -1, rudder: true), Controls(brace: true),
            Controls(edge: -1, brace: true), Controls(slide: 1, brace: true), Controls(drive: 1, sprint: true),
            Controls(),
        ]
        var poses: [PaddlePose] = []
        var arms = ArmExtremes()
        for ask in asks {
            scene.controls = ask
            run(scene, 2.7) { _ in
                poses.append(scene.kayak.paddler.pose)
                arms.watch(scene)
            }
        }
        // A forearm turns 90 degrees from thumb up, wrist and palm a few more.
        check("never wrings a forearm", arms.twist * 180 / .pi, 40...108, "degrees")
        check("never folds an elbow shut", arms.bend * 180 / .pi, 60...146, "degrees")
        check("keeps both hands on the shaft", arms.slip * 1000, 0...4, "mm")
        let tips = poses.map { $0.blade(.left) }
        let speeds = zip(tips.dropFirst(), tips).map { ($0 - $1) * 60 }
        let jolt = zip(speeds.dropFirst(), speeds).map { length($0 - $1) }.max()!
        check("moves the paddle", speeds.map { length($0) }.max()!, 2...10, "m/s")
        check("never jumps between strokes", jolt, 0...2.2, "m/s in a frame")
        check("lifts the shaft over deck and bags", poses.map(roomAboveDeck).min()!, 0...0.3, "m")
    }

    /// Least height of the shaft above what is under it: coaming at 0.28 m, bags on the fore deck at 0.43 m.
    static func roomAboveDeck(_ pose: PaddlePose) -> Float {
        stride(from: Float(-0.6), through: 0.6, by: 0.05).map { along -> Float in
            let p = pose.centre + pose.axis * along
            if abs(p.x) < 0.16, (-1.1 ... -0.6).contains(p.z) { return p.y - 0.43 }
            return abs(p.x) < 0.26 && abs(p.z) < 0.4 ? p.y - 0.28 : 1
        }.min()!
    }

    static func capsizes() throws {
        /// Rolls without help, flicking the hips up or not once the blade sweeps. Returns the heel left, in degrees.
        func rolled(flick: Bool) throws -> Float {
            let scene = try calm()
            scene.controls.assist = 0
            scene.controls.roll = true
            var under: Float = 0
            run(scene, 7) { _ in
                under = max(under, abs(scene.kayak.heel))
                guard let roll = scene.kayak.paddler.roll else { return }
                scene.controls.edge = flick && roll.stage == .sweep && roll.clock > 0.05 ? roll.side.sign : 0
            }
            check("goes right under", under * 180 / .pi, 150...180, "degrees")
            return abs(scene.kayak.heel) * 180 / .pi
        }
        check("rolls up with a hip flick", try rolled(flick: true), 0...25, "degrees")
        check("stays down without one", try rolled(flick: false), 60...180, "degrees")

        let scene = try calm()
        scene.controls.roll = true
        run(scene, 1.5)
        scene.controls = Controls(exit: true)
        run(scene, 1)
        check("leaves the boat", scene.kayak.crew == .aboard ? 0 : 1, 1...1, "")
        scene.controls = Controls()
        run(scene, 20)
        check("climbs back in", scene.kayak.crew == .aboard ? 1 : 0, 1...1, "")
        check("sits upright again", abs(scene.kayak.heel) * 180 / .pi, 0...5, "degrees")
        scene.controls = Controls(drive: 1)
        run(scene, 20)
        check("paddles a flooded boat slowly", scene.kayak.speed, 0.8...1.7, "m/s")
        check("still holds the water", scene.kayak.bilge.litres, 35...60, "litres")
        scene.controls = Controls()
        run(scene, 120)
        check("is pumped dry at rest", scene.kayak.bilge.litres, 0...0, "litres")
    }
}

/// The furthest any arm joint went, and any hand from its grip.
private struct ArmExtremes {
    var twist: Float = 0
    var bend: Float = 0
    var slip: Float = 0

    mutating func watch(_ scene: Scene) {
        let body = scene.body
        let pose = body.paddle
        for side in Side.allCases {
            func place(_ bone: Skeleton.Arm) -> V3 { body.places[Skeleton.index(side, bone)] }
            let angles = ArmAngles(
                side, chest: body.turns[Skeleton.Trunk.chest.rawValue], upper: place(.elbow) - place(.shoulder),
                lower: place(.hand) - place(.elbow),
                thumb: body.turns[Skeleton.index(side, .hand)].act([-side.sign, 0, 0]))
            twist = max(twist, abs(angles.twist))
            bend = max(bend, angles.bend)
            let grip = Skeleton.shaft + V3(side.sign * PaddlePose.gripReach, 0, 0)
            let palm =
                place(.hand) + body.turns[Skeleton.index(side, .hand)].act(grip - body.skeleton[side, .hand])
            slip = max(slip, distance(palm, pose.grip(side)))
        }
    }
}
