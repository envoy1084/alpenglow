import EngineCore
import Foundation
import simd

/// Decides who lives in each square of the shore from the depth, the slope and the trees there.
struct Settler {
    let lake: LakeSurvey
    let woods: Woods

    /// A hen with ducklings, a pair of grebes, a heron, a kite and a shoal of whitefish in front of a boat that sets out.
    func launchLife(_ place: SIMD2<Float>, _ course: Float) -> [Band] {
        let way = ahead(course)
        func spot(_ along: Float, _ right: Float) -> SIMD2<Float> {
            place + way * along + SIMD2(-way.y, way.x) * right
        }
        let shoal = spot(7, 2)
        // The shallow edge of the reed bed east of the Iseltwald slip, outside its boat channel.
        let reeds = SIMD2<Float>(-871.5, 527)
        let banks = openBank(around: place)
        let heron = banks.isEmpty ? [] : [heron(on: banks, Seed(value: 21))]
        let sky = spot(40, 35)
        return heron + [
            Skyfarers(
                .kite, model: "Kite", .kite, .soar, count: 1, at: V3(sky.x, 12, sky.y), ceiling: 40, range: 900,
                seed: Seed(value: 9)),
            Raft(
                [Raft.Member(kind: .mallard, model: "MallardHen", habit: .mother)]
                    + Array(repeating: Raft.Member(kind: .duckling, model: "Duckling", habit: .duckling), count: 7),
                at: spot(19, 6), seed: Seed(value: 11)),
            grebes(at: spot(17, -8)),
            Shoal(.whitefish, count: 34, at: shoal, bed: lake.height(shoal.x, shoal.y), seed: Seed(value: 3)),
            Shoal(.pike, count: 1, at: reeds, bed: lake.height(reeds.x, reeds.y), seed: Seed(value: 247)),
        ]
    }

    func grebes(at place: SIMD2<Float>) -> Raft {
        Raft(
            Array(repeating: Raft.Member(kind: .grebe, model: "Grebe", habit: .grebe), count: 2), at: place,
            seed: Seed(value: 5))
    }

    /// One trout just under the surface.
    func riser(at place: SIMD2<Float>) -> Shoal {
        Shoal(.trout, count: 1, at: place, bed: lake.height(place.x, place.y), seed: Seed(value: 17))
    }

    func dragonfly(at place: SIMD2<Float>) -> Band {
        Flutterers(.dragonfly, models: ["Dragonfly"], count: 1, at: V3(place.x, 0, place.y), seed: Seed(value: 23))
    }

    /// Places to stand in the open for a tall bird: a roomy one close by, then others well apart to fly to.
    private func openBank(around place: SIMD2<Float>) -> [V3] {
        let ways = (0..<360).compactMap { turn -> V3? in
            let way = ahead(Float(turn) / 360 * 2 * .pi)
            var last = V3(place.x, -1, place.y)
            for step in 1...90 {
                let p = place + way * Float(step) * 4
                let next = V3(p.x, lake.height(p.x, p.y), p.y)
                if next.y > -0.1 { return edge(last, next, at: -0.12) }
                last = next
            }
            return nil
        }
        let start = V3(place.x, 0, place.y)
        // Under the rim of a crown will do for a refuge.
        let open = ways.filter { canStand($0, clear: -1) }.sorted { distance($0, start) < distance($1, start) }
        for clear in [Float(2), 1, 0] {
            if let first = open.first(where: { canStand($0, clear: clear) }) {
                return [first] + open.filter { distance($0, first) > 40 }.prefix(5)
            }
        }
        return []
    }

    /// Flat enough to stand on, with no bough over it.
    private func canStand(_ p: V3, clear: Float) -> Bool {
        lake.normal(p.x, p.z).y > 0.88 && woods.open(SIMD2(p.x, p.z), clear)
    }

    private func heron(on perches: [V3], _ seed: Seed) -> Band {
        BankBird(
            .heron, model: "Heron", .stalk, .heron, stand: 0.476, wary: 17, perches: perches, range: 320,
            seed: seed)
    }

