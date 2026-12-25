import EngineCore
import Foundation
import simd

/// Says Lena's lines from where she sits. Each recording carries the name of its line: "Morning! I’m Lena." is
/// morning-im-lena.wav.
final class LeadVoice {
    private let board: SoundBoard
    private let library: ClipLibrary
    private var line: String?
    private var clip: Clip?
    private var age: Float = 0
    /// 1 while she speaks. Everything else makes room for her.
    private(set) var presence: Float = 0
    /// How far the sound of this moment opens her mouth, 0 to 1.
    private(set) var openness: Float = 0

    init(_ board: SoundBoard, _ folder: URL) throws {
        self.board = board
        library = try ClipLibrary(folder, isNumbered: false)
    }

    static func name(_ line: String) -> String {
        line.lowercased().filter { $0 != "’" }
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-")
    }

    func update(_ now: String?, _ lead: Lead?, listener: V3, _ dt: Float) {
        presence += ((now == nil ? 0 : 1) - presence) * (1 - exp(-dt * (now == nil ? 1.2 : 5)))
        age += dt
        openness = clip.map { Self.openness($0, at: age) } ?? 0
        guard now != line else { return }
        // A line that was cut off must not go on under the next one.
        if line != nil { board.silence(.speech) }
        line = now
        clip = now.flatMap { library[Self.name($0)] }
        guard let lead, let clip else { return }
        age = 0
        let mouth = lead.kayak.point(lead.body.eyes)
        // She talks louder to somebody further off, as people do. Every word has to arrive over the water, so no cliff
        // throws it back: two answers under a sentence sound like an echo in a tunnel.
        board.play(
            Shot(
                clip: clip, group: .speech, place: mouth, near: 11, falloff: 0.35,
                delay: distance(mouth, listener) / 343))
    }

    /// The vowels are loud and low. Eight samples taken together leave out the hiss of an S, which is said with the teeth
    /// shut.
    private static func openness(_ clip: Clip, at age: Float) -> Float {
        let first = Int(age * soundRate) - 960
        guard first >= 0, first + 1920 < clip.count else { return 0 }
        var power: Float = 0
        for block in stride(from: first, to: first + 1920, by: 8) {
            let mean = (0..<8).reduce(Float(0)) { $0 + clip.data[block + $1] } / 8
            power += mean * mean
        }
        return min(1, max(0, sqrt(power / 240) - 0.012) / 0.13)
    }
}
