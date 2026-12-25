import EngineCore
import Foundation
import simd

/// The boathouse behind the menu. Each page is a place in the room, each word on the first page has its lamp, and a
/// trip begins with the boat gliding out through the doors.
struct RoomStage {
    /// The hour and sky outside the doors. They come from the last trip, or from the day being planned.
    var weather: Weather
    var lamps = V4.zero
    /// Who has come home draws the doors half shut behind the boat.
    var isHome = false
    private static let halfShut: Float = 0.42
    /// Seconds since the page of a trip was opened, so that the light changes when nobody looks at the doors.
    private var planning: Float = 0

    /// An evening in July, for those who come for the first time.
    static let evening: Weather = {
        var weather = Weather(.clear, hour: 21.15)
        (weather.clouds, weather.cirrus, weather.mist) = (0.5, 0.6, 0.04)
        weather.windSpeed = 1.6
        return weather
    }()

    init(_ rest: Progress.Rest?) {
        guard let rest else {
            weather = Self.evening
            return
        }
        weather = Weather(rest.weather, hour: rest.hour)
        weather.dayOfYear = rest.season.dayOfYear
    }

    mutating func plan(_ dt: Float, _ day: Weather, open: Bool) {
        planning = open ? planning + dt : 0
        if planning > MenuCamera.glide * 0.8 { weather = day }
    }

    mutating func light(
        _ dt: Float, _ house: Boathouse, _ wanted: V4, atOnce: Bool, isLeaving: Bool = false
    ) {
        let shut = isHome && !isLeaving
        lamps += (wanted - lamps) * (atOnce ? 1 : 1 - exp(-dt * 5))
        house.lamps = lamps
        house.doors +=
            ((shut ? Self.halfShut : 1) - house.doors) * (atOnce ? 1 : 1 - exp(-dt * (shut ? 0.6 : 1.5)))
    }
}

/// The boat leaves its house. It ends on the lake outside, or in a glare that clears on another shore.
struct Departure {
    /// Seconds. The eye sits down in the boat, and paddles off.
    static let sitting = MenuCamera.glide
    private static let longest: Float = 7
    var time: Float = 0
    var isAboard = false
    /// The trip goes on from the doors without a cut.
    let isHere: Bool
    /// The sky of the trip. It is there when the paddler looks up from the spray deck.
    let weather: Weather
    /// Runs once the doors lie behind.
    let arrive: () -> Void

    /// What the paddler does until then: a few easy strokes, straight through the middle of the doors.
    static func helm(_ kayak: Kayak) -> Controls {
        let place = Boathouse.local(kayak.position)
        let course = Boathouse.heading - atan2(place.x, 3)
        let off = angleDelta(course - atan2(kayak.forward.x, -kayak.forward.z))
        return Controls(drive: 0.7, turn: min(1, max(-1, off * 4)))
    }

    func isOut(_ kayak: Kayak) -> Bool { time > Self.longest || Boathouse.local(kayak.position).y > 2.5 }
}

extension Interface.Page {
    /// Shown in the boathouse. The others need the lake: what they change is seen there.
    var isIndoors: Bool {
        switch self {
        case .main, .trip, .map, .day, .boat, .journal, .credits, .question, .find, .keys(.hands), .keys(.pad):
            true
        case .settings(let page): ![.picture, .finer, .view, .world].contains(page)
        case .keys(.strokes), .pause, .photo: false
        }
    }

    /// Where one stands in the room. Nil walks round the boat.
    fileprivate var stand: Boathouse.View? {
        switch self {
        case .trip, .day: .table
        case .map: .map
        case .journal: .wall
        case .credits: .doors
        case .boat: nil
        case .settings, .keys, .find: .set
        default: .main
        }
    }
}

extension Director {
    /// The page behind a question is still what one sees.
    var pageInSight: Interface.Page? { interface.pages.last { $0 != .question } }

