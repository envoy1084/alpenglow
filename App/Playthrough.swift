import EngineCore
import EngineMac
import Foundation
import Metal
import simd

/// Plays the whole guided day without a window, from the main menu to the last word, and tells how it went:
/// Alpenglow --playthrough beginner|expert|pad --size 1512x982 [--limit 2400] [--pictures folder] [--sound out.wav]
/// `--lesson 1` learns to paddle first and then goes with her.
/// The beginner reacts late, steers past the mark and rests a lot. The expert calls every stroke with the full
/// controls. The third holds nothing but a controller. Each goes through the real keys and buttons.
@MainActor
final class Playthrough {
    enum Player: String { case beginner, expert, pad }

    static func runIfAsked(resources: URL) throws -> Bool {
        guard let name = Capture.value("playthrough") else { return false }
        guard let player = Player(rawValue: name) else { throw BuildError.resource("No player called \(name).") }
        try ScreenCapture.open(resources) { director, output in
            try Playthrough(player, director, output).run()
        }
        return true
    }

    private let player: Player
    private let director: Director
    private let output: MTLTexture
    private var actions = ActionReader()
    private var random = SystemRandomNumberGenerator()
    private var time: Float = 0
    private var course: Float = 0
    private var restLeft: Float = 0
    private var nextRest: Float = 40
    private var over: Float = 0
    private var falls = 0
    private var slowest: Double = 0
    private var line: String?
    private var chapter = -1
    private var sound: SoundFile?

    private init(_ player: Player, _ director: Director, _ output: MTLTexture) {
        (self.player, self.director, self.output) = (player, director, output)
    }

    private func note(_ text: String) {
        print(String(format: "%5.0f s  %@", time, text))
        fflush(stdout)
    }

    private func run() throws {
        director.settings.ride.choose(player == .beginner ? .calm : player == .pad ? .natural : .expert)
        if player == .expert { director.settings.controlMode = .advanced }
        if let path = Capture.value("sound") {
            sound = try SoundFile(URL(fileURLWithPath: path))
            director.sound?.waitsForDisk = true
        }
        // Captures stand still. `--opening` lets the day begin with its flight, as in the window.
        if Capture.value("opening") != nil { director.interface.isStill = false }
        try openDay()
        let limit = Capture.value("limit").flatMap(Float.init) ?? 2400
        let began = director.world?.scene.kayak.position ?? .zero
        while time < limit, director.interface.stage == .playing || director.interface.stage == .reel {
            try step(began)
            if director.interface.page == .question, director.interface.stage == .paused { try goWithHer() }
            guard let guide = director.journey?.guide, !guide.isFree else { break }
        }
        note(
            "over on stage \(director.interface.stage), page \(director.interface.page.map { "\($0)" } ?? "none")")
        // The day looks back at itself, then offers the way home. The last strokes lead in through the doors.
        press([:])
        var isGoingHome = false
        for _ in 0..<(150 * 60) where director.interface.stage != .menu {
            try advance()
            if time.truncatingRemainder(dividingBy: 20) < 1 / 60 { try picture() }
            if isGoingHome, director.interface.stage == .playing { steerHome() }
            guard !isGoingHome, director.interface.stage == .reel, director.interface.reelWords.canGoHome else {
                continue
            }
            isGoingHome = true
            note("goes home")
            try picture()
            director.reelKey(skips: true, accepts: true)
        }
        for _ in 0..<240 { try advance() }
        try picture()
        let tracks = director.journey
        note(
            "ended on stage \(director.interface.stage), \(Int(tracks?.distance ?? 0)) m, \(falls) falls, "
                + "\(tracks?.rolls ?? 0) rolls, longest tick \(Int(slowest * 1000)) ms")
    }

    /// The lesson is over, and she asks. Yes is the second answer.
    private func goWithHer() throws {
        note("asked: \(director.interface.question?.title ?? "")")
        try picture()
        director.step(.down)
        director.step(.choose)
        for _ in 0..<(60 * 60) where director.interface.stage != .playing { try advance() }
        note("on her way: \(director.interface.stage)")
    }

