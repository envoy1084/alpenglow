import EngineCore
import EngineMetal
import Metal
import simd

/// Draws the floating lantern at the next stop of the tour: a slice of larch, a brass lamp and its light.
final class LanternRenderer {
    /// Mirrors `LanternVertex` in Shaders/Lantern.metal.
    private struct Vertex: BitwiseCopyable {
        var place, normal: (Float, Float, Float)
        var part: Float
    }

    /// Mirrors `LanternPlace`.
    private struct Placed: BitwiseCopyable {
        var now = identity
        var before = identity
        var glow = V4.zero
    }

    /// Outline from the axis outwards, as radius and height in metres. Each part is turned on a lathe.
    private static let outlines: [(part: Float, points: [SIMD2<Float>])] = [
        (
            0,
            [
                [0, -0.05], [0.27, -0.05], [0.31, -0.03], [0.325, 0.01], [0.32, 0.055], [0.305, 0.07], [0, 0.07],
            ]
        ),
        (1, [[0.115, 0.07], [0.115, 0.082], [0.09, 0.092], [0.09, 0.105], [0.07, 0.105]]),
        (2, [[0.068, 0.105], [0.078, 0.14], [0.08, 0.19], [0.078, 0.24], [0.068, 0.275]]),
        (
            1,
            [
                [0.07, 0.272], [0.105, 0.272], [0.105, 0.284], [0.06, 0.325], [0.03, 0.34], [0.03, 0.36],
                [0, 0.366],
            ]
        ),
    ]

    private let paint, halo: MTLRenderPipelineState
    private let mesh: IndexedMesh
    private let test: MTLDepthStencilState
    private var placed: Placed?
    private var last: (spot: SIMD2<Float>, matrix: Matrix)?

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        paint = try library.pipeline("placeLantern", "paintLantern") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
        halo = try library.pipeline("placeHalo", "paintHalo") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
            $0.colorAttachments[1].writeMask = []
            guard let light = $0.colorAttachments[0] else { return }
            light.isBlendingEnabled = true
            light.sourceRGBBlendFactor = .one
            light.destinationRGBBlendFactor = .one
        }
        test = try device.depthTest(write: false)
        mesh = try Self.turned(device)
    }

    private static func turned(_ device: MTLDevice) throws -> IndexedMesh {
        let sides = 48
        var vertices: [Vertex] = []
        var triangles: [UInt32] = []
        for (part, points) in outlines {
            for (a, b) in zip(points, points.dropFirst()) {
                let along = normalize(b - a)
                let first = UInt32(vertices.count)
                for i in 0...sides {
                    let angle = Float(i) / Float(sides) * 2 * .pi
                    let (s, c) = (sin(angle), cos(angle))
                    for p in [a, b] {
                        vertices.append(
                            Vertex(
                                place: (p.x * c, p.y, p.x * s), normal: (along.y * c, -along.x, along.y * s),
                                part: part))
                    }
                    guard i < sides else { continue }
                    let k = first + UInt32(i) * 2
                    triangles += [k, k + 1, k + 2, k + 2, k + 1, k + 3]
                }
            }
        }
        return try IndexedMesh(device: device, name: "Lantern", vertices: vertices, triangles: triangles)
    }

    /// Call once a frame before drawing. The lantern rides the same waves as the kayak.
    func prepare(_ spot: SIMD2<Float>?, swell: Swell, eye: V3, time: Float, weather: Weather, moved: Bool) {
        guard let spot else {
            placed = nil
            last = nil
            return
        }
        let water = swell.surface(spot.x, spot.y)
        let lean = simd_quatf(from: [0, 1, 0], to: normalize([-water.slope.x * 0.8, 1, -water.slope.y * 0.8]))
        let matrix = translation([spot.x, water.height, spot.y]) * Matrix(lean)
        let before = moved && last?.spot == spot ? last?.matrix ?? matrix : matrix
        last = (spot, matrix)
        let away = simd_distance(eye, [spot.x, water.height, spot.y])
        let flicker = 1 + 0.05 * sin(time * 7.3) * sin(time * 3.1) + 0.10 * sin(time * 1.4)
        // A flame in daylight would vanish at a distance and dazzle up close or at night.
        let power =
            mix(2.2, 26, t: simd_smoothstep(4, 110, away))
            * mix(0.3, 1, t: simd_smoothstep(0.02, 0.4, weather.sun.y)) * mix(1, 0.03, t: weather.night)
        let shift = translation(-eye)
        // From far off the light stays as large as a bright star, so it can be found without an arrow.
        placed = Placed(
            now: shift * matrix, before: shift * before, glow: V4(power * flicker, max(0.55, away * 0.011), 0, 0))
    }

    func draw(_ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture) {
        guard let placed else { return }
        encoder.setRenderPipelineState(paint)
        encoder.setCullMode(.none)
        encoder.set(placed, at: 2)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        encoder.setFragmentTextures([sky.sky, sky.air, ridges, shadows.map])
        mesh.draw(encoder)
    }

    /// After the lake, which would cover it.
    func drawHalo(_ encoder: MTLRenderCommandEncoder) {
        guard let placed else { return }
        encoder.setRenderPipelineState(halo)
        encoder.setDepthStencilState(test)
        encoder.set(placed, at: 2)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
}
