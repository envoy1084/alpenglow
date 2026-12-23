import EngineCore
import Foundation
import simd

/// The kayak as a camera crew sees it: where it is, where it goes, and where it will be.
struct Mark {
    /// On still water.
    var place: V3
    var course: Float
    var speed: Float
    /// Radians a second, positive to the right.
    var turning: Float

    var ahead: V3 { CameraSubject.direction(course, 0) }
    var right: V3 { CameraSubject.direction(course + .pi / 2, 0) }
    /// The paddler's chest.
    var chest: V3 { place + V3(0, 0.55, 0) }

    func after(_ seconds: Float) -> Mark {
        var later = self
        // Nobody holds one turn for long.
        let turn = turning * min(seconds, 3)
        later.course += turn
        later.place += CameraSubject.direction(course + turn / 2, 0) * speed * seconds
        return later
    }
}

/// What the camera does at one moment of a shot.
struct Framing {
    var place: V3
    var aim: V3
    /// What is sharp.
    var focus: V3
    var millimetres: Float
    var aperture: Float
    /// Where the top of the picture points when the camera looks straight down.
    var top: V3 = [0, 1, 0]
}

struct FilmShot {
    enum Kind: String, CaseIterable {
        case dolly, crane, bank, drone, steamer, falls, lockedOff, portrait, lead, overhead
    }

    enum Size { case close, medium, wide }

    enum Grip {
        case tripod, hand, gimbal

        /// Radians of drift through a 40 mm lens. A long lens is on a head that takes more of it.
        var drift: Float {
            switch self {
            case .tripod: 0.0006
            case .hand: 0.0042
            case .gimbal: 0.0010
            }
        }
    }

    let kind: Kind
    let size: Size
    let grip: Grip
    let seconds: Float
    /// 1 when filmed from the right of the boat, -1 from the left, 0 from neither.
    var side: Float = 0
    /// Leaves may cover part of the frame, as long as the boat shows this share of the time.
    var seen: Float = 1
    /// What the shot is about, when that is not the kayak.
    var subject: ((Mark) -> V3)?
    /// The boat leaves the frame at the end, and the cut comes with it.
    var passing = false
    let framing: (_ age: Float, _ boat: Mark) -> Framing
}
