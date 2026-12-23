/// Volume of each group from 0 to 1, as the settings show them.
struct Levels: Equatable {
    var master: Float = 1
    var water: Float = 1
    var nature: Float = 1
    var music: Float = 1
    var interface: Float = 1

    subscript(group: SoundGroup) -> Float {
        switch group {
        case .water: return water
        case .nature: return nature
        case .music: return music
        case .interface: return interface
        }
    }
}

enum SoundGroup: Int, CaseIterable {
    /// Everything the boat, the paddle and the lake do.
    case water = 0
    case nature
    case music
    case interface
}
