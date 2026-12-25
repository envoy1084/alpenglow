import EngineCore
import EngineMetal
import Foundation
import Metal
import MetalKit
import os
import simd

/// The same geometry appears in the lake and in the direct view.
final class BoathouseRenderer {
    private struct Room {
        var axes = identity
        var lamps = V4.zero
        var sun = V4.zero
        var settings = V4.zero
        var ends = (V4.zero, V4.zero)
        var before = (V4.zero, V4.zero)
        var table = V4.zero
    }

    private struct Piece {
        var hinge: Matrix
        var before: Matrix
        var tint, surface: V4
    }

    /// Stops between dusk and noon.
    private static let lift: Float = 5

    private let device: MTLDevice
    private let assets: URL
    private let models: ModelRenderer
    private let paint, fade, cast, carve: MTLRenderPipelineState
    private let test: MTLDepthStencilState
    private let shell: BoathouseMesh
    private let emptyDepth: MTLTexture
    private var close: (house: BoathouseMesh, light: BoathouseLight)?
    private var room = Room()
    /// The player's own photographs. They are read from files on another thread.
    private let prints = OSAllocatedUnfairLock<MTLTexture?>(uncheckedState: nil)
    private var previousDoors: Float = 1
    private var previousSun: V4?
    private var visible = false
    private(set) var tied = false
    var bytes: Int {
        shell.bytes + emptyDepth.allocatedSize + (close.map { $0.house.bytes + $0.light.bytes } ?? 0)
    }

    init(_ device: MTLDevice, _ library: MTLLibrary, models: ModelRenderer, assets: URL) throws {
        self.device = device
        self.models = models
        self.assets = assets
        shell = try BoathouseMesh(device, assets: assets, name: "BoathouseFar", models: models)
        emptyDepth = try device.renderTarget(.depth32Float, 1, 1, label: "No carved peaks")
        paint = try library.painted("placeBoathouse", "paintBoathouse", cuts: false)
        fade = try library.painted("placeBoathouse", "paintBoathouse", cuts: true)
        cast = try library.pipeline("castBoathouse", nil)
        carve = try library.pipeline("carveShadow", nil)
        test = try device.depthTest(write: true)
    }

    /// Puts other photographs on the wall, on a sheet laid out like Art/Boathouse/Journal.jpg.
    func hang(_ sheet: CGImage) {
        let options: [MTKTextureLoader.Option: Any] = [
            .generateMipmaps: true, .SRGB: true, .textureStorageMode: MTLStorageMode.private.rawValue,
        ]
        let hung = try? MTKTextureLoader(device: device).newTexture(cgImage: sheet, options: options)
        prints.withLockUnchecked { $0 = hung }
    }

    func prepare(_ scene: Scene, frame: Frame) throws {
        let house = scene.boathouse
        tied = house.tied
        if tied {
            // The forward deck line and the stern toggle pitch, roll and heave with the hull.
            let bow = Boathouse.local(scene.kayak.point([-0.169, 0.201, -1.20]))
            let stern = Boathouse.local(scene.kayak.point([0, 0.202, 1.971]))
            let ends = (V4(bow - [0.16, 0.25, 0.17], 0), V4(stern - [0.27, -3.02, 0.14], 0))
            room.before = frame.forward.w > 0 ? room.ends : ends
            room.ends = ends
        }
        let offset = Boathouse.origin - scene.eye.position
        let range = length(offset)
        visible = range < 2600 && ViewSides(frame.clip).sees(offset - Boathouse.forward * 3.3, reach: 12)
        if range < 85, close == nil {
            close = try (
                BoathouseMesh(device, assets: assets, name: "Boathouse", models: models),
                BoathouseLight(device, assets: assets)
            )
        } else if range > 100 {
            close = nil
            previousSun = nil
        }
        room.axes = Boathouse.axes
        room.axes.columns.3 = V4(offset, 1)
        // The film is set for the lake outside. By day a real lamp would vanish and the room would sink into black, so
        // both rise with the light in the doorway, as they do for an eye that has got used to the shade.
        let day = simd_smoothstep(-0.10, 0.45, frame.sun.y)
        let gain = exp2(day * Self.lift)
        room.lamps = house.lamps * gain
        previousDoors = frame.forward.w > 0 ? room.settings.x : house.doors
        room.settings = V4(house.doors, gain, range, 1 + day * 2.5)
        room.table = house.tableSky
        if let sun = house.sunLamp {
            room.sun = V4(cos(sun.angle), sin(sun.angle), sun.height, 1)
        } else {
            room.sun = V4(0.1, -0.1, 1.06, 0)
        }
    }

