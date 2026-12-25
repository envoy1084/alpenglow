import EngineCore
import EngineMetal
import Metal

/// Finds out which look suits this Mac, once, while the game loads for the first time. The player sees nothing of it.
enum FirstLook {
    private static let share: Float = 0.5
    /// Over the village and down the lake: woods, houses, water and sky, much as from the seat. The times in `Look`
    /// were taken from here.
    private static let view = Eye(
        position: [-1230, 96, 560], forward: CameraSubject.direction(84 * .pi / 180, -4 * .pi / 180),
        fov: LensSettings.angle(24))
    /// Frames before the chip runs at its full clock, and the seconds that count after them.
    private static let (warmUp, seconds) = (24, 2.4)

    /// Milliseconds a frame over the village takes at the usual look. Blocks for about three seconds, so call it off the
    /// main thread, before anyone else uses `world`.
    static func measure(_ world: World, width: Int, height: Int) throws -> Double {
        let (renderer, scene) = (world.renderer, world.scene)
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        spec.usage = [.renderTarget, .shaderRead]
        spec.storageMode = .private
        guard let output = renderer.device.makeTexture(descriptor: spec) else {
            throw MetalFailure.allocation("first look")
        }
        scene.begin(at: Start(name: "", note: "", place: Start.all[0].place, heading: 0.98))
        scene.days.pace = 0
        scene.weather = Weather(.fair, hour: 5.9)
        scene.fixedEye = view
        defer { scene.fixedEye = nil }
        renderer.governor.fixed = share
        defer { renderer.governor.fixed = nil }
        var drawn: [MTLCommandBuffer] = []
        while true {
            scene.update(1.0 / 60)
            drawn.append(try renderer.draw(scene, dt: 1.0 / 60, output: output, whole: drawn.isEmpty))
            guard drawn.count > warmUp, let now = drawn.last(where: { $0.status == .completed }) else { continue }
            if now.gpuEndTime - drawn[warmUp - 1].gpuEndTime > seconds { break }
        }
        drawn.last?.waitUntilCompleted()
        try renderer.forget()
        // Frames follow each other without a pause, so the time from one end to the next is what one costs.
        let ends = drawn.dropFirst(warmUp - 1).map(\.gpuEndTime)
        let times = zip(ends, ends.dropFirst()).map { $1 - $0 }.sorted()
        return times[times.count / 2] * 1000
    }
}
