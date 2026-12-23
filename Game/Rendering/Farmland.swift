import EngineMetal
import Foundation
import Metal

/// Hedges, orchards, hay and cattle across the lake, the tracks between them, the lake road and the railway.
/// See Art/FarShore/meadows.py.
final class Farmland {
    private let ways, things: MTLBuffer
    private let wayCount, thingCount: Int
    private let paintWay, paintThing, paintShade: MTLRenderPipelineState

    /// `shade` makes a pipeline that dims what is in the picture.
    init(
        _ device: MTLDevice, _ library: MTLLibrary, folder: URL,
        shade: (String, String) throws -> MTLRenderPipelineState
    ) throws {
        func load(_ name: String, stride: Int) throws -> (MTLBuffer, Int) {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)), data.count >= stride
            else {
                throw BuildError.resource("\(name) is missing. Run make assets.")
            }
            guard
                let buffer = data.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) })
            else { throw MetalFailure.allocation("farmland") }
            return (buffer, data.count / stride)
        }
        (ways, wayCount) = try load("Ways.bin", stride: 32)
        (things, thingCount) = try load("Meadows.bin", stride: 16)
        paintWay = try library.pipeline("layWay", "paintWay") { $0.colorAttachments[1].pixelFormat = .rg16Float }
        paintThing = try library.pipeline("standThing", "paintThing") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
        paintShade = try shade("layThingShade", "paintThingShade")
    }

    /// The caller has bound what the far shore needs.
    func drawSolids(_ encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(paintWay)
        encoder.setVertexBuffer(ways, offset: 0, index: 5)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 18, instanceCount: wayCount)
        draw(encoder, paintThing)
    }

    func drawShade(_ encoder: MTLRenderCommandEncoder) { draw(encoder, paintShade) }

    private func draw(_ encoder: MTLRenderCommandEncoder, _ pipeline: MTLRenderPipelineState) {
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(things, offset: 0, index: 5)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: thingCount)
    }
}
