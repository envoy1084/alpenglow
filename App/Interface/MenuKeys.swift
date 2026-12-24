import EngineMac

/// Moves through menus with keys or a controller.
extension Director {
    enum Step { case up, down, left, right, choose, back, before, after, usual }

    var rows: [MenuRow] { interface.page.map { MenuBook(director: self).rows($0) } ?? [] }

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
        if interface.page == .main, let row = acrossTheSky(step) { return focus(on: row) }
        let rows = rows
        if interface.page == .credits, step == .up || step == .down { return scroll(step == .up ? -1 : 1) }
        switch step {
        case .up where !rows.isEmpty: focus(on: (interface.row + rows.count - 1) % rows.count)
        case .down where !rows.isEmpty: focus(on: (interface.row + 1) % rows.count)
        case .left: change(-1)
        case .right: change(1)
        case .choose: choose()
        case .back: back()
        case .before: turnPage(-1)
        case .after: turnPage(1)
        case .usual: clearRow()
        default: break
        }
    }

    /// The row in focus, scrolled into view.
    func focus(on row: Int) {
        guard !interface.focus.isEmpty else { return }
        if row != interface.row { sound?.touch(.move) }
        interface.point(at: row)
        let top = interface.tops.count - 1
        interface.tops[top] = interface.layout.first(rows, now: interface.tops[top], focus: row)
    }

    /// Moves the page under the mouse without moving the focus out of it.
    func scroll(_ by: Int) {
        guard let now = interface.tops.last, interface.page?.isPanel == true else {
            return step(by > 0 ? .down : .up)
        }
        if interface.page == .credits {
            interface.tops[interface.tops.count - 1] = max(0, min(interface.credits.count - 2, now + by))
            return
        }
        let rows = rows
        let layout = interface.layout
        let next = min(layout.last(rows), max(0, now + by))
        interface.tops[interface.tops.count - 1] = next
        let shown = layout.shown(rows, from: next)
        guard !shown.isEmpty else { return }
        interface.point(at: min(shown.upperBound - 1, max(shown.lowerBound, interface.row)))
    }

    /// The main menu lies across the sky, with two words at its foot.
    private func acrossTheSky(_ step: Step) -> Int? {
        let (row, sky, all) = (interface.row, MainMenuView.inSky, rows.count)
        switch step {
        case .left: return (row + all - 1) % all
        case .right: return (row + 1) % all
        case .down: return row < sky ? sky : min(all - 1, row + 1)
        case .up: return row < sky ? row : 0
        default: return nil
        }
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
        sound?.touch(.back)
        switch interface.stage {
        case .photo: closePhoto()
        case .paused where interface.pages.count == 1: resume()
        case .menu where interface.pages.count == 1: showTitle()
        default: if interface.pages.count > 1 { interface.close() }
        }
    }

    private func change(_ by: Int) {
        let rows = rows
        guard rows.indices.contains(interface.row) else { return }
        sound?.touch(.move)
        switch rows[interface.row].kind {
        case .choice(_, _, _, let step): step(by)
        case .flag(_, let turn): turn()
        case .amount(let value, _, let step, _, let set): set(value + Float(by) * step)
        case .swatches(let all, let index, let set): set((index + by + all.count) % all.count)
        case .icons(let all, let index, let set): set((index + by + all.count) % all.count)
        case .hour(let hour, _, let set):
            let next = ((hour * 4).rounded() + Float(by)) / 4
            set(next < 0 ? next + 24 : next >= 24 ? next - 24 : next)
        case .key: interface.place = min(Bindings.places - 1, max(0, interface.place + by))
        case .action, .go, .place: break
        }
    }

    private func choose() {
        let rows = rows
        guard rows.indices.contains(interface.row) else { return }
        sound?.touch(.choose)
        switch rows[interface.row].kind {
        case .action(let run), .go(let run), .place(let run), .flag(_, let run): run()
        case .choice(_, _, _, let step): step(1)
        case .key(let action, let device):
            interface.binding = Interface.Slot(action: action, device: device, place: interface.place)
        case .amount, .swatches, .icons, .hour: break
        }
        // The list may have become shorter or longer.
        if interface.row >= self.rows.count, !self.rows.isEmpty { focus(on: self.rows.count - 1) }
    }

    /// Gives the waiting place the key, button or part of the controller that was pressed. True when one waited.
    func catchTrigger(_ trigger: Trigger) -> Bool {
        guard let slot = interface.binding else { return false }
        if trigger == .key(.escape) {
            interface.binding = nil
            return true
        }
        if trigger == .key(.delete) {
            empty(slot)
            interface.binding = nil
            return true
        }
        guard trigger.isPad == (slot.device == .pad) else { return true }
        let label = trigger.label
        switch bindings.bind(slot.action, place: slot.place, to: trigger) {
        case .bound: break
        case .swapped(let other): say("\(label) did “\(other.title.lowercased())”. The two have traded places.")
        case .needed(let other): say("\(label) is the only key for “\(other.title.lowercased())”.")
        case .reserved: say("\(label) always opens the menu.")
        }
        interface.binding = nil
        return true
    }

    private func empty(_ slot: Interface.Slot) {
        if !bindings.clear(slot.action, slot.device, place: slot.place), slot.device == .hands,
            bindings[slot.action, slot.device][slot.place] != nil
        {
            say("“\(slot.action.title)” needs at least one key.")
        }
    }

    /// The row in focus goes back to its usual value, or loses its key.
    private func clearRow() {
        let rows = rows
        guard trial == nil, rows.indices.contains(interface.row) else { return }
        if case .key(let action, let device) = rows[interface.row].kind {
            empty(Interface.Slot(action: action, device: device, place: interface.place))
        } else {
            rows[interface.row].reset?()
            if interface.row >= self.rows.count, !self.rows.isEmpty { focus(on: self.rows.count - 1) }
        }
    }

    /// A key while a menu is open. True when it was used.
    func menuKey(_ key: Key) -> Bool {
        if interface.page == .find, type(key) { return true }
        if key == .slash, case .settings? = interface.page, interface.page?.tabs.isEmpty == false {
            interface.query = ""
            interface.open(.find)
            return true
        }
        guard
            let step = PlayerHands.step(key)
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

    /// What a key, a button or the wheel does on the water with one press.
    func act(_ trigger: Trigger) {
        let actions = bindings.actions(trigger)
        for action in actions {
            switch action {
            case .camera: nextCamera()
            // On its way out of the boat the same button means that.
            case .photo where !(actions.contains(.exit) && (scene?.kayak.needsExit ?? false)): openPhoto()
            case .ahead: scene?.camera.recentre()
            case .readouts: showReadouts()
            case .skeg: toggleSkeg()
            // With one button for both, the last step leads back to the first.
            case .harder:
                changeEffort(1, around: trigger.isPad && bindings.triggers(.easier, .pad).isEmpty)
            case .easier: changeEffort(-1)
            case .shaft: changeShaft()
            default: break
            }
        }
    }
}
