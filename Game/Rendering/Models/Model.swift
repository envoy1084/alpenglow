import Compression
import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Only models that still use a skin keep its textures alive.
final class ModelSkin {
    let color, surface: MTLTexture

    init(_ textures: TextureLibrary, _ base: URL) throws {
        color = try textures.load(base.appendingPathExtension("color.ktx"), color: true)
        surface = try textures.load(base.appendingPathExtension("surface.ktx"), color: false)
    }
}

/// A baked model: one vertex block and named parts, each with its own texture set. See Art/Models/export_model.py.
struct Model {
    struct Part {
        let name: String
        /// Gear it comes with and gear it gives way to. See Art/Gear/export.py.
        let with, without: [String]
        let skin: String
        let maps: ModelSkin?
        let tint: V3
        let origin: V3
        let triangles: Range<Int>
        /// Square metres, and what share of the whole model's that is.
        let area, share: Float
        /// The same in pieces along the part. Empty for models that are seen whole.
        let slices: [ModelSlice]

        /// The middle of the glass of a lantern and, in w, its radius. Nil for everything else.
        var lanternGlass: V4? {
            guard name == "Lamp", with == [Gear.lantern.part], let first = slices.first else {
                return nil
            }
            let low = slices.reduce(first.low) { simd_min($0, $1.low) }
            let high = slices.reduce(first.high) { simd_max($0, $1.high) }
            return V4((low + high) / 2, (high.x - low.x) / 2)
        }

        /// Cords, bolts and buckles cost as much from afar as by the hand and end up smaller than a pixel. `pixel` is
        /// its size in radians.
        func isLost(at distance: Float, pixel: Float) -> Bool {
            share < 0.12 && area < 96 * distance * distance * pixel * pixel
        }

        /// `gear` names what is on board. Nil shows every part.
        func isShown(_ gear: Set<String>?) -> Bool {
            guard let gear else { return true }
            return with.allSatisfy(gear.contains) && !without.contains(where: gear.contains)
        }
    }

    /// Splits "Lamp+Lantern-Flag" into the name and what the part depends on.
    static func terms(_ name: String) -> (name: String, with: [String], without: [String]) {
        var (plain, with, without) = ("", [String](), [String]())
        var word = Substring(name)
        while let sign = word.first {
            let signed = sign == "+" || sign == "-"
            let body = (signed ? word.dropFirst() : word).prefix { $0 != "+" && $0 != "-" }
            if sign == "+" { with.append(String(body)) } else if signed { without.append(String(body)) }
            if !signed { plain = String(body) }
            word = word[body.endIndex...]
        }
        return (plain, with, without)
    }

    let mesh: IndexedMesh
    let parts: [Part]
    /// Centre and radius of a sphere around it.
    let middle: V3
    let reach: Float
    struct Bounds: Decodable {
        let low, high: V3

        func distance(to eye: V3) -> Float {
            length(eye - simd_clamp(eye, low, high))
        }
    }
    let bounds: Bounds
    /// Tint, occlusion and wear of each vertex, for buildings. See Shaders/Models/Structures.metal.
    let dressing: MTLBuffer?

    struct Panel: Decodable {
        let name: String
        let low, high, normal: V3

        func distanceToFace(_ eye: V3) -> Float {
            let away = eye - (low + high) / 2
            if dot(away, normal) < -0.25 { return .infinity }
            return length(eye - simd_clamp(eye, low, high))
        }
    }
    let panels: [Panel]

    var lanternGlass: V4? { parts.lazy.compactMap(\.lanternGlass).first }

    /// The corners of a box round the parts that come with this gear. Only sliced models know it.
    func box(of gear: String) -> (low: V3, high: V3)? {
        var box: (low: V3, high: V3)?
        for part in parts where part.with.isEmpty || part.with == [gear] {
            for slice in part.slices {
                let (low, high) = (part.origin + slice.low, part.origin + slice.high)
                box = box.map { (simd_min($0.low, low), simd_max($0.high, high)) } ?? (low, high)
            }
        }
        return box
    }

    private struct Head: Decodable {
        struct Part: Decodable {
            let name, skin: String
            let tint, origin: [Float]
            let start, count: Int
        }
        let vertices, indices: Int
        let parts: [Part]
        let dressed: Bool?
        let deflated: Bool?
        let panels: [Panel]?

