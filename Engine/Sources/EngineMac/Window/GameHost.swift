import MetalKit

/// Owns the application, standard menus, Metal device, window lifetime and focus changes.
/// The game provides its view after the application's launch notification.
@MainActor
public final class GameHost: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let title: String
    private let aspect: CGFloat
    private let minimum: NSSize
    private let fullScreen: Bool
    private let makeSurface: (NSRect, MTLDevice) throws -> GameSurface
    private var window: NSWindow?
    private weak var surface: GameSurface?

    private init(
        title: String, aspect: CGFloat, minimum: NSSize, fullScreen: Bool,
        makeSurface: @escaping (NSRect, MTLDevice) throws -> GameSurface
    ) {
        self.title = title
        self.aspect = aspect
        self.minimum = minimum
        self.fullScreen = fullScreen
        self.makeSurface = makeSurface
    }

    public static func run(
        title: String, aspect: CGFloat = 16 / 10, minimum: NSSize = NSSize(width: 640, height: 400),
        fullScreen: Bool = false,
        makeSurface: @escaping (NSRect, MTLDevice) throws -> GameSurface
    ) {
        precondition(aspect > 0)
        let app = NSApplication.shared
        let host = GameHost(
            title: title, aspect: aspect, minimum: minimum, fullScreen: fullScreen, makeSurface: makeSurface)
        app.setActivationPolicy(.regular)
        app.delegate = host
        withExtendedLifetime(host) { app.run() }
    }

    private func menus() -> NSMenu {
        let menu = NSMenu()
        let app = NSMenu()
        app.addItem(
            withTitle: "About \(title)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide \(title)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit \(title)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app
        let view = NSMenu(title: "View")
        view.addItem(
            withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f"
        ).keyEquivalentModifierMask = [.control, .command]
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = view
        return menu
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = menus()
        do {
            guard let device = MTLCreateSystemDefaultDevice() else { throw HostFailure.noGPU }
            let frame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            let width = min(frame.width * 0.92, (frame.height - 62) * aspect)
            let rect = NSRect(x: 0, y: 0, width: width, height: width / aspect)
            let window = NSWindow(
                contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false)
            window.title = title
            window.contentMinSize = minimum
            window.isReleasedWhenClosed = false
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.center()
            let view = try makeSurface(rect, device)
            surface = view
            self.window = window
            window.contentView = view
            window.delegate = self
            window.makeFirstResponder(view)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            if fullScreen { window.toggleFullScreen(nil) }
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }

    public func windowDidResignKey(_ notification: Notification) { surface?.setPaused(true) }
    public func windowDidBecomeKey(_ notification: Notification) { surface?.setPaused(false) }
    public func windowWillClose(_ notification: Notification) { surface?.releasePointer() }
    public func applicationWillTerminate(_ notification: Notification) { surface?.releasePointer() }
    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private enum HostFailure: LocalizedError {
        case noGPU
        var errorDescription: String? { "This application requires a Metal GPU." }
    }
}
