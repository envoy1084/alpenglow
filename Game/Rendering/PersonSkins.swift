import EngineMetal
import Foundation
import Metal

/// What everybody in a kayak is painted with. Two people share one set of pictures.
final class PersonSkins {
    /// Parts whose colour comes from a picture.
    static let painted: Set = ["Face", "Scalp", "Hands", "Arms"]

    let paint, paintHair, cast: MTLRenderPipelineState
    let pores, diffusion: MTLTexture
    /// Stands in for the skin of the hands.
    let glove: (look: PersonLook, weave: MTLTexture)
    private let textures: TextureLibrary
    private let folder: URL
    private var maps: [String: MTLTexture] = [:]

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL) throws {
        let textures = TextureLibrary(device)
        let folder = assets.appendingPathComponent("Skins")
        (self.textures, self.folder) = (textures, folder)
        func load(_ name: String) throws -> MTLTexture {
            try textures.load(folder.appendingPathComponent("Paddler_\(name).surface.ktx"), color: false)
        }
        pores = try load("Pores")
        diffusion = try load("Diffusion")
        var (look, map) = PersonLook.made("Glove")
        look.trim.w = 1.1
        look.finish.z = 0.18
        let weave = try load(map)
        glove = (look, weave)
        paint = try library.painted("placePerson", "paintPerson", cuts: false)
        paintHair = try library.painted("placePerson", "paintPerson", cuts: true)
        cast = try library.pipeline("castPerson", nil)
        maps["Paddler_\(map).surface"] = weave
    }

    func map(_ name: String, color: Bool) throws -> MTLTexture {
        let file = "\(name).\(color ? "color" : "surface")"
        if let known = maps[file] { return known }
        let map = try textures.load(folder.appendingPathComponent(file + ".ktx"), color: color)
        maps[file] = map
        return map
    }
}
