import EngineMetal
import Metal

/// Shafts of light that stand in the haze beside mountains and under broken cloud. See Shaders/Sky/LitAir.metal.
final class LitAir {
    private let shafts: SmallAir

    init(_ library: MTLLibrary) throws {
        shafts = try SmallAir(library, "Shafts", cast: "castShafts", share: 4, stands: 3000, hidesBehind: false)
    }

    /// Under one closed roof there are none, and by night too little light to see them.
    private static func shows(_ frame: Frame) -> Bool {
        frame.sun.y > 0.03 && frame.night.x < 0.5 && frame.veil.z < 0.98
    }

    func draw(
        _ command: MTLCommandBuffer, _ frame: Frame, over color: MTLTexture, depth: MTLTexture, sky: SkyLight,
        terrain: TerrainRenderer
    ) throws {
        guard Self.shows(frame) else { return shafts.skip() }
        try shafts.draw(
            command, frame, over: color, depth: depth,
            inputs: [terrain.ridges, terrain.mountains.shade, sky.clear, sky.beams], ambient: sky.ambient)
    }
}
