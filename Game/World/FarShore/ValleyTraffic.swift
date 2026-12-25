import EngineCore
import simd

/// Trains and cars along the north shore, and the steam train that climbs the Brienzer Rothorn.
struct ValleyTraffic {
    enum Vehicle: Float {
        case car = 0
        case carriage, cab, steamer, coach
    }

    struct Placed {
        let vehicle: Vehicle
        /// Tells apart cars of one kind.
        let number: Int
        let pose: Matrix
        let size: V3
    }

    /// One train on the valley line. It shuttles, and stops for the night at whichever end it reaches.
    private struct Shuttle {
        var clock: Float
        var rests = false
    }

    private let valley, rack, road: Track
    private let eastward, uphill: Haul
    private var shuttles: [Shuttle]
    /// Seconds since each steam train left Brienz.
    private var climbs: [Float]
    private var time: Float = 0
    /// Seven bodies and six half-metre gangways span the 126 m set.
    private static let trainLength: Float = (126 - 6 * 0.5) / 7
    /// Seconds at each end of the valley line.
    private static let turnround: Float = 150
    private static let climbEvery: Float = 2700
    private static let spacing: Float = 610
    private static let summitWait: Float = 900

    init(valley: Track, rack: Track, road: Track) {
        (self.valley, self.rack, self.road) = (valley, rack, road)
        // The survey ends at the last station, so the train must fit in front of it.
        var stops = valley.stops
        stops[0] = 80
        eastward = Haul(stops: stops, speed: 20, pull: 0.5, wait: 40)
        uphill = Haul(stops: [30] + rack.stops.dropFirst().map { $0 - 20 }, speed: 2.6, pull: 0.2, wait: 200)
        let round = 2 * (eastward.duration + Self.turnround)
        // Half a round apart, the two trains always meet at the same station.
        shuttles = [Shuttle(clock: 620), Shuttle(clock: 620 + round / 2)]
        climbs = [900, 900 + Self.climbEvery]
    }

    /// The first train leaves after five and the last one gets in after midnight.
    private func runs(_ hour: Float) -> Bool { hour > 5.2 || hour < 0.4 }
    private func steams(_ weather: Weather) -> Bool {
        weather.hour > 8.4 && weather.hour < 17.6 && weather.rain < 0.6
    }

    mutating func update(_ dt: Float, _ weather: Weather) {
        time += dt
        let half = eastward.duration + Self.turnround
        for index in shuttles.indices {
            let within = shuttles[index].clock.truncatingRemainder(dividingBy: half)
            let atEnd = within < 1 || within > eastward.duration
            shuttles[index].rests = atEnd && !runs(weather.hour)
            if !shuttles[index].rests { shuttles[index].clock += dt }
        }
        let day = 2 * uphill.duration + 2 * Self.summitWait
        for index in climbs.indices where steams(weather) || climbs[index] > 1 {
            climbs[index] = (climbs[index] + dt).truncatingRemainder(dividingBy: day)
        }
    }

    private func climber(_ clock: Float) -> (distance: Float, upwards: Bool) {
        let up = uphill.duration + Self.summitWait
        return clock < up
            ? (uphill.distance(after: clock), true)
            : (uphill.distance(after: max(0, uphill.duration - (clock - up))), false)
    }

    /// Middle of each valley train with the way it goes. Two trains pass on separate tracks.
    private var trains: [(distance: Float, backwards: Bool)] {
        let half = eastward.duration + Self.turnround
        return shuttles.map {
            let at = $0.clock.truncatingRemainder(dividingBy: 2 * half)
            return at < half
                ? (eastward.distance(after: at), false)
                : (eastward.distance(after: max(0, eastward.duration - (at - half))), true)
        }
    }

    /// Middle of each valley train, for its sound.
    var trainPlaces: [V3] { trains.map { valley.place($0.distance) } }

    private func cars(_ weather: Weather) -> [(pose: Matrix, number: Int)] {
        let busy = simd_smoothstep(4.5, 7.5, weather.hour) * (1 - 0.75 * simd_smoothstep(20.5, 24, weather.hour))
        let count = Int(road.length / Self.spacing)
        return (0..<(2 * count)).compactMap { index in
            let roll = fract(Float(index) * 0.6180340)
            guard roll < 0.12 + 0.88 * busy else { return nil }
            let back = index % 2 == 1
            let start =
                (Float(index / 2) + 0.8 * fract(roll * 7.3)) * Self.spacing + time * (15 + 3 * fract(roll * 13.7))
            let along = start.truncatingRemainder(dividingBy: road.length - 20) + 10
            return (road.pose(back ? road.length - along : along, length: 4, backwards: back, aside: 1.7), index)
        }
    }

    func vehicles(_ weather: Weather) -> [Placed] {
        var all: [Placed] = []
        for (index, train) in trains.enumerated() {
            for unit in 0..<7 {
                let along = train.distance + (Float(unit) - 3) * (Self.trainLength + 0.5)
                let last = unit == 0 || unit == 6
                // Reversing the rear cab also reverses the local right vector.
                let track: Float = index == 0 ? 1.9 : -1.9
                all.append(
                    Placed(
                        vehicle: last ? .cab : .carriage, number: index,
                        pose: valley.pose(
                            along, length: Self.trainLength, backwards: unit == 0,
                            aside: unit == 0 ? -track : track),
                        size: V3(2.65, 3.75, Self.trainLength)))
            }
        }
        for clock in climbs where clock > 1 {
            let at = climber(clock).distance
            // The engine stays below its coaches and pushes them up.
            all.append(
                Placed(vehicle: .steamer, number: 0, pose: rack.pose(at, length: 6.2), size: V3(2.2, 3.3, 6.2)))
            for coach in 0..<2 {
                all.append(
                    Placed(
                        vehicle: .coach, number: coach,
                        pose: rack.pose(at + 8.6 + Float(coach) * 10.4, length: 9.8), size: V3(2.3, 3.0, 9.8)))
            }
        }
        for car in cars(weather) {
            all.append(Placed(vehicle: .car, number: car.number, pose: car.pose, size: V3(1.85, 1.6, 4.5)))
        }
        return all
    }

    /// Where the chimney of each climbing engine was some seconds ago. Going down needs hardly any steam.
    func plumes(_ ago: Float) -> [V3] {
        climbs.compactMap { clock in
            guard clock - ago > 1 else { return nil }
            let now = climber(clock - ago)
            guard now.upwards, now.distance < (rack.stops.last ?? 0) - 40 else { return nil }
            return rack.place(now.distance - 2) + V3(0, 3.6, 0)
        }
    }

    private func fract(_ x: Float) -> Float { x - x.rounded(.down) }
}
