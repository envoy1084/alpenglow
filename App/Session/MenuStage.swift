import EngineCore
import Foundation
import simd

/// What the camera shows behind a menu page. Every page has the picture that its choices change.
extension Director {
    /// The light a page is seen in, while no trip waits on the water.
    private enum Light: Equatable {
        /// The hour of the opening, a day that shows colours well, or the day the player picked.
        case dawn, studio, day, chosen(Weather)
    }

    /// The sun stands behind the eye that looks at the boat from its right side. Little wind keeps the boat still.
    private static let studio = calm(9.6)
    /// The sun stands behind the eye that looks over the boat to the mountains.
    private static let day = calm(17.6)

    private static func calm(_ hour: Float) -> Weather {
        var weather = Weather(.fair, hour: hour)
        weather.windSpeed = 1.0
        return weather
    }

    /// Runs in every frame of a menu.
    func stageMenu(_ dt: Float) {
        guard let scene, let page = interface.page, page != .photo else { return }
        scene.camera.menu.aspect = interface.aspect
        if journey == nil { setScene(page, scene, dt) }
        frame(page, scene, dt)
    }

    /// The boat lies where the page wants it, in the light the page wants.
    private func setScene(_ page: Interface.Page, _ scene: Scene, _ dt: Float) {
        guard !fade.busy else { return }
        let start = place(page) ?? stagedStart ?? Start.all[0]
        let weather = weather(page)
        let isFar = simd_distance(SIMD2(scene.kayak.position.x, scene.kayak.position.z), start.place) > 90
        if stagedStart != start || isFar {
            // The list may still be running past this place.
            stageWait += dt
            guard stageWait > 0.28 || stagedStart == nil || isFar else { return }
            stageWait = 0
            dip { [self] in set(start, weather, scene) }
        } else if scene.weather != weather {
            // A step of the hour shows at once, another day comes through the dark.
            if case .chosen = light(page), stagedPage?.isDay == true {
                scene.weather = weather
            } else {
                dip { [self] in set(start, weather, scene) }
            }
        }
        stagedPage = page
        if show.lesson == nil { scene.kayak.hold(at: start.place, heading: start.heading, dt) }
    }

    private func set(_ start: Start, _ weather: Weather, _ scene: Scene) {
        scene.days.pace = 0
        scene.weather = weather
        if stagedStart != start || show.lesson != nil { scene.begin(at: start) }
        stagedStart = start
        interface.start = Start.all.first { $0 == start } ?? interface.start
        scene.camera.select(.menu)
        if let page = interface.page { scene.camera.menu.show(framing(page, scene), atOnce: true) }
        chart(SIMD2(start.place.x, start.place.y), scene.lake)
    }

    private func light(_ page: Interface.Page) -> Light {
        switch page {
        case .places, .tour, .settings(.world): .chosen(settings.outing.opening)
        case .main, .journal, .credits: .dawn
        case .boat: .studio
        default: .day
        }
    }

    private func weather(_ page: Interface.Page) -> Weather {
        switch light(page) {
        case .dawn: OpeningCamera.weather
        case .studio: Self.studio
        case .day: Self.day
        case .chosen(let weather): weather
        }
    }

    /// Where the boat lies for the row in focus. Nil leaves it where it is.
    private func place(_ page: Interface.Page) -> Start? {
        switch page {
        case .main: OpeningCamera.start
        case .places:
            Start.all.indices.contains(interface.row) ? Start.all[interface.row] : interface.start
        case .tour:
            world.flatMap { world in
                world.tour.stops.indices.contains(interface.row) ? world.tour.stops[interface.row].start : nil
            }
        default: nil
        }
    }

    // MARK: The camera

    private func frame(_ page: Interface.Page, _ scene: Scene, _ dt: Float) {
        // The trip waits. Only the camera leaves it, and comes back.
        let away = waitingView ?? scene.camera.view
        let wanted = page == .settings(.camera) ? previewed : journey == nil || page.showsBoat ? .menu : away
        if journey != nil { waitingView = wanted == away ? nil : away }
        let isFresh = scene.camera.view != wanted
        if isFresh { scene.camera.select(wanted) }
        if wanted == .menu {
            scene.camera.menu.show(framing(page, scene), atOnce: isFresh)
        } else {
            let half = tan(48 * Float.pi / 360) * interface.aspect
            let aside = page.isPanel ? atan(Float(interface.layout.share) * half) : 0
            let share = settings.reading.reduceMotion || interface.isStill || isFresh ? 1 : 1 - exp(-dt * 6)
            scene.camera.aside += (aside - scene.camera.aside) * share
        }
    }

    /// Puts the camera back where the trip had it.
    func leaveMenu(_ scene: Scene) {
        scene.camera.aside = 0
        if let waitingView { scene.camera.select(waitingView) }
        waitingView = nil
    }

