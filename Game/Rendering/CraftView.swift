import EngineCore
import EngineMetal
import Foundation
import simd

/// Puts the kayak, what it carries and its paddle in the picture and tells the lake how they push it.
final class CraftView {
    private typealias Pair = (near: Model, far: Model)

    /// Brightest channel of the colour each skin was baked with, linear.
    private static let bases: (deck: Float, hull: Float, blade: Float, bag: Float) = (0.80, 0.744, 0.223, 0.81)

    private let kayak, tow: Pair
    private let gear: [Pair]
    private let paddles: [PaddleKind: Pair]
    private var last: (hull: Matrix, paddle: Matrix, cord: SIMD2<Float>)?

    init(_ models: ModelRenderer) throws {
        func pair(_ name: String) throws -> Pair {
            (try models.load(name, sliced: true), try models.load(name + "Far", sliced: true))
        }
        kayak = try pair("Kayak")
        tow = try pair("TowLine")
        gear = [try pair("DeckGear"), try pair("DeckCords"), try pair("ExtraGear")]
        paddles = [
            .touring: try pair("Paddle"), .wing: try pair("PaddleWing"), .greenland: try pair("PaddleGreenland"),
        ]
    }

    /// Another boat of the same make, with a wake and a past of its own.
    init(like other: CraftView) {
        (kayak, tow, gear, paddles) = (other.kayak, other.tow, other.gear, other.paddles)
    }

    /// Matrices are relative to the eye, so far shores do not cost precision near the camera. The kayak comes first.
    /// `held` is where the hands have the paddle. `dusk` is how bright a lamp on board burns, 0 to 1.
    /// `grip` takes the paddle to somebody of another size.
    func objects(
        _ kayak: Kayak, held: PaddlePose, grip: Matrix = identity, deck: DeckWater, eye: V3, dusk: Float,
        moved: Bool
    ) -> [ModelRenderer.Placed] {
        let outfit = kayak.outfit
        let aboard = Set(outfit.gear.map(\.part))
        let boat = translation(kayak.position) * Matrix(kayak.attitude)
        let shaft = boat * grip * translation(held.centre) * Matrix(held.rotation)
        let present = (hull: boat, paddle: shaft, cord: kayak.cord.hang)
        let before = moved ? last ?? present : present
        last = present
        let shift = translation(-eye)
        func onBoat(_ pair: Pair) -> ModelRenderer.Placed {
            ModelRenderer.Placed(
                model: pair.near, far: pair.far, now: shift * boat, before: shift * before.hull,
                slack: V4(present.cord.x, present.cord.y, before.cord.x, before.cord.y), gear: aboard)
        }
        var hull = onBoat(self.kayak)
        hull.moves["SM_Kayak_Skeg"] = rotation(-kayak.skeg * 1.0 + 1.0, [1, 0, 0])
        hull.moves["SM_Kayak_CompassCard"] = Matrix(kayak.card.turn(on: kayak.attitude))
        hull.wetLine = 0.05 + 0.03 * min(2, abs(kayak.speed))
        hull.deck = deck
        hull.coats["Kayak_Shell.1001"] = ModelRenderer.Coat(
            paint: outfit.deck, accent: outfit.accent, pattern: outfit.pattern, base: Self.bases.deck)
        // Only what runs round the whole boat goes on below the seam.
        let whole = outfit.pattern == .bow
        hull.coats["Kayak_Shell.1002"] = ModelRenderer.Coat(
            paint: outfit.hull, accent: outfit.accent, pattern: whole ? .bow : .plain, base: Self.bases.hull)
        var objects = [hull]
        for pair in gear {
            var piece = onBoat(pair)
            piece.deck = deck
            piece.lamp = dusk
            if outfit.bags != .asMade {
                piece.coats["Gear_Coated"] = ModelRenderer.Coat(paint: outfit.bags, base: Self.bases.bag)
            }
            objects.append(piece)
        }
        if outfit.gear.contains(.towLine) { objects.append(onBoat(tow)) }
        // Without anybody there is nobody to hold it.
        if !kayak.unmanned { objects += paddle(outfit, now: shift * shaft, before: shift * before.paddle) }
        return objects
    }

    /// The lantern of the bow, set on the stern for who follows.
    func sternLantern(on boat: ModelRenderer.Placed, dusk: Float) -> ModelRenderer.Placed {
        let about = rotation(.pi, [0, 1, 0])
        var lantern = ModelRenderer.Placed(
            model: gear[2].near, far: gear[2].far, now: boat.now * about, before: boat.before * about,
            gear: [Gear.lantern.part])
        lantern.lamp = dusk
        return lantern
    }

    /// In the boathouse one sees what stays behind.
    func ashore(_ kayak: Kayak, eye: V3, dusk: Float) -> [ModelRenderer.Placed] {
        Gear.allCases.filter { !kayak.outfit.gear.contains($0) }.compactMap { piece in
            let pair = piece == .towLine ? tow : Outfit.usualGear.contains(piece) ? gear[0] : gear[2]
            guard let place = GearAshore.place(piece), let box = pair.near.box(of: piece.part) else { return nil }
            let now = translation(-eye) * place.moved(low: box.low, high: box.high)
            var placed = ModelRenderer.Placed(
                model: pair.near, far: pair.far, now: now, before: now, gear: [piece.part])
            placed.lamp = dusk
            if kayak.outfit.bags != .asMade {
                placed.coats["Gear_Coated"] = ModelRenderer.Coat(paint: kayak.outfit.bags, base: Self.bases.bag)
            }
            return placed
        }
    }

    /// How far from the middle the rings sit that keep water off the hands.
    private static let dripRing: Float = 0.5

    private func paddle(_ outfit: Outfit, now: Matrix, before: Matrix) -> [ModelRenderer.Placed] {
        let extra = (outfit.paddleLength - PaddleKind.usualLength) / 2
        // Where the blades begin.
        let neck: Float = outfit.paddle == .greenland ? 0.37 : 0.61
        var stretch = identity
        stretch.columns.0.x = 1 + extra / neck
        let moves = ["Left": translation([-extra, 0, 0]), "Right": translation([extra, 0, 0]), "Shaft": stretch]
        // The wing blades sit on the shaft of the touring paddle.
        let kinds: [PaddleKind] = outfit.paddle == .wing ? [.touring, .wing] : [outfit.paddle]
        return kinds.compactMap { paddles[$0] }.map { pair in
            var placed = ModelRenderer.Placed(model: pair.near, far: pair.far, now: now, before: before)
            placed.moves = moves
            placed.wetLine = outfit.paddle == .greenland ? -0.4 : -Self.dripRing
            placed.gear = outfit.paddle == .touring ? ["Touring"] : []
            if outfit.blades != .asMade {
                placed.coats["Paddle_GlassFibre"] = ModelRenderer.Coat(
                    paint: outfit.blades, base: Self.bases.blade)
            }
            return placed
        }
    }

    func hull(_ kayak: Kayak) -> WakeField.Hull {
        let ahead = kayak.forward
        let flat = normalize(SIMD2(ahead.x, ahead.z) + SIMD2(0, 1e-5))
        return WakeField.Hull(
            place: V4(kayak.position.x, kayak.position.z, flat.x, flat.y),
            shape: V4(1.95, 0.285, 0.112, kayak.capsized ? 0.35 : 0.52), motion: V4(kayak.speed, 0, 0, 0))
    }
}
