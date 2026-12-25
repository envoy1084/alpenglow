import EngineCore
import EngineMetal
import Metal
import simd

/// Draws the floating lanterns of the guided day: a slice of larch, a pole with a pennant, a brass lamp and its light.
final class LanternRenderer {
    /// Mirrors `LanternVertex` in Shaders/Models/Lantern.metal.
    private struct Vertex: BitwiseCopyable {
        var place, normal: (Float, Float, Float)
        var part: Float
    }

    /// Mirrors `LanternPlace`.
    private struct Placed: BitwiseCopyable {
        var now = identity
        var before = identity
        /// Brightness of the flame, size of its halo, seconds, and height of the flame over the water.
        var glow = V4.zero
        /// Where the pennant points, how far it lifts, and how fast it beats.
        var wind = V4.zero
    }

    /// Outline from the axis outwards, as radius and height in metres. Each part is turned on a lathe.
    private static let outlines: [(part: Float, points: [SIMD2<Float>])] = [
        (
            0,
            [
                [0, -0.05], [0.27, -0.05], [0.31, -0.03], [0.325, 0.01], [0.32, 0.055], [0.305, 0.07], [0, 0.07],
            ]
        ),
        // An iron foot, the ash pole and a ring that carries the lamp.
        (1, [[0.075, 0.07], [0.075, 0.08], [0.034, 0.09], [0.034, 0.16], [0.02, 0.165]]),
        (0, [[0.019, 0.16], [0.017, 0.60], [0.016, height]]),
        (
            1,
            [[0.016, height - 0.02], [0.05, height - 0.015], [0.115, height + 0.012], [0.09, height + 0.022]]
        ),
        (1, [[0.09, height + 0.022], [0.09, height + 0.035], [0.07, height + 0.035]]),
        (
            2,
            [
                [0.068, height + 0.035], [0.078, height + 0.07], [0.08, height + 0.12], [0.078, height + 0.17],
                [0.068, height + 0.205],
            ]
        ),
        (
            1,
            [
                [0.07, height + 0.202], [0.105, height + 0.202], [0.105, height + 0.214], [0.06, height + 0.255],
                [0.03, height + 0.27], [0.03, height + 0.29], [0, height + 0.296],
            ]
        ),
    ]
    /// Metres from the water to the foot of the lamp, and to the flame above it.
    private static let height: Float = 0.92
    private static let flame: Float = height + 0.12

    /// Beyond this many metres only the light of day is left of them.
    private static let range: Float = 900

    private let paint, halo: MTLRenderPipelineState
    private let mesh: IndexedMesh
    private let test: MTLDepthStencilState
    private var placed: [Placed] = []
    /// The lit lanterns on board, which `ModelRenderer` draws. Only their glow comes from here.
    private var aboard: [Placed] = []
    private var last: [SIMD2<Float>: Matrix] = [:]

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        paint = try library.pipeline("placeLantern", "paintLantern") {
            $0.colorAttachments.addSceneTargets()
        }
        halo = try library.pipeline("placeHalo", "paintHalo") {
            WaterRenderer.addTargets($0)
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
        // The pennant: a strip of cloth that the vertex shader blows out. x runs along it, y across.
        let first = UInt32(vertices.count)
        let pieces = 12
        for i in 0...pieces {
            for edge in [Float(-1), 1] {
                vertices.append(
                    Vertex(place: (Float(i) / Float(pieces), edge, 0), normal: (0, 0, 1), part: 3))
            }
            guard i < pieces else { continue }
            let k = first + UInt32(i) * 2
            triangles += [k, k + 1, k + 2, k + 2, k + 1, k + 3]
        }
        return try IndexedMesh(device: device, name: "Lantern", vertices: vertices, triangles: triangles)
    }

    /// Call once a frame before drawing. The lanterns ride the same waves as the kayak.
    func prepare(_ beacons: [Beacon], swell: Swell, eye: V3, time: Float, weather: Weather, moved: Bool) {
        let before = last
        last = [:]
        placed = beacons.filter { simd_distance($0.spot, SIMD2(eye.x, eye.z)) < Self.range }.map { beacon in
            let spot = beacon.spot
            let water = swell.surface(spot.x, spot.y)
            let lean = simd_quatf(
                from: [0, 1, 0], to: normalize([-water.slope.x * 0.8, 1, -water.slope.y * 0.8]))
            let matrix = translation([spot.x, water.height, spot.y]) * Matrix(lean)
            last[spot] = matrix
            let away = simd_distance(eye, [spot.x, water.height, spot.y])
            let phase = spot.x * 0.7
            let flicker =
                1 + 0.05 * sin(time * 7.3 + phase) * sin(time * 3.1 + phase) + 0.10 * sin(time * 1.4 + phase)
            // A flame in daylight would vanish at a distance and dazzle up close or at night.
            let power =
                mix(2.2, 26, t: simd_smoothstep(4, 110, away))
                * mix(0.3, 1, t: simd_smoothstep(0.02, 0.4, weather.sun.y)) * mix(1, 0.03, t: weather.night)
                * (1 + 9 * weather.mist)
            // It leaps up as the boat comes by, and then burns low.
            let leap = beacon.reached.map { 2.4 * exp(-$0 * 0.9) * min(1, $0 * 4) } ?? 0
            let shift = translation(-eye)
            // From far off the light stays as large as a bright star, so it can be found without an arrow.
            let size = max(0.55, away * 0.011) * (0.5 + 0.5 * beacon.flame) * (1 + 0.4 * leap)
            let wind = weather.windDirection
            let lift = simd_smoothstep(0.5, 6, weather.windSpeed)
            return Placed(
                now: shift * matrix, before: shift * (moved ? before[spot] ?? matrix : matrix),
                glow: V4(power * flicker * (beacon.flame + leap), size, time, Self.flame),
                wind: V4(wind.x, wind.y, lift, 5 + weather.windSpeed))
        }
    }

    /// The glow round every lit lantern among what is drawn.
    func glow(round objects: [ModelRenderer.Placed], weather: Weather) {
        aboard = objects.compactMap { object -> Placed? in
            guard object.lamp > 0.01, object.gear?.contains(Gear.lantern.part) ?? true,
                let glass = object.model.lanternGlass
            else { return nil }
            var one = Placed()
            one.now = object.now * translation([glass.x, glass.y, glass.z])
            let away = simd_length(V3(one.now.columns.3.x, one.now.columns.3.y, one.now.columns.3.z))
            one.glow = V4(
                0.16 * object.lamp * mix(1, 0.03, t: weather.night) * (1 + 2 * weather.mist),
                max(0.20, away * 0.012), 0,
                0)
            return one
        }
    }

    func draw(_ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture) {
        guard !placed.isEmpty else { return }
        encoder.setRenderPipelineState(paint)
        encoder.setCullMode(.none)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        encoder.setFragmentTextures([sky.sky, sky.air, ridges, shadows.map])
        for one in placed {
            encoder.set(one, at: 2)
            mesh.draw(encoder)
        }
    }

    /// After the lake, which would cover it.
    func drawHalo(_ encoder: MTLRenderCommandEncoder) {
        guard !placed.isEmpty || !aboard.isEmpty else { return }
        encoder.setRenderPipelineState(halo)
        encoder.setDepthStencilState(test)
        for one in placed + aboard {
            encoder.set(one, at: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }
}
