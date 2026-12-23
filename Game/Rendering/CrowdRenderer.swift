import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Draws everybody but the paddler: a dozen figures at three levels of detail, instanced.
final class CrowdRenderer {
    /// Bone matrices now and a frame ago, then a colour for each kind of surface and the lamp. Mirrors `Dressed` in Shaders/Crowd.metal.
    private static let stride = (2 * Figure.bones) * 64 + (Figure.kinds + 1) * 16
    /// One more than the frames in flight, so a buffer is never written while the GPU reads it.
    private static let slots = 4
    private static let most = 256

    private struct Group {
        let level: Figure.Level
        let first: Int
        var count: Int
        let near: Bool
    }

    private let vertices, indices: MTLBuffer
    private let ring: [MTLBuffer]
    private let paint, cast: MTLRenderPipelineState
    private let kayak, paddle: (near: Model, far: Model)
    private var turn = 0
    private var groups: [Group] = []
    private var last: [Int: (place: Matrix, bones: [Matrix])] = [:]
    private var lastBoats: [(hull: Matrix, paddle: Matrix)] = []

    init(_ device: MTLDevice, _ library: MTLLibrary, _ models: ModelRenderer, file: CrowdFile) throws {
        let size = file.head.vertices * 32
        func buffer(_ range: Range<Int>) throws -> MTLBuffer {
            try file.data.withUnsafeBytes { raw in
                guard
                    let made = device.makeBuffer(
                        bytes: raw.baseAddress! + range.lowerBound, length: range.count,
                        options: .storageModeShared)
                else { throw MetalFailure.allocation("crowd") }
                return made
            }
        }
        vertices = try buffer(file.body..<(file.body + size))
        indices = try buffer((file.body + size)..<(file.body + size + file.head.indices * 4))
        ring = try (0..<Self.slots).map { _ in
            guard let made = device.makeBuffer(length: Self.most * Self.stride, options: .storageModeShared)
            else { throw MetalFailure.allocation("crowd poses") }
            return made
        }
        paint = try library.pipeline("placeCrowd", "paintCrowd") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
        cast = try library.pipeline("castCrowd", nil)
        kayak = (try models.load("Kayak"), try models.load("KayakFar"))
        paddle = (try models.load("Paddle"), try models.load("PaddleFar"))
    }

    /// Kayaks and paddles of the others.
    func boats(_ crowd: Crowd, eye: V3, moved: Bool) -> [ModelRenderer.Placed] {
        let now = crowd.boats.map { boat in
            (hull: boat.place, paddle: boat.place * translation(boat.stroke.centre) * Matrix(boat.stroke.rotation))
        }
        let before = moved && lastBoats.count == now.count ? lastBoats : now
        lastBoats = now
        let shift = translation(-eye)
        var out: [ModelRenderer.Placed] = []
        for member in crowd.members where member.shown {
            guard case .boat(let i) = member.mount, !crowd.boats[i].stands else { continue }
            let away = distance(simd_make_float3(now[i].hull.columns.3), eye)
            guard away < Crowd.range else { continue }
            for (pair, a, b) in [(kayak, now[i].hull, before[i].hull), (paddle, now[i].paddle, before[i].paddle)] {
                out.append(
                    ModelRenderer.Placed(
                        model: away > 25 ? pair.far : pair.near, far: pair.far, now: shift * a, before: shift * b,
                        wetLine: 0.05))
            }
        }
        return out
    }

    func pose(_ crowd: Crowd, eye: Eye, moved: Bool) {
        turn = (turn + 1) % Self.slots
        var lots: [Int: [(figure: Int, bones: [Matrix], before: [Matrix], colors: [V4])]] = [:]
        let shift = translation(-eye.position)
        var seen: [Int: (place: Matrix, bones: [Matrix])] = [:]
        let dark = V4(0, 0, 0, 0)
        for (i, member) in crowd.members.enumerated() where member.shown && !member.bones.isEmpty {
            let there = simd_make_float3(member.place.columns.3)
            let away = distance(there, eye.position)
            guard away < Crowd.range else { continue }
            seen[i] = (member.place, member.bones)
            let old = moved ? last[i] ?? (member.place, member.bones) : (member.place, member.bones)
            let zoomed = away * tan(eye.fov * .pi / 360) / tan(Float(23) * .pi / 180)
            let level = zoomed < 9 ? 0 : zoomed < 45 ? 1 : 2
            let (now, before) = (shift * member.place, shift * old.0)
            // The lamp stands on whatever carries the person.
            let own = translation(member.spot) * rotation(-member.heading, [0, 1, 0])
            let lamp = member.lamp.map { shift * member.place * scaled(1 / member.size) * own.inverse * V4($0, 1) }
            let colors = member.colors + [lamp ?? dark]
            lots[member.figure * 3 + level, default: []].append(
                (member.figure, member.bones.map { now * $0 }, old.1.map { before * $0 }, colors))
            for prop in member.props {
                func bones(_ place: Matrix) -> [Matrix] {
                    var bones = [Matrix](repeating: place * prop.place, count: Figure.bones)
                    if let waist = prop.waist { bones[1] = place * waist }
                    return bones
                }
                lots[prop.figure * 3 + level, default: []].append(
                    (prop.figure, bones(now), bones(before), colors))
            }
        }
        last = seen
        groups = []
        var next = 0
        let base = ring[turn].contents()
        for (key, lot) in lots.sorted(by: { $0.key < $1.key }) {
            let people = lot.prefix(Self.most - next)
            guard let first = people.first else { continue }
            groups.append(
                Group(
                    level: crowd.file.head.figures[first.figure].levels[key % 3], first: next, count: people.count,
                    near: key % 3 < 2))
            for person in people {
                let at = base + next * Self.stride
                let half = Figure.bones * 64
                person.bones.withUnsafeBytes { at.copyMemory(from: $0.baseAddress!, byteCount: half) }
                person.before.withUnsafeBytes { (at + half).copyMemory(from: $0.baseAddress!, byteCount: half) }
                person.colors.withUnsafeBytes {
                    (at + 2 * half).copyMemory(from: $0.baseAddress!, byteCount: (Figure.kinds + 1) * 16)
                }
                next += 1
            }
        }
    }

    private func draw(_ encoder: MTLRenderCommandEncoder, nearOnly: Bool) {
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(vertices, offset: 0, index: 1)
        encoder.setVertexBuffer(ring[turn], offset: 0, index: 5)
        for group in groups where group.near || !nearOnly {
            encoder.setVertexBufferOffset(group.first * Self.stride, index: 5)
            encoder.drawIndexedPrimitives(
                type: .triangle, indexCount: group.level.count, indexType: .uint32, indexBuffer: indices,
                indexBufferOffset: group.level.start * 4, instanceCount: group.count)
        }
    }

    func draw(_ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture) {
        guard !groups.isEmpty else { return }
        encoder.setRenderPipelineState(paint)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        for (index, texture) in [sky.sky, sky.air, ridges, shadows.map].enumerated() {
            encoder.setFragmentTexture(texture, index: 2 + index)
        }
        draw(encoder, nearOnly: false)
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder) {
        guard !groups.isEmpty else { return }
        encoder.setRenderPipelineState(cast)
        draw(encoder, nearOnly: true)
    }
}

private func scaled(_ s: Float) -> Matrix { Matrix(diagonal: V4(s, s, s, 1)) }
