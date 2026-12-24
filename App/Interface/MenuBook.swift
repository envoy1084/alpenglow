import EngineCore
import Foundation

/// The words and choices of every menu page.
@MainActor
struct MenuBook {
    let director: Director
    private var interface: Interface { director.interface }

    func title(_ page: Interface.Page) -> String {
        switch page {
        case .main: ""
        case .places: "Paddle"
        case .tour: "Guided tour"
        case .conditions: "Day and weather"
        case .settings: "Settings"
        case .picture: "Picture"
        case .view: "View and readouts"
        case .sound: "Sound"
        case .paddling: "Paddling"
        case .comfort: "Comfort"
        case .controls: "Controls"
        case .keys(let group): group.rawValue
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
        case .conditions: conditions
        case .settings: settings
        case .picture: picture
        case .view: view
        case .sound: sound
        case .paddling: paddling
        case .comfort: comfort
        case .controls: controls
        case .keys(let group): keys(group)
        case .credits: []
        case .pause: pause
        case .photo: PhotoBook(director: director).rows
        }
    }

    private func open(_ title: String, _ page: Interface.Page, _ note: String = "", apart: Bool = false) -> MenuRow
    {
        .act(title, note, apart: apart) { interface.open(page) }
    }

    private var main: [MenuRow] {
        [
            open("Paddle", .places, "Choose a place and go where you like"),
            open("Guided tour", .tour, "Five kilometres from Iseltwald to Giessbach"),
            open("Settings", .settings, apart: true),
            open("Controls", .controls),
            open("Credits", .credits),
            .act("Quit") { director.quit() },
        ]
    }

    private var places: [MenuRow] {
        Start.all.map { start in .act(start.name, start.note) { director.begin(at: start) } }
            + [open("Day and weather", .conditions, outing, apart: true)]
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
        rows.append(open("Day and weather", .conditions, outing, apart: true))
        return rows
    }

    private var conditions: [MenuRow] {
        let outing = director.settings.outing
        func change(_ edit: (inout Outing) -> Void) {
            edit(&director.settings.outing)
            director.applyOuting()
        }
        return [
            .pick(
                "Time of day", "The sun and the moon stand where they really would in July", outing.moment,
                name: Self.named
            ) {
                value in change { $0.moment = value }
            },
            .pick("Weather", "", outing.weather, name: Self.named) { value in change { $0.weather = value } },
            .pick(
                "Let time pass", "Slow: an hour on the water is eight hours of the day",
                outing.passing, apart: true, name: Self.named
            ) { value in change { $0.passing = value } },
            .flag("Changing weather", "The weather turns by itself while time passes", outing.changing) { value in
                change { $0.changing = value }
            },
        ]
    }

    private var settings: [MenuRow] {
        [
            open("Picture", .picture, "Sharpness, frame rate, full screen"),
            open("View and readouts", .view, "Camera, units, what is shown on the water"),
            open("Sound", .sound, "Water, nature, music"),
            open("Paddling", .paddling, "How much the boat helps, looking around, rumble"),
            open("Comfort", .comfort, "Motion, text size, subtitles"),
        ]
    }

    private var pause: [MenuRow] {
        [
            .act("Back to the water") { director.resume() },
            .act("Photo mode", "Stop the moment and walk around it") { director.openPhoto() },
            open("Day and weather", .conditions, outing, apart: true),
            open("Settings", .settings),
            open("Controls", .controls),
            .act("Start again", "From where this trip began, or the last lantern", apart: true) {
                director.restart()
            },
            .act("Leave the water", "Back to the title. The tour keeps its place") { director.leave() },
        ]
    }

    private var controls: [MenuRow] {
        let mode = director.settings.controlMode
        let groups = Action.Group.allCases.filter { group in
            Action.allCases.contains { $0.group == group && ($0.mode ?? mode) == mode }
        }
        return [
            .pick(
                "Controls",
                mode == .simple
                    ? "You say where to go. The paddler picks the stroke"
                    : "You call every stroke: which side, what it does and where the blade goes",
                mode, name: Self.named
            ) { [director] in director.settings.controlMode = $0 }
        ]
            + groups.map { group in
                open(group.rawValue, .keys(group), "Change the keys", apart: group == groups[0])
            }
            + [.act("Reset all keys", apart: true) { director.bindings = Bindings() }]
    }

    private func keys(_ group: Action.Group) -> [MenuRow] {
        let mode = director.settings.controlMode
        return Action.allCases.filter { $0.group == group && ($0.mode ?? mode) == mode }.map {
            MenuRow(title: $0.title, kind: .key($0))
        }
    }

    static func named<Value: RawRepresentable>(_ value: Value) -> String where Value.RawValue == String {
        value.rawValue.prefix(1).uppercased() + value.rawValue.dropFirst()
    }

    static func percent(_ value: Float) -> String { "\(Int((value * 100).rounded()))%" }
}