    /// The way in is the player's own: rows and buttons, not calls.
    private func openDay() throws {
        director.showMenu()
        let isPupil = Capture.value("lesson") != nil
        for press in 0..<8 where director.interface.stage == .menu {
            for _ in 0..<60 { try advance() }
            if director.interface.page == .main { choose(isPupil ? "Learn to paddle" : "Choose a trip") }
            note("press \(press) on \(director.interface.page.map { "\($0)" } ?? "nothing")")
            director.step(player == .pad ? PlayerHands.step(Trigger.Pad.south)! : PlayerHands.step(Key.enter)!)
        }
        for _ in 0..<(60 * 120) where director.interface.stage != .playing {
            try advance()
            if director.interface.stage == .opening, time > 12 {
                director.step(player == .pad ? PlayerHands.step(Trigger.Pad.south)! : PlayerHands.step(Key.enter)!)
            }
        }
        note("on the water: \(director.interface.stage)")
    }

    private func choose(_ title: String) {
        guard let row = director.rows.firstIndex(where: { $0.title == title }) else { return }
        for _ in 0..<director.rows.count where director.interface.row != row { director.step(.down) }
    }

    private func advance() throws {
        let start = Date()
        director.tick(1.0 / 60)
        slowest = max(slowest, Date().timeIntervalSince(start))
        if let sound, let mixer = director.world?.sound.mixer { try sound.add(mixer) }
        time += 1.0 / 60
        if Int(time * 60) % 30 == 0 { RunLoop.main.run(until: Date()) }
    }

    private func step(_ began: V3) throws {
        guard let scene = director.world?.scene, let guide = director.journey?.guide else { return }
        let kayak = scene.kayak
        if guide.chapter != chapter {
            chapter = guide.chapter
            note("chapter \(chapter), \(kayak.paddler.strokes) strokes")
            try picture()
        }
        if guide.line != line {
            line = guide.line
            if let line { note("  \u{201C}\(line)\u{201D}") }
        }
        play(scene, guide)
        try advance()
        if director.momentWanted { try picture() }
        if time.truncatingRemainder(dividingBy: 60) < 1 / 60 {
            try picture()
            note(
                String(
                    format: "  at %.0f, %.0f, %.1f m/s, %d MB", kayak.position.x, kayak.position.z, kayak.speed,
                    (scene.kayak.position == began ? 0 : output.device.currentAllocatedSize / 1_048_576)))
        }
    }

