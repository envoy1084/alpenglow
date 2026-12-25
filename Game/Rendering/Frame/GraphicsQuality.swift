/// What the picture may cost. The defaults are the full look of the game. A setting only has to change values here
/// and give them to `Renderer.quality`.
struct GraphicsQuality: Codable, Equatable {
    /// Pixels across of the picture MetalFX rebuilds. The film stage carries it on to the panel.
    var rebuiltWidth = 2304
    /// Least and most of the panel's width the scene is drawn at before that. The governor moves between them.
    var drawn: ClosedRange<Float> = 0.46...0.67
    /// Width of the lake's mirror picture against the scene's. Waves never let the lake show the finest detail.
    var mirrorShare: Float = 0.7
    /// Frames from one mirror picture to the next.
    var mirrorInterval = 2
    /// Texels along each side of a square of sun shadow.
    var shadowTexels = 2048
    /// Frames from one drawing of the shade on the bank to the next.
    var bankShadowInterval = 2
    /// How far whole trees stand, and how small the pictures of trees may get, against the usual.
    var treeReach: Float = 1
    /// Share of the trees that stand.
    var treeShare: Float = 1
    /// How far herbs and stones lie around the eye, against the usual.
    var groundReach: Float = 1
    /// Cells from the middle of each ring of the lake's surface to its edge.
    var waterCells = 128
    /// Points along each side of the grids that move the lake around the boat.
    struct WaterGrids: Codable, Equatable {
        /// At most 1024: two columns of it fill the memory of a threadgroup.
        var wake = 1024
        var ripples = 512
        var caustics = 768
    }
    var waterGrids = WaterGrids()
    /// Drops against the usual number.
    var sprayShare: Float = 1
    /// Pixels round the horizon of the painted clouds. Painting takes 256 slices, so it must divide by them.
    var cloudWidth = 5120
    /// How closely the light between things is looked at. Mirrors `Rays` in Shaders/Frame/Near.metal.
    struct NearRays: Codable, Equatable {
        /// Planes through each place, and looks along each of their two sides.
        var slices: Int32
        var steps: Int32
    }
    /// Nil leaves things close together without light and shade from each other.
    var nearLight: NearRays? = NearRays(slices: 2, steps: 6)
    /// How far off buildings and boats show every board, against the usual.
    var buildingReach: Float = 1
    /// Makes the picture halfway between two frames too, for about 7 ms a frame on an M3 Pro.
    var isMotionSmoothed = false

    /// For the boathouse. The room hardly moves, so its picture settles from fewer pixels, and what lies outside the
    /// doors is small in it.
    var indoors: GraphicsQuality {
        var calm = self
        calm.drawn = min(0.36, drawn.lowerBound)...min(0.55, drawn.upperBound)
        calm.mirrorInterval = max(4, mirrorInterval)
        calm.bankShadowInterval = max(8, bankShadowInterval)
        calm.nearLight = nearLight.map { NearRays(slices: min(2, $0.slices), steps: min(5, $0.steps)) }
        calm.groundReach = min(0.6, groundReach)
        calm.treeReach = min(1, treeReach)
        return calm
    }
}
