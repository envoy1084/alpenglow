import EngineCore
import Foundation
import simd

/// What a player relies on when they dress the boat: weight counts, water comes in, and nothing is in the way.
extension Trials {
    static func outfit() throws {
        try weights()
        try cockpit()
        try paddles()
        try figures()
        try mounts()
        try keeping()
    }

    private static func worn(_ change: (inout Outfit) -> Void) throws -> Scene {
        let scene = try calm()
        change(&scene.kayak.outfit)
        return scene
    }

    private static func weights() throws {
        let bare = try worn { $0.gear = [] }
        let usual = try worn { _ in }
        check("all gear off lightens the boat", usual.kayak.body.mass - bare.kayak.body.mass, 7.1...7.2, "kg")
        bare.restart()
        check("and it stays off after a new start", usual.kayak.body.mass - bare.kayak.body.mass, 7.1...7.2, "kg")

        func settled(_ change: (inout Outfit) -> Void) throws -> (height: Float, bow: Float) {
            let scene = try worn(change)
            run(scene, 8)
            return (scene.kayak.position.y, scene.kayak.forward.y * 180 / .pi)
        }
        let light = try settled { _ in }
        let stern = try settled { $0.rear = 25 }
        let bow = try settled { $0.front = 25 }
        // 25 kg on a waterplane of about 1.8 square metres.
        check("25 kg push the boat down", (light.height - stern.height) * 100, 0.8...2.5, "cm")
        check("in the stern they lift the bow", stern.bow - light.bow, 0.5...4, "degrees")
        check("in the bow they lower it", bow.bow - light.bow, -4 ... -0.5, "degrees")
    }

    private static func cockpit() throws {
        func capsized(_ change: (inout Outfit) -> Void) throws -> Scene {
            let scene = try worn(change)
            scene.controls.roll = true
            run(scene, 1.6)
            return scene
        }
        check("a spray deck keeps the water out", try capsized { _ in }.kayak.bilge.litres, 0...0, "litres")
        let open = try capsized { $0.sprayDeck = false }
        check("an open cockpit fills upside down", open.kayak.bilge.litres, 15...60, "litres")

        func emptied(_ change: (inout Outfit) -> Void) throws -> Float {
            let scene = try capsized(change)
            scene.controls = Controls(exit: true)
            run(scene, 1)
            scene.controls = Controls()
            run(scene, 120)
            return scene.kayak.bilge.litres
        }
        check("two minutes with a pump", try emptied { _ in }, 0...0, "litres left")
        check("and without one", try emptied { $0.gear.remove(.bilgePump) }, 20...44, "litres left")
    }

    private static func paddles() throws {
        func speed(_ drive: Float, _ change: (inout Outfit) -> Void) throws -> Float {
            let scene = try worn(change)
            scene.controls.drive = drive
            run(scene, 14)
            var sum: Float = 0
            run(scene, 12) { _ in sum += abs(scene.kayak.speed) / 720 }
            return sum
        }
        let touring = try speed(1) { _ in }
        check("a wing blade drives harder", try speed(1) { $0.paddle = .wing } / touring, 1.02...1.2, "times")
        check(
            "a Greenland paddle keeps up", try speed(1) { $0.paddle = .greenland } / touring, 0.85...1.03, "times")
        let long = try worn { $0.paddleLength = 2.4 }
        run(long, 1)
        check(
            "a longer paddle puts its blades further apart",
            simd_distance(long.kayak.blade(.left), long.kayak.blade(.right)), 1.97...1.99, "m")
        let back = try speed(-1) { _ in }
        check("a wing is weak in reverse", try speed(-1) { $0.paddle = .wing } / back, 0.6...0.95, "times")
    }

    /// The boat page promises these figures, so the boat on the water must keep them.
    private static func figures() throws {
        let outfits: [(name: String, outfit: Outfit)] = [
            ("the usual boat", Outfit()), ("a loaded tour boat", Outfit.presets[2].outfit),
            ("a wing boat", Outfit.presets[3].outfit),
            (
                "a long Greenland paddle",
                {
                    var outfit = Outfit.presets[4].outfit
                    outfit.paddleLength = 2.4
                    outfit.front = 25
                    return outfit
                }()
            ),
        ]
        let usual = try worn { _ in }
        run(usual, 6)
        for (name, outfit) in outfits {
            let scene = try worn { $0 = outfit }
            run(scene, 6)
            let told = Handling(outfit)
            check(
                "\(name) lies as deep as told",
                (usual.kayak.position.y - scene.kayak.position.y) * 100 - told.sinkage, -0.3...0.3, "cm off")
            scene.controls.drive = 1
            run(scene, 14)
            var sum: Float = 0
            run(scene, 12) { _ in sum += abs(scene.kayak.speed) / 720 }
            check("\(name) is as fast as told", sum / told.speed, 0.94...1.06, "times")
        }
    }

