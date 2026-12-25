import EngineCore
import simd

extension Skeleton {
    enum Secondary: Int, CaseIterable {
        case scapula, pectoral, biceps, olecranon, radius, carpal
        case thigh, knee, foot
        case indexBase, indexMiddle, indexTip, middleBase, middleMiddle, middleTip
        case ringBase, ringMiddle, ringTip, littleBase, littleMiddle, littleTip, thumbBase, thumbMiddle, thumbTip
        case palm

        func index(_ side: Side) -> Int {
            Extra.deck.index + 1 + side.rawValue * Self.allCases.count + rawValue
        }
    }

    /// How far each finger opens in a light hold, from the first to the little one and the thumb, in radians.
    private static let loosening: [Float] = [0.14, 0.27, 0.35, 0.40, 0.05]
    /// Share of it at each joint of the finger, from the knuckle out.
    private static let unfolding: [Float] = [1, 0.8, 0.5]

    /// The stroke owns the arm segments. Solve the joints between them before building the skin palette.
    func secondary(
        _ turns: inout [simd_quatf], _ places: inout [V3], shaft: V3, open: SIMD2<Float>
    ) {
        let chest = Trunk.chest.rawValue
        let pelvis = Trunk.pelvis.rawValue
        for side in Side.allCases {
            let blade = Self.index(side, .clavicle)
            let shoulder = Self.index(side, .shoulder)
            let upper = Self.index(side, .upper)
            let elbow = Self.index(side, .elbow)
            let forearm = Self.index(side, .forearm)
            let wrist = Self.index(side, .hand)

            func follow(_ bone: Secondary, _ parent: Int, _ rotation: simd_quatf, offset: V3 = .zero) {
                let i = bone.index(side)
                turns[i] = rotation
                places[i] = places[parent] + turns[parent].act(joints[i] - joints[parent] + offset)
            }

            // The shoulder blade slides with the clavicle. Only part of the slide pulls the chest forward.
            for (bone, share) in [(Secondary.scapula, Float(0.85)), (.pectoral, 0.48)] {
                let i = bone.index(side)
                turns[i] = simd_slerp(turns[chest], turns[blade], share)
                places[i] = places[blade] + turns[i].act(joints[i] - joints[blade])
            }
            follow(.biceps, upper, simd_slerp(turns[shoulder], turns[upper], 0.92))
            follow(.olecranon, elbow, simd_slerp(turns[upper], turns[elbow], 0.5))
            follow(.radius, elbow, simd_slerp(turns[forearm], turns[wrist], 0.54))
            follow(.carpal, wrist, simd_slerp(turns[forearm], turns[wrist], 0.78))

            // The knees brace the hull. The lower legs and feet stay planted at the footrests.
            let thigh = Secondary.thigh.index(side)
            let knee = Secondary.knee.index(side)
            places[thigh] = places[pelvis] + turns[pelvis].act(joints[thigh] - joints[pelvis])
            turns[thigh] = simd_quatf(
                from: normalize(joints[knee] - joints[thigh]), to: normalize(joints[knee] - places[thigh]))
            let hull = Trunk.hull.rawValue
            follow(.knee, hull, turns[hull])
            follow(.foot, hull, turns[hull])

            // The solver lets the wrist tip towards the forearm. Keep the finger pads square to the
            // shaft by unwinding that tip around the centre of the grip, leaving wrist roll intact.
            let palm = Secondary.palm.index(side)
            let along = turns[wrist].act([1, 0, 0])
            turns[palm] = simd_quatf(from: along, to: shaft) * turns[wrist]
            places[palm] = places[wrist] + turns[wrist].act(joints[palm] - joints[wrist])
            // The built hand grips a 29 mm shaft. A light hold keeps thumb and first finger round it and lets the rest go.
            for digit in 0..<5 {
                var parent = palm
                let first = Secondary.indexBase.index(side) + digit * 3
                let loose = open[side.rawValue] * Self.loosening[digit]
                for (k, joint) in (first..<(first + 3)).enumerated() {
                    let slack = loose * Self.unfolding[k]
                    places[joint] = places[parent] + turns[parent].act(joints[joint] - joints[parent])
                    turns[joint] = turns[parent] * simd_quatf(angle: slack, axis: [1, 0, 0])
                    parent = joint
                }
            }
        }
    }
}
