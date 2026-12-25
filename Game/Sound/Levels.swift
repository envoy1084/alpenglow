/// Volume of each group from 0 to 1, as the settings show them, and how the sum reaches the ears.
struct Levels: Equatable {
    var master: Float = 1
    var water: Float = 1
    var paddle: Float = 1
    var voice: Float = 1
    var speech: Float = 1
    var wildlife: Float = 1
    var nature: Float = 1
    var music: Float = 1
    var interface: Float = 1
    /// How hard quiet and loud are pressed together, 0 to 1.
    var press: Float = 0
    /// Both ears hear the same.
    var mono = false

    subscript(group: SoundGroup) -> Float {
        switch group {
        case .water, .bank: water
        case .paddle: paddle
        case .voice: voice
        case .speech: speech
        case .wildlife, .farLife: wildlife
        case .nature, .place, .event: nature
        case .music: music
        case .interface: interface
        }
    }
}

enum SoundGroup: Int, CaseIterable {
    /// The lake and the hull in it.
    case water = 0
    case paddle
    /// The paddler's breath and clothes.
    case voice
    case wildlife
    /// Wind, woods, falls and everything the valley does.
    case nature
    case music
    case interface

    // Different parts of a volume row can have different priorities.
    case bank, farLife, place, event
    /// What Lena says.
    case speech

    var rank: MixWindow.Rank {
        switch self {
        case .water, .paddle, .voice, .speech, .interface, .music: .body
        case .event: .event
        case .wildlife: .life
        case .place, .bank: .place
        case .nature, .farLife: .bed
        }
    }

    var trim: Float {
        switch self {
        // At the seat, water and breath are within arm's reach. Keep the blade 9 dB above their trim.
        case .water, .bank, .voice: 0.17
        case .paddle: 0.48
        case .wildlife, .farLife: 0.60
        case .nature: 2.86
        case .place, .event: 3.6
        case .music: 0.6
        case .interface: 1
        case .speech: 1.55
        }
    }

    /// Comes from around the boat, so it echoes in a boathouse.
    var isNear: Bool { self == .water || self == .paddle || self == .voice || self == .speech }
    /// Comes from outside, so walls and water shut it out.
    var isOutdoors: Bool { !isNear && self != .music && self != .interface }
}
