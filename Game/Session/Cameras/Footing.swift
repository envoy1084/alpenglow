import EngineCore
import Foundation
import simd

/// Where a camera really is: as near to where it wants to be as solid things allow. It slides along them and never
/// passes through, because it always moves in small steps from a place that was free.
struct Footing {
    /// Metres of air around the lens that nothing may enter, and the soft cushion around that.
    static let margin: Float = 0.25
    private static let cushion: Float = 0.9
    private static let step: Float = 0.12
    /// Metres per second at which it comes back once the way is free, and at which the cushion pushes.
    private static let ease: Float = 2.2

    private var place: V3?
    private var wantedBefore = V3.zero
    /// How far the camera is held from where it wants to be, without the small knocks of the last few frames.
    private var held = Glide(V3.zero)

    init() {}

    /// Begins at a place that is known to be free.
    init(at place: V3) {
        self.place = place
        wantedBefore = place
    }

    /// `water` is the least height above the surface of the lake.
    mutating func move(_ dt: Float, to wanted: V3, _ subject: CameraSubject, water: Float = 0.22) -> V3 {
        defer { wantedBefore = wanted }
        guard var spot = place else {
            let start = Self.free(wanted, subject)
            place = start
            held = Glide(start - wanted)
            return above(start, subject, water)
        }
        // It travels with the view, and makes up what it was held back without hurry.
        let behind = wanted - spot - (wanted - wantedBefore)
        let far = length(behind)
        let back = far > 1e-4 ? behind / far * min(far * (1 - exp(-dt * 3)), Self.ease * dt) : behind
        let way = wanted - wantedBefore + back
        let steps = min(80, max(1, Int(length(way) / Self.step + 1)))
        for _ in 0..<steps {
            spot = Self.push(spot + way / Float(steps), from: spot, Self.ease * dt / Float(steps), subject)
        }
        place = spot
        return above(settled(spot, wanted, dt, subject), subject, water)
    }

    /// Leaves pushed aside one after another would make the picture tremble.
    private mutating func settled(_ spot: V3, _ wanted: V3, _ dt: Float, _ subject: CameraSubject) -> V3 {
        held.pull(to: spot - wanted, speed: 13, dt)
        guard length(held.value) > 1e-3 else { return spot }
        let calm = wanted + held.value
        let trust = simd_smoothstep(0.04, 0.16, subject.around.clearance(calm))
        return simd_mix(spot, calm, V3(repeating: trust))
    }

    private func above(_ spot: V3, _ subject: CameraSubject, _ water: Float) -> V3 {
        V3(spot.x, max(spot.y, subject.swell.surface(spot.x, spot.z).height + water), spot.z)
    }

    private static func push(_ wanted: V3, from: V3, _ gentle: Float, _ subject: CameraSubject) -> V3 {
        var spot = wanted
        var free = subject.around.clearance(spot)
        guard free < cushion else { return spot }
        if free > margin {
            let near = (cushion - free) / (cushion - margin)
            return spot + subject.around.wayOut(spot) * (near * near * gentle)
        }
        for _ in 0..<5 where free < margin {
            spot += subject.around.wayOut(spot) * (margin - free + 0.004)
            free = subject.around.clearance(spot)
        }
        return free > margin * 0.5 ? spot : from
    }

    /// A free place near a wanted one, for the first frame of a view.
    private static func free(_ wanted: V3, _ subject: CameraSubject) -> V3 {
        var spot = wanted
        for _ in 0..<12 {
            let free = subject.around.clearance(spot)
            if free > margin { return spot }
            spot += subject.around.wayOut(spot) * (margin * 1.2 - free)
        }
        let boat = subject.kayak.position + V3(0, 1.2, 0)
        for share in stride(from: Float(0), through: 1, by: 0.04) {
            let nearer = simd_mix(wanted, boat, V3(repeating: share))
            if subject.around.clearance(nearer) > margin { return nearer }
        }
        return boat
    }
}