    /// Elbows and forearms pass beside the cockpit, the shaft and the lower blade over the foredeck.
    private static func mounts() throws {
        let deck = try parts("Kayak").filter { $0.with.isEmpty }.flatMap(\.points)
        var tops: [SIMD2<Int>: Float] = [:]
        func cell(_ p: V3) -> SIMD2<Int> { SIMD2(Int((p.x * 50).rounded()), Int((p.z * 50).rounded())) }
        for p in deck { tops[cell(p)] = max(tops[cell(p)] ?? -1, p.y) }
        func deckHeight(_ p: V3) -> Float {
            let c = cell(p)
            return (-1...1).flatMap { i in (-1...1).compactMap { tops[c &+ SIMD2(i, $0)] } }.max() ?? 0
        }
        var seen: Set<String> = []
        for part in try ["Kayak", "DeckGear", "DeckCords", "ExtraGear"].flatMap(parts) {
            seen.formUnion(part.with)
            // The ropes along the edge are part of the boat and hang where hands reach for them.
            guard !part.with.isEmpty || !part.without.isEmpty, part.with != [Gear.deckLines.part] else { continue }
            let inTheWay = part.points.filter { p in
                let beside = (-0.35...0.30).contains(p.z) && abs(p.x) > 0.22
                let ahead = (-0.90 ... -0.35).contains(p.z) && p.y > 0.30
                return (beside || ahead) && p.y > deckHeight(p) + 0.03
            }
            if let worst = inTheWay.max(by: { $0.y < $1.y }) {
                check("\(part.with) stands in the way at \(worst)", Float(inTheWay.count), 0...0, "points")
            }
        }
        // The tow line is a model of its own.
        let unseen = Gear.allCases.filter { $0 != .towLine && !seen.contains($0.part) }
        check("gear that shows nowhere", Float(unseen.count), 0...0, unseen.map(\.title).joined(separator: ", "))
    }

    private static func keeping() throws {
        var book = OutfitBook()
        for preset in Outfit.presets {
            book.worn = preset.outfit
            book.keep()
        }
        let back = try JSONDecoder().decode(OutfitBook.self, from: JSONEncoder().encode(book))
        check("outfits come back after a restart", back == book ? 1 : 0, 1...1, "")
        book.worn = Outfit()
        book.wear(2)
        check("a kept outfit goes on as it was", book.worn == Outfit.presets[2].outfit ? 1 : 0, 1...1, "")
        let foreign = #"{"worn": {}, "kept": [{"name": "Old", "outfit": {"deck": "plaid", "hull": "sand"}}]}"#
        let old = try JSONDecoder().decode(OutfitBook.self, from: Data(foreign.utf8))
        check(
            "an outfit of another version keeps what is known", old.kept.first?.outfit.hull == .sand ? 1 : 0,
            1...1, "")
    }

    private struct Shape {
        let with, without: [String]
        let points: [V3]
    }

    /// The parts of a baked model with their corners.
    private static func parts(_ name: String) throws -> [Shape] {
        struct Head: Decodable {
            struct Part: Decodable {
                let name: String
                let start, count: Int
            }
            let vertices: Int
            let parts: [Part]
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: "Assets/Models/\(name).model"))
        let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        let head = try JSONDecoder().decode(Head.self, from: data[8..<(8 + length)])
        let (corners, indices) = (8 + length, 8 + length + head.vertices * 24)
        return data.withUnsafeBytes { raw in
            head.parts.map { part in
                let terms = Model.terms(part.name)
                let used = Set(
                    (part.start..<(part.start + part.count)).map {
                        raw.loadUnaligned(fromByteOffset: indices + $0 * 4, as: UInt32.self)
                    })
                return Shape(
                    with: terms.with, without: terms.without,
                    points: used.map {
                        let at = corners + Int($0) * 24
                        return V3(
                            raw.loadUnaligned(fromByteOffset: at, as: Float.self),
                            raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self),
                            raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self))
                    })
            }
        }
    }
}
