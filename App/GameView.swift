import EngineCore
import EngineMac
import EngineMetal
import MetalKit
import SwiftUI

/// The window's content: the picture, the interface over it, and the player's hands on keys and mouse.
final class GameView: GameSurface {
    let director: Director
    private let overlay: OverlayView
    private var mouse = SIMD2<Float>.zero
    private var mousePaddles = false
    private var mouseSteers = false

    init(frame: NSRect, gpu: MTLDevice, resources: URL) {
        director = Director(saves: Rehearsal.saves ?? .standard)
        Typeface.register(resources)
        overlay = OverlayView(rootView: RootView(director: director))
        super.init(frame: frame, gpu: gpu, framesPerSecond: director.settings.framesPerSecond)
        // The film stage writes sRGB. Without this a wide gamut display would oversaturate it.
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        clearColor = MTLClearColor(red: 0.027, green: 0.043, blue: 0.066, alpha: 1)
        overlay.frame = bounds
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)
        director.quit = { NSApp.terminate(nil) }
        director.windowChanged = { [weak self] in self?.windowChanged() }
        director.gamepad.pressed = { [weak self] in self?.pressed($0) }
        load(gpu, resources)
    }

    private func load(_ gpu: MTLDevice, _ resources: URL) {
        DispatchQueue.global(qos: .userInitiated).async { [self, director] in
            let result = Result {
                try World.load(resources, device: gpu) { skyline in
                    DispatchQueue.main.async { director.interface.skyline = skyline }
                }
            }
            DispatchQueue.main.async {
                switch result {
                case .success(let world):
                    director.enter(world)
                    director.sound?.muted = Rehearsal.saves != nil
                    // Without speakers the game still plays.
                    do {
                        try director.sound?.start()
                        if self.isPaused { try director.sound?.setPaused(true) }
                    } catch {
                        director.say("There is no sound. \(error.localizedDescription)")
                    }
                case .failure(let error):
                    director.interface.failure = "Alpenglow cannot start. \(error.localizedDescription)"
                }
            }
        }
    }

    private func windowChanged() {
        preferredFramesPerSecond = director.settings.framesPerSecond
        guard let window, window.styleMask.contains(.fullScreen) != director.settings.fullScreen,
            !CommandLine.arguments.contains("--windowed")
        else { return }
        window.toggleFullScreen(nil)
    }

    // MARK: The loop

    override func pauseChanged(_ paused: Bool) {
        mousePaddles = false
        mouseSteers = false
        mouse = .zero
        if paused { director.pause() }
        do { try director.sound?.setPaused(paused) } catch {
            director.say("The sound did not come back. \(error.localizedDescription)")
        }
    }

    override func render(dt: Float, drawable: CAMetalDrawable) throws {
        let interface = director.interface
        guard director.world != nil else {
            try clear(drawable)
            return
        }
        let stage = interface.stage
        usesRelativeMouse = stage == .playing
        overlay.passes =
            stage == .playing ? .everything : stage == .photo && interface.panelShown ? .picture : .nothing
        if stage == .photo, !interface.panelShown { overlay.passes = .everything }
        director.gamepad.poll(menus: stage != .playing, direct: director.settings.controlMode == .advanced)
        gather(dt, stage)
        director.tick(dt)
        try director.draw(dt, to: drawable.texture, drawable: drawable)
        if director.pictureWanted {
            director.pictureWanted = false
            director.takePicture(width: drawable.texture.width, height: drawable.texture.height)
        }
    }

    /// While loading, the interface covers a plain dark picture.
    private func clear(_ drawable: CAMetalDrawable) throws {
        guard let pass = currentRenderPassDescriptor, let queue = device?.makeCommandQueue(),
            let command = queue.makeCommandBuffer(),
            let encoder = command.makeRenderCommandEncoder(descriptor: pass)
        else { throw MetalFailure.encoding("loading screen") }
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }

    private func held(_ action: Action) -> Bool { keyboard.down(director.bindings[action]) }

    private func axis(_ more: Action, _ less: Action) -> Float { (held(more) ? 1 : 0) - (held(less) ? 1 : 0) }

    /// Every stroke by its own key.
    private var directKeys: DirectWish {
        var keys = DirectWish()
        for (row, left, right) in [
            (DirectWish.Row.pull, Action.pullLeft, Action.pullRight), (.push, .pushLeft, .pushRight),
            (.side, .sideLeft, .sideRight),
        ] {
            keys[row, .left] = held(left) ? 1 : 0
            keys[row, .right] = held(right) ? 1 : 0
        }
        if mousePaddles { keys[.pull, .left] = 1 }
        if mouseSteers { keys[.pull, .right] = 1 }
        keys.ahead = held(.placeAhead)
        keys.behind = held(.placeBehind)
        keys.wide = held(.placeWide)
        keys.support = held(.placeSupport)
        keys.edge = axis(.edgeRight, .edgeLeft)
        keys.pitch = axis(.openBlade, .closeBlade)
        keys.roll = held(.roll)
        keys.exit = held(.exit)
        return keys
    }

    private func gather(_ dt: Float, _ stage: Interface.Stage) {
        let pad = director.gamepad
        var turn = mouse * 0.0021
        mouse = .zero
        switch stage {
        case .playing where director.settings.controlMode == .advanced:
            director.direct = directKeys.joined(pad.direct)
            director.restartHeldDown = held(.restart)
            turn += pad.look * 2.6 * dt
        case .playing:
            var keys = Wish()
            keys.drive = axis(.forward, .back)
            if mousePaddles, keys.drive == 0 { keys.drive = 1 }
            keys.turn = axis(.right, .left)
            keys.lean = axis(.leanRight, .leanLeft)
            keys.slide = axis(.drawRight, .drawLeft)
            keys.sternRudder = held(.sternRudder) || mouseSteers
            keys.bowRudder = held(.bowRudder)
            keys.brace = held(.brace)
            keys.braceLeft = held(.braceLeft)
            keys.braceRight = held(.braceRight)
            keys.roll = held(.roll)
            keys.exit = held(.exit)
            keys.sprint = held(.sprint)
            director.wish = keys.joined(pad.wish)
            director.restartHeldDown = held(.restart)
            turn += (SIMD2(axis(.lookRight, .lookLeft), axis(.lookUp, .lookDown)) * 1.5 + pad.look * 2.6) * dt
        case .photo:
            let quick: Float = held(.sprint) ? 9 : 2.6
            let lift = axis(.leanRight, .leanLeft) + pad.lift
            director.carry =
                V3(axis(.right, .left) + pad.move.x, lift, axis(.forward, .back) + pad.move.y) * quick
            turn += pad.look * 1.7 * dt
        default: break
        }
        if stage == .playing || stage == .photo { director.look(turn) }
    }

    // MARK: Keys and buttons

    override func pressed(_ key: Key) {
        let interface = director.interface
        switch interface.stage {
        case .loading: break
        case .title: if key == .escape { NSApp.terminate(nil) } else { director.showMenu() }
        case .menu, .paused: _ = director.menuKey(key)
        case .photo:
            if director.bindings[.readouts] == key {
                interface.panelShown.toggle()
            } else if director.bindings[.photo] == key {
                director.closePhoto()
            } else {
                _ = director.menuKey(key)
            }
        case .playing: ride(key)
        }
    }

    private func ride(_ key: Key) {
        guard key != .escape else { return director.pause() }
        switch director.bindings.action(key, in: director.settings.controlMode) {
        case .camera: director.nextCamera()
        case .photo: director.openPhoto()
        case .ahead: director.scene?.camera.recentre()
        case .readouts: director.showReadouts()
        case .skeg: director.toggleSkeg()
        case .harder: director.changeEffort(1)
        case .easier: director.changeEffort(-1)
        case .shaft: director.changeShaft()
        default: break
        }
    }

    private func pressed(_ button: PadButton) {
        let interface = director.interface
        switch (interface.stage, button) {
        case (.loading, _): break
        case (.title, _): director.showMenu()
        case (.playing, .menu): director.pause()
        case (.playing, .options): if director.scene?.kayak.capsized == false { director.openPhoto() }
        case (.playing, .camera): director.nextCamera()
        case (.playing, .ahead): director.scene?.camera.recentre()
        case (.playing, .skeg): director.toggleSkeg()
        case (.playing, .effort): director.changeEffort(1, around: true)
        case (.photo, .options), (.photo, .menu): director.closePhoto()
        case (.photo, .camera): interface.panelShown.toggle()
        case (.paused, .menu): director.resume()
        case (_, .up): director.step(.up)
        case (_, .down): director.step(.down)
        case (_, .left): director.step(.left)
        case (_, .right): director.step(.right)
        case (_, .choose): director.step(.choose)
        case (_, .back): director.step(.back)
        default: break
        }
    }

    // MARK: Mouse

    override func mouseMoved(with event: NSEvent) { if pointerCaptured { drag(event) } }
    override func mouseDragged(with event: NSEvent) { drag(event) }
    override func rightMouseDragged(with event: NSEvent) { drag(event) }

    private func drag(_ event: NSEvent) {
        mouse += SIMD2(Float(event.deltaX), -Float(event.deltaY))
    }

    override func mouseDown(with event: NSEvent) {
        if director.interface.stage == .title { director.showMenu() } else { mousePaddles = true }
    }

    override func mouseUp(with event: NSEvent) { mousePaddles = false }
    override func rightMouseDown(with event: NSEvent) { mouseSteers = true }
    override func rightMouseUp(with event: NSEvent) { mouseSteers = false }
    override func scrollWheel(with event: NSEvent) {
        director.zoom(Float(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.12 : 1))
    }
}

/// Lets the mouse through to the game where the interface has nothing to click.
final class OverlayView: NSHostingView<RootView> {
    enum Passing { case nothing, picture, everything }

    var passes = Passing.nothing

    override var acceptsFirstResponder: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        switch passes {
        case .everything: return nil
        case .picture:
            let fit = RootView.fit(bounds.size) * rootView.director.settings.textSize.scale
            return point.x < bounds.width - PhotoView.width * fit ? nil : super.hitTest(point)
        case .nothing: return super.hitTest(point)
        }
    }
}