    /// Life along the lake, for a square of `size` metres.
    func shoreLife(_ middle: SIMD2<Float>, _ size: Float, _ start: Seed) -> [Band] {
        var seed = start
        var bands: [Band] = []
        let spots = (0..<40).map { _ -> V3 in
            let p = middle + SIMD2(seed.next() - 0.5, seed.next() - 0.5) * size
            return V3(p.x, lake.height(p.x, p.y), p.y)
        }
        let wet = spots.filter { $0.y < 0 }
        let dry = spots.filter { $0.y >= 0 }
        func spot(_ low: Float, _ high: Float) -> V3? { wet.first { -$0.y > low && -$0.y < high } }
        bands += fish(seed, wet)
        let coast = !wet.isEmpty && !dry.isEmpty
        bands += rafts(&seed, spot)
        if coast || !wet.isEmpty && seed.chance(0.25) {
            if seed.chance(0.30), let p = spot(0.3, 60) {
                let count = seed.pick(3...7)
                var flock = seed
                let species: (AnimalKind, String, WingHabit) =
                    switch flock.pick(0...4) {
                    case 0, 1: (.cragMartin, "CragMartin", .martin)
                    case 2: (.alpineSwift, "AlpineSwift", .swift)
                    default: (.swallow, "Swallow", .swallow)
                    }
                bands.append(
                    Skyfarers(
                        species.0, model: species.1, species.2, .skim, count: count, at: V3(p.x, 0, p.z),
                        ceiling: 9, range: 160, seed: flock))
            }
            if seed.chance(0.14), let p = spot(0.5, 200) {
                bands.append(
                    Skyfarers(
                        .gull, model: "Gull", .gull, .patrol, count: seed.pick(2...5), at: V3(p.x, 0, p.z),
                        ceiling: 12,
                        range: 320, seed: seed))
            }
        }
        if coast { bands += bank(&seed, wet, dry) }
        bands += land(&seed, dry, coast)
        if coast, seed.chance(0.08), let p = spot(1, 10) {
            bands.append(
                Skyfarers(
                    .kingfisher, model: "Kingfisher", .kingfisher, .skim, count: 1, at: V3(p.x, 0, p.z),
                    ceiling: 1.2, range: 100, seed: seed))
        }
        return bands
    }

    private func fish(_ start: Seed, _ wet: [V3]) -> [Band] {
        var seed = start
        var shoals: [Band] = []
        func add(_ habit: Shoal.Habit, _ count: Int, _ p: V3) {
            shoals.append(Shoal(habit, count: count, at: SIMD2(p.x, p.z), bed: p.y, seed: seed))
        }
        if seed.chance(0.65), let p = wet.first(where: { $0.y < -10 }) {
            add(seed.chance(0.88) ? .brienzlig : .whitefish, seed.pick(24...44), p)
        }
        // Projet Lac counts individuals, not schools. A small school is more likely than a solitary
        // predator for the same catch. Only use places with enough water above the bed.
        func shore(_ habit: Shoal.Habit, _ catchCount: Float, _ group: ClosedRange<Int>, _ deepest: Float) {
            let mean = Float(group.lowerBound + group.upperBound) / 2
            guard seed.chance(catchCount / (17 * mean)) else { return }
            let shallow = habit.depth.lowerBound + habit.clearance + 0.15
            let places = wet.filter { -$0.y > shallow && -$0.y < deepest }
            guard !places.isEmpty else { return }
            let p = places[seed.pick(0...(places.count - 1))]
            add(habit, seed.pick(group), p)
        }
        shore(.perch, 284, 14...26, 6)
        shore(.roach, 253, 12...24, 5)
        shore(.bleak, 176, 16...32, 8)
        shore(.bullhead, 12, 1...2, 4)
        shore(.burbot, 12, 1...2, 25)
        shore(.trout, 5, 1...2, 14)
        shore(.minnow, 3, 5...10, 1.5)
        shore(.pike, 2, 1...1, 3.5)
        shore(.dace, 25, 4...9, 4)
        shore(.char, 1, 1...1, 22)
        shore(.chub, 1, 1...2, 5)
        return shoals
    }

