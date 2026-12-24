/// What the picture may cost. The defaults are the full look of the game. A setting only has to change values here
/// and give them to `Renderer.quality`.
struct GraphicsQuality: Codable, Equatable {
    /// Pixels across of the picture MetalFX rebuilds. The film stage carries it on to the panel.
    var rebuiltWidth = 2304
    /// Least and most of the panel's width the scene is drawn at before that. The governor moves between them.
    var leastScale: Float = 0.42
    var mostScale: Float = 0.75
    /// Width of the lake's mirror picture against the scene's. Waves never let the lake show the finest detail.
    var mirrorShare: Float = 0.7
    /// Frames from one mirror picture to the next.
    var mirrorInterval = 2
    /// Texels along each side of a square of sun shadow.
    var shadowTexels = 2048
    /// Frames from one drawing of the shade on the bank to the next.
    var bankShadowInterval = 2
    /// Makes the picture halfway between two frames too, for about 7 ms a frame on an M3 Pro. Only captures show it so
    /// far: the window needs a display link that paces two pictures a frame, and a frame cheap enough to keep 30 a second.
    var isMotionSmoothed = false
}
