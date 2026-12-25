import EngineCore
import EngineMac
import EngineMetal
import MetalKit
import SwiftUI

/// The window's content: the picture, the interface over it, and the player's hands on keys and mouse.
final class GameView: GameSurface {
    let director: Director
    private let overlay: OverlayView
    private let hands: PlayerHands
    private var lastWheel: TimeInterval = 0
    private var wheeled: Float = 0
    private var paced: Float?
    private var peeked = false
    private var wasInRoom = false

    init(frame: NSRect, gpu: MTLDevice, resources: URL) {
        director = Director(saves: Rehearsal.saves ?? .standard)
        Typeface.register(resources)
        overlay = OverlayView(rootView: RootView(director: director))
        hands = PlayerHands(director)
        super.init(frame: frame, gpu: gpu, framesPerSecond: 60)
        clearColor = MTLClearColor(red: 0.027, green: 0.043, blue: 0.066, alpha: 1)
        overlay.frame = bounds
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)
        director.quit = { NSApp.terminate(nil) }
        director.windowChanged = { [weak self] in self?.windowChanged() }
        director.gamepad.pressed = { [weak self] in self?.pressed($0) }
        director.gamepad.menuPressed = { [weak self] in self?.menuPressed() }
        watchWindow()
        windowChanged()
        load(gpu, resources)
    }

    private func load(_ gpu: MTLDevice, _ resources: URL) {
        let settings = director.settings
        // Someone who has played before has their own look, even if it is the usual one.
        let isFirst = !director.saves.holds(SaveFile.settings.rawValue)
        let screen = NSScreen.main.map { $0.convertRectToBacking($0.frame).size } ?? bounds.size
        DispatchQueue.global(qos: .userInitiated).async { [self, director] in
            let result = Result {
                let world = try World.load(resources, device: gpu, settings: settings) { share in
                    DispatchQueue.main.async { director.interface.loaded = share }
                }
                let opening =
                    isFirst || settings.display.pace == nil
                    ? try FirstLook.measure(world, width: Int(screen.width), height: Int(screen.height)) : nil
                return (world, opening)
            }
            DispatchQueue.main.async {
                switch result {
                case .success(let (world, opening)):
                    director.enter(world, opening: opening, isFirst: isFirst)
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

    private func watchWindow() {
        let center = NotificationCenter.default
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            center.addObserver(self, selector: #selector(fullScreenChanged), name: name, object: nil)
        }
        for name in [NSWindow.didChangeScreenNotification, NSApplication.didChangeScreenParametersNotification] {
            center.addObserver(self, selector: #selector(screenChanged), name: name, object: nil)
        }
        center.addObserver(
            self, selector: #selector(willQuit), name: NSApplication.willTerminateNotification, object: nil)
    }

    /// The green button of the window counts as a choice, too.
    @objc private func fullScreenChanged(_ note: Notification) {
        guard let window, note.object as? NSWindow === window, !Self.staysWindowed else { return }
        director.settings.display.fullScreen = window.styleMask.contains(.fullScreen)
    }

    @objc private func screenChanged() { windowChanged() }
    @objc private func willQuit() {
        _ = director.bankJourney()
        director.saveNow()
    }

    private static let staysWindowed = CommandLine.arguments.contains("--windowed")

    /// Puts the settings that belong to window and display in place.
    private func windowChanged() {
        let display = director.settings.display
        let screen = window?.screen ?? NSScreen.main
        director.machine.refresh = screen?.maximumFramesPerSecond ?? 60
        director.machine.highRange = (screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1.05
        // A display changes its beat only for a picture that fills it.
        let varies =
            display.fullScreen && !Self.staysWindowed
            && screen?.minimumRefreshInterval != screen?.maximumRefreshInterval
        director.machine.refreshStep = varies ? screen?.displayUpdateGranularity : nil
        let limit = director.frameRate
        let steady = director.machine.refresh % limit == 0
        let isSmoothed = director.isSmoothing
        // Eighty and ninety do not divide 120. The display is asked for its own rate and each frame then waits its
        // time.
        preferredFramesPerSecond = isSmoothed ? limit / 2 : steady ? limit : director.machine.refresh
        director.framePause = steady ? 0 : 1 / Double(limit)
        let bright = display.highRange && director.machine.highRange
        colorPixelFormat = bright ? .rgba16Float : .bgra8Unorm
        // Without its own colour space a wide gamut display would oversaturate the picture.
        colorspace = CGColorSpace(name: bright ? CGColorSpace.extendedLinearSRGB : CGColorSpace.sRGB)
        if let layer = layer as? CAMetalLayer {
            layer.displaySyncEnabled = display.verticalSync
            layer.wantsExtendedDynamicRangeContent = bright
            pace(layer, isSmoothed ? Float(limit) : nil)
        }
        guard let window, window.styleMask.contains(.fullScreen) != display.fullScreen, !Self.staysWindowed else {
            return
        }
        window.toggleFullScreen(nil)
    }

    /// `rate` is nil where each frame goes to the screen by itself.
    private func pace(_ layer: CAMetalLayer, _ rate: Float?) {
        guard rate != paced else { return }
        do {
            pacer = try rate.flatMap { rate in try device.map { try PicturePacer(layer, device: $0, rate: rate) } }
            paced = rate
        } catch {
            director.say("Motion stays as it was. \(error.localizedDescription)")
        }
    }

    // MARK: The loop

    override func pauseChanged(_ paused: Bool) {
        hands.release()
        if paused {
            director.pause()
            director.saveNow()
        }
        do { try director.sound?.setPaused(paused) } catch {
            director.say("The sound did not come back. \(error.localizedDescription)")
        }
    }

    override func render(dt: Float, onto canvas: Canvas) throws -> MTLCommandBuffer? {
        let interface = director.interface
        guard director.world != nil else {
            if let drawable = canvas.drawable { try clear(drawable) }
            return nil
        }
        if interface.size != bounds.size { interface.size = bounds.size }
        if director.isInRoom != wasInRoom {
            wasInRoom = director.isInRoom
            windowChanged()
            director.adoptPicture()
        }
        let stage = interface.stage
        usesRelativeMouse = stage == .playing
        overlay.passes = passing(stage)
        // The key that shows the picture shows it for as long as it is down.
        let peeks = keyboard.down(.h)
        if peeked, !peeks { interface.isPeeking = false }
        peeked = peeks
        hands.gather(dt, keyboard)
        director.headroom = Float(window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1)
        director.tick(dt)
        // Only a frame that is open for reading can be copied. The next one is.
        if pacer == nil, framebufferOnly == director.momentWanted { framebufferOnly = !director.momentWanted }
        let drawing = try director.draw(
            dt, to: canvas.picture, between: canvas.between, drawable: canvas.drawable)
        if director.pictureWanted {
            director.pictureWanted = false
            director.takePicture(width: canvas.picture.width, height: canvas.picture.height)
        }
        return drawing
    }

    private func passing(_ stage: Interface.Stage) -> OverlayView.Passing {
        switch stage {
        case .playing: return .everything
        case .photo: return director.interface.panelShown ? .picture : .everything
        default: return .nothing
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

    // MARK: Keys and buttons

    override func pressed(_ key: Key) {
        let interface = director.interface
        if director.catchTrigger(.key(key)) { return }
        switch interface.stage {
        case .loading: break
        case .title: director.showMenu()
        case .leaving: director.hurry()
        case .opening: director.openingKey(skips: [.escape, .space, .enter].contains(key))
        case .reel: director.reelKey(skips: [.escape, .space, .enter].contains(key), accepts: key == .enter)
        case .menu, .paused: _ = director.menuKey(key)
        case .photo: if !photograph(.key(key)) { _ = director.menuKey(key) }
        case .playing: if key == .escape { director.pause() } else { director.act(.key(key)) }
        }
    }

    /// What a key or button does in photo mode, besides moving through the panel.
    private func photograph(_ trigger: Trigger) -> Bool {
        let actions = director.bindings.actions(trigger)
        if actions.contains(.photo) {
            director.closePhoto()
        } else if actions.contains(trigger.isPad ? .camera : .readouts) {
            director.interface.panelShown.toggle()
        } else {
            return false
        }
        return true
    }

    private func pressed(_ part: Trigger.Pad) {
        if director.catchTrigger(.pad(part)) { return }
        switch director.interface.stage {
        case .loading: break
        case .title: director.showMenu()
        case .leaving: director.hurry()
        case .opening: director.openingKey(skips: [.south, .east].contains(part))
        case .reel: director.reelKey(skips: [.south, .east].contains(part), accepts: part == .south)
        case .playing: director.act(.pad(part))
        case .photo where photograph(.pad(part)): break
        // The sticks move the camera there.
        case .photo where part.isStick: break
        case .menu, .paused, .photo: if let step = PlayerHands.step(part) { director.step(step) }
        }
    }

    private func menuPressed() {
        if director.interface.binding != nil { return director.step(.back) }
        switch director.interface.stage {
        case .loading: break
        case .title: director.showMenu()
        case .leaving: director.hurry()
        case .opening: director.openingKey(skips: true)
        case .reel: director.reelKey(skips: true)
        case .playing: director.pause()
        case .paused: director.resume()
        case .photo: director.closePhoto()
        case .menu: director.step(.back)
        }
    }

    // MARK: Mouse

    override func mouseMoved(with event: NSEvent) { if pointerCaptured { drag(event) } }
    override func mouseDragged(with event: NSEvent) { drag(event) }
    override func rightMouseDragged(with event: NSEvent) { drag(event) }
    override func otherMouseDragged(with event: NSEvent) { drag(event) }

    private func isBesidePage(_ event: NSEvent) -> Bool {
        convert(event.locationInWindow, from: nil).x > director.interface.layout.width
    }

    private func drag(_ event: NSEvent) { hands.move(SIMD2(Float(event.deltaX), -Float(event.deltaY))) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { mouse(.left) }
    override func mouseUp(with event: NSEvent) { hands.lift(.left) }
    override func rightMouseDown(with event: NSEvent) { mouse(.right) }
    override func rightMouseUp(with event: NSEvent) { hands.lift(.right) }
    override func otherMouseDown(with event: NSEvent) { mouse(.middle) }
    override func otherMouseUp(with event: NSEvent) { hands.lift(.middle) }

    private func mouse(_ button: Trigger.Mouse) {
        // A click beside the place that waits for a key means something else.
        if button == .left, director.interface.binding != nil { return director.interface.binding = nil }
        if director.catchTrigger(.mouse(button)) { return }
        switch director.interface.stage {
        case .title: director.showMenu()
        case .leaving: director.hurry()
        case .opening: director.openingKey(skips: button == .left)
        case .reel: director.reelKey(skips: button == .left)
        case .playing:
            hands.press(button)
            director.act(.mouse(button))
        default: break
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let amount = Float(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.12 : 1)
        guard abs(amount) > 0.02 else { return }
        let wheel = Trigger.mouse(amount > 0 ? .wheelUp : .wheelDown)
        if director.interface.binding != nil {
            // A finger resting on the trackpad has not chosen the wheel.
            if abs(amount) > 0.4 { _ = director.catchTrigger(wheel) }
            return
        }
        switch director.interface.stage {
        case .photo: director.zoom(amount)
        case .playing:
            let actions = director.bindings.actions(wheel)
            // Distance follows the wheel smoothly. Anything else is a press.
            if actions.contains(.nearer) {
                director.zoom(abs(amount))
            } else if actions.contains(.farther) {
                director.zoom(-abs(amount))
            } else if event.timestamp - lastWheel > 0.25 {
                director.act(wheel)
                lastWheel = event.timestamp
            }
        case .menu, .paused:
            if director.interface.page?.turnsBoat == true, isBesidePage(event) {
                director.scene?.camera.menu.zoom(amount)
                return
            }
            wheeled += amount
            let rows = Int(wheeled / 1.2)
            wheeled -= Float(rows) * 1.2
            if rows != 0 { director.scroll(-rows) }
        default: break
        }
    }
}

/// Lets the mouse through to the game where the interface has nothing to click.
final class OverlayView: NSHostingView<RootView> {
    enum Passing { case nothing, picture, everything }

    var passes = Passing.nothing

    override var acceptsFirstResponder: Bool { false }
    /// The click that brings the window back counts as one.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        switch passes {
        case .everything: return nil
        case .picture:
            let page = rootView.director.interface.layout.width
            return point.x > page ? nil : super.hitTest(point)
        case .nothing: return super.hitTest(point)
        }
    }
}