    private func picture() throws {
        for _ in 0..<20 { try director.draw(1.0 / 60, to: output)?.waitUntilCompleted() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        guard let folder = Capture.value("pictures") else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent(
            String(format: "%@-%04d.png", player.rawValue, Int(time)))
        try PictureFile.write(ScreenCapture.compose(director, output, loading: false), to: url)
    }

    // MARK: The hands

    private func play(_ scene: Scene, _ guide: TripGuide) {
        let kayak = scene.kayak
        var wants: [Action: Float] = [:]
        if kayak.capsized {
            if over == 0 {
                falls += 1
                note("went over, balance help \(guide.balance(director.settings.ride.balance))")
            }
            over += 1.0 / 60
            // Who does not know the roll swims after a while.
            if over > 1.5 { wants[over < 12 ? .roll : .exit] = 1 }
        } else if kayak.crew != .aboard {
            if over > 0 { note("swims") }
            over = 0
        } else {
            if over > 0 { note("is up again after \(Int(over)) s") }
            over = 0
            // Once a day somebody goes over on purpose. The roll upright begins with that.
            if falls == 0, time > 300, time < 320, player != .beginner {
                wants[.roll] = 1
            } else {
                paddle(scene, guide, &wants)
            }
        }
        press(wants)
    }

    private func paddle(_ scene: Scene, _ guide: TripGuide, _ wants: inout [Action: Float]) {
        if guide.trip.isLesson, guide.isLearning, practise(guide, kayak: scene.kayak, &wants) { return }
        let isLast = guide.chapter == guide.trip.chapters.count - 1 && !guide.trip.isLesson
        let ahead = isLast ? 1.5 * Float.pi : guide.course ?? guide.next.map { guide.facts.bearing(to: $0.at) }
        // A beginner sees late where the way goes, and not to the degree.
        let quickness: Float = player == .beginner ? 0.012 : 0.2
        if let ahead { course += angleDelta(ahead - course) * quickness }
        let off = ahead == nil ? 0 : angleDelta(course - guide.facts.heading)
        restLeft -= 1.0 / 60
        nextRest -= 1.0 / 60
        if nextRest < 0, player == .beginner {
            restLeft = .random(in: 3...9, using: &random)
            nextRest = .random(in: 25...70, using: &random)
        }
        if guide.prompt == .skeg, !director.strokes.skeg, time.truncatingRemainder(dividingBy: 4) < 1 / 60 {
            let device: Bindings.Device = player == .pad ? .pad : .hands
            note("skeg down with \(director.bindings.triggers(.skeg, device).map { "\($0)" })")
            director.toggleSkeg()
        }
        guard !isLast, restLeft < 0, ahead != nil else {
            if isLast, abs(off) > 0.25 { turn(off, &wants) }
            return
        }
        switch player {
        case .beginner:
            wants[.forward] = 1
            if abs(off) > 0.35 { turn(off, &wants) }
        case .pad:
            wants[.forward] = 0.8
            if abs(off) > 0.06 { turn(min(1, max(-1, off * 2)), &wants) }
        case .expert:
            pull(off, &wants)
        }
    }

    /// Does what a lesson asks, some seconds after the word. False for what paddling on does.
    private func practise(_ guide: TripGuide, kayak: Kayak, _ wants: inout [Action: Float]) -> Bool {
        let isExpert = player == .expert
        let isLate = guide.voice.waits(for: .start) || guide.isTalking
        switch guide.trip.chapters[guide.chapter].id {
        case "look", "glide": return true
        case _ where isLate: return true
        case "back": wants[isExpert ? .pushRight : .back] = 1
        case "left": turn(-1, &wants)
        case "right": turn(1, &wants)
        case "follow":
            let off = angleDelta(guide.facts.bearing(to: guide.post) - guide.facts.heading)
            if isExpert { pull(off, &wants) } else { wants[.forward] = 1 }
            if abs(off) > 0.2, !isExpert { turn(off, &wants) }
        case "lean": wants[isExpert ? .edgeRight : .leanRight] = 0.7
        case "brace":
            wants[isExpert ? .placeSupport : .brace] = 1
            if isExpert { wants[.pullRight] = 1 }
        case "roll": if player != .pad || falls == 0 { wants[.roll] = 1 }
        default: return false
        }
        return true
    }

    /// Both held keep up a rhythm. To turn, one side is tapped again and again.
    private func pull(_ off: Float, within least: Float = 0.2, _ wants: inout [Action: Float]) {
        let taps = time.truncatingRemainder(dividingBy: 1.2) < 0.6
        if off < least, off > -least || taps { wants[.pullRight] = 1 }
        if off > -least, off < least || taps { wants[.pullLeft] = 1 }
    }

    /// In through the doors, bow first.
    private func steerHome() {
        guard let kayak = director.world?.scene.kayak else { return }
        let way = Boathouse.berth - kayak.position
        let off = angleDelta(atan2(way.x, -way.z) - atan2(kayak.forward.x, -kayak.forward.z))
        var wants: [Action: Float] = [:]
        if player == .expert {
            pull(off, within: 0.05, &wants)
        } else {
            wants[.forward] = 0.8
            if abs(off) > 0.05 { turn(off * 2, &wants) }
        }
        press(wants)
    }

    private func turn(_ amount: Float, _ wants: inout [Action: Float]) {
        if player == .expert {
            wants[amount > 0 ? .pullLeft : .pullRight] = 1
            wants[.placeWide] = 1
        } else {
            wants[amount > 0 ? .right : .left] = player == .pad ? max(0.35, abs(amount)) : 1
        }
    }

    /// Finds the key or the part of the controller for each action and holds that.
    private func press(_ wants: [Action: Float]) {
        var keys: Set<Trigger> = []
        var pad = PadReading()
        for (action, amount) in wants where amount > 0 {
            let device: Bindings.Device = player == .pad ? .pad : .hands
            guard let trigger = director.bindings.triggers(action, device).first else {
                // Without a button of its own the roll on a controller is both leans at once.
                if action == .roll { pad.buttons.formUnion([.leftShoulder, .rightShoulder]) }
                continue
            }
            keys.insert(trigger)
            guard case .pad(let part) = trigger else { continue }
            switch part {
            case .rightTrigger: pad.rightTrigger = amount
            case .leftTrigger: pad.leftTrigger = amount
            case .leftStickLeft: pad.leftStick.x = -amount
            case .leftStickRight: pad.leftStick.x = amount
            case .leftStickUp: pad.leftStick.y = amount
            case .leftStickDown: pad.leftStick.y = -amount
            default: pad.buttons.insert(part)
            }
        }
        actions.read(
            { !$0.isPad && keys.contains($0) }, pad, director.bindings, director.settings.hands)
        if director.settings.controlMode == .advanced {
            director.direct = DirectWish(actions)
        } else {
            director.wish = Wish(actions)
        }
    }
}
