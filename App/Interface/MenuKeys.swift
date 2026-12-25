import AppKit
import EngineMac

/// Moves through menus with keys or a controller.
extension Director {
    enum Step {
        case up, down, left, right, choose, back, before, after, usual, peek, find, surprise
        /// The button of a controller for whatever else the page can do.
        case other
    }

    var rows: [MenuRow] { interface.page.map { MenuBook(director: self).rows($0) } ?? [] }

    private var row: MenuRow? {
        let rows = rows
        return rows.indices.contains(interface.row) ? rows[interface.row] : nil
    }

    func step(_ step: Step) {
        guard interface.binding == nil else {
            if step == .back { interface.binding = nil }
            return
        }
        // A display on trial wants an answer first. The row that is on trial can still move on.
        if trial != nil, step != .left, step != .right {
            if step == .choose { keepTrial() } else if step == .back { undoTrial() }
            return
        }
        if interface.isPeeking {
            interface.isPeeking = false
            if step == .peek || step == .back { return }
        }
        // Rows that move under a mouse at rest have not been pointed at.
        restingPointer = NSEvent.mouseLocation
        let count = rows.count
        if interface.page == .credits, step == .up || step == .down { return scroll(step == .up ? -1 : 1) }
        if interface.page == .journal, count > 0, let by = [.up: -3, .down: 3, .left: -1, .right: 1][step] {
            return focus(on: min(count - 1, max(0, interface.row + by)))
        }
        switch step {
        case .up where count > 0: focus(on: (interface.row + count - 1) % count)
        case .down where count > 0: focus(on: (interface.row + 1) % count)
        case .left: change(-1)
        case .right: change(1)
        case .choose: choose()
        case .back: back()
        case .before: turnPage(-1)
        case .after: turnPage(1)
        case .usual: clearRow()
        case .peek: interface.isPeeking = interface.page?.canPeek == true
        case .find: find()
        case .other: self.step(interface.page?.canPeek == true ? .peek : .surprise)
        case .surprise: surprise()
        default: break
        }
    }

    // MARK: The mouse

    func hover(_ row: Int) {
        guard restingPointer != NSEvent.mouseLocation, trial == nil, interface.binding == nil else { return }
        focus(on: row)
    }

    /// A press on a row, or on one of the things it can be.
    func press(_ index: Int, choice: Int? = nil) {
        guard interface.binding == nil else { return interface.binding = nil }
        let rows = rows
        guard rows.indices.contains(index), trial == nil || index == interface.row else { return }
        focus(on: index)
        switch rows[index].kind {
        case .choice(_, let now, let set):
            // On the name of a thing a click goes to the next it can be, as Return does.
            guard let choice else { return choose() }
            guard choice != now, !rows[index].isIdle else { return }
            sound?.touch(.move)
            set(choice)
        case .swatches(_, let now, let set):
            guard let choice, choice != now else { return }
            sound?.touch(.move)
            set(choice)
        // Their own drag sets them.
        case .amount, .hour: break
        case .key(let action, let device):
            guard let choice, !rows[index].isIdle else { return }
            interface.place = choice
            interface.binding = Interface.Slot(action: action, device: device, place: choice)
        default: choose()
        }
    }

    // MARK: Moving about

    /// The row in focus, scrolled into view.
    func focus(on row: Int) {
        guard !interface.focus.isEmpty else { return }
        if row != interface.row { sound?.touch(.move) }
        interface.point(at: row)
        guard interface.page?.isList == true else { return }
        let top = interface.tops.count - 1
        interface.tops[top] = interface.layout.first(rows, now: interface.tops[top], focus: row)
    }

    /// Moves the page under the mouse without moving the focus out of it.
    func scroll(_ by: Int) {
        guard let now = interface.tops.last else { return }
        if interface.page == .credits {
            interface.tops[interface.tops.count - 1] = max(0, now + by)
            return
        }
        guard interface.page?.isList == true else { return step(by > 0 ? .down : .up) }
        let rows = rows
        let layout = interface.layout
        let next = min(layout.last(rows), max(0, now + by))
        interface.tops[interface.tops.count - 1] = next
        let shown = layout.shown(rows, from: next)
        guard !shown.isEmpty else { return }
        interface.point(at: min(shown.upperBound - 1, max(shown.lowerBound, interface.row)))
    }

    /// Opens a tab of the page, by its place beside the one that is open or by name.
    private func turnPage(_ by: Int) {
        guard let page = interface.page, let index = page.tabs.firstIndex(of: page) else { return }
        show(page.tabs[(index + by + page.tabs.count) % page.tabs.count])
    }

    func show(_ tab: Interface.Page) {
        guard tab != interface.page, trial == nil else { return }
        sound?.touch(.move)
        interface.turn(to: tab)
    }

