import MetalKit

/// An event-driven Mac window surface with a bounded frame delta. Override
/// `render` for the game loop and `pressed` for discrete commands.
open class GameSurface: MTKView {
    /// What one frame is drawn onto.
    public struct Canvas {
        public let picture: MTLTexture
        /// Takes the picture halfway from the last frame, where a pacer shows two a frame.
        public var between: MTLTexture?
        /// To present, unless a pacer does.
        public var drawable: CAMetalDrawable?
    }

    /// Shows two pictures for each frame in place of the view's own drawable.
    public var pacer: PicturePacer? {
        didSet {
            oldValue?.stop()
            framebufferOnly = pacer == nil
            pacer?.isPaused = isPaused
        }
    }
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
        pacer?.isPaused = paused
        synchronizePointer()
        pauseChanged(paused)
    }

    open func pauseChanged(_ paused: Bool) {}
    open func pressed(_ key: Key) {}
    /// Returns the commands that make the pictures of `canvas`.
    open func render(dt: Float, onto canvas: Canvas) throws -> MTLCommandBuffer? { nil }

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
        guard !isPaused else { return }
        do {
            if let pacer {
                let size = (
                    width: Int(drawableSize.width), height: Int(drawableSize.height), format: colorPixelFormat
                )
                guard let pair = try pacer.pair(like: size) else { return }
                let canvas = Canvas(picture: pair.frame, between: pair.between)
                if let drawing = try render(dt: passed(), onto: canvas) { pacer.show(pair, after: drawing) }
            } else if let drawable = currentDrawable {
                _ = try render(dt: passed(), onto: Canvas(picture: drawable.texture, drawable: drawable))
            }
        } catch {
            setPaused(true)
            NSAlert(error: error).runModal()
        }
    }

    /// Seconds since the last frame.
    private func passed() -> Float {
        let now = CACurrentMediaTime()
        defer { last = now }
        return min(maximumDelta, max(0, Float(now - last)))
    }
}