        /// Inverse of Art/Structures/pack.py. Each byte plane holds deltas of one 32-bit field.
        func unpack(_ file: Data, start: Int, name: String) throws -> Data {
            let blocks = [(vertices, 6), (indices, 1), (dressed == true ? vertices : 0, 2)]
            let count = blocks.reduce(0) { $0 + $1.0 * $1.1 * 4 }
            var planes = [UInt8](repeating: 0, count: count + 1)
            let size = file.withUnsafeBytes { raw in
                compression_decode_buffer(
                    &planes, count + 1, raw.bindMemory(to: UInt8.self).baseAddress! + start,
                    file.count - start, nil, COMPRESSION_ZLIB)
            }
            guard size == count else {
                throw BuildError.resource("\(name) has damaged geometry. Run make assets.")
            }
            var result = Data(count: count)
            result.withUnsafeMutableBytes { raw in
                let words = raw.bindMemory(to: UInt32.self)
                var base = 0
                for (rows, stride) in blocks {
                    for field in 0..<stride {
                        let first = base * 4 + field * 4 * rows
                        var value: UInt32 = 0
                        for row in 0..<rows {
                            let i = first + row
                            let low = UInt32(planes[i]) | UInt32(planes[i + rows]) << 8
                            let high = UInt32(planes[i + rows * 2]) | UInt32(planes[i + rows * 3]) << 8
                            value &+= low | (high << 16)
                            words[base + row * stride + field] = value
                        }
                    }
                    base += rows * stride
                }
            }
            return result
        }
    }

    /// `sliced` cuts the parts, for a model that reaches past the edges of the picture.
    init(_ device: MTLDevice, _ url: URL, sliced: Bool = false, skin: ((String) throws -> ModelSkin)? = nil) throws
    {
        guard let file = try? Data(contentsOf: url, options: .alwaysMapped), file.count >= 8,
            file.prefix(4) == Data("AMDL".utf8)
        else {
            throw BuildError.resource("\(url.lastPathComponent) is missing. Run make assets.")
        }
        let length = Int(file.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        guard length < file.count - 8 else { throw BuildError.resource("\(url.lastPathComponent) is cut short.") }
        let head = try JSONDecoder().decode(Head.self, from: file[8..<(8 + length)])
        panels = head.panels ?? []
        let data =
            try head.deflated == true ? head.unpack(file, start: 8 + length, name: url.lastPathComponent) : file
        let start = head.deflated == true ? 0 : 8 + length
        let middle = start + head.vertices * 24
        var slices = [[ModelSlice]](repeating: [], count: head.parts.count)
        mesh = try data.withUnsafeBytes { raw in
            var triangles = UnsafeRawBufferPointer(rebasing: raw[middle..<(middle + head.indices * 4)]).bindMemory(
                to: UInt32.self)
            var sorted: [UInt32] = []
            if sliced {
                sorted = Array(triangles)
                sorted.withUnsafeMutableBufferPointer { indices in
                    slices = head.parts.map { part in
                        ModelSlice.cut(indices, (part.start / 3)..<((part.start + part.count) / 3)) {
                            raw.loadUnaligned(fromByteOffset: start + Int($0) * 24, as: SIMD3<Float>.self)
                        }
                    }
                }
            }
            return try sorted.withUnsafeBufferPointer { sorted in
                if sliced { triangles = sorted }
                return try IndexedMesh(
                    device: device, name: url.lastPathComponent,
                    vertices: UnsafeRawBufferPointer(rebasing: raw[start..<middle]), stride: 24,
                    triangles: triangles)
            }
        }
        dressing =
            head.dressed == true
            ? try data.withUnsafeBytes { raw in
                let bytes = UnsafeRawBufferPointer(
                    rebasing: raw[(middle + head.indices * 4)...].prefix(head.vertices * 8))
                guard let from = bytes.baseAddress, bytes.count == head.vertices * 8,
                    let buffer = device.makeBuffer(bytes: from, length: bytes.count)
                else { throw BuildError.resource("\(url.lastPathComponent) is cut short. Run make assets.") }
                return buffer
            } : nil
        var low = V3(repeating: .infinity)
        var high = -low
        data.withUnsafeBytes { raw in
            for vertex in 0..<head.vertices {
                let p = raw.loadUnaligned(fromByteOffset: start + vertex * 24, as: SIMD3<Float>.self)
                low = simd_min(low, p)
                high = simd_max(high, p)
            }
        }
        self.middle = (low + high) / 2
        bounds = Bounds(low: low, high: high)
        reach = simd_length((high - low) / 2)
        let areas = data.withUnsafeBytes { raw in
            func corner(_ place: Int) -> V3 {
                let index = Int(raw.loadUnaligned(fromByteOffset: middle + place * 4, as: UInt32.self))
                return raw.loadUnaligned(fromByteOffset: start + index * 24, as: V3.self)
            }
            return head.parts.map { part in
                stride(from: part.start, to: part.start + part.count, by: 3).reduce(Float(0)) { sum, first in
                    let origin = corner(first)
                    return sum + simd_length(cross(corner(first + 1) - origin, corner(first + 2) - origin)) / 2
                }
            }
        }
        let whole = max(areas.reduce(0, +), 1e-6)
        parts = try zip(zip(head.parts, areas), slices).map { item, slices in
            let (part, area) = item
            let terms = Model.terms(part.name)
            return Part(
                name: terms.name, with: terms.with, without: terms.without, skin: part.skin,
                maps: try skin?(part.skin),
                tint: V3(part.tint[0], part.tint[1], part.tint[2]),
                origin: V3(part.origin[0], part.origin[1], part.origin[2]),
                triangles: (part.start / 3)..<((part.start + part.count) / 3), area: area, share: area / whole,
                slices: slices)
        }
    }
}
