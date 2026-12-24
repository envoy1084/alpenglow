/// Volume of each group from 0 to 1, as the settings show them, and how the sum reaches the ears.
struct Levels: Equatable {
    var master: Float = 1
    var water: Float = 1
    var paddle: Float = 1
    var voice: Float = 1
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
        case .water: water
        case .paddle: paddle
        case .voice: voice
        case .wildlife: wildlife
        case .nature: nature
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

    /// Comes from around the boat, so it echoes in a boathouse.
    var isNear: Bool { self == .water || self == .paddle || self == .voice }
    /// Comes from outside, so walls and water shut it out.
    var isOutdoors: Bool { self == .wildlife || self == .nature }
}