    /// Runs in every frame of a menu that is shown in the room.
    func stageRoom(_ page: Interface.Page, _ scene: Scene, _ dt: Float) {
        let atOnce = interface.isStill || settings.reading.reduceMotion
        var isPlanning = false
        if case .trip = page { isPlanning = true }
        room.plan(dt, settings.outing.opening, open: isPlanning)
        if scene.weather != room.weather { scene.weather = room.weather }
        room.light(dt, scene.boathouse, lamps(page), atOnce: atOnce)
        scene.boathouse.gather(isPlanning ? settings.outing.opening : nil, dt, atOnce: atOnce)
        if isPlanning {
            scene.boathouse.lightRelief(hour: settings.outing.hour)
        } else if case .day(let id) = page, let day = day(id) {
            scene.boathouse.lightRelief(hour: day.ended)
        } else if scene.camera.menu.isThere {
            scene.boathouse.sunLamp = nil
        }
        hangPrints(page)
        // The paddler only comes along to try things on.
        scene.kayak.unmanned = !(page == .boat && [.clothes, .paddle].contains(interface.drawer))
    }

    /// The lamp stands over what is chosen.
    private func lamps(_ page: Interface.Page) -> V4 {
        switch page {
        case .main:
            let title = rows.indices.contains(interface.row) ? rows[interface.row].title : ""
            switch title {
            case "Choose a trip", "Learn to paddle": return [1, 0, 0, 0]
            case "Your boat": return [0.12, 1, 0, 0]
            case "Journal": return [0.12, 0, 1, 0]
            case "Settings": return [0.12, 0, 0, 1]
            default: return [0.3, 0, 0, 0]
            }
        // Bright enough to see every strap.
        case .boat: return [0.4, 4, 0, 0.6]
        case .journal: return [0, 0, 2.4, 0]
        case .credits, .trip, .map, .day: return .zero
        default: return [0.3, 0.2, 0, 1]
        }
    }

    /// The camera for a page in the room.
    func stand(_ page: Interface.Page, _ scene: Scene, atOnce: Bool) -> Bool {
        guard page.isIndoors, let view = page.stand else { return false }
        scene.camera.menu.stand(at: view.camera, atOnce: atOnce)
        return true
    }

    // MARK: The map

    /// The trip waits while one looks at the lake on the table.
    func openMap() {
        guard interface.stage == .playing || interface.stage == .paused, !fade.busy else { return }
        dip { [self] in
            if interface.stage == .playing { halt(on: .map) } else { interface.open(.map) }
        }
    }

    /// Back to the water, or to the page the map was opened from.
    func closeMap() {
        guard interface.page == .map, !fade.busy else { return }
        dip { [self] in
            scene?.boathouse.sunLamp = nil
            if interface.pages.count > 1 { interface.close() } else { paddleOn() }
        }
    }

    // MARK: Going out

    /// From the menu one sits down in the boat and paddles out of the doors. `arrive` puts the trip in place.
    func depart(isHere: Bool, in weather: Weather, _ arrive: @escaping () -> Void) {
        guard let scene, interface.stage == .menu, pageInSight?.isIndoors == true,
            !settings.reading.reduceMotion, !interface.isStill, !fade.busy
        else {
            interface.show(nil)
            return fadeOut(arrive)
        }
        interface.show(nil)
        interface.stage = .leaving
        scene.camera.menu.stand(at: Boathouse.View.seat.camera)
        departure = Departure(isHere: isHere, weather: weather, arrive: arrive)
    }

    /// A press while the boat leaves its house goes straight to the trip.
    func hurry() {
        guard let departure, !fade.busy else { return }
        glare(departure.arrive)
    }

    func leaveRoom(_ dt: Float, _ scene: Scene) -> Controls {
        guard departure != nil else { return Controls() }
        departure!.time += dt
        room.light(dt, scene.boathouse, .zero, atOnce: false, isLeaving: true)
        scene.boathouse.sunLamp = nil
        guard departure!.isAboard else {
            // The hands come to the paddle behind a blink.
            if departure!.time > Departure.sitting - Fade.blink, !fade.busy {
                dip { [self] in
                    departure?.isAboard = true
                    if let sky = departure?.weather { scene.weather = sky }
                    scene.boathouse.tied = false
                    scene.kayak.unmanned = false
                    scene.camera.select(.seated)
                }
            }
            return Controls()
        }
        let controls = Departure.helm(scene.kayak)
        if departure!.isOut(scene.kayak), !fade.busy {
            if departure!.isHere { departure!.arrive() } else { glare(departure!.arrive) }
        }
        return controls
    }
}
