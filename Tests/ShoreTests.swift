import EngineCore
import Foundation
import simd

/// What stands and floats along the shore, met by the kayak.
extension Trials {
    static func shore() throws {
        let under = try calm()
        under.kayak.reset(at: [3704, -2298], heading: .pi)
        under.controls.drive = 1
        var strike: Float?
        run(under, 8) { _ in
            if strike == nil, let hit = under.moorings.knock, hit.rock { strike = hit.place.z }
        }
        check("bow clears the Giessbach roof and hits its toe", strike ?? 0, -2290.5 ... -2288.5, "m south")

        // The headland does not face north, so its slices are turned.
        let corner = try calm()
        corner.kayak.reset(at: [3931.8, -2333], heading: atan2(-0.4, -0.92))
        corner.controls.drive = 1
        var struck: SIMD2<Float>?
        run(corner, 10) { _ in
            if struck == nil, let hit = corner.moorings.knock, hit.rock { struck = [hit.place.x, hit.place.z] }
        }
        let way = (struck ?? .zero) - [3931.8, -2333]
        check("bow strikes the headland", dot(way, [-0.4, 0.92]), 6.5...9.5, "m on")

        let scene = try calm()
        let boat = scene.kayak
        boat.reset(at: [-949, 611], heading: .pi / 2)
        scene.controls.drive = 1
        run(scene, 14)
        check("stops at the jetty", boat.position.x, -944.5 ... -941.5, "m east")

        guard let index = scene.moorings.bodies.firstIndex(where: { $0.model == "RowLake" }) else {
            return check("finds a rowing boat", 0, 1...1, "")
        }
        let rowing = scene.moorings.bodies[index]
        let side = rowing.attitude.act([1, 0, 0])
        let start = rowing.position + side * 5
        boat.reset(at: [start.x, start.z], heading: atan2(-side.x, side.z))
        var shoved: Float = 0
        var sunk: Float = 0
        run(scene, 9) { _ in
            shoved = max(shoved, dot(scene.moorings.bodies[index].position - rowing.position, -side))
            let now = scene.moorings.bodies[index]
            for z in stride(from: Float(-2), through: 2, by: 0.5) {
                let local = now.attitude.inverse.act(boat.point([0, 0.1, z]) - now.position)
                guard abs(local.z) < now.hull.long * 0.7 else { continue }
                sunk = max(sunk, now.hull.wide * 0.94 - abs(local.x))
            }
        }
        check("shoves a rowing boat", shoved, 0.15...4, "m")
        check("bow sinks into it", sunk, -0.1...0.12, "m")

        scene.controls = Controls()
        scene.weather.windSpeed = 8
        run(scene, 90)
        var stray: Float = 0
        var tilt: Float = 0
        for body in scene.moorings.bodies where !body.hull.round {
            // A swinging boat reaches its own length, its line and its buoy's chain from where it was laid.
            stray = max(stray, distance(body.home, [body.position.x, body.position.z]) - 2 * body.hull.long)
            tilt = max(tilt, acos(min(1, body.attitude.act([0, 1, 0]).y)) * 180 / .pi)
        }
        check("moorings hold in a fresh wind", stray, -8...8, "m")
        check("moored boats stay upright", tilt, 0...25, "degrees")

        var steamer = Steamer()
        var shallow: Float = 99
        var room: Float = 99
        let standing = try! Obstacle.standing(scene.lake.folder.deletingLastPathComponent())
        for second in stride(from: Float(0), to: 2700, by: 2) {
            steamer.advance(to: second)
            for along in stride(from: Float(-26), through: 26, by: 13) {
                let place = steamer.place + steamer.ahead * along
                shallow = min(shallow, -scene.lake.height(place.x, place.y))
            }
            for box in steamer.obstacles {
                let corners = [SIMD2<Float>(-1, -1), [-1, 0], [-1, 1], [1, -1], [1, 0], [1, 1]].map {
                    SIMD2(box.position.x, box.position.z) + box.sides.x * box.halfExtents.x * $0.x
                        + box.sides.z * box.halfExtents.z * $0.y
                }
                for wall in standing {
                    room = corners.reduce(room) { min($0, wall.nearest($1).distance) }
                }
            }
        }
        check("the steamer has water under her", shallow, 2.5...300, "m")
        check("the steamer clears the walls", room, 0...50, "m")

        // Somebody rests right on her way out, and later paddles off it.
        let rower = SIMD2<Float>(-690, 240)
        var gap: Float = 999
        var clock: Float = 0
        steamer = Steamer()
        func sail(_ seconds: Float, around boat: SIMD2<Float>) {
            for _ in 0..<Int(seconds * 240) {
                clock += 1.0 / 240
                steamer.watch(for: boat)
                steamer.advance(to: clock)
                gap = min(gap, distance(boat, steamer.place) - Steamer.half)
            }
        }
        sail(160, around: rower)
        check("the steamer stops before a small boat", gap, 5...20, "m")
        check("and lies still", steamer.speed, 0...0.1, "m/s")
        sail(60, around: [-690, 340])
        check("and goes on when the way is free", steamer.speed, 4...6, "m/s")
    }
}