    private func rafts(_ seed: inout Seed, _ spot: (Float, Float) -> V3?) -> [Band] {
        var rafts: [Band] = []
        func add(_ share: Float, _ low: Float, _ high: Float, _ members: (inout Seed) -> [Raft.Member]) {
            guard seed.chance(share), let p = spot(low, high) else { return }
            rafts.append(Raft(members(&seed), at: SIMD2(p.x, p.z), seed: seed))
        }
        let hen = Raft.Member(kind: .mallard, model: "MallardHen", habit: .mallard)
        let drake = Raft.Member(kind: .mallard, model: "MallardDrake", habit: .mallard)
        add(0.14, 0.6, 12) { seed in
            [Raft.Member(kind: .mallard, model: "MallardHen", habit: .mother)]
                + Array(
                    repeating: Raft.Member(kind: .duckling, model: "Duckling", habit: .duckling),
                    count: seed.pick(4...8))
        }
        add(0.28, 0.6, 14) { seed in (0..<seed.pick(2...4)).map { $0 % 2 == 0 ? drake : hen } }
        add(0.26, 0.6, 9) { seed in
            Array(repeating: Raft.Member(kind: .coot, model: "Coot", habit: .coot), count: seed.pick(1...3))
        }
        add(0.22, 4, 60) { seed in
            Array(repeating: Raft.Member(kind: .grebe, model: "Grebe", habit: .grebe), count: seed.pick(1...2))
        }
        add(0.08, 0.8, 8) { _ in Array(repeating: Raft.Member(kind: .swan, model: "Swan", habit: .swan), count: 2)
        }
        add(0.15, 1, 12) { seed in
            [Raft.Member(kind: .goosander, model: "Goosander", habit: .goosander)]
                + Array(
                    repeating: Raft.Member(kind: .sawbillChick, model: "SawbillChick", habit: .chick),
                    count: seed.pick(4...8))
        }
        add(0.19, 1.5, 18) { seed in
            (0..<seed.pick(2...5)).map { i in
                Raft.Member(
                    kind: .tufted, model: i.isMultiple(of: 2) ? "TuftedHen" : "TuftedDrake", habit: .tufted)
            }
        }
        // Off the bank, resting adults keep apart from the broods.
        var pair = seed
        if pair.chance(0.11), let p = spot(12, 50) {
            let adults = [
                Raft.Member(kind: .goosander, model: "GoosanderDrake", habit: .goosander),
                Raft.Member(kind: .goosander, model: "Goosander", habit: .goosander),
            ]
            rafts.append(Raft(adults, at: SIMD2(p.x, p.z), seed: pair))
        }
        return rafts
    }

    /// Halve the way between water and land until the edge is found.
    private func edge(_ wet: V3, _ dry: V3, at height: Float) -> V3 {
        var (low, high) = (wet, dry)
        for _ in 0..<14 {
            var p = (low + high) / 2
            p.y = lake.height(p.x, p.z)
            if p.y < height { low = p } else { high = p }
        }
        return high
    }

    private func bank(_ seed: inout Seed, _ wet: [V3], _ dry: [V3]) -> [Band] {
        var bands: [Band] = []
        func shore(_ height: Float, clear: Float) -> [V3] {
            var places: [V3] = []
            for w in wet.prefix(12) {
                for d in dry.prefix(4) where places.count < 4 {
                    let p = edge(w, d, at: height)
                    if canStand(p, clear: clear) { places.append(p) }
                }
            }
            return places
        }
        for _ in 0..<seed.pick(1...3) {
            let p = edge(wet[seed.pick(0...(wet.count - 1))], dry[seed.pick(0...(dry.count - 1))], at: -0.1)
            bands.append(MidgeDance(at: V3(p.x, 0.9, p.z)))
        }
        let near = shore(-0.12, clear: 1)
        if seed.chance(0.40), !near.isEmpty {
            // Off to the next stretch of bank when disturbed.
            let far = near.map { p -> V3 in
                let along = lake.normal(p.x, p.z)
                let way = SIMD2(-along.z, along.x) / max(0.05, length(SIMD2(along.x, along.z)))
                let q = SIMD2(p.x, p.z) + way * 60
                return V3(q.x, lake.height(q.x, q.y), q.y)
            }.filter { $0.y > -0.4 && $0.y < 3 }
            bands.append(heron(on: near + far, seed))
        }
        let stones = shore(0.15, clear: 0.3)
        if seed.chance(0.6), !stones.isEmpty {
            bands.append(
                BankBird(
                    .wagtail, model: "Wagtail", .run, .wagtail, stand: 0.0545, wary: 6, perches: stones, range: 45,
                    seed: seed))
        }
        if seed.chance(0.45), let p = near.first {
            bands.append(
                Flutterers(
                    .dragonfly, models: ["Dragonfly"], count: seed.pick(1...4), at: V3(p.x, 0, p.z), seed: seed))
        }
        return bands
    }

