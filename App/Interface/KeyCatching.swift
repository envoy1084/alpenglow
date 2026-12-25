import EngineMac

/// Gives actions other keys, and does what a key means on the water.
extension Director {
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
    func clearRow() {
        let rows = rows
        guard trial == nil, rows.indices.contains(interface.row), !rows[interface.row].isIdle else { return }
        if case .key(let action, let device) = rows[interface.row].kind {
            empty(Interface.Slot(action: action, device: device, place: interface.place))
        } else {
            rows[interface.row].reset?()
            if interface.row >= self.rows.count, !self.rows.isEmpty { focus(on: self.rows.count - 1) }
        }
    }

    /// What a key, a button or the wheel does on the water with one press.
    func act(_ trigger: Trigger) {
        let actions = bindings.actions(trigger)
        for action in actions {
            switch action {
            case .camera: pressCamera()
            // On its way out of the boat the same button means that.
            case .photo where !(actions.contains(.exit) && (scene?.kayak.needsExit ?? false)): openPhoto()
            case .ahead: scene?.camera.recentre()
            case .map: pressMap()
            case .readouts: turnReadouts()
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
