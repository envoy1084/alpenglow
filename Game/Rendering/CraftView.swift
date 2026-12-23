import EngineCore
import EngineMetal
import Foundation
import simd

/// Puts the kayak and its paddle in the picture and tells the lake how they push it.
final class CraftView {
    private let hull, hullFar, paddle, paddleFar, gear, gearFar, tow, towFar: Model
    private var last: (hull: Matrix, paddle: Matrix)?

    init(_ models: ModelRenderer) throws {
        hull = try models.load("Kayak")
        hullFar = try models.load("KayakFar")
        paddle = try models.load("Paddle")
        paddleFar = try models.load("PaddleFar")
        gear = try models.load("DeckGear")
        gearFar = try models.load("DeckGearFar")
        tow = try models.load("TowLine")
        towFar = try models.load("TowLineFar")
    }

    /// Matrices are relative to the eye, so far shores do not cost precision near the camera.
    func objects(_ kayak: Kayak, eye: V3, moved: Bool) -> [ModelRenderer.Placed] {
        let boat = translation(kayak.position) * Matrix(kayak.attitude)
        let pose = kayak.paddler.pose
        let shaft = boat * translation(pose.centre) * Matrix(pose.rotation)
        let present = (hull: boat, paddle: shaft)
        let before = moved ? last ?? present : present
        last = present
        let shift = translation(-eye)
        let drop = rotation(-kayak.skeg * 1.0 + 1.0, [1, 0, 0])
        return [
            ModelRenderer.Placed(
                model: hull, far: hullFar, now: shift * boat, before: shift * before.hull,
                moves: ["SM_Kayak_Skeg": drop], wetLine: 0.06),
            ModelRenderer.Placed(
                model: paddle, far: paddleFar, now: shift * shaft, before: shift * before.paddle, wetLine: 0.03),
            ModelRenderer.Placed(model: gear, far: gearFar, now: shift * boat, before: shift * before.hull),
            ModelRenderer.Placed(model: tow, far: towFar, now: shift * boat, before: shift * before.hull),
        ]
    }

    func footprint(_ kayak: Kayak) -> WaterRenderer.Footprint {
        let ahead = kayak.forward
        let flat = normalize(SIMD2(ahead.x, ahead.z) + SIMD2(0, 1e-5))
        return WaterRenderer.Footprint(
            place: V4(kayak.position.x, kayak.position.z, flat.x, flat.y), shape: V4(2.0, 0.29, 0.112, 1))
    }

    /// A blade piles water up ahead of itself and leaves a hollow behind.
    func pushes(_ kayak: Kayak) -> [WaterRenderer.Push] {
        Side.allCases.compactMap { side in
            let i = side.rawValue
            let depth = kayak.bladeDepth[i]
            guard depth > -0.05 else { return nil }
            let place = kayak.point(kayak.paddler.pose.blade(side))
            let motion = kayak.bladeSpeed[i]
            let near = exp(-max(0, depth) * 5)
            let speed = length(motion)
            return WaterRenderer.Push(
                place: V4(place.x, place.z, 0.14, 0),
                force: V4(
                    -motion.y * 0.10 * near, motion.x * 0.55 * near, motion.z * 0.55 * near,
                    max(0, speed - 0.5) * near * 0.9))
        }
    }
}
