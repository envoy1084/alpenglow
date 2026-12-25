import EngineCore
import Foundation
import simd

/// The Lötschberg on her round: Iseltwald, Giessbach See, back along the far side. Where she is depends on the clock
/// alone, as on a timetable.
struct Steamer {
    /// Metres from her middle to her stem.
    static let half: Float = 27.3
    private static let cruise: Float = 5.6
    private static let pull: Float = 0.09
    private static let stay: Float = 75
    /// From the middle of the wheel to the middle of a float. The water slips back under it.
    private static let wheel: Float = 1.72
    private static let slip: Float = 0.78

    private struct Stop {
        let distance: Float
        let arrives: Float
        let leaves: Float
    }

    private let track: [SIMD2<Float>]
    private let distances: [Float]
    private var stops: [Stop] = []
    private var round: Float = 0

    private(set) var place = SIMD2<Float>.zero
    private(set) var heading: Float = 0
    private(set) var speed: Float = 0
    private(set) var wheelAngle: Float = 0
    /// She sounds her whistle as she casts off and before she comes alongside.
    private(set) var whistling = false
    private var bend: Float = 0

    /// Mooring places alongside the two landings, and the water between. Closed.
    private static let course: [SIMD2<Float>] = [
        [-949.2, 558.5], [-939, 541.3], [-932.3, 515.8], [-885, 440], [-760, 310], [-560, 110], [-250, -170],
        [200, -420],
        [900, -900],
        [2000, -1500], [3000, -1960], [3240, -1960], [3347.8, -2017.6], [3379.6, -2041.9], [3411.8, -2066.2],
        [3560, -2190], [3820, -2480],
        [3900, -2800], [3650, -3010], [3100, -2900], [1500, -2000], [0, -950], [-900, -150], [-1430, 420],
        [-1520, 680],
        [-1390, 800], [-1180, 740], [-1020, 640], [-971, 591.7],
    ]
    private static let landings = [0, 13]
    enum Landing: Int { case iseltwald, giessbach }

    /// Seconds her timetable is ahead of the game's clock. She has just cast off from Iseltwald when it begins.
    private var lead: Float = stay + 25
    /// Where she lies for as long as nobody calls her.
    private var berth: Landing?
    private var time: Float = 0

    /// Lies at a landing until she is sent off.
    mutating func rest(at landing: Landing) {
        berth = landing
        advance(to: time)
    }

    /// Goes by her timetable again, from where she lies.
    mutating func castOff() {
        guard let berth else { return }
        lead = stops[berth.rawValue].leaves - 4 - time
        self.berth = nil
    }

    init() {
        let points = Self.course
        var line: [SIMD2<Float>] = []
        var marks: [Int] = []
        for i in points.indices {
            func at(_ offset: Int) -> SIMD2<Float> { points[(i + offset + points.count) % points.count] }
            if Self.landings.contains(i) { marks.append(line.count) }
            // Centripetal spacing keeps the curve from swinging wide where the marks are close together.
            var knots: [Float] = [0]
            for j in -1..<2 { knots.append(knots[knots.count - 1] + sqrt(distance(at(j), at(j + 1)))) }
            let steps = max(2, Int(distance(at(0), at(1)) / 4))
            for step in 0..<steps {
                let t = knots[1] + (knots[2] - knots[1]) * Float(step) / Float(steps)
                func mix(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ low: Float, _ high: Float) -> SIMD2<Float> {
                    a + (b - a) * ((t - low) / (high - low))
                }
                let first = mix(at(-1), at(0), knots[0], knots[1])
                let second = mix(at(0), at(1), knots[1], knots[2])
                let third = mix(at(1), at(2), knots[2], knots[3])
                line.append(
                    mix(
                        mix(first, second, knots[0], knots[2]), mix(second, third, knots[1], knots[3]), knots[1],
                        knots[2]
                    ))
            }
        }
        line.append(line[0])
        var sums: [Float] = [0]
        for (a, b) in zip(line, line.dropFirst()) { sums.append(sums[sums.count - 1] + distance(a, b)) }
        track = line
        distances = sums
        var clock: Float = 0
        for (i, mark) in marks.enumerated() {
            stops.append(Stop(distance: sums[mark], arrives: clock, leaves: clock + Self.stay))
            let next = i + 1 < marks.count ? sums[marks[i + 1]] : sums[sums.count - 1]
            clock += Self.stay + Self.passage(next - sums[mark])
        }
        round = clock
        advance(to: 0)
    }

