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
        case .amount(let value, _, let set): set(value + Float(by) * (interface.stage == .photo ? 0.02 : 0.05))
        case .action, .key: break
        }
    }

    private func choose() {
        let rows = rows
        guard rows.indices.contains(interface.row) else { return }
        sound?.touch(.choose)
        switch rows[interface.row].kind {
        case .action(let run): run()
        case .choice(_, let step): step(1)
        case .key(let action): interface.binding = action
        case .amount: break
        }
    }

    /// A key while a menu is open. True when it was used.
    func menuKey(_ key: Key) -> Bool {
        if let action = interface.binding {
            if key != .escape { bindings.bind(action, to: key) }
            interface.binding = nil
            return true
        }
        let steps: [Key: Step] = [
            .up: .up, .down: .down, .left: .left, .right: .right, .enter: .choose, .escape: .back,
        ]
        guard let step = steps[key] ?? (key == .space && interface.stage != .photo ? .choose : nil) else {
            return false
        }
        self.step(step)
        return true
    }
}
