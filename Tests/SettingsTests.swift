import EngineMac
import Foundation

/// What a player relies on in the menu: choices last, do something, and never take the controls away.
extension Trials {
    static func settings() throws {
        // Every row one step on, so that nothing is as it was when the game was new.
        var chosen = Settings()
        for row in SettingPage.allCases.flatMap(\.rows) { row.step(&chosen, 1) }
        let file = try JSONEncoder().encode(chosen)
        check("all choices come back after a restart", Settings.reading(file) == chosen ? 1 : 0, 1...1, "")
        // A step on the preset or the hour can be undone by a later row, so each row is asked alone.
        let before = try leaves(Settings())
        var touched: Set<String> = []
        for row in SettingPage.allCases.flatMap(\.rows) {
            for by in [1, -1] {
                var next = Settings()
                row.step(&next, by)
                let after = try leaves(next)
                touched.formUnion(Set(after.keys).union(before.keys).filter { after[$0] != before[$0] })
            }
        }
        let missing = before.keys.filter { !touched.contains($0) }.sorted()
        if !missing.isEmpty { print("  no row for \(missing.joined(separator: ", "))") }
        check("settings nobody can reach", Float(missing.count), 0...0, "")

        let damaged = #"{"display": {"frameLimit": "ninetynine"}, "ride": {"wind": 0.5}, "unheardOf": 3}"#
        let read = Settings.reading(Data(damaged.utf8))
        check("a damaged file keeps what it can say", read.ride.wind, 0.5...0.5, "of the wind")
        check("and leaves out the rest", read.display.frameLimit == .sixty ? 1 : 0, 1...1, "")

        var idle: [String] = []
        for row in SettingRow.graphics where !row.needsRestart && row.title != "Soft background" {
            var up = Settings()
            var down = Settings()
            row.step(&up, 1)
            row.step(&down, -1)
            if picture(up) == picture(Settings()), picture(down) == picture(Settings()) { idle.append(row.title) }
        }
        if !idle.isEmpty { print("  nothing comes of \(idle.joined(separator: ", "))") }
        check("graphics rows that change nothing", Float(idle.count), 0...0, "")
        drawnShare()
        try lakeSettings()
        bindings()
        try reader()
    }

    private static func picture(_ settings: Settings) -> [String] {
        [
            "\(GraphicsQuality(settings.graphics, settings.display))", "\(Finish(settings, headroom: 1))",
        ]
    }

    private static func leaves(_ settings: Settings) throws -> [String: String] {
        func walk(_ object: Any, _ path: String) -> [(String, String)] {
            guard let group = object as? [String: Any] else { return [(path, "\(object)")] }
            return group.flatMap { walk($0.value, path + "." + $0.key) }
        }
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings))
        return Dictionary(uniqueKeysWithValues: walk(object, ""))
    }

    private static func lakeSettings() throws {
        let scene = try calm()
        scene.weather = Weather(.breezy, hour: 12)
        var settings = Settings()
        settings.ride.wind = 0
        settings.ride.current = 0.5
        settings.ride.capsize = false
        scene.adopt(settings)
        scene.restart()
        check("no wind by choice in a breeze", scene.weather.windSpeed, 0...0.01, "m/s")
        let start = scene.kayak.position
        run(scene, 30)
        let drift = scene.kayak.position - start
        check("a current carries the boat west", -drift.x, 10...16, "m in 30 s")
        var most: Float = 0
        for (edge, roll) in [(Float(1), true), (-1, false), (1, false)] {
            scene.controls = Controls(edge: edge, brace: false, roll: roll, assist: 0)
            run(scene, 6) { _ in most = max(most, abs(scene.kayak.heel)) }
        }
        check("a boat that cannot go over does not", most * 180 / .pi, 10...60, "degrees")
    }

    private static func bindings() {
        for mode in Settings.ControlMode.allCases {
            for layout in Layout.allCases {
                let keys = Bindings(mode, layout)
                for device in Bindings.Device.allCases {
                    let used = keys.actions.flatMap { action in keys.triggers(action, device).map { ($0, action) }
                    }
                    let shared = Dictionary(grouping: used, by: \.0).values.filter {
                        $0.count > 1 && Set($0.map(\.1)) != [.photo, .exit]
                    }
                    for users in shared { print("  \(users[0].0.name): \(users.map(\.1.rawValue))") }
                    check("\(mode) \(layout) \(device): keys with two meanings", Float(shared.count), 0...0, "")
                }
            }
        }
        // Someone who binds without looking still has a key for everything, and Escape for the menu.
        var random = SeededNumbers(seed: 7)
        var keys = BindingSets()
        let triggers = Key.allCases.map(Trigger.key) + Trigger.Mouse.allCases.map(Trigger.mouse)
        for _ in 0..<4000 {
            let mode: Settings.ControlMode = random.next(2) == 0 ? .simple : .advanced
            let action = keys[mode].actions[random.next(keys[mode].actions.count)]
            if random.next(3) == 0 {
                keys[mode].clear(action, .hands, place: random.next(2))
            } else {
                _ = keys[mode].bind(action, place: random.next(2), to: triggers[random.next(triggers.count)])
            }
        }
        let bare = Settings.ControlMode.allCases.flatMap { mode in
            keys[mode].actions.filter { keys[mode].triggers($0, .hands).isEmpty && !$0.isExtra }
        }
        check("actions left without a key", Float(bare.count), 0...0, "")
        let escape = Settings.ControlMode.allCases.flatMap { keys[$0].actions(.key(.escape)) }
        check("actions on Escape", Float(escape.count), 0...0, "")
        let back = (try? JSONEncoder().encode(keys)).flatMap {
            try? JSONDecoder().decode(BindingSets.self, from: $0)
        }
        check("keys come back after a restart", back == keys ? 1 : 0, 1...1, "")

        let old = try? JSONDecoder().decode(BindingSets.self, from: Data(#"{"forward": 40, "camera": 8}"#.utf8))
        check(
            "keys of an earlier version still count", old?[.simple].actions(.key(.k)) == [.forward] ? 1 : 0, 1...1,
            "")
    }

    private static func reader() throws {
        let keys = Bindings(.simple)
        var feel = Settings.Hands()
        feel.lean = .toggle
        var actions = ActionReader()
        func press(_ held: Set<Trigger>, _ pad: PadReading = PadReading()) -> ActionReader {
            actions.read({ held.contains($0) }, pad, keys, feel)
            return actions
        }
        _ = press([.key(.q)])
        check("one press keeps leaning", press([]).axis(.leanRight, .leanLeft), -1 ... -1, "")
        _ = press([.key(.e)])
        check("the other side ends it", press([]).axis(.leanRight, .leanLeft), 0...0, "")
        let resting = press([], PadReading(leftStick: [0.1, 0.02], leftTrigger: 0.03))
        check("a worn stick does not steer", resting.axis(.right, .left), 0...0, "")
        check("a stick pushed over does", press([], PadReading(leftStick: [1, 0]))[.right], 0.95...1, "")

        let advanced = Bindings(.advanced)
        actions.release()
        actions.read({ _ in false }, PadReading(rightTrigger: 1, buttons: [.west]), advanced, feel)
        check("a held button turns the pull sideways", DirectWish(actions)[.side, .right], 1...1, "")
    }
}

/// The same numbers on every run.
private struct SeededNumbers {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next(_ count: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int(state >> 33) % count
    }
}
