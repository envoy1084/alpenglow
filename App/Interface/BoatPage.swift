import Foundation

/// The groups of what belongs to the boat. One is open at a time.
enum Drawer: String, CaseIterable {
    case deck = "On deck", longer = "For longer days", hatches = "In the hatches", paddle = "Paddle",
        clothes = "Clothes", colours = "Colours", sets = "My sets"
}

/// The boat, the paddle and the clothes as menu rows.
extension MenuBook {
    private var worn: Outfit { director.outfits.worn }

    private func edit(_ change: (inout Outfit) -> Void) { change(&director.outfits.worn) }

    var boat: [MenuRow] {
        Drawer.allCases.flatMap { drawer in
            let isOpen = interface.drawer == drawer
            let head = MenuRow(
                title: drawer.rawValue, note: isOpen ? "" : glance(drawer),
                kind: .drawer(isOpen: isOpen) { director.pull(drawer) }, verb: isOpen ? "Close" : "Open",
                key: "drawer")
            return [head] + (isOpen ? things(drawer) : [])
        }
    }

    private func things(_ drawer: Drawer) -> [MenuRow] {
        switch drawer {
        case .deck: gear.filter { Outfit.usualGear.contains($0) }.map(piece)
        case .longer: gear.filter { !Outfit.usualGear.contains($0) }.map(piece)
        case .hatches: load
        case .paddle: paddle
        case .clothes: clothes
        case .colours: colours
        case .sets: sets
        }
    }

    private var gear: [Gear] { Gear.allCases }

    /// What is in a closed group.
    private func glance(_ drawer: Drawer) -> String {
        switch drawer {
        case .deck, .longer:
            let on = gear.filter { Outfit.usualGear.contains($0) == (drawer == .deck) && worn.gear.contains($0) }
            return on.isEmpty ? "Nothing on board." : on.map(\.title).formatted() + "."
        case .hatches:
            let mass = worn.front + worn.day + worn.rear
            return mass > 0 ? "\(kilograms(mass)) below deck." : "Empty."
        case .paddle: return "\(worn.paddle.title), \(centimetres(worn.paddleLength))."
        case .clothes: return "\(worn.top.title), vest, cap\(worn.sunglasses ? " and glasses" : "")."
        case .colours: return "\(worn.deck.title) over \(worn.hull.title.lowercased())."
        case .sets: return "Boats ready packed, and your own."
        }
    }

    /// The piece in focus on the page of the boat.
    var piece: Gear? {
        guard interface.page == .boat, rows(.boat).indices.contains(interface.row) else { return nil }
        let row = rows(.boat)[interface.row]
        guard case .piece = row.kind else { return nil }
        return gear.first { $0.rawValue == row.key }
    }

    private func piece(_ piece: Gear) -> MenuRow {
        let isOn = worn.gear.contains(piece)
        return thing(
            piece.title, piece.note + ".", isOn, key: piece.rawValue,
            isChanged: isOn != Outfit.dayGear.contains(piece),
            reset: {
                if Outfit.dayGear.contains(piece) { $0.gear.insert(piece) } else { $0.gear.remove(piece) }
            }
        ) { if isOn { $0.gear.remove(piece) } else { $0.gear.insert(piece) } }
    }

    private func thing(
        _ title: String, _ note: String, _ isOn: Bool, key: String, isChanged: Bool,
        reset: @escaping (inout Outfit) -> Void, _ change: @escaping (inout Outfit) -> Void
    ) -> MenuRow {
        MenuRow(
            title: title, note: note, kind: .piece(isOn: isOn) { edit(change) }, isChanged: isChanged,
            reset: { edit(reset) }, verb: isOn ? "Take off" : "Put on", key: key)
    }

    private var colours: [MenuRow] {
        [
            paint("Deck", "Everything above the seam.", \.deck), paint("Hull", "Everything below it.", \.hull),
            choose("Pattern", "Painted in the second colour.", \.pattern, Outfit.Pattern.allCases, \.title),
            paint("Second colour", "For the pattern.", \.accent),
            paint("Bags", "Deck bag, dry bag and paddle float.", \.bags, Paint.allCases),
        ]
    }

    private var paddle: [MenuRow] {
        let range = PaddleKind.lengths
        let span = range.upperBound - range.lowerBound
        return [
            choose("Kind", worn.paddle.note + ".", \.paddle, PaddleKind.allCases, \.title),
            row(
                "Length", "A longer one reaches further and turns the boat harder. A shorter one is quicker.",
                \.paddleLength,
                .amount(
                    value: (worn.paddleLength - range.lowerBound) / span, label: centimetres(worn.paddleLength),
                    step: 0.05 / span, usual: (PaddleKind.usualLength - range.lowerBound) / span
                ) { share in
                    let steps = (share * span / 0.05).rounded()
                    edit { $0.paddleLength = min(range.upperBound, range.lowerBound + steps * 0.05) }
                }),
            paint("Blades", "For the touring paddle.", \.blades, Paint.allCases),
        ]
    }

