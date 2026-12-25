import AppKit
import EngineCore
import Foundation

/// What a player relies on in the menu: every control works by key and by click, acts on what was pressed, can be
/// reached, fits in the window and speaks in plain words.
extension Trials {
    @MainActor static func menu() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Alpenglow-\(getpid())")
        defer { try? FileManager.default.removeItem(at: folder) }
        // The names of all fonts are known, so widths are the real ones.
        Typeface.register(URL(fileURLWithPath: "App/Resources"))
        let menu = MenuTrial(folder)
        let pages = menu.pages()
        check("pages reached by keys alone", Float(pages.count), 18...18, "")
        menu.press(pages)
        menu.ask()
        menu.fit(pages)
        menu.words(pages)
    }
}

@MainActor
private struct MenuTrial {
    let director: Director
    private var interface: Interface { director.interface }

    init(_ folder: URL) {
        director = Director(saves: SaveFolder(folder: folder))
        director.interface.stage = .menu
        // A Mac that can do everything, so that no row is idle.
        director.machine = SettingRow.Machine(highRange: true, refresh: 120, canSmooth: true, hasPad: true)
        director.interface.show(.main)
    }

    private struct Spot {
        let page: Interface.Page
        let drawer: Drawer?
        var name: String { "\(page)\(drawer.map { " \($0.rawValue)" } ?? "")" }
    }

    /// Everything a press can change.
    private func state() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func text<Value: Encodable>(_ value: Value) -> String {
            (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        }
        return [
            text(director.settings), text(director.bindingSets), text(director.outfits), "\(interface.pages)",
            "\(interface.start) \(interface.chapter) \(interface.side) \(interface.place)",
            "\(interface.binding as Any) \(interface.drawer as Any) \(interface.question?.title ?? "")",
        ].joined(separator: "\n")
    }

    private func show(_ spot: Spot) {
        director.undoTrial()
        interface.stage = .menu
        interface.show(.main)
        interface.open(spot.page)
        if let drawer = spot.drawer { interface.drawer = drawer }
    }

    /// Walks through every door from the main menu with Return, the arrows and the keys for tabs.
    func pages() -> [Interface.Page] {
        var found: [Interface.Page] = [.main]
        var next = 0
        while next < found.count {
            let page = found[next]
            next += 1
            func note() {
                if let page = interface.page, page != .question, !found.contains(page) { found.append(page) }
            }
            interface.show(.main)
            if page != .main { interface.open(page) }
            for step in [Director.Step.after, .find] {
                director.step(step)
                note()
                interface.show(.main)
                if page != .main { interface.open(page) }
            }
            for index in director.rows.indices {
                interface.show(.main)
                if page != .main { interface.open(page) }
                guard director.rows[index].verb == "Open", director.rows[index].key != "drawer" else { continue }
                for _ in 0..<index { director.step(.down) }
                director.step(.choose)
                note()
                let depth = interface.pages.count
                director.step(.back)
                Trials.check(
                    "the way back from \(found.last!)", Float(depth - interface.pages.count), 1...1, "page")
            }
        }
        return found
    }

    /// Presses every control of every page, once by key and once by mouse, while the light stands somewhere else.
    func press(_ pages: [Interface.Page]) {
        // No lake is loaded here, so neither the guided trip nor the lesson has anywhere to go. Return goes out from every row but the doors.
        func leaves(_ spot: Spot, _ row: MenuRow, _ step: Director.Step) -> Bool {
            row.title == "Learn to paddle"
                || spot.page == .trip(.guided) && step == .choose && row.verb != "Open"
        }
        var (dead, wrong, count) = ([String](), [String](), 0)
        let spots = pages.flatMap { page in
            page == .boat ? Drawer.allCases.map { Spot(page: page, drawer: $0) } : [Spot(page: page, drawer: nil)]
        }
        for spot in spots {
            show(spot)
            if spot.page == .find { interface.query = "water" }
            for index in director.rows.indices {
                show(spot)
                let row = director.rows[index]
                guard !row.isIdle else {
                    if row.note.isEmpty { dead.append("\(spot.name): \(row.title) gives no reason") }
                    continue
                }
                count += 1
                director.focus(on: index)
                for step in steps(row) where !leaves(spot, row, step) {
                    let before = state()
                    director.step(step)
                    if state() == before { dead.append("\(spot.name): \(row.title), \(step)") }
                    show(spot)
                    director.focus(on: index)
                }
                if !leaves(spot, row, .choose) || !["Go out", "Learn to paddle"].contains(row.title) {
                    click(spot, index, &dead, &wrong)
                }
            }
        }
        for line in dead + wrong { print("  \(line)") }
        Trials.check("controls pressed", Float(count), 200...600, "")
        Trials.check("controls that do nothing", Float(dead.count), 0...0, "")
        Trials.check("clicks that act on another row", Float(wrong.count), 0...0, "")
    }

    private func steps(_ row: MenuRow) -> [Director.Step] {
        switch row.kind {
        case .action where row.isChosen: []
        case .action, .go, .drawer, .piece: [.choose]
        case .choice(let names, _, _): names.count > 1 ? [.choose, .right, .left] : []
        case .key: [.choose]
        // At one end only one of them moves.
        case .amount(let value, _, _, _, _): [value < 0.5 ? .right : .left]
        case .swatches, .hour: [.right, .left]
        }
    }

