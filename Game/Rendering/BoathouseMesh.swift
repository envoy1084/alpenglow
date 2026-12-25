import EngineCore
import EngineMetal
import Foundation
import Metal

/// The shell stays resident. Only the close mesh owns the maps and the fittings.
struct BoathouseMesh {
    struct Part: Decodable {
        let skin: String
        let kind: Int
        let tint: V3
        let scale: Float
        let side, lamp: Int
        let tie: Bool
        let start, count: Int

        var triangles: Range<Int> { start / 3..<(start + count) / 3 }
    }

    private struct Head: Decodable {
        let vertices, indices: Int
        let parts: [Part]
    }

    let mesh: IndexedMesh
    let parts: [Part]
    var skins: [String: ModelSkin] = [:]

    init(_ device: MTLDevice, assets: URL, name: String, models: ModelRenderer) throws {
        let file = try Data(contentsOf: assets.appendingPathComponent(name + ".room"), options: .alwaysMapped)
        let damaged = BuildError.resource("Invalid \(name).room. Run make boathouse.")
        guard file.count > 8, file.prefix(4) == Data("ABH1".utf8) else { throw damaged }
        let start = 8 + file.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
        guard start < file.count, start.isMultiple(of: 4) else { throw damaged }
        let head = try JSONDecoder().decode(Head.self, from: file[8..<start])
        let split = start + head.vertices * 32
        guard split + head.indices * 4 == file.count else { throw damaged }
        parts = head.parts
        mesh = try file.withUnsafeBytes { raw in
            try IndexedMesh(
                device: device, name: name, vertices: UnsafeRawBufferPointer(rebasing: raw[start..<split]),
                stride: 32,
                triangles: UnsafeRawBufferPointer(rebasing: raw[split...]).bindMemory(to: UInt32.self))
        }
        let textures = TextureLibrary(device)
        for key in Set(parts.map(\.skin)) where !key.isEmpty {
            if key.hasPrefix("@") {
                skins[key] = try models.skin(String(key.dropFirst()))
            } else {
                skins[key] = try ModelSkin(textures, assets.appendingPathComponent("Boathouse_" + key))
            }
        }
    }

    var bytes: Int {
        let textures = skins.filter { !$0.key.hasPrefix("@") }.values
        return mesh.vertices.allocatedSize + mesh.indices.allocatedSize
            + textures.reduce(0) { $0 + $1.color.allocatedSize + $1.surface.allocatedSize }
    }
}

struct BoathouseLight {
    let lamps, sky, bed, peaks: MTLTexture

    init(_ device: MTLDevice, assets: URL) throws {
        let file = try Data(contentsOf: assets.appendingPathComponent("Boathouse.light"), options: .alwaysMapped)
        let width = 1664
        guard file.count == width * width * 6 else {
            throw BuildError.resource("Invalid Boathouse.light. Run make boathouse.")
        }
        func map(_ format: MTLPixelFormat, channels: Int, start: Int) throws -> MTLTexture {
            let spec = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: width, mipmapped: false)
            spec.usage = .shaderRead
            guard let texture = device.makeTexture(descriptor: spec) else {
                throw MetalFailure.allocation("Boathouse")
            }
            file.withUnsafeBytes { raw in
                texture.replace(
                    region: MTLRegionMake2D(0, 0, width, width), mipmapLevel: 0,
                    withBytes: raw.baseAddress! + start, bytesPerRow: width * channels)
            }
            return texture
        }
        lamps = try map(.rgba8Unorm, channels: 4, start: 0)
        sky = try map(.rg8Unorm, channels: 2, start: width * width * 4)
        bed = try TextureLibrary(device).load(
            assets.appendingPathComponent("Boathouse_Bed.color.ktx"), color: true)
        peaks = try device.renderTarget(.depth32Float, 1024, 1024, label: "Carved peaks")
    }

    var bytes: Int { lamps.allocatedSize + sky.allocatedSize + bed.allocatedSize + peaks.allocatedSize }
}
