import EngineCore
import simd

/// What can be heard when this particular animal moves or opens its bill.
extension AnimalKind {
    var voice: String {
        switch self {
        case .mallard, .duckling: "Mallard"
        case .coot: "Coot"
        case .grebe: "Grebe"
        case .goosander, .sawbillChick: "Goosander"
        case .tufted: "Tufted"
        case .heron: "Heron"
        case .cormorant: "Cormorant"
        case .gull: "Gull"
        case .kite: "Kite"
        case .swallow: "Swallow"
        case .wagtail: "Wagtail"
        case .finch: "ChaffinchCall"
        case .chough: "Chough"
        case .raven: "Raven"
        case .goldenEagle: "GoldenEagle"
        case .cragMartin: "CragMartin"
        case .alpineSwift: "AlpineSwift"
        case .kingfisher: "Kingfisher"
        case .cow, .goat: "CowBell"
        case .chamois: "Pebbles"
        case .swan, .dragonfly, .butterfly: "Wings"
        case .whitefish, .brienzlig, .perch, .roach, .bleak, .dace, .bullhead, .trout, .pike, .burbot, .minnow,
            .char, .chub:
            "Blade0"
        }
    }
}

/// Short calls go with the animal's gesture. The longer dawn chorus belongs to Wildlife.
final class AnimalVoices {
    private let board: SoundBoard
    private let clips: [AnimalKind: [Clip]]
    private let splashes: [Clip]
    private var noise = Noise(626)
    private var active: Set<Int> = []
    private var wet: Set<SIMD2<Float>> = []
    private var pause: Float = 0
    private var next: [AnimalKind: Float] = [:]
    private var time: Float = 0

    init(_ board: SoundBoard) throws {
        self.board = board
        clips = try Dictionary(
            uniqueKeysWithValues: AnimalKind.allCases.map { ($0, try board.library.all($0.voice)) })
        splashes = try board.library.all("Blade2")
    }

    func update(_ creatures: [Creature], _ pushes: [WakeField.Push], listener: V3, night: Float = 0, _ dt: Float) {
        guard dt > 0 else { return }
        // Keep incidental voices as quiet as the bed on still nights, even just off the bow.
        let level = 1 - 0.75 * night
        time += dt
        pause -= dt
        var now: Set<Int> = []
        for animal in creatures {
            let gap = simd_distance_squared(animal.position, listener)
            guard gap < 320 * 320 else { continue }
            let kind = animal.kind
            var gain: Float = 0.20
            var near: Float = 7
            var pace: Float = 1
            var interval: Float = 8
            switch animal.gesture {
            case .fish: continue
            case .grazer(let pose):
                guard animal.calling, kind != .chamois || pose.stride > 0.1 else { continue }
                if kind == .goat { pace = 1.35 }
                near = 18
            case .insect(let beat, _):
                guard gap < 1.5, sin(beat) > 0 else { continue }
                (gain, near, pace, interval) = (0.012, 0.24, 2, 1.5)
            case .bird(let pose):
                if kind == .swan {
                    guard pose.swing > 0.18, sin(pose.beat) < 0, gap < 120 * 120 else { continue }
                    (gain, near, interval) = (0.27, 10, 0.25)
                } else {
                    guard animal.calling, animal.position.y > -0.2 else { continue }
                    if kind == .duckling || kind == .sawbillChick { pace = 1.55 }
                    if kind == .raven || kind == .goldenEagle { near = 22 }
                }
            }
            now.insert(animal.id)
            guard !active.contains(animal.id), time >= next[kind, default: 0], pause <= 0,
                let bank = clips[kind]
            else { continue }
            let strong = kind == .raven || kind == .coot || kind == .heron || kind == .chough
            board.play(
                Shot(
                    clip: bank.any(&noise), group: .wildlife, place: animal.position,
                    gain: level * gain * min(1, sqrt(gap) / (near * 1.5)), pace: pace * noise.between(0.95, 1.05),
                    near: near, delay: sqrt(gap) / 343, reflect: strong))
            next[kind] = time + interval
            pause = kind == .swan ? 0.05 : 0.65
        }
        active = now
        ripples(pushes, level)
    }

    /// Ripple pushes stay in the wake for several frames. Only the first downstroke makes a sound.
    private func ripples(_ pushes: [WakeField.Push], _ level: Float) {
        var now: Set<SIMD2<Float>> = []
        for push in pushes where push.force.x < 0 && push.force.w > 0 {
            let p = SIMD2(push.place.x, push.place.y)
            guard now.insert(p).inserted, !wet.contains(p) else { continue }
            let speed = -push.force.x * 0.5
            guard let bank = speed > 0.48 ? splashes : clips[.trout] else { continue }
            board.play(
                Shot(
                    clip: bank.any(&noise), group: .wildlife, place: [p.x, 0, p.y],
                    gain: level * min(0.19, 0.12 * speed), pace: noise.between(0.95, 1.16), near: 2.6))
        }
        wet = now
    }
}
