import EngineCore
import EngineMetal
import Metal
import os
import simd

/// Waves, foam and whirls the boat makes, on a square of lake that follows it.
final class WakeField {
    static let width: Float = 40.96
    private static let points = 1024

    /// Water pushed by a blade or the bow. Mirrors `Push` in Shaders/Wake.metal.
    struct Push {
        var place: V4
        var force: V4
    }

    /// Where the hull presses on the lake. Mirrors `Hull` in Shaders/Wake.metal.
    struct Hull {
        var place: V4
        var shape: V4
        var motion: V4
    }

    /// A whirl left by a blade: XZ, core radius, circulation in m2/s.
    struct Swirl {
        var place: V4
    }

    /// Something the waves break against. Mirrors `Solid` in Shaders/Wake.metal.
    private struct Solid {
        var place: V4
        var turn: V4
    }

    private let disturb, forwardRows, forwardColumns, backRows, backColumns, move, carry,
        keep, hold, hear: MTLComputePipelineState
    /// Height and velocity potential of each cell.
    private let lake: MTLBuffer
    private let spectrum, moved: MTLTexture
    private var spare: MTLTexture
    /// Height and slope.
    let shape: MTLTexture
    /// Foam, calmed water and flow.
    private(set) var trail: MTLTexture
    /// Dents of drops that landed, in micrometres for each cell.
    let splashes: MTLBuffer
    /// One copy for each frame on its way through the GPU.
    private let ears: [MTLBuffer]
    private var ear = 0
    private let heard = OSAllocatedUnfairLock<Echo.Reading?>(initialState: nil)

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        let n = Self.points
        disturb = try library.kernel("disturbWater")
        func transform(columns: Bool, inverse: Bool) throws -> MTLComputePipelineState {
            try library.kernel(
                "transformWake",
                constants: .waves(n, columns: columns, inverse: inverse, fresh: !columns && !inverse))
        }
        forwardRows = try transform(columns: false, inverse: false)
        forwardColumns = try transform(columns: true, inverse: false)
        backRows = try transform(columns: false, inverse: true)
        backColumns = try transform(columns: true, inverse: true)
        move = try library.kernel("moveWake")
        carry = try library.kernel("carryFoam")
        keep = try library.kernel("storeWake")
        hold = try library.kernel("holdStill")
        hear = try library.kernel("hearWake")
        spectrum = try device.computeTarget(.rg32Float, n, n, label: "Wake spectrum")
        moved = try device.computeTarget(.rg32Float, n, n, label: "Wake moved on")
        shape = try device.computeTarget(.rgba16Float, n, n, label: "Wake")
        trail = try device.computeTarget(.rgba16Float, n, n, label: "Wake trail")
        spare = try device.computeTarget(.rgba16Float, n, n, label: "Wake trail before")
        guard let splashes = device.makeBuffer(length: n * n * 4, options: .storageModePrivate),
            let lake = device.makeBuffer(length: n * n * 8, options: .storageModePrivate)
        else { throw MetalFailure.allocation("wake") }
        (self.splashes, self.lake) = (splashes, lake)
        ears = try (0..<3).map { _ in
            guard let ear = device.makeBuffer(length: Echo.along * Echo.across * 4, options: .storageModeShared)
            else { throw MetalFailure.allocation("wake heights") }
            return ear
        }
    }

    func advance(
        _ command: MTLCommandBuffer, _ frame: Frame, hull: Hull, contact: WaterContact, solids: [Obstacle],
        swell: MTLTexture, terrain: TerrainRenderer
    ) throws {
        guard frame.wake.w > 0 else { return }
        try command.compute("Wake push") { encoder in
            encoder.set(frame, at: 0)
            encoder.set(hull, at: 1)
            encoder.setList(contact.pushes, at: 2)
            encoder.set(Int32(contact.pushes.count), at: 3)
            encoder.set(terrain.survey, at: 4)
            encoder.setBuffer(splashes, offset: 0, index: 5)
            encoder.setList(contact.swirls, at: 6)
            encoder.set(Int32(contact.swirls.count), at: 7)
            encoder.setBuffer(lake, offset: 0, index: 8)
            encoder.setTextures([shape, terrain.basin, terrain.shore, terrain.falls, swell])
            encoder.run(disturb, over: shape)
            for solid in solids { still(encoder, solid) }
            encoder.set(hull, at: 1)
            encoder.setList(contact.pushes, at: 2)
            encoder.setTextures([trail, spare])
            encoder.run(carry, over: spare)
        }
        swap(&trail, &spare)
        try command.compute("Wake") { encoder in
            encoder.setBuffer(lake, offset: 0, index: 0)
            encoder.setTextures([moved, spectrum])
            encoder.transform(forwardRows, points: Self.points, signals: 1)
            encoder.setTextures([spectrum, moved])
            encoder.transform(forwardColumns, points: Self.points, signals: 1)
            encoder.set(frame, at: 0)
            encoder.setTextures([moved, spectrum])
            encoder.run(move, over: moved)
            encoder.setTextures([spectrum, moved])
            encoder.transform(backRows, points: Self.points, signals: 1)
            encoder.setTextures([moved, spectrum])
            encoder.transform(backColumns, points: Self.points, signals: 1)
            encoder.set(hull, at: 1)
            encoder.setBuffer(lake, offset: 0, index: 8)
            encoder.setTextures([shape, spectrum, shape])
            encoder.run(keep, over: shape)
            encoder.set(Echo.spacing, at: 2)
            encoder.setBuffer(ears[ear], offset: 0, index: 3)
            encoder.setTexture(shape, index: 0)
            encoder.run(hear, over: shape, size: MTLSize(width: Echo.along, height: Echo.across, depth: 1))
        }
        let place = hull.place
        command.addCompletedHandler { [heard, buffer = ears[ear]] _ in
            let count = Echo.along * Echo.across
            let values = buffer.contents().bindMemory(to: Float.self, capacity: count)
            let reading = Echo.Reading(
                middle: SIMD2(place.x, place.y), ahead: SIMD2(place.z, place.w),
                heights: Array(UnsafeBufferPointer(start: values, count: count)))
            heard.withLock { $0 = reading }
        }
        ear = (ear + 1) % ears.count
    }

    /// The newest heights around the hull, once.
    func reading() -> Echo.Reading? {
        heard.withLock { value in
            defer { value = nil }
            return value
        }
    }

    private func still(_ encoder: MTLComputeCommandEncoder, _ solid: Obstacle) {
        let cell = Self.width / Float(Self.points)
        // A corner cell, and as many as cover it whichever way it is turned.
        let reach = min(Self.width / 4, solid.reach) + cell * 2
        let first = ((SIMD2(solid.position.x, solid.position.z) - reach) / cell).rounded(.down)
        let side = Int(2 * reach / cell) + 1
        let turn = solid.sides.x
        encoder.set(
            Solid(
                place: V4(solid.position.x, solid.position.z, solid.halfExtents.x, solid.halfExtents.z),
                turn: V4(turn.x, turn.y, first.x, first.y)), at: 1)
        encoder.set(Int32(Self.points), at: 2)
        encoder.run(hold, over: shape, size: MTLSize(width: side, height: side, depth: 1))
    }
}

extension MTLComputeCommandEncoder {
    /// A short list. An empty one still needs a binding, so it sends one zeroed element.
    func setList<Value: BitwiseCopyable>(_ values: [Value], at index: Int) {
        if values.isEmpty {
            let zeros = [UInt8](repeating: 0, count: MemoryLayout<Value>.stride)
            setBytes(zeros, length: zeros.count, index: index)
        } else {
            values.withUnsafeBytes { setBytes($0.baseAddress!, length: $0.count, index: index) }
        }
    }
}

extension MTLRenderCommandEncoder {
    func setFragmentList<Value: BitwiseCopyable>(_ values: [Value], at index: Int) {
        if values.isEmpty {
            let zeros = [UInt8](repeating: 0, count: MemoryLayout<Value>.stride)
            setFragmentBytes(zeros, length: zeros.count, index: index)
        } else {
            values.withUnsafeBytes { setFragmentBytes($0.baseAddress!, length: $0.count, index: index) }
        }
    }
}
