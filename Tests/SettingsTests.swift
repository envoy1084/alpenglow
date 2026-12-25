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
        check(
            "and leaves out the rest", read.display.frameLimit == Settings().display.frameLimit ? 1 : 0, 1...1, "")

        var idle: [String] = []
        // How bright the brightest light is only counts on a display that goes beyond white.
        var usual = Settings()
        usual.display.highRange = true
        for row in SettingRow.graphics + SettingRow.drawing + SettingRow.picture {
            let effects = [1, -1].map { by in
                var next = usual
                row.step(&next, by)
                return result(next)
            }
            if effects.allSatisfy({ $0 == result(usual) }) { idle.append(row.title) }
        }
        if !idle.isEmpty { print("  nothing comes of \(idle.joined(separator: ", "))") }
        check("picture rows that change nothing", Float(idle.count), 0...0, "")
        var lens = Settings()
        check("a little blur at first", Finish(lens, headroom: 1).blur, 0.5...0.5, "")
        lens.graphics.motionBlur = 1
        lens.reading.reduceMotion = true
        check("less movement keeps a fast stroke sharp", Finish(lens, headroom: 1).blur, 0...0, "")
        lens.reading.reduceMotion = false
        check("the chosen shutter comes back", Finish(lens, headroom: 1).blur, 1...1, "")
        lens.choose(.low)
        check("the smooth look skips blur", Finish(lens, headroom: 1).blur, 0...0, "")
        looks()
        drawnShare()
        try lakeSettings()
        bindings()
        try reader()
    }

    /// Everything the renderer, the lens, the loader and the window take from the settings.
    private static func result(_ settings: Settings) -> [String] {
        let display = settings.display
        return [
            "\(GraphicsQuality(settings.graphics, display))", "\(Finish(settings, headroom: 2))",
            "\(settings.graphics.texturesHalved) \(settings.graphics.depthOfField)",
            "\(display.frameLimit.rate(on: 120)) \(display.fullScreen) \(display.verticalSync)",
            "\(display.highRange) \(display.highRange ? display.highlights : 0) \(display.frames)",
        ]
    }

    /// The four looks are what they promise, and what the player chose alone stays.
    private static func looks() {
        typealias Level = Settings.Graphics.Level
        func quality(_ level: Level) -> (GraphicsQuality, Settings) {
            var settings = Settings()
            settings.choose(level)
            return (GraphicsQuality(settings.graphics, settings.display), settings)
        }
        check("the usual look", Settings().look == .high ? 1 : 0, 1...1, "")
        for (richer, poorer) in [(Level.medium, Level.low), (.high, .medium), (.ultra, .high)] {
            let ((a, _), (b, _)) = (quality(richer), quality(poorer))
            // More to draw in every part, and never less.
            let pairs: [(Float, Float)] = [
                (a.drawn.lowerBound, b.drawn.lowerBound), (a.drawn.upperBound, b.drawn.upperBound),
                (Float(a.rebuiltWidth), Float(b.rebuiltWidth)), (a.mirrorShare, b.mirrorShare),
                (Float(-a.mirrorInterval), Float(-b.mirrorInterval)),
                (Float(a.shadowTexels), Float(b.shadowTexels)),
                (Float(-a.bankShadowInterval), Float(-b.bankShadowInterval)), (a.treeReach, b.treeReach),
                (a.treeShare, b.treeShare), (a.groundReach, b.groundReach), (a.buildingReach, b.buildingReach),
                (Float(a.waterCells), Float(b.waterCells)), (Float(a.waterGrids.wake), Float(b.waterGrids.wake)),
                (Float(a.waterGrids.ripples), Float(b.waterGrids.ripples)),
                (Float(a.waterGrids.caustics), Float(b.waterGrids.caustics)), (a.sprayShare, b.sprayShare),
                (Float(a.cloudWidth), Float(b.cloudWidth)),
                (Float(a.nearLight?.steps ?? 0), Float(b.nearLight?.steps ?? 0)),
            ]
            check("parts of \(richer) below \(poorer)", Float(pairs.filter { $0.0 < $0.1 }.count), 0...0, "")
            check("parts above it", Float(pairs.filter { $0.0 > $0.1 }.count), 9...18, "")
        }
        // A column of sky that no slice covers stays black. The clouds are painted a slice at a time.
        for level in Level.allCases {
            let width = quality(level).0.cloudWidth
            let painted = (0..<CloudLayer.slices).flatMap { CloudLayer.columns(of: width, from: $0, count: 1) }
            check("columns of sky left out on \(level)", painted == Array(0..<width) ? 0 : 1, 0...0, "")
        }
        var own = quality(.low).1
        own.display.frameLimit = .thirty
        own.graphics.filmGrain = 1
        check("a look with another pace and taste keeps its name", own.look == .low ? 1 : 0, 1...1, "")
        own.graphics.shadows = .high
        check("one with other shadows is the player's own", own.look == nil ? 1 : 0, 1...1, "")
        let old = Settings.reading(
            Data(#"{"graphics": {"nearLight": false, "shadows": "low"}, "display": {"frameLimit": "sixty"}}"#.utf8)
        )
        let isKept =
            old.graphics.nearLight == .off && old.graphics.shadows == .low && old.display.frameLimit == .sixty
        check("choices from an earlier version stay", isKept ? 1 : 0, 1...1, "")

        // The slowest Macs get the lightest look, and a faster one never less than a slower.
        let found = stride(from: 90.0, through: 4, by: -2).map { time in
            var settings = Settings()
            settings.suit(time, refresh: 120)
            return Level.allCases.firstIndex(of: settings.look!)! * 100 + settings.display.frameLimit.rate(on: 120)
        }
        check("the look of a slow Mac", Float(found.first!), 60...60, "")
        check("the look of a fast one", Float(found.last!), 360...360, "")
        var slow = Settings()
        slow.display.pace = 24
        slow.suit(24, refresh: 120)
        let isWarned = slow.stutters(on: 120)
        slow.choose(.ultra)
        slow.display.frameLimit = .sixty
        check(
            "a word of warning for too much, and only then", !isWarned && slow.stutters(on: 120) ? 1 : 0, 1...1, ""
        )
        let looks = found.map { $0 / 100 }
        check("faster Macs with a poorer look", Float(zip(looks, looks.dropFirst()).filter(>).count), 0...0, "")
        check("forty on a display of 60", Float(Settings.Display.FrameLimit.forty.rate(on: 60)), 30...30, "")
        let eighty = Settings.Display.FrameLimit.eighty
        check(
            "eighty where a picture can stay half a beat longer", Float(eighty.rate(on: 120, step: 1 / 240)),
            80...80, "")
        check("eighty where it cannot", Float(eighty.rate(on: 120)), 60...60, "")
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

extension SettingRow {
    /// One step up or down. Choices go round, amounts stop at their ends.
    fileprivate func step(_ settings: inout Settings, _ by: Int) {
        switch kind {
        case .flag(let path): settings[keyPath: path].toggle()
        case .amount(let path, let range, let step, _):
            let steps = ((settings[keyPath: path] - range.lowerBound) / step).rounded() + Float(by)
            settings[keyPath: path] = min(range.upperBound, max(range.lowerBound, range.lowerBound + steps * step))
        case .choice(let names, let get, let set):
            let now = get(settings)
            set(&settings, now < 0 ? 0 : (now + by + names.count) % names.count)
        }
    }
}
