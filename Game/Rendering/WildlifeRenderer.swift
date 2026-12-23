import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Draws every animal near enough to see, many of a kind at once.
final class WildlifeRenderer {
    /// Mirrors `Creature` in Shaders/Wildlife.metal.
    private struct Instance {
        var now: UInt32
        var before: UInt32
        var look: SIMD2<Float>
        var swim = V4.zero
        var swimBefore = V4.zero
        var hinge = V4.zero
    }

    /// First three rows of a matrix. Mirrors `Bone` in the shader.
    private struct Rows {
        var x, y, z: V4
        init(_ m: Matrix) {
            let t = m.transpose
            (x, y, z) = (t.columns.0, t.columns.1, t.columns.2)
        }
    }

    private struct Species {
        let near, far: AnimalModel
        let rig: AnimalRig
        /// Light let through feathers or fins, fish or not, brightness of loose hair at the outline.
        let finish: V4
    }

    private struct Batch {
        let model: AnimalModel
        /// Good enough for shadows and reflections.
        let far: AnimalModel
        let finish: V4
        var instances: [Instance] = []
        let dry: Bool
        /// Close enough for a shadow worth drawing.
        var shadows = 0
    }

    private struct Memory {
        var bones: [Matrix]
        var swim: V4
    }

    private static let paletteSize = 16384
    private let paint, cast: MTLRenderPipelineState
    private let palettes: [MTLBuffer]
    private let textures: TextureLibrary
    private let folder: URL
    private var species: [String: Species] = [:]
    private var batches: [String: Batch] = [:]
    private var memory: [Int: Memory] = [:]
    private var palette: MTLBuffer

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL, copies: Int = 3) throws {
        textures = TextureLibrary(device)
        folder = assets.appendingPathComponent("Wildlife")
        paint = try library.pipeline("placeAnimal", "paintAnimal") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
        cast = try library.pipeline("castAnimal", nil)
        palettes = try (0..<copies).map { _ in
            guard let buffer = device.makeBuffer(length: Self.paletteSize * MemoryLayout<Rows>.stride) else {
                throw MetalFailure.allocation("animal bones")
            }
            buffer.label = "Animal bones"
            return buffer
        }
        palette = palettes[0]
    }

    private func load(_ creature: Creature) throws -> Species {
        if let known = species[creature.model] { return known }
        let near = try AnimalModel(textures, folder: folder, name: creature.model)
        let finish: V4 =
            switch creature.gesture {
            case .fish: V4(0.8, 1, 0, 0)
            case .bird: V4(0.35, 0, 0.8, 0)
            case .grazer: V4(0.1, 0, 1.6, 0)
            case .insect: V4(0.7, 0, 0, 0)
            }
        let made = Species(
            near: near, far: (try? AnimalModel(textures, folder: folder, name: creature.model + "Far")) ?? near,
            rig: AnimalRig(near), finish: finish)
        species[creature.model] = made
        return made
    }

    /// Pose what can be seen and fill this frame's buffers.
    func prepare(_ creatures: [Creature], frame: Frame, index: Int) throws {
        palette = palettes[index]
        let rows = palette.contents().bindMemory(to: Rows.self, capacity: Self.paletteSize)
        var used = 0
        let eye = simd_make_float3(frame.eye)
        let forward = simd_make_float3(frame.forward)
        let pixel = frame.up.w
        batches = [:]
        var remembered: [Int: Memory] = [:]
        for creature in creatures {
            let offset = creature.position - eye
            let distance = length(offset)
            let kind = try load(creature)
            let reach = kind.near.reach * creature.scale
            guard reach / max(distance, 0.1) > pixel * 0.8 else { continue }
            // Things behind still show in the lake and throw shadows when they are close.
            guard dot(offset, forward) > -reach - 12 || distance < 25 else { continue }
            let place = translation(offset) * Matrix(creature.attitude) * scaled(creature.scale)
            let bones = kind.rig.pose(creature.gesture).map { place * $0 }
            guard used + bones.count * 2 <= Self.paletteSize else { break }
            var swim = V4.zero
            var hinge = V4.zero
            if case .fish(let g) = creature.gesture {
                swim = V4(g.phase, g.strength, g.bend, g.fins)
                let facts = kind.near.facts
                hinge = V4(facts["finX"] ?? 0, facts["finY"] ?? 0, facts["finZ"] ?? 0, facts["length"] ?? 1)
            }
            // Poses are remembered in world places. `frame.previous` takes them relative to this frame's eye.
            let world = bones.map { translation(eye) * $0 }
            let last = memory[creature.id]
            let older = last?.bones.count == bones.count ? last!.bones.map { translation(-eye) * $0 } : bones
            for (i, bone) in bones.enumerated() { rows[used + i] = Rows(bone) }
            for (i, bone) in older.enumerated() { rows[used + bones.count + i] = Rows(bone) }
            remembered[creature.id] = Memory(bones: world, swim: swim)
            let close = distance < reach * 55 + 1
            let name = creature.model + (close ? "" : "Far")
            var batch =
                batches[name]
                ?? Batch(
                    model: close ? kind.near : kind.far, far: kind.far, finish: kind.finish,
                    dry: kind.finish.y == 0)
            let instance = Instance(
                now: UInt32(used), before: UInt32(used + bones.count), look: creature.look, swim: swim,
                swimBefore: last?.swim ?? swim, hinge: hinge)
            used += bones.count * 2
            if distance < 60 + reach * 20 {
                // Those that cast shadows come first.
                batch.instances.insert(instance, at: 0)
                batch.shadows += 1
            } else {
                batch.instances.append(instance)
            }
            batches[name] = batch
        }
        memory = remembered
    }

    private func scaled(_ s: Float) -> Matrix { Matrix(diagonal: [s, s, s, 1]) }

    func draw(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture, mirror: Bool
    ) {
        encoder.setRenderPipelineState(paint)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(palette, offset: 0, index: 5)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        for (index, texture) in [sky.sky, sky.air, ridges, shadows.map].enumerated() {
            encoder.setFragmentTexture(texture, index: 2 + index)
        }
        for batch in batches.values where !mirror || batch.dry {
            let model = mirror ? batch.far : batch.model
            encoder.setFragmentTexture(model.color, index: 0)
            encoder.setFragmentTexture(model.surface, index: 1)
            withUnsafeBytes(of: batch.finish) {
                encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2)
            }
            drawInstances(encoder, batch, of: model, batch.instances.count)
        }
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(cast)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(palette, offset: 0, index: 5)
        for batch in batches.values { drawInstances(encoder, batch, of: batch.far, batch.shadows) }
    }

    /// Inline constants hold 4 KB, so long batches go in pieces.
    private func drawInstances(
        _ encoder: MTLRenderCommandEncoder, _ batch: Batch, of model: AnimalModel, _ count: Int
    ) {
        let most = 4096 / MemoryLayout<Instance>.stride
        for start in stride(from: 0, to: count, by: most) {
            let some = min(most, count - start)
            batch.instances.withUnsafeBufferPointer {
                encoder.setVertexBytes(
                    $0.baseAddress! + start, length: some * MemoryLayout<Instance>.stride, index: 2)
            }
            model.mesh.draw(encoder, instances: some)
        }
    }
}
