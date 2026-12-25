import EngineMetal
import Metal

/// The few meshes the far shore repeats. Each vertex carries a place in the thing's own frame and the part it is on.
struct FarShoreShapes {
    /// Places are codes that Shaders/FarShore/FarShore.metal fits to each house.
    let house: IndexedMesh
    /// Boxes one unit wide and long, standing on the ground, nose towards -Z.
    let vehicle, glider, liner: IndexedMesh

    private struct Builder {
        var points: [SIMD4<Float>] = []
        var triangles: [UInt32] = []

        mutating func fan(_ corners: [SIMD3<Float>], _ part: Float) {
            let first = UInt32(points.count)
            points += corners.map { SIMD4($0, part) }
            for next in 1..<UInt32(corners.count - 1) { triangles += [first, first + next, first + next + 1] }
        }

        /// The same outline at both ends, joined all round.
        mutating func prism(_ outline: [SIMD2<Float>], from: Float, to: Float, _ part: Float, taper: Float = 1) {
            let middle = outline.reduce(SIMD2(0, 0), +) / Float(outline.count)
            func ring(_ z: Float, _ scale: Float) -> [SIMD3<Float>] {
                outline.map { SIMD3(middle + ($0 - middle) * scale, z) }
            }
            let near = ring(from, taper)
            let far = ring(to, 1)
            for index in outline.indices {
                let next = (index + 1) % outline.count
                fan([near[index], near[next], far[next], far[index]], part)
            }
            fan(near, part)
            fan(far, part)
        }
    }

    init(_ device: MTLDevice) throws {
        func mesh(_ name: String, _ build: (inout Builder) -> Void) throws -> IndexedMesh {
            var builder = Builder()
            build(&builder)
            return try IndexedMesh(
                device: device, name: name, vertices: builder.points, triangles: builder.triangles)
        }
        house = try mesh("Far house", Self.buildHouse)
        vehicle = try mesh("Far vehicle") {
            let outline: [SIMD2<Float>] = [
                [-0.5, 0.06], [-0.5, 0.72], [-0.4, 0.93], [-0.22, 1], [0.22, 1], [0.4, 0.93], [0.5, 0.72],
                [0.5, 0.06],
            ]
            $0.prism(outline, from: -0.5, to: -0.44, 0, taper: 0.8)
            $0.prism(outline, from: -0.44, to: 0.5, 0)
        }
        glider = try mesh("Paraglider", Self.buildGlider)
        liner = try mesh("Airliner") {
            let round = (0..<8).map { index -> SIMD2<Float> in
                let turn = Float(index) * .pi / 4
                return SIMD2(3 * sin(turn), 3 * cos(turn))
            }
            $0.prism(round, from: -32, to: -26, 0, taper: 0.3)
            $0.prism(round, from: -26, to: 30, 0)
            for side in [Float(-1), 1] {
                $0.fan([[2 * side, 0, -8], [30 * side, 2, 12], [30 * side, 2, 15], [2 * side, 0, 5]], 0)
                $0.fan([[side, 1, 24], [10 * side, 1.5, 30], [10 * side, 1.5, 32], [side, 1, 30]], 0)
            }
            $0.fan([[0, 3, 22], [0, 11, 30], [0, 11, 33], [0, 3, 30]], 0)
        }
    }

    private static func buildHouse(_ mesh: inout Builder) {
        let sides: [Float] = [-1, 1]
        for a in sides {
            mesh.fan([[a, 0, -1], [a, 0, 1], [a, 1, 1], [a, 1, -1]], 0)
            mesh.fan([[-1, 0, a], [1, 0, a], [1, 1, a], [0, 2, a], [-1, 1, a]], 1)
            mesh.fan([[a, 1, -1], [a, 1, 1], [0, 2, 1], [0, 2, -1]], 2)
            mesh.fan([[-1, 1, a], [1, 1, a], [0, 2, a]], 5)
            // The underside of the roof and the boards along its edges. Half marks the lower edge.
            mesh.fan([[a, 1, -1], [a, 1, 1], [0, 2, 1], [0, 2, -1]], 3.5)
        }
        func board(_ from: SIMD3<Float>, _ to: SIMD3<Float>) {
            let first = UInt32(mesh.points.count)
            mesh.points += [SIMD4(from, 3), SIMD4(to, 3), SIMD4(to, 3.5), SIMD4(from, 3.5)]
            mesh.triangles += [first, first + 1, first + 2, first, first + 2, first + 3]
        }
        for a in sides {
            board([a, 1, -1], [a, 1, 1])
            for b in sides { board([a, 1, b], [0, 2, b]) }
            mesh.fan([[a, 0, -1], [a, 0, 1], [a, 1, 1], [a, 1, -1]], 4)
            mesh.fan([[-1, 0, a], [1, 0, a], [1, 1, a], [-1, 1, a]], 4)
        }
        mesh.fan([[-1, 1, -1], [1, 1, -1], [1, 1, 1], [-1, 1, 1]], 4)
    }

    /// A wing of eleven metres over its pilot, 1 unit to the metre except across the span.
    private static func buildGlider(_ mesh: inout Builder) {
        func rib(_ index: Int) -> (front: SIMD3<Float>, back: SIMD3<Float>) {
            let along = Float(index) / 6 - 1
            let turn = along * 1.05
            let chord = 1.35 * (1 - 0.55 * along * along * along * along)
            let x = sin(turn) * 5.6 / 11.2
            let y = 7.4 - 5.4 * (1 - cos(turn))
            return (SIMD3(x, y, -chord), SIMD3(x, y - 0.15, chord))
        }
        for index in 0..<12 {
            let one = rib(index)
            let two = rib(index + 1)
            mesh.fan([one.front, two.front, two.back, one.back], 0)
        }
        mesh.prism([[-0.03, -0.5], [-0.03, 0.6], [0.03, 0.6], [0.03, -0.5]], from: -0.5, to: 0.6, 1)
    }
}