    /// The camera that the row in focus changes.
    private var previewed: CameraRig.View {
        let rows = SettingRow.camera
        guard rows.indices.contains(interface.row) else { return .chase }
        switch rows[interface.row].title {
        case "Start in": return settings.cameras.view
        case "Width from the seat", "Level horizon": return .seated
        case "Width on the bow": return .bow
        case "Width from beside": return .beside
        default: return .chase
        }
    }

    private func framing(_ page: Interface.Page, _ scene: Scene) -> MenuCamera.Framing {
        // The middle of what the page leaves free.
        let shift = -Float(interface.layout.share)
        let course = scene.start.heading * 180 / .pi
        func boat(_ around: Float, _ above: Float, _ distance: Float, _ aim: V3 = [0, 0.2, 0], fov: Float = 34)
            -> MenuCamera.Framing
        {
            // With large text or a narrow window less of the picture is left, so the camera steps back.
            let room = max(0.38, interface.aspect * (1 + shift) / 0.85)
            // The figures stand under the boat.
            let aim = page.hasFigures ? aim - V3(0, 0.075 * distance, 0) : aim
            return MenuCamera.Framing(
                around: around, above: above, distance: distance / min(1, room), aim: aim, fov: fov, shift: shift)
        }
        func lake(_ turn: Float, up: Float, _ distance: Float, height: Float, fov: Float, shift: Float)
            -> MenuCamera.Framing
        {
            MenuCamera.Framing(
                around: course + turn, above: up, distance: distance, aim: [0, height, 0], fov: fov, shift: shift,
                onLake: true)
        }
        switch page {
        case .main: return lake(-6, up: 7, 8.5, height: 1.5, fov: 46, shift: 0.05)
        case .places, .tour, .settings(.world): return lake(0, up: 2, 9, height: 2.4, fov: 44, shift: shift)
        case .boat(.gear):
            guard let piece = MenuBook(director: self).piece else { return boat(40, 30, 2.6, [0, 0.3, 0.1]) }
            let spot = piece.load.moment / piece.load.mass
            if piece == .deckLines { return boat(62, 24, 5.4) }
            let side: Float = spot.x < -0.05 ? -1 : 1
            // What lies ahead of the paddler is seen over the bow, the rest over the stern.
            return boat(
                side * (spot.z < 0 ? 52 : 128), 30, piece == .fishingRod || piece == .flag ? 3.4 : 2.7,
                V3(spot.x * 0.5, spot.y * 0.8, spot.z * 0.86))
        case .boat(.colours):
            switch interface.row {
            case 1: return boat(66, 5, 7.0, [0, 0.12, 0])
            case 4: return boat(132, 32, 3.6, [0, 0.2, 0.5])
            default: return boat(42, 34, 6.2, [0, 0, -0.3])
            }
        case .boat(.paddle): return boat(24, 14, 3.2, [0, 0.45, -0.2])
        case .boat(.clothes):
            return interface.row == 2 ? boat(26, 5, 0.95, [0, 0.79, 0]) : boat(26, 8, 1.75, [0, 0.55, 0])
        case .boat(.load): return boat(90, 9, 9.4)
        case .boat(.outfits): return boat(48, 20, 6.8)
        case .controls(.strokes):
            // The table of strokes needs the lower third.
            return settings.controlMode == .advanced
                ? boat(146, 46, 6.8, [0, -1.4, 0]) : boat(146, 42, 5.3, [0, -0.3, 0])
        case .controls: return boat(162, 12, 5.6, [0, 0.4, 0])
        // The forest, the ridge and the open water, since those are what the graphics change.
        case .settings(.graphics): return lake(38, up: 4, 8, height: 1.9, fov: 46, shift: shift)
        default: return lake(10, up: 3, 7, height: 1.8, fov: 42, shift: shift)
        }
    }

    // MARK: The stroke school

    /// Between trips the paddler shows the stroke in focus.
    func demonstrate(_ dt: Float, _ scene: Scene) -> Controls {
        guard journey == nil else { return Controls() }
        let lesson = MenuBook(director: self).lesson
        if lesson == nil, show.lesson != nil, let start = stagedStart, !fade.busy {
            // Back to where the boat lay before it showed off.
            dip { [self] in
                show.turn(to: nil, .right)
                scene.begin(at: start)
                scene.camera.select(.menu)
            }
        }
        if lesson != nil || !fade.busy { show.turn(to: lesson, interface.side) }
        return lesson == nil ? Controls() : show.update(dt, scene.kayak)
    }
}

extension Interface.Page {
    /// The player sets the sky on it.
    fileprivate var isDay: Bool { self == .places || self == .settings(.world) }

    /// Figures of the outfit stand under the picture.
    var hasFigures: Bool {
        switch self {
        case .boat(.gear), .boat(.paddle), .boat(.load), .boat(.outfits): true
        default: false
        }
    }

    fileprivate var showsBoat: Bool {
        if case .boat = self { return true }
        return false
    }
}
