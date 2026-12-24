/// The pages of the boat, in order.
enum OutfitPage: String, CaseIterable {
    case gear, colours, paddle, clothes, load, outfits

    var title: String {
        switch self {
        case .load: "Weight on board"
        default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }
}

/// The boat, the paddle and the clothes as menu rows.
extension MenuBook {
    private var worn: Outfit { director.outfits.worn }

    private func edit(_ change: @escaping (inout Outfit) -> Void) { change(&director.outfits.worn) }

    var boat: [MenuRow] {
        let worn = worn
        let notes: [OutfitPage: String] = [
            .gear: "\(worn.gear.count) of \(Gear.allCases.count) pieces on board",
            .colours: "\(worn.deck.title) deck, \(worn.hull.title.lowercased()) hull",
            .paddle: "\(worn.paddle.title), \(centimetres(worn.paddleLength))",
            .clothes: "Jacket \(worn.jacket.title.lowercased()), vest \(worn.vest.title.lowercased())",
            .load: "\(kilograms(worn.carried)) of gear and luggage",
            .outfits: "Ready made, and your own",
        ]
        return OutfitPage.allCases.map { open($0.title, .outfit($0), notes[$0] ?? "") } + [usual]
    }

    private var usual: MenuRow {
        .act("Usual boat", "The day trip outfit the game starts with", apart: true) { edit { $0 = Outfit() } }
    }

    func outfit(_ page: OutfitPage) -> [MenuRow] {
        switch page {
        case .gear: gear
        case .colours: colours
        case .paddle: paddle
        case .clothes: clothes
        case .load: load
        case .outfits: outfits
        }
    }

    private var gear: [MenuRow] {
        let worn = worn
        return Gear.allCases.map { piece in
            let isOn = worn.gear.contains(piece)
            let weight = kilograms(piece.load.mass)
            return row(
                piece.title, "\(piece.note). \(weight)", \.gear,
                .choice(value: isOn ? "On" : "Off") { _ in
                    edit { if isOn { $0.gear.remove(piece) } else { $0.gear.insert(piece) } }
                }, isChanged: isOn != Outfit.usualGear.contains(piece), apart: piece == .lantern,
                reset: {
                    if Outfit.usualGear.contains(piece) { $0.gear.insert(piece) } else { $0.gear.remove(piece) }
                })
        } + [
            row(
                "Spray deck", "Keeps waves out of the cockpit. Without it every wave over the rim comes in",
                \.sprayDeck,
                .choice(value: worn.sprayDeck ? "On" : "Off") { _ in edit { $0.sprayDeck.toggle() } }, apart: true)
        ]
    }

    private var colours: [MenuRow] {
        [
            paint("Deck", "Everything above the seam", \.deck), paint("Hull", "Everything below it", \.hull),
            choose(
                "Pattern", "Painted in the second colour", \.pattern, Outfit.Pattern.allCases, \.title, apart: true
            ),
            paint("Second colour", "For the pattern", \.accent),
            paint("Bags", "Deck bag, dry bag and paddle float", \.bags, Paint.allCases, apart: true),
        ]
    }

    private var paddle: [MenuRow] {
        let range = PaddleKind.lengths
        let span = range.upperBound - range.lowerBound
        return [
            choose("Paddle", worn.paddle.note, \.paddle, PaddleKind.allCases, \.title),
            row(
                "Length", "A longer one reaches further and turns the boat harder. A shorter one is quicker",
                \.paddleLength,
                .amount(
                    value: (worn.paddleLength - range.lowerBound) / span, label: centimetres(worn.paddleLength),
                    step: 0.05 / span
                ) { share in
                    let steps = (share * span / 0.05).rounded()
                    edit { $0.paddleLength = min(range.upperBound, range.lowerBound + steps * 0.05) }
                }),
            paint("Blade colour", "For the touring blade", \.blades, Paint.allCases),
        ]
    }

    private var clothes: [MenuRow] {
        [
            paint("Jacket", "", \.jacket, Paint.allCases), paint("Buoyancy vest", "", \.vest, Paint.allCases),
            paint("Cap", "", \.cap, Paint.allCases),
        ]
    }

    private var load: [MenuRow] {
        [
            weight("Front hatch", "Weight here lowers the bow and holds the course", \.front, most: 25),
            weight("Day hatch", "Behind the seat, left of the middle", \.day, most: 8),
            weight(
                "Rear hatch", "Weight here lowers the stern and keeps the bow over the waves", \.rear, most: 30),
        ]
    }

    private var outfits: [MenuRow] {
        let kept = director.outfits.kept
        var rows = Outfit.presets.map { preset in
            MenuRow.act(preset.name, summary(preset.outfit)) { edit { $0 = preset.outfit } }
        }
        rows += kept.enumerated().map { index, one in
            .act(one.name, summary(one.outfit), apart: index == 0) { director.outfits.wear(index) }
        }
        let full = kept.count == OutfitBook.places
        rows.append(
            .act(
                "Keep this outfit", full ? "All \(OutfitBook.places) places are taken" : "Saves what you wear now",
                apart: true
            ) { _ = director.outfits.keep() })
        if let last = kept.indices.last {
            rows.append(
                .act("Throw away \(kept[last].name)", "Only the saved outfit goes. You keep what you wear") {
                    director.outfits.drop(last)
                })
        }
        return rows
    }

    private func summary(_ outfit: Outfit) -> String {
        "\(outfit.deck.title) deck, \(outfit.paddle.title.lowercased()), \(kilograms(outfit.carried)) on board"
    }

    // MARK: Making rows

    private func row<Value: Equatable>(
        _ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Value>, _ kind: MenuRow.Kind,
        isChanged: Bool? = nil, apart: Bool = false, reset: ((inout Outfit) -> Void)? = nil
    ) -> MenuRow {
        let usual = Outfit()[keyPath: path]
        return MenuRow(
            title: title, note: note, kind: kind, apart: apart,
            isChanged: isChanged ?? (worn[keyPath: path] != usual),
            reset: { edit(reset ?? { $0[keyPath: path] = usual }) })
    }

    private func choose<Value: Equatable>(
        _ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Value>, _ all: [Value],
        _ name: KeyPath<Value, String>, apart: Bool = false
    ) -> MenuRow {
        let now = worn[keyPath: path]
        let index = all.firstIndex(of: now) ?? 0
        return row(
            title, note, path,
            .choice(value: now[keyPath: name]) { by in
                edit { $0[keyPath: path] = all[(index + by + all.count) % all.count] }
            }, apart: apart)
    }

    private func paint(
        _ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Paint>, _ all: [Paint] = Paint.solid,
        apart: Bool = false
    ) -> MenuRow { choose(title, note, path, all, \.title, apart: apart) }

    private func weight(_ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Float>, most: Float)
        -> MenuRow
    {
        let now = worn[keyPath: path]
        return row(
            title, note, path,
            .amount(value: now / most, label: kilograms(now), step: 1 / most) { share in
                edit { $0[keyPath: path] = (share * most).rounded() }
            })
    }

    private var isImperial: Bool { director.settings.ride.units == .imperial }

    private func kilograms(_ mass: Float) -> String {
        isImperial ? String(format: "%.1f lb", mass * 2.2046) : String(format: "%.1f kg", mass)
    }

    private func centimetres(_ length: Float) -> String {
        isImperial ? String(format: "%.0f in", length * 39.37) : String(format: "%.0f cm", length * 100)
    }
}
