/// The pages of the boat, in order.
enum OutfitPage: String, CaseIterable {
    case gear, colours, paddle, clothes, load, outfits

    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// The boat, the paddle and the clothes as menu rows.
extension MenuBook {
    private var worn: Outfit { director.outfits.worn }

    private func edit(_ change: @escaping (inout Outfit) -> Void) { change(&director.outfits.worn) }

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
            return row(
                piece.title, "\(piece.note). \(kilograms(piece.load.mass))", \.gear,
                .flag(isOn) { edit { if isOn { $0.gear.remove(piece) } else { $0.gear.insert(piece) } } },
                heading: Outfit.usualGear.contains(piece) ? "On deck" : "For longer days",
                isChanged: isOn != Outfit.usualGear.contains(piece),
                reset: {
                    if Outfit.usualGear.contains(piece) { $0.gear.insert(piece) } else { $0.gear.remove(piece) }
                })
        } + [
            row(
                "Spray deck", "Keeps waves out of the cockpit. Without it every wave over the rim comes in",
                \.sprayDeck, .flag(worn.sprayDeck) { edit { $0.sprayDeck.toggle() } }, heading: "On you"),
            row(
                "Sunglasses", "Dark lenses against the glare, on a cord", \.sunglasses,
                .flag(worn.sunglasses) { edit { $0.sunglasses.toggle() } }, heading: "On you"),
        ]
    }

    /// The piece in focus on the page of gear.
    var piece: Gear? {
        guard interface.page == .boat(.gear), Gear.allCases.indices.contains(interface.row) else { return nil }
        return Gear.allCases[interface.row]
    }

    /// The outfit with the piece in focus taken off or put on, or the one a press would put on.
    var considered: Outfit? {
        var next = worn
        switch interface.page {
        case .boat(.gear):
            if let piece {
                next.gear.formSymmetricDifference([piece])
            } else if interface.row == Gear.allCases.count {
                next.sprayDeck.toggle()
            } else {
                next.sunglasses.toggle()
            }
        case .boat(.outfits):
            let all = Outfit.presets.map(\.outfit) + director.outfits.kept.map(\.outfit)
            guard all.indices.contains(interface.row) else { return nil }
            next = all[interface.row]
        default: return nil
        }
        return next
    }

    private var colours: [MenuRow] {
        [
            paint("Deck", "Everything above the seam", \.deck), paint("Hull", "Everything below it", \.hull),
            choose(
                "Pattern", "Painted in the second colour", \.pattern, Outfit.Pattern.allCases, \.title),
            paint("Second colour", "For the pattern", \.accent),
            paint("Bags", "Deck bag, dry bag and paddle float", \.bags, Paint.allCases),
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
                    step: 0.05 / span, usual: (PaddleKind.usualLength - range.lowerBound) / span
                ) { share in
                    let steps = (share * span / 0.05).rounded()
                    edit { $0.paddleLength = min(range.upperBound, range.lowerBound + steps * 0.05) }
                }),
            paint("Blade colour", "For the touring blade", \.blades, Paint.allCases),
        ]
    }

    private var clothes: [MenuRow] {
        [
            paint("Shirt", "Light cotton, dry again before the next bay", \.shirt, Paint.allCases),
            paint("Buoyancy vest", "Bright colours are seen from the steamer", \.vest, Paint.allCases),
            paint("Cap", "Against the sun on the water", \.cap, Paint.allCases),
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
        let ready = Outfit.presets.map { preset in
            MenuRow(
                title: preset.name, note: summary(preset.outfit),
                kind: .action { edit { $0 = preset.outfit } }, heading: "Ready made",
                isChosen: preset.outfit == worn)
        }
        let own = kept.enumerated().map { index, one in
            MenuRow(
                title: one.name, note: "\(summary(one.outfit)). Delete throws it away",
                kind: .action { director.outfits.wear(index) }, heading: "Your own",
                isChosen: one.outfit == worn, reset: { director.outfits.drop(index) })
        }
        let full = kept.count == OutfitBook.places
        return ready + own + [
            .act(
                "Keep this outfit", full ? "All \(OutfitBook.places) places are taken" : "Saves what you wear now",
                heading: kept.isEmpty ? "Your own" : "", apart: true
            ) { _ = director.outfits.keep() }
        ]
    }

    private func summary(_ outfit: Outfit) -> String {
        "\(outfit.deck.title) deck, \(outfit.paddle == .greenland ? outfit.paddle.title : outfit.paddle.title.lowercased()), \(kilograms(outfit.carried)) on board"
    }

    // MARK: Making rows

    private func row<Value: Equatable>(
        _ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Value>, _ kind: MenuRow.Kind,
        heading: String = "", isChanged: Bool? = nil, reset: ((inout Outfit) -> Void)? = nil
    ) -> MenuRow {
        let usual = Outfit()[keyPath: path]
        return MenuRow(
            title: title, note: note, kind: kind, heading: heading,
            isChanged: isChanged ?? (worn[keyPath: path] != usual),
            reset: { edit(reset ?? { $0[keyPath: path] = usual }) })
    }

    private func choose<Value: Equatable>(
        _ title: String, _ note: String, _ path: WritableKeyPath<Outfit, Value>, _ all: [Value],
        _ name: KeyPath<Value, String>
    ) -> MenuRow {
        let now = worn[keyPath: path]
        let index = all.firstIndex(of: now)
        return row(
            title, note, path,
            .choice(value: now[keyPath: name], index: index, count: all.count) { by in
                edit { $0[keyPath: path] = all[((index ?? 0) + by + all.count) % all.count] }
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

    var isImperial: Bool { director.settings.ride.units == .imperial }

    func kilograms(_ mass: Float) -> String {
        // Gear adds up in no fixed order. Without whole grams 7.15 reads 7.1 on one page and 7.2 on the next.
        let mass = (mass * 1000).rounded() / 1000
        return isImperial ? String(format: "%.1f lb", mass * 2.2046) : String(format: "%.1f kg", mass)
    }

    private func centimetres(_ length: Float) -> String {
        isImperial ? String(format: "%.0f in", length * 39.37) : String(format: "%.0f cm", length * 100)
    }
}
