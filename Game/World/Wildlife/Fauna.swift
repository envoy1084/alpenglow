import EngineCore
import Foundation
import simd

/// All animals of the lake. The shore is divided into squares, each settled from its own seed when the player
/// comes near, so the same bay always holds the same life.
final class Fauna {
    private static let square: Float = 80
    private static let reach: Int32 = 4
    /// The lake draws this many disturbances at once.
    private static let mostPushes = 60

    private let settler: Settler
    private var squares: [SIMD2<Int32>: [Band]] = [:]
    private var highlands: [SIMD2<Int32>: [Band]] = [:]
    /// Company at the launch place, whatever the seeds say.
    private let greeters: [Band]
    /// Who came for one moment, and the seconds they stay at least.
    private var guests: [(band: Band, left: Float)] = []
    private var bladeWasIn = [false, false]
    private(set) var creatures: [Creature] = []
    private(set) var swarms: [V4] = []
    private(set) var pushes: [WakeField.Push] = []

    init(_ lake: LakeSurvey, _ forest: Forest, assets: URL) throws {
        settler = Settler(lake: lake, woods: Woods(forest))
        greeters =
            settler.launchLife(Start.all[0].place, Start.all[0].heading)
            + (try settler.perches(assets))
    }

    /// A pair of grebes comes up from a dive here, and goes down again a while later.
    func surface(at place: SIMD2<Float>) {
        let pair = settler.grebes(at: place)
        pair.rise(after: 2.5, dive: 13)
        guests.append((pair, 40))
    }

    /// A trout takes a fly here. It leaps, or leaves nothing but a ring.
    func rise(at place: SIMD2<Float>, leaps: Bool) {
        let fish = settler.riser(at: place)
        fish.rise(leaps: leaps)
        guests.append((fish, 9))
    }

    func pass(_ birds: Passer) { guests.append((birds, 40)) }

    /// A dragonfly looks at the bow.
    func hover(at place: SIMD2<Float>) { guests.append((settler.dragonfly(at: place), 14)) }

    /// The nearest of its kind calls now. Where it is, or nil when none is near.
    func call(_ kind: AnimalKind, within reach: Float, of place: V3) -> V3? {
        guard let animal = nearest(kind, to: place), distance(animal.position, place) < reach else { return nil }
        bands.compactMap { $0 as? Skyfarers }.first { $0.creatures.contains { $0.id == animal.id } }?.call()
        return animal.position
    }

    /// A heron, or ducks on the water, take off in front of who comes near. Where they were, or nil.
    func flush(_ heron: Bool, before eye: V3, towards way: V3) -> V3? {
        let near = bands.compactMap { band -> (band: Shy, gap: Float)? in
            guard let shy = band as? Shy, shy.canFlee, heron == (band is BankBird) else { return nil }
            let off = band.middle - eye
            let gap = length(off)
            return gap > 14 && gap < 90 && dot(off / gap, way) > 0.64 ? (shy, gap) : nil
        }
        guard let nearest = near.min(by: { $0.gap < $1.gap }) else { return nil }
        let place = nearest.band.middle
        nearest.band.flee(from: SIMD2(eye.x, eye.z))
        return place
    }

    private var bands: [Band] { greeters + guests.map(\.band) + squares.values.joined() }

    /// For the sound of the world.
    var animals: [Animal] {
        creatures.map { Animal(kind: $0.kind, position: $0.position, calling: $0.calling) }
    }

    func nearest(_ kind: AnimalKind, to place: V3) -> Creature? {
        creatures.filter { $0.kind == kind }.min { distance($0.position, place) < distance($1.position, place) }
    }