    private func land(_ seed: inout Seed, _ dry: [V3], _ coast: Bool) -> [Band] {
        var bands: [Band] = []
        if coast, seed.chance(0.7) {
            let trees = dry.prefix(3).flatMap { woods.trees(near: SIMD2($0.x, $0.z), 14) }
            let tops = trees.filter { $0.w > 4 && $0.w < 22 }.prefix(6).map { V3($0.x, $0.y + $0.w * 0.99, $0.z) }
            if tops.count > 1 {
                bands.append(
                    BankBird(
                        .finch, model: "Finch", .sing, .finch, stand: 0.0487, wary: 4, perches: Array(tops),
                        range: 60, seed: seed))
            }
        }
        // Open, gentle ground is pasture.
        let meadow = dry.first { p in
            p.y > 3 && lake.normal(p.x, p.z).y > 0.90 && woods.trees(near: SIMD2(p.x, p.z), 16).isEmpty
        }
        if let meadow {
            if seed.chance(0.25) {
                let goats = seed.chance(0.3)
                let cows = [["CowRed"], ["CowBrown"], ["CowRed", "CowBrown"]][seed.pick(0...2)]
                bands.append(
                    Herd(
                        goats ? .goat : .cow, models: goats ? ["Goat"] : cows,
                        count: seed.pick(4...9), at: meadow, radius: 15, range: 420, seed: seed))
            }
            bands.append(
                Flutterers(
                    .butterfly, models: ["Tortoiseshell", "White"], count: seed.pick(3...7), at: meadow, seed: seed
                ))
        }
        return bands
    }

    /// Soaring birds over the slopes and chamois on the steep pastures below the cliffs, for a square of 600 m.
    func highLife(_ middle: SIMD2<Float>, _ size: Float, _ start: Seed) -> [Band] {
        var seed = start
        var bands: [Band] = []
        let spots = (0..<60).map { _ -> V3 in
            let p = middle + SIMD2(seed.next() - 0.5, seed.next() - 0.5) * size
            return V3(p.x, lake.height(p.x, p.y), p.y)
        }
        if let slope = spots.first(where: { $0.y > 10 && $0.y < 160 }), seed.chance(0.75) {
            let count = seed.pick(1...3)
            var thermal = seed
            let ravens = thermal.chance(0.38)
            bands.append(
                Skyfarers(
                    ravens ? .raven : .kite, model: ravens ? "Raven" : "Kite", ravens ? .raven : .kite,
                    .soar, count: count, at: slope + V3(0, 30, 0), ceiling: 110, range: 900, seed: thermal))
        }
        if let crag = spots.first(where: { $0.y > 250 && lake.normal($0.x, $0.z).y < 0.75 }) {
            bands.append(
                Skyfarers(
                    .chough, model: "Chough", .chough, .soar, count: seed.pick(6...14), at: crag + V3(0, 40, 0),
                    ceiling: 90,
                    range: 1100, seed: seed))
            var ridge = seed
            if ridge.chance(0.18) {
                bands.append(
                    Skyfarers(
                        .goldenEagle, model: "GoldenEagle", .eagle, .soar, count: 1, at: crag + V3(0, 90, 0),
                        ceiling: 175, range: 1400, seed: ridge))
            }
            // Steeper ground is drawn as broken rock that the survey height does not follow.
            let ledge = spots.first {
                $0.y > 150 && $0.y < 700 && (0.88..<0.96).contains(lake.normal($0.x, $0.z).y)
                    && woods.open(SIMD2($0.x, $0.z), 4)
            }
            if let ledge {
                bands.append(
                    Herd(
                        .chamois, models: ["Chamois"], count: seed.pick(1...4), at: ledge, radius: 12, range: 700,
                        seed: seed))
            }
        }
        return bands
    }
}
