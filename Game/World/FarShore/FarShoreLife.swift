import EngineCore
import Foundation
import simd

/// A point of light. Mirrors `Lamp` in Shaders/FarShore/FarShore.metal.
struct Lamp {
    var place: V4
    /// Colour times intensity. A negative last value marks one that is given in the world, not above the ground.
    var glow: V4
}

/// What moves and glows across the lake: villages, trains, cars, wings, smoke and lightning.
final class FarShoreLife {
    private struct Lines: Decodable { let valley, rack, road: Track }

    /// Twelve floats a house, as Art/FarShore/bake.py writes them.
    let houses: [Float]
    /// X, Y, Z and kind with seed.
    let lamps: [V4]
    private(set) var storm = Storm()
    private(set) var traffic: ValleyTraffic
    private(set) var air = AirTraffic()
    private(set) var vapours: Vapours
    private(set) var time: Float = 0

    init(assets: URL, lake: LakeSurvey) throws {
        let folder = assets.appendingPathComponent("FarShore")
        func floats(_ name: String) throws -> [Float] {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else {
                throw BuildError.resource("\(name) is missing. Run make assets.")
            }
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        let homes = try floats("Houses.bin")
        houses = homes
        let points = try floats("Lamps.bin")
        lamps = stride(from: 0, to: points.count, by: 4).map {
            V4(points[$0], points[$0 + 1], points[$0 + 2], points[$0 + 3])
        }
        let lines = try JSONDecoder().decode(
            Lines.self, from: Data(contentsOf: folder.appendingPathComponent("Lines.json")))
        traffic = ValleyTraffic(valley: lines.valley, rack: lines.rack, road: lines.road)
        let village = try JSONDecoder().decode(
            [Float].self, from: Data(contentsOf: folder.appendingPathComponent("Chimneys.json")))
        let hearths = stride(from: 0, to: village.count, by: 3).map {
            V3(village[$0], village[$0 + 1], village[$0 + 2])
        }
        vapours = Vapours(chimneys: Self.stoves(homes), hearths: hearths, lake: lake)
    }

    /// Every so often one of the houses within sight of the launch place still heats with wood.
    private static func stoves(_ homes: [Float]) -> [V3] {
        let near = stride(from: 0, to: homes.count, by: 12).filter {
            homes[$0 + 4] > 7 && homes[$0 + 1] < 260 && abs(homes[$0]) < 5500 && homes[$0 + 2] < -1200
        }
        return stride(from: 0, to: near.count, by: max(1, near.count / 26)).map {
            let home = near[$0]
            return V3(homes[home], homes[home + 1] + homes[home + 7] + 1, homes[home + 2])
        }
    }

    func update(_ dt: Float, _ weather: Weather) {
        time += dt
        traffic.update(dt, weather)
        air.update(dt)
        vapours.update(dt, weather)
        storm.update(dt, now: time, weather: weather)
    }

    /// Brightness of lightning in the clouds now.
    var flash: Float { storm.strike?.glow(at: time) ?? 0 }

    /// How far lamps have come on, 0 to 1. Dusk under heavy cloud starts earlier.
    static func lampsOn(_ weather: Weather) -> Float {
        1 - simd_smoothstep(-0.075, -0.02, weather.sun.y - 0.05 * simd_smoothstep(0.9, 1.3, weather.clouds))
    }

    /// Share of windows with a light behind them.
    static func windowsLit(_ weather: Weather) -> Float {
        let hour = weather.hour < 12 ? weather.hour + 24 : weather.hour
        let evening = 1 - 0.955 * simd_smoothstep(21.9, 25.2, hour)
        let morning = 0.4 * simd_smoothstep(29, 30.6, hour)
        return 0.45 * max(evening, morning) * (1 - simd_smoothstep(-0.09, 0.03, weather.sun.y))
    }

    /// Lights that move: headlights, train lamps, wings.
    func movingLights(_ weather: Weather) -> [Lamp] {
        let dark = Self.lampsOn(weather)
        var lights: [Lamp] = []
        for item in traffic.vehicles(weather) {
            let ahead = -simd_make_float3(item.pose.columns.2)
            let place = simd_make_float3(item.pose.columns.3)
            func shine(_ way: V3, _ height: Float, _ reach: Float, _ color: V3, _ power: Float) {
                let at = place + way * reach + V3(0, height, 0)
                // A headlight is a beam: most of it goes where the vehicle does.
                let facing = max(0, dot(way, normalize(V3(0, 0, 0) - place)))
                lights.append(Lamp(place: V4(at, 1), glow: V4(color * power * (0.06 + 3 * pow(facing, 6)), 0)))
            }
            switch item.vehicle {
            case .car where dark > 0:
                shine(ahead, 0.7, 2.2, V3(1, 0.93, 0.80), 1.5 * dark)
                shine(-ahead, 0.8, 2.2, V3(1, 0.06, 0.02), 0.28 * dark)
            case .cab: shine(ahead, 1.6, 9, V3(1, 0.90, 0.72), 1.1 + 2.4 * dark)
            default: break
            }
        }
        for liner in air.airliners {
            // White strobes flash twice, a second apart from each other. The beacon under the belly is red.
            let beat = time.truncatingRemainder(dividingBy: 1.3)
            let strobe: Float = beat < 0.06 || (beat > 0.16 && beat < 0.22) ? 1 : 0
            let red: Float = beat > 0.7 && beat < 0.82 ? 1 : 0
            let glow = V3(1, 0.97, 0.92) * (9 * strobe + 0.5) + V3(1, 0.05, 0.02) * 5 * red
            lights.append(Lamp(place: V4(liner.position, 1), glow: V4(glow * (0.15 + 0.85 * dark), -1)))
        }
        return lights
    }
}