    func back() {
        switch interface.stage {
        case .photo: closePhoto()
        case .paused where interface.page == .map: closeMap()
        case .paused where interface.pages.count == 1: resume()
        // There is nothing behind the first page but the way out.
        case .menu where interface.pages.count == 1:
            guard interface.row != rows.count - 1 else { return }
            return focus(on: rows.count - 1)
        default: if interface.pages.count > 1 { interface.close() }
        }
        sound?.touch(.back)
    }

    /// Opens a group of the boat's things and closes the one before.
    func pull(_ drawer: Drawer) {
        interface.drawer = interface.drawer == drawer ? nil : drawer
        let now = rows.firstIndex { $0.title == drawer.rawValue && $0.key == "drawer" } ?? 0
        focus(on: interface.drawer == nil ? now : now + 1)
    }

    /// A click on the thing itself, on the boat or on the planks.
    func handle(_ piece: Gear) {
        interface.drawer = Outfit.usualGear.contains(piece) ? .deck : .longer
        guard let row = rows.firstIndex(where: { $0.key == piece.rawValue }) else { return }
        press(row)
    }

    /// A click on a pin that stands in the table while the guided day is open: that shore is for paddling freely.
    func pick(_ start: Start) {
        interface.start = start
        show(.trip(.free))
    }

    func ask(_ question: Interface.Question) {
        interface.question = question
        interface.open(.question)
    }

    private func find() {
        guard case .settings = interface.page, interface.page?.tabs.isEmpty == false else { return }
        interface.query = ""
        interface.open(.find)
    }

    /// Any place, hour and sky, but one worth going out for.
    private func surprise() {
        guard interface.page == .trip(.free) else { return }
        sound?.touch(.choose)
        interface.start = Start.all.filter { $0 != interface.start }.randomElement()!
        settings.outing.hour = (Float.random(in: 5.5...21.5) * 4).rounded() / 4
        settings.outing.weather = Weather.Kind.allCases.randomElement()!
        settings.outing.season = Outing.Season.allCases.randomElement()!
    }

    // MARK: Changing things

    private func change(_ by: Int) {
        guard let row, !row.isIdle else { return }
        switch row.kind {
        case .choice(let all, let index, let set):
            guard !all.isEmpty else { return }
            let next = index.map { ($0 + by + all.count) % all.count } ?? 0
            guard next != index else { return }
            set(next)
        case .amount(let value, _, let step, _, let set):
            let next = min(1, max(0, value + Float(by) * step))
            guard next != value else { return }
            set(next)
        case .swatches(let all, let index, let set): set((index + by + all.count) % all.count)
        case .hour(let hour, _, let set):
            let next = ((hour * 4).rounded() + Float(by)) / 4
            set(next < 0 ? next + 24 : next >= 24 ? next - 24 : next)
        case .key:
            let next = min(Bindings.places - 1, max(0, interface.place + by))
            guard next != interface.place else { return }
            interface.place = next
        case .drawer(let isOpen, let run):
            guard isOpen == (by < 0) else { return }
            run()
        case .action, .go, .piece: return
        }
        sound?.touch(.move)
    }

    private func choose() {
        let rows = rows
        guard let row else { return }
        // On the page of a trip everything is in view, and Return means the one thing the page is for.
        if case .trip = interface.page, let last = rows.last, case .go(let run) = last.kind, row.verb != "Open" {
            sound?.touch(.choose)
            return run()
        }
        guard !row.isIdle else { return }
        switch row.kind {
        case .action(let run), .go(let run), .drawer(_, let run), .piece(_, let run): run()
        case .choice: return change(1)
        case .key(let action, let device):
            interface.binding = Interface.Slot(action: action, device: device, place: interface.place)
        case .amount, .swatches, .hour: return
        }
        sound?.touch(.choose)
        // The list may have become shorter or longer.
        if interface.row >= self.rows.count, !self.rows.isEmpty { focus(on: self.rows.count - 1) }
    }

    /// A key while a menu is open. True when it was used.
    func menuKey(_ key: Key) -> Bool {
        if interface.page == .find, type(key) { return true }
        let own: Step? =
            switch key {
            case .slash: .find
            // Held it shows the picture until it is let go.
            case .h: .peek
            case .s: .surprise
            default: nil
            }
        guard
            let step = own ?? PlayerHands.step(key)
                ?? (key == .space && interface.stage != .photo ? .choose : nil)
        else { return false }
        self.step(step)
        return true
    }

    /// Letters go into the search for a setting.
    private func type(_ key: Key) -> Bool {
        if key == .delete {
            interface.query = String(interface.query.dropLast())
        } else if key == .space, !interface.query.isEmpty {
            interface.query += " "
        } else if key.label.count == 1, key.label.first?.isLetter == true {
            interface.query += key.label.lowercased()
        } else {
            return false
        }
        focus(on: 0)
        return true
    }
}