    func update(_ dt: Float, scene: Scene) {
        let kayak = scene.kayak
        let here = SIMD2(kayak.position.x, kayak.position.z)
        settle(&squares, here, Self.square, Self.reach, settler.shoreLife)
        settle(&highlands, here, 600, 2, settler.highLife)
        let ahead = kayak.forward
        let motion = kayak.attitude.act(kayak.velocity)
        let around = Surroundings(
            lake: scene.lake, swell: scene.swell, time: scene.time, dayOfYear: scene.weather.dayOfYear,
            sun: scene.weather.sun,
            wind: scene.weather.windDirection * scene.weather.windSpeed, rain: scene.weather.rain,
            kayak: kayak.position,
            kayakAhead: normalize(SIMD2(ahead.x, ahead.z) + SIMD2(0, 1e-5)),
            kayakVelocity: SIMD2(motion.x, motion.z),
            boats: scene.crowd.afloat.map { (scene.crowd.boats[$0].spot, scene.crowd.boats[$0].ahead) },
            splashes: splashes(kayak))
        creatures.removeAll(keepingCapacity: true)
        swarms.removeAll(keepingCapacity: true)
        var near: [(Float, WakeField.Push)] = []
        for i in guests.indices { guests[i].left -= dt }
        guests.removeAll { $0.left < 0 && distance($0.band.middle, kayak.position) > ($0.band is Shoal ? 0 : 60) }
        let eye = scene.eye.position
        for band in living(scene.lakeRules.wildlife) {
            // A camera away from the boat wakes what it looks at, too.
            let gap = min(distance(band.middle, kayak.position), distance(band.middle, eye))
            guard gap < band.range else { continue }
            band.update(dt, around)
            creatures += band.creatures
            swarms += band.swarms
            for push in band.pushes {
                let gap = distance(SIMD2(push.place.x, push.place.y), here)
                if gap < WakeField.width / 2 { near.append((gap, push)) }
            }
        }
        pushes = near.sorted { $0.0 < $1.0 }.prefix(Self.mostPushes).map(\.1)
    }

    /// The bands that are about when only a share of them is. The same ones stay away on every visit.
    private func living(_ share: Float) -> [Band] {
        guard share < 1 else { return bands + highlands.values.joined() }
        func chosen(_ bands: [Band], _ key: SIMD2<Int32>) -> [Band] {
            var seed = Seed(value: UInt32(bitPattern: key.x &* 19_349_663 ^ key.y &* 83_492_791))
            _ = seed.next()
            return bands.filter { _ in seed.next() < share }
        }
        return chosen(greeters, .zero) + guests.map(\.band) + squares.flatMap { chosen($0.value, $0.key) }
            + highlands.flatMap { chosen($0.value, $0.key) }
    }

    /// Settle the squares around a place and forget those far behind.
    private func settle(
        _ squares: inout [SIMD2<Int32>: [Band]], _ here: SIMD2<Float>, _ size: Float, _ reach: Int32,
        _ make: (SIMD2<Float>, Float, Seed) -> [Band]
    ) {
        let middle = SIMD2(Int32((here.x / size).rounded(.down)), Int32((here.y / size).rounded(.down)))
        for i in -reach...reach {
            for j in -reach...reach {
                let key = middle &+ SIMD2(i, j)
                guard squares[key] == nil else { continue }
                let mixed = UInt32(bitPattern: key.x &* 73_856_093 ^ key.y &* 19_349_663) &+ UInt32(size)
                var seed = Seed(value: mixed)
                _ = seed.next()
                squares[key] = make((SIMD2(Float(key.x), Float(key.y)) + 0.5) * size, size, seed)
            }
        }
        if squares.count > Int((2 * reach + 1) * (2 * reach + 1)) * 2 {
            squares = squares.filter { max(abs($0.key.x - middle.x), abs($0.key.y - middle.y)) <= reach + 1 }
        }
    }

    /// A blade scares fish as it breaks the surface, more so when it slaps.
    private func splashes(_ kayak: Kayak) -> [V4] {
        Side.allCases.compactMap { side in
            let i = side.rawValue
            let wet = kayak.bladeDepth[i] > 0
            defer { bladeWasIn[i] = wet }
            guard wet, !bladeWasIn[i] else { return nil }
            let place = kayak.point(kayak.blade(side))
            return V4(place.x, 0, place.z, min(1, 0.25 + length(kayak.bladeSpeed[i]) * 0.18))
        }
    }
}
