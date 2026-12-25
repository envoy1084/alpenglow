import EngineCore
import Foundation
import simd

/// One of the built people: joints in the standing pose the mesh was made in. Same bones and order as
/// Art/People/anatomy.py.
struct Figure: Decodable {
    enum Trunk: Int { case pelvis = 0, spine, chest, neck, head }
    enum Limb: Int { case clavicle = 0, upper, forearm, hand, thigh, shin, foot }
    /// What a point wears. Each person has a colour for each.
    enum Kind: CaseIterable { case skin, brow, eye, hair, top, bottom, shoe, sole, hat, trim, webbing }

    struct Level: Decodable { let start, count: Int }

    static let bones = 19
    static let kinds = Kind.allCases.count

    let name: String
    let joints: [V3]
    let eyes: V3
    /// For each hand as built: where the fingers point, the way across the knuckles, the way the palm faces.
    let hands: [[V3]]
    let levels: [Level]

    static func index(_ side: Side, _ limb: Limb) -> Int { 5 + 7 * side.rawValue + limb.rawValue }

    subscript(_ bone: Trunk) -> V3 { joints[bone.rawValue] }
    subscript(_ side: Side, _ limb: Limb) -> V3 { joints[Self.index(side, limb)] }

    /// Size against a grown man.
    var scale: Float { self[.neck].y / 1.515 }
}

/// Assets/Models/People.crowd: a JSON header, vertices of 32 bytes, then indices.
struct CrowdFile {
    struct Head: Decodable {
        let vertices, indices: Int
        let figures: [Figure]
    }
    let head: Head
    let data: Data
    let body: Int

    init(_ url: URL) throws {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), data.prefix(4) == Data("ACRO".utf8)
        else { throw BuildError.resource("\(url.lastPathComponent) is missing. Run make assets.") }
        let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        head = try JSONDecoder().decode(Head.self, from: data[8..<(8 + length)])
        self.data = data
        body = 8 + length
    }
}
