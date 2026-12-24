import AppKit
import EngineMac

/// Plays keys into the real window, to try the game without hands on it:
/// Alpenglow --windowed --rehearse "wait:6 return:0.1 w:4 w+d:2 escape:0.1"
/// `click@0.1,0.5` clicks at a share of the width and height from the top left.
/// `drag@0.2,0.5,0.4,0.5` drags from one place to another.
/// `--set` changes the settings as it does for captures. Each step holds its keys for that many seconds. The window's number is printed for `screencapture -l`.
@MainActor
enum Rehearsal {
    private static let names: [String: Key] = [
        "return": .enter, "escape": .escape, "space": .space, "tab": .tab, "shift": .shift, "up": .up,
        "down": .down, "left": .left, "right": .right, "w": .w, "a": .a, "s": .s, "d": .d, "q": .q, "e": .e,
        "z": .z, "c": .c, "f": .f, "g": .g, "x": .x, "v": .v, "p": .p, "h": .h, "r": .r, "t": .t, "k": .k,
        "slash": .slash, "delete": .delete,
    ]

    /// A rehearsal starts from fresh settings and leaves the player's own alone.
    static var saves: SaveFolder? {
        guard CommandLine.arguments.contains("--rehearse") else { return nil }
        return SaveFolder(
            folder: FileManager.default.temporaryDirectory.appendingPathComponent("Alpenglow-\(getpid())"))
    }

    static func startIfAsked(_ view: GameView) {
        let all = CommandLine.arguments
        guard let index = all.firstIndex(of: "--rehearse"), index + 1 < all.count else { return }
        let steps = all[index + 1].split(separator: " ").map { step -> (String, [Key], Double) in
            let parts = step.split(separator: ":")
            let keys = parts[0].split(separator: "+").compactMap { names[String($0)] }
            return (String(parts[0]), keys, parts.count > 1 ? Double(parts[1]) ?? 0.1 : 0.1)
        }
        Task {
            while view.director.world == nil { try? await Task.sleep(for: .milliseconds(100)) }
            print("window \(view.window?.windowNumber ?? 0)")
            fflush(stdout)
            if all.contains("--set") { view.director.settings = Capture.settings }
            let (began, first) = (CACurrentMediaTime(), view.pacer?.shown ?? 0)
            for (name, keys, seconds) in steps {
                if name.hasPrefix("click@") { click(name.dropFirst(6), in: view) }
                if name.hasPrefix("drag@") { await drag(name.dropFirst(5), in: view) }
                keys.forEach { send($0, down: true, to: view) }
                try? await Task.sleep(for: .seconds(seconds))
                keys.forEach { send($0, down: false, to: view) }
                try? await Task.sleep(for: .milliseconds(120))
            }
            if let pacer = view.pacer {
                print("\(Double(pacer.shown - first) / (CACurrentMediaTime() - began)) pictures a second")
            }
            let boat = view.director.scene?.kayak
            print("done, speed \(boat?.speed ?? 0) m/s, strokes \(boat?.paddler.strokes ?? 0)")
            fflush(stdout)
        }
    }

    private static func click(_ spot: Substring, in view: GameView) {
        let share = spot.split(separator: ",").compactMap { Double($0) }
        guard share.count == 2 else { return }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { mouse(type, share[0], share[1], in: view) }
    }

    private static func drag(_ way: Substring, in view: GameView) async {
        let share = way.split(separator: ",").compactMap { Double($0) }
        guard share.count == 4 else { return }
        mouse(.leftMouseDown, share[0], share[1], in: view)
        for step in 1...20 {
            let part = Double(step) / 20
            mouse(
                .leftMouseDragged, share[0] + (share[2] - share[0]) * part,
                share[1] + (share[3] - share[1]) * part,
                in: view)
            try? await Task.sleep(for: .milliseconds(16))
        }
        mouse(.leftMouseUp, share[2], share[3], in: view)
    }

    private static func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double, in view: GameView) {
        guard let window = view.window else { return }
        let event = NSEvent.mouseEvent(
            with: type, location: NSPoint(x: view.bounds.width * x, y: view.bounds.height * (1 - y)),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        if let event { window.sendEvent(event) }
    }

    private static func send(_ key: Key, down: Bool, to view: GameView) {
        guard let window = view.window else { return }
        let flags: NSEvent.ModifierFlags = key == .shift && down ? .shift : []
        let event = NSEvent.keyEvent(
            with: key == .shift ? .flagsChanged : down ? .keyDown : .keyUp, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key.rawValue)
        if let event { window.sendEvent(event) }
    }
}
