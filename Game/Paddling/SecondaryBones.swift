import EngineCore
import simd

extension Skeleton {
    enum Secondary: Int, CaseIterable {
        case scapula, pectoral, biceps, olecranon, radius, carpal
        case thigh, knee, foot, brow, corner, lowerLid
        case indexBase, indexMiddle, indexTip, middleBase, middleMiddle, middleTip
        case ringBase, ringMiddle, ringTip, littleBase, littleMiddle, littleTip, thumbBase, thumbMiddle, thumbTip
        case palm

        func index(_ side: Side) -> Int {
            Extra.deck.index + 1 + side.rawValue * Self.allCases.count + rawValue
        }
    }

    /// The stroke owns the arm segments. Solve the joints between them before building the skin palette.
    func secondary(
        _ turns: inout [simd_quatf], _ places: inout [V3], _ face: Face, _ paddler: Paddler
    ) {
        let skull = Trunk.head.rawValue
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

            let exertion = min(1, paddler.effort)
            let lift = 0.0016 * face.gaze.y - 0.0012 * face.shut - 0.0007 * exertion
            follow(.brow, skull, turns[skull], offset: [0, lift, 0])
            follow(.corner, skull, turns[skull], offset: [side.sign * exertion * 0.0009, -face.jaw * 0.03, 0])
            follow(.lowerLid, skull, turns[skull] * simd_quatf(angle: 0.095 * face.shut, axis: [1, 0, 0]))

            // The solver lets the wrist tip towards the forearm. Keep the finger pads square to the
            // shaft by unwinding that tip around the centre of the grip, leaving wrist roll intact.
            let palm = Secondary.palm.index(side)
            let along = turns[wrist].act([1, 0, 0])
            turns[palm] = simd_quatf(from: along, to: paddler.pose.axis) * turns[wrist]
            places[palm] = places[wrist] + turns[wrist].act(joints[palm] - joints[wrist])
            // The bind pose is already gripping a 29 mm shaft. Ease the last joints on recovery.
            for digit in 0..<5 {
                var parent = palm
                let first = Secondary.indexBase.index(side) + digit * 3
                let slack = (1 - exertion) * (digit == 4 ? -0.001 : 0.0015)
                for joint in first..<(first + 3) {
                    places[joint] = places[parent] + turns[parent].act(joints[joint] - joints[parent])
                    turns[joint] = turns[parent] * simd_quatf(angle: slack, axis: [1, 0, 0])
                    parent = joint
                }
            }
        }
    }
}

extension Body {
    /// Signed metres along the jacket normal. Coefficients fit the enclosed volumes of 125 mm
    /// neighbourhoods of each joint, measured on the dressed rig through 145 degrees of flexion.
    var sleeveCorrection: V4 {
        var corrections = V4.zero
        let down = turns[Skeleton.Trunk.chest.rawValue].act([0, -1, 0])
        func angle(_ a: V3, _ b: V3) -> Float {
            acos(max(-1, min(1, dot(normalize(a), normalize(b)))))
        }
        for side in Side.allCases {
            let shoulder = Skeleton.index(side, .shoulder)
            let elbow = Skeleton.index(side, .elbow)
            let wrist = Skeleton.index(side, .hand)
            let upper = places[elbow] - places[shoulder]
            let lower = places[wrist] - places[elbow]
            let built = skeleton.joints
            let arm = built[elbow] - built[shoulder]
            let bend = angle(upper, lower) - angle(arm, built[wrist] - built[elbow])
            let lift = min(2.1, angle(upper, down)) - angle(arm, [0, -1, 0])
            corrections[2 * side.rawValue] = 0.0055 * lift
            corrections[2 * side.rawValue + 1] = 0.0028 * bend
        }
        return corrections
    }
}
