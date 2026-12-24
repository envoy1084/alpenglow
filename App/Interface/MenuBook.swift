import EngineCore
import Foundation

/// The words and choices of every menu page.
@MainActor
struct MenuBook {
    let director: Director
    var interface: Interface { director.interface }

    /// The heading over the page. Its tabs share it.
    func title(_ page: Interface.Page) -> String {
        switch page {
        case .main: ""
        case .places: "Paddle"
        case .tour: "Guided tour"
        case .journal: "Journal"
        case .settings(.world): "Day and weather"
        case .settings: "Settings"
        case .boat: "Your boat"
        case .controls: "Controls"
        case .find: "Find a setting"
        case .credits: "Credits"
        case .pause: "Paused"
        case .photo: "Photo"
        }
    }

    func tab(_ page: Interface.Page) -> String {
        switch page {
        case .settings(let page): page.title
        case .boat(let page): page.title
        case .controls(let page): page.title
        default: title(page)
        }
    }

    func rows(_ page: Interface.Page) -> [MenuRow] {
        switch page {
        case .main: main
        case .places: places
        case .tour: tour
        case .settings(.world): world
        case .settings(let page): settings(page)
        case .boat(let page): outfit(page)
        case .controls(let page): controls(page)
        case .find: found
        case .journal, .credits: []
        case .pause: pause
        case .photo: PhotoBook(director: director).rows
        }
    }

    func open(_ title: String, _ page: Interface.Page, _ note: String = "", apart: Bool = false) -> MenuRow {
        .act(title, note, apart: apart) { interface.open(page) }
    }

    private var main: [MenuRow] {
        [
            open("Paddle", .places, "Choose a place, an hour and the weather"),
            open("Guided tour", .tour, "Five kilometres along the wild south shore, from Iseltwald to Giessbach"),
            open("Your boat", .boat(.gear), "Gear, colours, paddle, clothes and load"),
            open("Journal", .journal, "Where you have been on the lake"),
            open("Controls", .controls(.strokes), "All strokes, shown by the paddler, and every key"),
            open("Settings", .settings(.display), "Picture, sound, cameras, help and reading"),
            open("Credits", .credits),
            .act("Quit") { director.quit() },
        ]
    }

    // MARK: Going out

    private var places: [MenuRow] {
        Start.all.map { start in
            MenuRow(
                title: start.name, note: start.note, kind: .place { director.begin(at: start) },
                isChosen: interface.start == start)
        } + day + [
            MenuRow(
                title: "Go out on the water",
                note:
                    "\(interface.start.name), \(Self.clock(director.settings.outing.hour)), \(Self.named(director.settings.outing.weather).lowercased())",
                kind: .go { director.begin(at: interface.start) }, apart: true)
        ]
    }

    /// The day of a trip. What can be drawn is drawn, the rest are the rows of the settings.
    private var day: [MenuRow] {
        SettingRow.world.compactMap { row in
            var line = menuRow(row)
            let outing = director.settings.outing
            switch row.title {
            case "Hour":
                line = MenuRow(
                    title: Self.clock(outing.hour), note: row.note,
                    kind: .hour(outing.hour, dayOfYear: outing.season.dayOfYear) {
                        director.settings.outing.hour = $0
                    }, heading: "Day", reset: line.reset)
            case "Weather":
                let all = Weather.Kind.allCases
                line = MenuRow(
                    title: "Weather", note: "Wind, waves, cloud and light all follow from it",
                    kind: .icons(
                        all.map { MenuRow.Icon(symbol: $0.symbol, title: Self.named($0)) },
                        index: all.firstIndex(of: outing.weather) ?? 0
                    ) { director.settings.outing.weather = all[$0] }, heading: "Weather", reset: line.reset)
            default: break
            }
            return line
        }
    }

    private var world: [MenuRow] { day + [usual(.world)] }

    private var tour: [MenuRow] {
        guard let stops = director.world?.tour.stops else { return [] }
        let reached = min(director.progress.tourStop ?? 0, stops.count - 1)
        return stops.indices.dropLast().map { index in
            let isOpen = index <= reached
            return MenuRow(
                title: stops[index].name,
                note: index == 0
                    ? "Follow the lanterns along the south shore. Take all the time you want"
                    : isOpen ? "You have been here. Start from this lantern" : "Not reached yet",
                kind: .place { if isOpen { director.beginTour(from: index) } },
                isChosen: index == reached && index > 0, isIdle: !isOpen)
        } + [open("Day and weather", .settings(.world), outing, apart: true)]
    }

    private var outing: String {
        let outing = director.settings.outing
        return "\(Self.clock(outing.hour)), \(Self.named(outing.weather).lowercased())"
    }

    private var pause: [MenuRow] {
        [
            .act("Back to the water") { director.resume() },
            .act("Photo mode", "Stop the moment and walk around it") { director.openPhoto() },
            open("Day and weather", .settings(.world), outing, apart: true),
            open("Your boat", .boat(.gear), "Gear, colours, paddle, clothes and load"),
            open("Journal", .journal, "Where you have been on the lake"),
            open("Controls", .controls(.strokes), "All strokes and every key"),
            open("Settings", .settings(.display), "Picture, sound, cameras, help and reading"),
            .act("Start again", "From where this trip began, or the last lantern", apart: true) {
                director.restart()
            },
            .act("Leave the water", "Back to the main menu. The tour keeps its place") { director.leave() },
        ]
    }

    static func clock(_ hour: Float) -> String {
        let minutes = Int((hour * 60).rounded())
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func named<Value: RawRepresentable>(_ value: Value) -> String where Value.RawValue == String {
        value.rawValue.prefix(1).uppercased() + value.rawValue.dropFirst()
    }
}

extension Weather.Kind {
    var symbol: String {
        switch self {
        case .clear: "sun.max"
        case .fair: "cloud.sun"
        case .breezy: "wind"
        case .mist: "cloud.fog"
        case .overcast: "cloud"
        case .rain: "cloud.rain"
        }
    }
}