    private func click(
        _ spot: Spot, _ index: Int, _ dead: inout [String], _ wrong: inout [String]
    ) {
        show(spot)
        let row = director.rows[index]
        let other = index == 0 ? director.rows.count - 1 : 0
        director.focus(on: other)
        let before = state()
        let choice: Int?
        switch row.kind {
        case .choice(let names, let now, _):
            guard names.count > 1 else { return }
            choice = now == 0 ? 1 : 0
        case .swatches(_, let now, _): choice = now == 0 ? 1 : 0
        case .key: choice = 1
        case .amount, .hour: return
        case .action where row.isChosen: return
        default: choice = nil
        }
        director.press(index, choice: choice)
        if state() == before { dead.append("\(spot.name): \(row.title), click") }
        guard let choice, interface.page == spot.page, director.rows.indices.contains(index) else { return }
        // The clicked thing itself is chosen now, not the one the light stood on.
        switch director.rows[index].kind {
        case .choice(_, let now, _) where now != choice: wrong.append("\(spot.name): \(row.title)")
        case .swatches(_, let now, _) where now != choice: wrong.append("\(spot.name): \(row.title)")
        default: break
        }
        if interface.row != index { wrong.append("\(spot.name): the light is not on \(row.title)") }
        interface.binding = nil
    }

    /// Nothing is lost without a question, and its first answer is the safe one.
    func ask() {
        var quits = 0
        director.quit = { quits += 1 }
        interface.show(.main)
        director.press(director.rows.firstIndex { $0.title == "Quit" }!)
        director.step(.choose)
        Trials.check("quitting by pressing Return twice", Float(quits), 0...0, "times")
        director.press(director.rows.firstIndex { $0.title == "Quit" }!)
        director.step(.down)
        director.step(.choose)
        Trials.check("quitting on purpose", Float(quits), 1...1, "times")

        director.settings = Settings()
        director.settings.volumes.music = 0.1
        show(Spot(page: .settings(.sound), drawer: nil))
        director.press(director.rows.count - 1)
        director.step(.choose)
        Trials.check("music after the safe answer", director.settings.volumes.music, 0.1...0.1, "")
        director.press(director.rows.count - 1)
        director.press(1)
        Trials.check("music put back", director.settings.volumes.music, 0.6...0.6, "")

        director.outfits.keep()
        director.outfits.worn.paddle = .wing
        director.outfits.keep()
        let kept = director.outfits.kept.count
        show(Spot(page: .boat, drawer: .sets))
        director.focus(on: director.rows.firstIndex { $0.key == "own0" }!)
        director.step(.usual)
        director.step(.back)
        Trials.check(
            "sets after a delete that was called off", Float(kept - director.outfits.kept.count), 0...0, "lost")
    }

    /// Small windows, large ones and words of twice the size.
    func fit(_ pages: [Interface.Page]) {
        var tight: Set<String> = []
        for size in [
            CGSize(width: 1024, height: 640), CGSize(width: 1512, height: 982), CGSize(width: 3840, height: 2160),
        ] {
            for text in [Float(0.8), 1, 1.5, 2] {
                director.settings = Settings()
                director.settings.reading.text = text
                interface.size = size
                for page in pages {
                    show(Spot(page: page, drawer: .sets))
                    let layout = interface.layout
                    let scale = layout.scale
                    guard page.isList else { continue }
                    let at = "\(page) at \(Int(size.width)), words \(text)"
                    for (index, row) in director.rows.enumerated() {
                        director.focus(on: index)
                        let shown = layout.shown(director.rows, from: interface.tops.last ?? 0)
                        if !shown.contains(index) { tight.insert("\(at): \(row.title) is out of sight") }
                        let wide = Typeface.width(row.title, 22 * scale, 660)
                        switch row.kind {
                        case .action, .go, .drawer, .piece:
                            if wide > layout.column + layout.room { tight.insert("\(at): \(row.title)") }
                        // The names keep a little distance from what stands beside them.
                        default: if wide > layout.column - 8 * scale { tight.insert("\(at): \(row.title)") }
                        }
                    }
                }
            }
        }
        director.settings = Settings()
        interface.size = CGSize(width: 1512, height: 982)
        for line in tight.sorted().prefix(20) { print("  \(line)") }
        Trials.check("rows that do not fit", Float(tight.count), 0...0, "")
    }

    /// Nobody needs to know how a computer draws a picture.
    func words(_ pages: [Interface.Page]) {
        let banned = [
            "gpu", "fps", "ms", "render", "texture", "aliasing", "temporal", "resolution", "vsync", "hdr",
            "shader",
            "buffer", "upscal", "preset", "dead zone", "toggle", "enable", "disable",
        ]
        var found: [String] = []
        for page in pages {
            for drawer in page == .boat ? Drawer.allCases : [.deck] {
                show(Spot(page: page, drawer: drawer))
                for row in director.rows {
                    var text = "\(row.title) \(row.note) \(row.heading) \(row.verb)"
                    if case .choice(let names, _, _) = row.kind { text += " " + names.joined(separator: " ") }
                    let words = text.lowercased().split { !$0.isLetter && $0 != " " }.joined(separator: " ")
                    for word in banned where " \(words) ".contains(word.count < 4 ? " \(word) " : word) {
                        found.append("\(page): “\(word)” in \(row.title)")
                    }
                }
            }
        }
        for line in found { print("  \(line)") }
        Trials.check("technical words", Float(found.count), 0...0, "")
    }
}
