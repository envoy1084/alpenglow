import EngineCore
import Foundation
import simd

/// The paddler's joints in the pose the model is built in: seated, both hands on a level shaft.
/// Same bones and order as Art/Paddler/skeleton.py.
struct Skeleton {
    enum Trunk: Int, CaseIterable {
        case hull = 0
        case pelvis, spine, ribs, chest, neck, head
    }

    enum Arm: Int, CaseIterable {
        case clavicle = 0
        case shoulder, upper, elbow, forearm, hand
    }

    /// Eyes, lids and jaw ride on the head, the spray deck on the hull.
    enum Extra: Int, CaseIterable {
        case leftEye = 0
        case rightEye, leftLid, rightLid, jaw, deck

        var index: Int { Trunk.allCases.count + 2 * Arm.allCases.count + rawValue }
    }

    static let count = Trunk.allCases.count + 2 * Arm.allCases.count + Extra.allCases.count
    /// Middle of the shaft in the built pose.
    static let shaft = V3(0, 0.49, -0.40)

    let joints: [V3]
    /// Midway between the eyes in the built pose.
    let eyes: V3

    init(joints: [V3], eyes: V3) {
        precondition(joints.count == Self.count)
        self.joints = joints
        self.eyes = eyes
    }

    init(_ url: URL) throws {
        struct Head: Decodable {
            let joints: [[Float]]
            let eyes: [Float]
        }
        let head = try JSONDecoder().decode(Head.self, from: PersonFile(url).header)
        self.init(
            joints: head.joints.map { V3($0[0], $0[1], $0[2]) }, eyes: V3(head.eyes[0], head.eyes[1], head.eyes[2])
        )
    }

    static func index(_ side: Side, _ bone: Arm) -> Int {
        Trunk.allCases.count + side.rawValue * Arm.allCases.count + bone.rawValue
    }

    subscript(_ bone: Trunk) -> V3 { joints[bone.rawValue] }
    subscript(_ bone: Extra) -> V3 { joints[bone.index] }
    subscript(_ side: Side, _ bone: Arm) -> V3 { joints[Self.index(side, bone)] }
}

/// The container Art/Paddler/assemble.py writes: a JSON header, then vertices, then indices.
struct PersonFile {
    let data: Data
    let header: Data
    let body: Int

    init(_ url: URL) throws {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), data.prefix(4) == Data("APER".utf8)
        else { throw BuildError.resource("\(url.lastPathComponent) is missing. Run make assets.") }
        let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        self.data = data
        header = data[8..<(8 + length)]
        body = 8 + length
    }
}