    private var clothes: [MenuRow] {
        [
            choose(
                "On top", "The jacket keeps wind and spray off.", \.top, Outfit.Top.allCases, \.title),
            paint("Its colour", "", \.shirt, Paint.allCases),
            paint("Vest", "Bright colours are seen from the steamer.", \.vest, Paint.allCases),
            paint("Cap", "Against the sun on the water.", \.cap, Paint.allCases),
            thing(
                "Sunglasses", "Dark lenses against the glare, on a cord.", worn.sunglasses, key: "glasses",
                isChanged: !worn.sunglasses, reset: { $0.sunglasses = true }
            ) { $0.sunglasses.toggle() },
            thing(
                "Gloves", "Thin neoprene for cold mornings.", worn.gloves, key: "gloves", isChanged: worn.gloves,
                reset: { $0.gloves = false }
            ) { $0.gloves.toggle() },
            thing(
                "Spray deck", "Keeps waves out of the cockpit. Without it every wave over the rim comes in.",
                worn.sprayDeck, key: "deck", isChanged: !worn.sprayDeck, reset: { $0.sprayDeck = true }
            ) { $0.sprayDeck.toggle() },
        ]
    }

    private var load: [MenuRow] {
        [
            weight("At the front", "Lowers the bow and holds the course.", \.front, most: 25),
            weight("Behind the seat", "What you want to reach on the way.", \.day, most: 8),
            weight("At the back", "Lowers the stern and keeps the bow over the waves.", \.rear, most: 30),
        ]
    }

    // MARK: Sets

    private var sets: [MenuRow] {
        let kept = director.outfits.kept
        let ready = Outfit.presets.map { preset in
            MenuRow(
                title: preset.name, note: summary(preset.outfit),
                kind: .action { edit { $0 = preset.outfit } }, isChosen: preset.outfit == worn, verb: "Take",
                key: "ready")
        }
        let own = kept.enumerated().map { index, one in
            MenuRow(
                title: one.name, note: "Your own. \(summary(one.outfit))",
                kind: .action { director.outfits.wear(index) }, isChosen: one.outfit == worn,
                reset: {
                    director.ask(
                        Interface.Question(
                            title: "Throw “\(one.name)” away?", note: summary(one.outfit), no: "Keep it",
                            yes: "Throw away"
                        ) { director.outfits.drop(index) })
                }, verb: "Take", key: "own\(index)")
        }
        let isFull = kept.count == OutfitBook.places
        let isKnown = (Outfit.presets.map(\.outfit) + kept.map(\.outfit)).contains(worn)
        return ready + own + [
            MenuRow(
                title: "Keep this one",
                note: isFull
                    ? "All \(OutfitBook.places) places are taken. Throw one away first."
                    : isKnown ? "This one is in the list already." : "The boat as it lies here gets a place.",
                kind: .action { if !isFull, !isKnown { _ = director.outfits.keep() } }, isIdle: isFull || isKnown,
                verb: "Keep", key: "keep")
        ]
    }

    /// The outfit with the piece in focus taken off or put on, or the set that a press would take.
    var considered: Outfit? {
        guard interface.page == .boat, rows(.boat).indices.contains(interface.row) else { return nil }
        let row = rows(.boat)[interface.row]
        var next = worn
        if let piece {
            next.gear.formSymmetricDifference([piece])
            return next
        }
        guard interface.drawer == .sets else { return nil }
        let all = Outfit.presets.map { ($0.name, $0.outfit) } + director.outfits.kept.map { ($0.name, $0.outfit) }
        return all.first { $0.0 == row.title }?.1
    }

    private func summary(_ outfit: Outfit) -> String {
        "\(outfit.deck.title) deck, \(kilograms(outfit.carried)) on board."
    }

    // MARK: Making rows

    private func row<Value: Equatable>(
        _ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Value>, _ kind: MenuRow.Kind
    ) -> MenuRow {
        let usual = Outfit()[keyPath: path]
        return MenuRow(
            title: title, note: note, kind: kind, isChanged: worn[keyPath: path] != usual,
            reset: { edit { $0[keyPath: path] = usual } })
    }

    private func choose<Value: Equatable>(
        _ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Value>, _ all: [Value],
        _ name: KeyPath<Value, String>
    ) -> MenuRow {
        row(
            title, note, path,
            .choice(all.map { $0[keyPath: name] }, index: all.firstIndex(of: worn[keyPath: path])) { index in
                edit { $0[keyPath: path] = all[index] }
            })
    }

    private func paint(
        _ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Paint>, _ all: [Paint] = Paint.solid
    ) -> MenuRow {
        row(
            title, note, path,
            .swatches(all, index: all.firstIndex(of: worn[keyPath: path]) ?? 0) { index in
                edit { $0[keyPath: path] = all[index] }
            })
    }

    private func weight(_ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Float>, most: Float)
        -> MenuRow
    {
        let now = worn[keyPath: path]
        return row(
            title, note, path,
            .amount(value: now / most, label: kilograms(now), step: 1 / most, usual: 0) { share in
                edit { $0[keyPath: path] = (share * most).rounded() }
            })
    }

    private var isImperial: Bool { director.settings.ride.units == .imperial }

    func kilograms(_ mass: Float) -> String {
        // Gear adds up in no fixed order. Without whole grams 7.15 reads 7.1 on one page and 7.2 on the next.
        let mass = (mass * 1000).rounded() / 1000
        return isImperial ? String(format: "%.0f lb", mass * 2.2046) : String(format: "%.1f kg", mass)
    }

    private func centimetres(_ length: Float) -> String {
        isImperial ? String(format: "%.0f in", length * 39.37) : String(format: "%.0f cm", length * 100)
    }
}
