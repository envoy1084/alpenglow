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
    func objects(_ kayak: Kayak, deck: DeckWater, eye: V3, moved: Bool) -> [ModelRenderer.Placed] {
        let boat = translation(kayak.position) * Matrix(kayak.attitude)
        let pose = kayak.paddler.pose
        let shaft = boat * translation(pose.centre) * Matrix(pose.rotation)
        let present = (hull: boat, paddle: shaft)
        let before = moved ? last ?? present : present
        last = present
        let shift = translation(-eye)
        let drop = rotation(-kayak.skeg * 1.0 + 1.0, [1, 0, 0])
        let objects = [
            ModelRenderer.Placed(
                model: hull, far: hullFar, now: shift * boat, before: shift * before.hull,
                moves: ["SM_Kayak_Skeg": drop], wetLine: 0.05 + 0.03 * min(2, abs(kayak.speed)), deck: deck),
            ModelRenderer.Placed(
                model: paddle, far: paddleFar, now: shift * shaft, before: shift * before.paddle, wetLine: 0.4),
            ModelRenderer.Placed(
                model: gear, far: gearFar, now: shift * boat, before: shift * before.hull, deck: deck),
            ModelRenderer.Placed(model: tow, far: towFar, now: shift * boat, before: shift * before.hull),
        ]
        return kayak.unmanned ? [objects[0]] : objects
    }

    func hull(_ kayak: Kayak) -> WakeField.Hull {
        let ahead = kayak.forward
        let flat = normalize(SIMD2(ahead.x, ahead.z) + SIMD2(0, 1e-5))
        return WakeField.Hull(
            place: V4(kayak.position.x, kayak.position.z, flat.x, flat.y),
            shape: V4(1.95, 0.285, 0.112, kayak.capsized ? 0.35 : 0.52), motion: V4(kayak.speed, 0, 0, 0))
    }
}
