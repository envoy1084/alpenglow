import MetalKit

/// An event-driven Mac window surface with a bounded frame delta. Override
/// `render` for the game loop and `pressed` for discrete commands.
open class GameSurface: MTKView {
    private var last = CACurrentMediaTime()
    public private(set) var keyboard = Keyboard()
    public var maximumDelta: Float = 0.1
    public var usesRelativeMouse = false {
        didSet { synchronizePointer() }
    }
    public private(set) var pointerCaptured = false
    private var previousMouseTracking = false

    public init(frame: NSRect, gpu: MTLDevice, framesPerSecond: Int = 120) {
        super.init(frame: frame, device: gpu)
        colorPixelFormat = .bgra8Unorm
        depthStencilPixelFormat = .invalid
        preferredFramesPerSecond = framesPerSecond
    }

    @available(*, unavailable)
    public required init(coder: NSCoder) { fatalError("Use init(frame:gpu:)") }

    public override var acceptsFirstResponder: Bool { true }

    public final func clearInput() { keyboard = Keyboard() }

    // Core Graphics disassociates the system pointer for the whole process.
    // Balance the hide exactly once, including when the game loses focus.
    private func synchronizePointer() {
        guard usesRelativeMouse, !isPaused, let window, window.isKeyWindow, NSApp.isActive,
            !inLiveResize, !bounds.isEmpty
        else {
            releasePointer()
            return
        }
        guard !pointerCaptured, let desktop = NSScreen.screens.first else { return }
        let center = window.convertPoint(toScreen: convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil))
        guard CGWarpMouseCursorPosition(CGPoint(x: center.x, y: desktop.frame.maxY - center.y)) == .success,
            CGAssociateMouseAndMouseCursorPosition(0) == .success
        else { return }
        previousMouseTracking = window.acceptsMouseMovedEvents
        window.acceptsMouseMovedEvents = true
        NSCursor.hide()
        pointerCaptured = true
    }

    public final func releasePointer() {
        guard pointerCaptured else { return }
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
        window?.acceptsMouseMovedEvents = previousMouseTracking
        pointerCaptured = false
    }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        releasePointer()
        super.viewWillMove(toWindow: newWindow)
    }

    public final func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        clearInput()
        last = CACurrentMediaTime()
        isPaused = paused
        synchronizePointer()
        pauseChanged(paused)
    }

    open func pauseChanged(_ paused: Bool) {}
    open func pressed(_ key: Key) {}
    open func render(dt: Float, drawable: CAMetalDrawable) throws {}

    public final override func keyDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.command), !event.isARepeat,
            let key = Key(rawValue: event.keyCode)
        else { return }
        keyboard.modifiers = event.modifierFlags
        if !isPaused { keyboard.press(key) }
        pressed(key)
    }

    public final override func keyUp(with event: NSEvent) {
        guard let key = Key(rawValue: event.keyCode) else { return }
        keyboard.release(key)
    }

    public final override func flagsChanged(with event: NSEvent) {
        keyboard.modifiers = event.modifierFlags
        guard !isPaused, let key = Key(rawValue: event.keyCode), keyboard.change(key, event.modifierFlags) else {
            return
        }
        pressed(key)
    }

    public final override func draw(_ dirtyRect: NSRect) {
        synchronizePointer()
        guard !isPaused, let drawable = currentDrawable else { return }
        let now = CACurrentMediaTime()
        let dt = min(maximumDelta, max(0, Float(now - last)))
        last = now
        do {
            try render(dt: dt, drawable: drawable)
        } catch {
            setPaused(true)
            NSAlert(error: error).runModal()
        }
    }
}
