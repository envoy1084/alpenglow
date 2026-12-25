import EngineCore
import Foundation

/// The words and controls of every page.
@MainActor
struct MenuBook {
    let director: Director
    var interface: Interface { director.interface }

    /// The heading of a page, or its name among its tabs.
    func title(_ page: Interface.Page) -> String {
        switch page {
        case .main, .credits: ""
        case .trip(.guided): "A day on the lake"
        case .trip(.free): "Paddle freely"
        case .map: "Map"
        case .journal, .day: "Journal"
        case .settings(let page): page.title
        case .boat: "Your boat"
        case .keys(.strokes): "Strokes"
        case .keys(.hands): "Keys and mouse"
        case .keys(.pad): "Controller"
        case .find: "Find a setting"
        case .pause: "Paused"
        case .photo: "Photo"
        case .question: interface.question?.title ?? ""
        }
    }

    func rows(_ page: Interface.Page) -> [MenuRow] {
        switch page {
        case .main: main
        case .trip(let kind): trip(kind)
        case .settings(let page): settings(page)
        case .boat: boat
        case .keys(let page): keys(page)
        case .find: found
        case .map, .credits: []
        case .journal: director.days.map(print)
        case .day(let id): director.day(id).map(remember) ?? []
        case .pause: pause
        case .photo: PhotoBook(director: director).rows
        case .question: answers
        }
    }

    func open(
        _ title: String, _ page: Interface.Page, _ note: String = "", heading: String = "", apart: Bool = false
    )
        -> MenuRow
    {
        .act(title, note, heading: heading, apart: apart, verb: "Open") { interface.open(page) }
    }

    /// The rows from the first one that stands apart lie small at the foot of the picture.
    private var main: [MenuRow] {
        var rows: [MenuRow] = []
        if let rest = director.progress.rest {
            rows.append(.act("Continue", Self.told(rest), verb: "Go on") { director.goOn(rest) })
        }
        rows += [
            open("Choose a trip", .trip(.guided), "A day along the wild shore, or anywhere you like"),
            open("Your boat", .boat, "Everything on deck, and what stays ashore"),
            open("Journal", .journal, "Where you have been on the lake"),
            open("Settings", .settings(.picture), "Picture, sound, controls"),
            open("Credits", .credits, apart: true),
            .act("Quit", apart: true, verb: "Quit") {
                director.ask(
                    Interface.Question(title: "Leave the lake?", no: "Stay", yes: "Quit") { director.quit() })
            },
        ]
        return rows
    }

    private var pause: [MenuRow] {
        let isGuided = director.journey?.guide != nil
        return [
            .act("Back to the water", verb: "Go on") { director.resume() },
            .act("Photo", "Stop the moment and walk round it", verb: "Open") { director.openPhoto() },
            .act("Map", "The lake on the table, and the way so far", verb: "Open") { director.openMap() },
            open("Weather and hour", .settings(.world), "\(Self.clock(hour)), \(sky.lowercased())"),
            open("Your boat", .boat, "Everything on deck, and what stays ashore"),
            open("Journal", .journal, "Where you have been on the lake"),
            open("Settings", .settings(.picture), "Picture, sound, controls"),
            .act("Start again", apart: true, verb: "Start again") {
                director.ask(
                    Interface.Question(
                        title: "Start again?",
                        note: isGuided
                            ? "You go back to the last lantern." : "You go back to where this trip began.",
                        no: "Paddle on", yes: "Start again"
                    ) { director.restart() })
            },
            .act("End the trip", apart: true, verb: "End") {
                director.ask(
                    Interface.Question(
                        title: "End the trip?",
                        note: "It goes into the journal, and you can continue from here another time.",
                        no: "Paddle on", yes: "End the trip"
                    ) { director.leave() })
            },
        ]
    }

    private var hour: Float { director.scene?.weather.hour ?? 12 }
    private var sky: String { director.settings.outing.weather.name }

    private var answers: [MenuRow] {
        guard let question = interface.question else { return [] }
        return [
            .act(question.no, verb: "Choose") {
                interface.close()
                question.cancel?()
            },
            .act(question.yes, verb: "Choose") {
                interface.close()
                question.run()
            },
        ]
    }

    // MARK: Going out

    /// Where, when, in what weather, and off.
    private func trip(_ kind: Interface.Trip) -> [MenuRow] {
        let outing = director.settings.outing
        let place: MenuRow
        switch kind {
        case .free:
            place = MenuRow(
                title: "Where", note: interface.start.note,
                kind: .choice(Start.all.map(\.name), index: Start.all.firstIndex(of: interface.start)) {
                    interface.start = Start.all[$0]
                })
        case .guided:
            let stops = director.world?.tour.stops ?? []
            let reached = min(director.progress.tourStop ?? 0, max(0, stops.count - 2))
            place = MenuRow(
                title: "From",
                note: interface.stop == 0
                    ? "Five kilometres along the wild south shore. Follow the lanterns, and take all the time you want."
                    : "Go on from the lantern you reached.",
                kind: .choice(stops.prefix(reached + 1).map(\.name), index: min(interface.stop, reached)) {
                    interface.stop = $0
                })
        }
        let weathers = Weather.Kind.allCases
        return [
            place,
            MenuRow(
                title: "Hour",
                kind: .hour(outing.hour, dayOfYear: outing.season.dayOfYear) {
                    director.settings.outing.hour = $0
                }),
            MenuRow(
                title: "Weather",
                kind: .choice(Weather.Kind.names, index: weathers.firstIndex(of: outing.weather)) {
                    director.settings.outing.weather = weathers[$0]
                }),
            .pick("Time of year", "", outing.season, from: Outing.Season.allCases, name: Self.named) {
                director.settings.outing.season = $0
            },
            open("More about the day", .settings(.world)),
            MenuRow(title: "Go out", kind: .go { director.goOut(kind) }, verb: "Go out"),
        ]
    }

    // MARK: The journal

    private func print(_ day: Day) -> MenuRow {
        MenuRow(
            title: day.from, kind: .action { interface.open(.day(day.id)) }, verb: "Look", key: "\(day.when)")
    }

    private func remember(_ day: Day) -> [MenuRow] {
        let isHome = interface.pages.count < 3
        return [
            .act(isHome ? "Home" : "Back to the wall", verb: "Choose") { director.back() },
            .act("Paddle there again", "The same hour and the same sky", verb: "Go out") {
                director.repeatDay(day)
            },
            .act("Throw away", apart: true, verb: "Throw away") {
                director.ask(
                    Interface.Question(
                        title: "Throw this day away?", note: "Its pictures go with it.", no: "Keep it",
                        yes: "Throw away"
                    ) { director.throwAway(day) })
            },
        ]
    }

    // MARK: Words

    /// "Evening off Iseltwald, two hours ago"
    static func told(_ rest: Progress.Rest, now: Date = Date()) -> String {
        let words = RelativeDateTimeFormatter()
        words.unitsStyle = .full
        words.dateTimeStyle = .named
        words.locale = Locale(identifier: "en_GB")
        let ago =
            now.timeIntervalSince(rest.when) < 90
            ? "just now" : words.localizedString(for: rest.when, relativeTo: now)
        return "\(Outing.part(rest.hour)) \(rest.near), \(ago)"
    }

    static func clock(_ hour: Float) -> String {
        let minutes = Int((hour * 60).rounded())
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func named<Value: RawRepresentable>(_ value: Value) -> String where Value.RawValue == String {
        value.rawValue.prefix(1).uppercased() + value.rawValue.dropFirst()
    }
}