    /// Reuse the depth of the terraces until the lamp moves. Stored in table space, independent of the eye.
    func relief(_ command: MTLCommandBuffer) throws {
        guard let close, visible, previousSun != room.sun, room.sun.w > 0 || room.lamps.x > 0 else { return }
        try command.render("Relief", depth: close.light.peaks) { encoder in
            encoder.setRenderPipelineState(carve)
            encoder.setDepthStencilState(test)
            encoder.setCullMode(.none)
            encoder.set(room, at: 14)
            for part in close.house.parts where part.kind == 9 || part.kind == 5 {
                close.house.mesh.draw(encoder, triangles: part.triangles)
            }
        }
        previousSun = room.sun
    }

    private func piece(_ part: BoathouseMesh.Part) -> Piece {
        func turn(_ doors: Float) -> Matrix {
            part.side == 0 ? identity : Boathouse.hinge(side: Float(part.side), doors: doors)
        }
        return Piece(
            hinge: turn(room.settings.x), before: turn(previousDoors), tint: V4(part.tint, part.scale),
            surface: V4(
                Float(part.kind), part.lamp < 0 ? 0 : room.lamps[part.lamp],
                part.tie ? -1 : part.skin.isEmpty ? 0 : 1, 0))
    }

    func bind(_ encoder: MTLRenderCommandEncoder) {
        encoder.set(room, at: 14)
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture, mirror: Bool
    ) {
        // The kayak also reads the lamps, including when the eye looks out of the doorway.
        bind(encoder)
        guard visible else { return }
        let share = 1 - simd_smoothstep(64, 82, room.settings.z)
        let blending = !mirror && share > 0 && share < 1
        encoder.setCullMode(.none)
        encoder.setRenderPipelineState(blending ? fade : paint)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        encoder.setFragmentTextures([
            sky.sky, sky.air, ridges, shadows.map, close?.light.lamps ?? sky.sky,
            close?.light.sky ?? sky.sky, close?.light.bed ?? sky.sky,
        ])
        encoder.setFragmentTexture(close?.light.peaks ?? emptyDepth, index: 7)
        func draw(_ house: BoathouseMesh, coverage: Float) {
            for part in house.parts {
                if part.tie && !tied { continue }
                if part.kind == 9 && mirror { continue }
                let skin = house.skins[part.skin]
                let photographs = part.skin == "Journal" ? prints.withLockUnchecked { $0 } : nil
                encoder.setFragmentTexture(photographs ?? skin?.color ?? sky.sky, index: 8)
                encoder.setFragmentTexture(skin?.surface ?? sky.sky, index: 9)
                var material = piece(part)
                material.surface.w = coverage
                encoder.set(material, at: 2)
                house.mesh.draw(encoder, triangles: part.triangles)
            }
        }
        if let close, share > 0, !mirror || share > 0.5 { draw(close.house, coverage: share) }
        if blending || share == 0 || (mirror && share <= 0.5) {
            draw(shell, coverage: blending ? -share : -1)
        }
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder, view: ShadowMaps.View) {
        let offset = simd_make_float3(room.axes.columns.3 - view.centre)
        guard length(offset) < view.centre.w * 2 + 18 else { return }
        encoder.setRenderPipelineState(cast)
        encoder.setCullMode(.none)
        encoder.set(room, at: 14)
        for part in shell.parts {
            encoder.set(piece(part), at: 2)
            shell.mesh.draw(encoder, triangles: part.triangles)
        }
        if let close, view.centre.w < 10 {
            for part in close.house.parts where part.lamp >= 0 {
                encoder.set(piece(part), at: 2)
                close.house.mesh.draw(encoder, triangles: part.triangles)
            }
        }
    }
}
