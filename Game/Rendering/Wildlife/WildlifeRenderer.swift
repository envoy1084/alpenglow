import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Draws every animal near enough to see, many of a kind at once.
final class WildlifeRenderer {
    var opening: BoathouseOpening?
    /// Mirrors `Creature` in Shaders/Wildlife/Wildlife.metal.
    private struct Instance {
        var now: UInt32
        var before: UInt32
        var look: SIMD2<Float>
        var swim = V4.zero
        var swimBefore = V4.zero
        var hinge = V4.zero
        var coverage: Float = 1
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
        let far: AnimalModel
        let outline: IndexedMesh?
        let outlineColor: V4
        var near: AnimalModel?
        let rig: AnimalRig
        /// Transmission, fish (+1) or bird (-1), rim strength, optional negative contact thickness.
        let finish: V4
    }

    private struct Batch {
        let mesh: IndexedMesh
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
            $0.colorAttachments.addSceneTargets()
        }
        cast = try library.pipeline("castAnimal", "cutAnimal", color: .invalid)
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
        let insect: Bool
        if case .insect = creature.gesture { insect = true } else { insect = false }
        let far = try AnimalModel(textures, folder: folder, name: creature.model + (insect ? "" : "Far"))
        let outline: IndexedMesh?
        if case .bird = creature.gesture {
            outline = try AnimalModel.outline(textures.device, folder: folder, name: creature.model)
        } else {
            outline = nil
        }
        let finish: V4 =
            switch creature.gesture {
            case .fish: V4(0.8, 1, 0, 0)
            case .bird: V4(0.35, -1, 0.8, creature.kind == .wagtail ? -0.041 : 0)
            case .grazer: V4(0.1, 0, 1.6, 0)
            case .insect: V4(0.7, 0, 0, 0)
            }
        // Linear plumage averages. The silhouette has no UVs. Keep the colour through the handover.
        let outlineColor: V4 =
            switch creature.kind {
            case .swan, .gull: V4(0.81, 0.78, 0.73, 1)
            case .heron, .goosander, .grebe: V4(0.22, 0.22, 0.22, 1)
            case .chough, .raven, .cormorant, .coot: V4(0.018, 0.018, 0.021, 1)
            case .goldenEagle: V4(0.08, 0.055, 0.041, 1)
            case .kite: V4(0.27, 0.15, 0.083, 1)
            case .tufted: V4(0.068, 0.058, 0.052, 1)
            case .mallard, .duckling, .sawbillChick: V4(0.32, 0.21, 0.12, 1)
            default: V4(0.096, 0.096, 0.096, 1)
            }
        let made = Species(
            far: far, outline: outline, outlineColor: outlineColor, near: insect ? far : nil, rig: AnimalRig(far),
            finish: finish)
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
        let view = ViewSides(frame.clip)
        let reflection = ViewSides(frame.mirror)
        let sunRight = simd_make_float3(frame.sunRight)
        let sunUp = simd_make_float3(frame.sunUp)
        func casts(_ offset: V3, radius: Float, in cascade: V4) -> Bool {
            let p = offset - simd_make_float3(cascade)
            return max(abs(dot(p, sunRight)), abs(dot(p, sunUp))) <= cascade.w + radius
        }
        batches = [:]
        var remembered: [Int: Memory] = [:]
        for creature in creatures {
            if let opening, !opening.sees(creature.position, radius: 4) { continue }
            let offset = creature.position - eye
            let distance = length(offset)
            // The contrast of a fish through six metres of summer water is below the lake's own scatter.
            if case .fish = creature.gesture, distance > 60 || (eye.y > 0 && creature.position.y < -6) { continue }
            var kind = try load(creature)
            let reach = kind.far.reach * creature.scale
            guard reach / max(distance, 0.1) > pixel * 0.8 else { continue }
            // Things behind still show in the lake and throw shadows when they are close.
            guard dot(offset, forward) > -reach - 12 || distance < 25 else { continue }
            let detailed: Bool
            var shadow = distance < 60 + reach * 20
            if case .bird = creature.gesture {
                // Leave room for a straightened neck or a raised wing. Off-screen birds
                // need at most the light mesh, even if the camera is beside them.
                let radius = reach * 1.6
                let visible = view.sees(offset, reach: radius)
                shadow =
                    distance < 60
                    && (casts(offset, radius: radius, in: frame.cascade.0)
                        || casts(offset, radius: radius, in: frame.cascade.1))
                let image = V3(offset.x, -offset.y - 2 * eye.y, offset.z)
                guard visible || shadow || reflection.sees(image, reach: radius) else { continue }
                detailed = visible && distance < 17
            } else if case .grazer = creature.gesture {
                detailed = distance < reach * 55 + 1
            } else {
                detailed = distance < 17
            }
            if detailed, kind.near == nil {
                kind.near = try AnimalModel(textures, folder: folder, name: creature.model)
                species[creature.model] = kind
            }
            let place = translation(offset) * Matrix(creature.attitude) * scaled(creature.scale)
            let bones = kind.rig.pose(creature.gesture).map { place * $0 }
            guard used + bones.count * 2 <= Self.paletteSize else { break }
            var swim = V4.zero
            var hinge = V4.zero
            if case .fish(let g) = creature.gesture {
                swim = V4(g.phase, g.strength, g.bend, g.fins)
                let facts = kind.far.facts
                hinge = V4(facts["finX"] ?? 0, facts["finY"] ?? 0, facts["finZ"] ?? 0, facts["length"] ?? 1)
            }
            if case .bird(let g) = creature.gesture, g.open > 0.01 {
                swim = V4(g.beat, g.swing, g.open, kind.far.facts["span"] ?? 0)
            }
            // Poses are remembered in world places. `frame.previous` takes them relative to this frame's eye.
            let world = bones.map { translation(eye) * $0 }
            let last = memory[creature.id]
            let older = last?.bones.count == bones.count ? last!.bones.map { translation(-eye) * $0 } : bones
            for (i, bone) in bones.enumerated() { rows[used + i] = Rows(bone) }
            for (i, bone) in older.enumerated() { rows[used + bones.count + i] = Rows(bone) }
            remembered[creature.id] = Memory(bones: world, swim: swim)
            let instance = Instance(
                now: UInt32(used), before: UInt32(used + bones.count), look: creature.look, swim: swim,
                swimBefore: last?.swim ?? swim, hinge: hinge)
            used += bones.count * 2
            // Complementary screen-door masks meet without a gap. Only one level casts a shadow
            // or appears in the reflection, where the light mesh is enough even at arm's length.
            let detailedShare = detailed ? 1 - simd_smoothstep(15, 17, distance) : 0
            if detailed, let near = kind.near, kind.outline != nil || hinge.w > 0 {
                append(
                    instance, to: creature.model, model: near, kind: kind, coverage: detailedShare,
                    shadow: shadow)
                if detailedShare < 1 {
                    append(
                        instance, to: creature.model + "Far", model: kind.far, kind: kind,
                        coverage: -detailedShare, secondary: true)
                }
            } else if let outline = kind.outline, distance >= 60 {
                let share = simd_smoothstep(60, 66, distance)
                append(
                    instance, to: creature.model + "Outline", model: kind.far, kind: kind, outline: outline,
                    coverage: share)
                if share < 1 {
                    append(
                        instance, to: creature.model + "Far", model: kind.far, kind: kind, coverage: -share,
                        secondary: true)
                }
            } else {
                append(
                    instance, to: creature.model + (detailed ? "" : "Far"),
                    model: detailed ? kind.near ?? kind.far : kind.far, kind: kind,
                    shadow: shadow)
            }
        }
        memory = remembered
    }

    private func append(
        _ instance: Instance, to name: String, model: AnimalModel, kind: Species, outline: IndexedMesh? = nil,
        coverage: Float = 1, shadow: Bool = false, secondary: Bool = false
    ) {
        var item = instance
        item.coverage = coverage
        let finish = outline == nil ? kind.finish : kind.outlineColor
        let key = name + (secondary ? "Blend" : "")
        if batches[key] == nil {
            batches[key] = Batch(
                mesh: outline ?? model.mesh, model: model, far: kind.far, finish: finish,
                dry: kind.finish.y <= 0 && !secondary)
        }
        if shadow {
            batches[key]!.instances.insert(item, at: 0)
            batches[key]!.shadows += 1
        } else {
            batches[key]!.instances.append(item)
        }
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
            drawInstances(
                encoder, batch, of: mirror && batch.finish.w <= 0 ? model.mesh : batch.mesh, batch.instances.count)
        }
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(cast)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(palette, offset: 0, index: 5)
        for batch in batches.values where batch.shadows > 0 {
            encoder.setFragmentTexture(batch.far.color, index: 0)
            drawInstances(encoder, batch, of: batch.far.mesh, batch.shadows)
        }
    }

    /// Inline constants hold 4 KB, so long batches go in pieces.
    private func drawInstances(
        _ encoder: MTLRenderCommandEncoder, _ batch: Batch, of mesh: IndexedMesh, _ count: Int
    ) {
        let most = 4096 / MemoryLayout<Instance>.stride
        for start in stride(from: 0, to: count, by: most) {
            let some = min(most, count - start)
            batch.instances.withUnsafeBufferPointer {
                encoder.setVertexBytes(
                    $0.baseAddress! + start, length: some * MemoryLayout<Instance>.stride, index: 2)
            }
            mesh.draw(encoder, instances: some)
        }
    }
}
