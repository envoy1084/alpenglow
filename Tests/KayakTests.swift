import EngineCore
import Foundation
import simd

/// Sea trials on flat, windless water, checked against measured boats. See research/plan/001-alpenglow.md.
@main
enum Trials {
    static var failures = 0

    static func check(_ name: String, _ value: Float, _ range: ClosedRange<Float>, _ unit: String) {
        let good = range.contains(value)
        if !good { failures += 1 }
        print(
            String(
                format: "%@ %@: %.3f %@ (%.3g to %.3g)", good ? "pass" : "FAIL", name, value, unit,
                range.lowerBound, range.upperBound))
    }

    static func calm() throws -> Scene {
        let scene = try Scene(
            LakeSurvey(assets: URL(fileURLWithPath: "Assets")), assets: URL(fileURLWithPath: "Assets"))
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

    static func main() throws {
        try input()
        try tour()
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

        var swell = Swell(wind: 3, direction: [0.85, -0.53])
        let still = (0..<200).map { swell.surface(Float($0) * 3.7, 0).height }
        swell.follow(wind: 9, direction: [0.2, -0.98])
        swell.advance(1.0 / 240)
        let jump = (0..<200).map { abs(swell.surface(Float($0) * 3.7, 0).height - still[$0]) }.max()!
        check("lake keeps its shape when the wind shifts", jump * 100, 0...0.3, "cm")
        let traffic = scene.farShore.traffic
        check("trains neither jump nor speed", topSpeed(of: traffic), 15...21, "m/s")
        try shore()
        if failures > 0 { exit(1) }
    }
}
