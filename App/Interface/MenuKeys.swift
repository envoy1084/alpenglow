import EngineMac

/// Moves through menus with keys or a controller.
extension Director {
    enum Step { case up, down, left, right, choose, back }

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
        let rows = rows
        switch step {
        case .up where !rows.isEmpty:
            sound?.touch(.move)
            interface.point(at: (interface.row + rows.count - 1) % rows.count)
        case .down where !rows.isEmpty:
            sound?.touch(.move)
            interface.point(at: (interface.row + 1) % rows.count)
        case .left: change(-1)
        case .right: change(1)
        case .choose: choose()
        case .back: back()
        default: break
        }
    }

    func back() {
        sound?.touch(.back)
        switch interface.stage {
        case .photo: closePhoto()
        case .paused where interface.pages.count == 1: resume()
        case .menu where interface.pages.count == 1:
            interface.stage = .title
            interface.show(nil)
        default: if interface.pages.count > 1 { interface.close() }
        }
    }

    private func change(_ by: Int) {
        let rows = rows
        guard rows.indices.contains(interface.row) else { return }
        sound?.touch(.move)
        switch rows[interface.row].kind {
        case .choice(_, let step): step(by)
        case .amount(let value, _, let step, let set): set(value + Float(by) * step)
        case .key: interface.place = min(Bindings.places - 1, max(0, interface.place + by))
        case .action: break
        }
    }

    private func choose() {
        let rows = rows
        guard rows.indices.contains(interface.row) else { return }
        sound?.touch(.choose)
        switch rows[interface.row].kind {
        case .action(let run): run()
        case .choice(_, let step): step(1)
        case .key(let action, let device):
            interface.binding = Interface.Slot(action: action, device: device, place: interface.place)
        case .amount: break
        }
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
        }
    }

    /// A key while a menu is open. True when it was used.
    func menuKey(_ key: Key) -> Bool {
        if key == .delete {
            clearRow()
            return true
        }
        guard
            let step = PlayerHands.step(key)
                ?? (key == .enter ? .choose : key == .escape ? .back : nil)
                ?? (key == .space && interface.stage != .photo ? .choose : nil)
        else { return false }
        self.step(step)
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
