import EngineCore
import Foundation
import simd

/// The small sounds inside the menu. The lake still plays on the other side of the doors.
final class BoathouseSound {
    private let board: SoundBoard
    private let planks, rope, hinge, wash, straps, thuds, paper: [Clip]
    private let lamp, pin, departure: Clip
    private let taps: [SoundStage.Touch: Clip]
    private var noise = Noise(773)
    private var creak: Float = 4
    private var pull: Float = 2
    private var lap: Float = 0.5
    private var previousGear: Set<Gear>?
    private var opening = false
    private var wall = false
    private var touch: SoundStage.Touch?

    init(_ board: SoundBoard) throws {
        self.board = board
        planks = try board.library.all("Planks")
        rope = try board.library.all("Rope")
        hinge = try board.library.all("Hinge")
        wash = try board.library.all("Underfloor")
        straps = try board.library.all("Strap")
        thuds = try board.library.all("BumpWood")
        paper = try board.library.all("Paper")
        taps = try Dictionary(
            uniqueKeysWithValues: SoundStage.Touch.allCases.map { ($0, try board.library.first($0.rawValue)) })
        lamp = try board.library.first("Switch")
        pin = try board.library.first("Pin")
        departure = try board.library.first("Departure")
    }

    /// A click can both move focus and choose the new row. Give it one sound.
    func press(_ next: SoundStage.Touch) {
        if touch == nil || next != .move { touch = next }
    }

    func castOff(music: Bool) {
        play(rope.any(&noise), .water, 0.14, [1.2, -1, 0.5])
        if music { board.play(Shot(clip: departure, group: .music, gain: 0.37, pace: 0.58, delay: 0.45)) }
    }

    func update(_ scene: Scene, _ dt: Float) {
        defer { touch = nil }
        let house = scene.boathouse
        guard house.tied else {
            previousGear = nil
            opening = false
            wall = false
            if let touch { tap(touch) }
            return
        }
        if !opening, house.doors < 0.98 {
            swing()
            opening = true
        }
        let gear = scene.kayak.outfit.gear
        if let previousGear, previousGear != gear {
            let on = gear.count > previousGear.count
            play(straps.any(&noise), .interface, 0.16, delay: on ? 0.13 : 0)
            play(thuds.any(&noise), .interface, 0.14, delay: on ? 0 : 0.29)
        } else if let touch {
            // Only a day opened from the wall lights the map under a print.
            if touch == .choose && wall && house.sunLamp != nil {
                play(pin, .interface, 0.08)
                play(paper.any(&noise), .interface, 0.17, delay: 0.055)
            } else if touch == .move {
                if wall { play(pin, .interface, 0.075) } else { play(lamp, .interface, 0.115) }
            } else {
                tap(touch)
            }
        }
        previousGear = gear
        wall = house.lamps.z > 1 && house.sunLamp == nil
        settle(dt)
    }

    private func swing() {
        play(hinge.any(&noise), .interface, 0.23, [-1.53, 1.63, 1.6])
        play(hinge.any(&noise), .interface, 0.15, [1.53, 1.63, 1.6], delay: 0.14)
        play(thuds.any(&noise), .interface, 0.19, [-1.53, 1.63, 1.4], delay: 1.56)
    }

    private func settle(_ dt: Float) {
        creak -= dt
        if creak <= 0 {
            creak = noise.between(9, 24)
            let side: Float = noise.unit() > 0.5 ? 2.4 : -2.4
            play(planks.any(&noise), .interface, 0.085, [side, noise.between(-7, 0), 0.4])
        }
        pull -= dt
        if pull <= 0 {
            pull = noise.between(5, 14)
            play(rope.any(&noise), .water, 0.12, [1.2, -2, 0.45])
        }
        lap -= dt
        if lap <= 0 {
            lap = noise.between(1.4, 4.8)
            let side: Float = noise.unit() > 0.5 ? 1.6 : -1.6
            play(wash.any(&noise), .water, noise.between(0.10, 0.23), [side, noise.between(-5, 0), 0])
        }
    }

    private func tap(_ touch: SoundStage.Touch) {
        guard let clip = taps[touch] else { return }
        play(clip, touch == .discover ? .music : .interface, touch == .move ? 0.16 : 0.26)
    }

    private func play(_ clip: Clip, _ group: SoundGroup, _ gain: Float, _ local: V3? = nil, delay: Float = 0) {
        board.play(
            Shot(
                clip: clip, group: group, place: local.map(Boathouse.world), gain: gain,
                pace: noise.between(0.91, 1.08), near: 2.8, falloff: 0.7, delay: delay))
    }
}
