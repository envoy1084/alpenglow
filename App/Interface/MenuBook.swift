import EngineCore
import Foundation

/// The words and choices of every menu page.
@MainActor
struct MenuBook {
    let director: Director
    var interface: Interface { director.interface }

    func title(_ page: Interface.Page) -> String {
        switch page {
        case .main: ""
        case .places: "Paddle"
        case .tour: "Guided tour"
        case .settings: "Settings"
        case .page(.world): "Day and weather"
        case .page(let page): page.title
        case .boat: "Your boat"
        case .outfit(let page): page.title
        case .controls: "Controls"
        case .bindings(let device): device == .hands ? "Keys and mouse" : "Controller"
        case .keys(let group, _): group.rawValue
        case .credits: "Credits"
        case .pause: "Paused"
        case .photo: "Photo"
        }
    }

    func rows(_ page: Interface.Page) -> [MenuRow] {
        switch page {
        case .main: main
        case .places: places
        case .tour: tour
        case .settings: settings
        case .page(let page): settings(page)
        case .boat: boat
        case .outfit(let page): outfit(page)
        case .controls: controls
        case .bindings(let device): bindings(device)
        case .keys(let group, let device): keys(group, device)
        case .credits: []
        case .pause: pause
        case .photo: PhotoBook(director: director).rows
        }
    }

    func open(_ title: String, _ page: Interface.Page, _ note: String = "", apart: Bool = false) -> MenuRow {
        .act(title, note, apart: apart) { interface.open(page) }
    }

    private var main: [MenuRow] {
        [
            open("Paddle", .places, "Choose a place and go where you like"),
            open("Guided tour", .tour, "Five kilometres from Iseltwald to Giessbach"),
            open("Your boat", .boat, "Gear, colours, paddle, clothes and load", apart: true),
            open("Settings", .settings),
            open("Controls", .controls),
            open("Credits", .credits),
            .act("Quit") { director.quit() },
        ]
    }

    private var places: [MenuRow] {
        Start.all.map { start in .act(start.name, start.note) { director.begin(at: start) } }
            + [open("Day and weather", .page(.world), outing, apart: true)]
    }

    private var outing: String {
        let outing = director.settings.outing
        return "\(Self.named(outing.moment)), \(Self.named(outing.weather).lowercased())"
    }

    private var tour: [MenuRow] {
        guard let stops = director.world?.tour.stops else { return [] }
        let reached = min(director.progress.tourStop ?? 0, stops.count - 1)
        var rows: [MenuRow] = []
        if reached > 0, reached < stops.count - 1 {
            rows.append(
                .act("Continue from \(stops[reached].name)", "The next lantern is lit") {
                    director.beginTour(from: reached)
                })
        }
        rows.append(
            .act(
                "Begin at \(stops[0].name)",
                "Follow the lanterns along the wild south shore. Take all the time you want"
            ) {
                director.beginTour(from: 0)
            })
        for index in stops.indices where index > 0 && index < stops.count - 1 && index < reached {
            rows.append(
                .act(stops[index].name, "You have been here. Start from this lantern", apart: index == 1) {
                    director.beginTour(from: index)
                })
        }
        rows.append(open("Day and weather", .page(.world), outing, apart: true))
        return rows
    }

    private var pause: [MenuRow] {
        [
            .act("Back to the water") { director.resume() },
            .act("Photo mode", "Stop the moment and walk around it") { director.openPhoto() },
            open("Day and weather", .page(.world), outing, apart: true),
            open("Your boat", .boat, "Gear, colours, paddle, clothes and load"),
            open("Settings", .settings),
            open("Controls", .controls),
            .act("Start again", "From where this trip began, or the last lantern", apart: true) {
                director.restart()
            },
            .act("Leave the water", "Back to the title. The tour keeps its place") { director.leave() },
        ]
    }

    static func named<Value: RawRepresentable>(_ value: Value) -> String where Value.RawValue == String {
        value.rawValue.prefix(1).uppercased() + value.rawValue.dropFirst()
    }
}