    private static func passage(_ length: Float) -> Float { length / cruise + cruise / pull }

    /// Seconds since the game began.
    mutating func advance(to time: Float) {
        self.time = time
        var clock = (time + lead).truncatingRemainder(dividingBy: round)
        if clock < 0 { clock += round }
        if let berth { clock = stops[berth.rawValue].arrives + 10 }
        let index = stops.lastIndex { $0.arrives <= clock } ?? 0
        let stop = stops[index]
        let end = index + 1 < stops.count ? stops[index + 1].distance : distances[distances.count - 1]
        let length = end - stop.distance
        let whole = Self.passage(length)
        let t = max(0, clock - stop.leaves)
        let ramp = Self.cruise / Self.pull
        let done: Float
        if t < ramp {
            speed = Self.pull * t
            done = speed * t / 2
        } else if t < whole - ramp {
            speed = Self.cruise
            done = Self.cruise * (t - ramp / 2)
        } else {
            let rest = max(0, whole - t)
            speed = Self.pull * rest
            done = length - speed * rest / 2
        }
        let left = whole - t
        whistling = clock > stop.leaves - 3 && t < 1 || left < 70 && left > 67
        let travelled = stop.distance + done
        let here = spot(travelled)
        let bow = spot(travelled + 14)
        let stern = spot(travelled - 14)
        let way = normalize(bow - stern)
        place = here
        heading = atan2(way.x, -way.y)
        let before = here - stern
        let after = bow - here
        bend =
            asin(
                max(
                    -1,
                    min(
                        1,
                        (before.x * after.y - before.y * after.x)
                            / (max(1e-4, simd_length(before) * simd_length(after)))))) / 14
        wheelAngle = (travelled / (Self.wheel * Self.slip)).truncatingRemainder(dividingBy: 2 * .pi)
    }

    private func spot(_ travelled: Float) -> SIMD2<Float> {
        let total = distances[distances.count - 1]
        let along = (travelled + total).truncatingRemainder(dividingBy: total)
        var low = 0
        var high = distances.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if distances[middle] <= along { low = middle } else { high = middle }
        }
        let part = (along - distances[low]) / max(1e-4, distances[high] - distances[low])
        return track[low] + (track[high] - track[low]) * part
    }

    var ahead: SIMD2<Float> { SIMD2(sin(heading), -cos(heading)) }
    var wash: Wash { Wash(stem: place + ahead * Self.half, ahead: ahead, speed: speed, bend: bend) }

    /// Her hull in three boxes, and the wheel boxes that overhang it.
    var obstacles: [Obstacle] {
        let boxes: [(V3, V3)] = [
            (V3(0, 0.4, 0), V3(3.5, 1.9, 15)), (V3(0, 0.6, -20), V3(1.7, 2.1, 6)),
            (V3(0, 0.6, 20), V3(2.4, 2.1, 6)),
            (V3(0, 1.7, 1), V3(6.4, 1.6, 7)),
        ]
        let right = SIMD2(-ahead.y, ahead.x)
        return boxes.map { middle, half in
            let at = place + right * middle.x - ahead * middle.z
            return Obstacle(
                position: V3(at.x, middle.y, at.y), halfExtents: half, heading: heading,
                velocity: V3(ahead.x, 0, ahead.y) * speed)
        }
    }
}
