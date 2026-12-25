import EngineCore
import Foundation
import simd

/// What the camera shows behind a menu page. Every page has the picture that its choices change.
extension Director {
    /// The light a page is seen in, while no trip waits on the water.
    private enum Light: Equatable {
        /// A day that shows colours well, or the day the player picked.
        case studio, day, chosen(Weather)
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
        guard let scene, let page = pageInSight, page != .photo else { return }
        scene.camera.menu.aspect = interface.aspect
        if journey == nil { setScene(page, scene, dt) }
        if page == .map { scene.boathouse.lightRelief(hour: scene.weather.hour) }
        frame(page, scene, dt)
    }

    /// The boat lies where the page wants it, in the light the page wants.
    private func setScene(_ page: Interface.Page, _ scene: Scene, _ dt: Float) {
        guard !fade.busy else { return }
        if page.isIndoors {
            if stagedStart == Boathouse.start {
                stageRoom(page, scene, dt)
                stagedPage = page
            } else {
                dip { [self] in
                    if show.lesson != nil { show.turn(to: nil, .right) }
                    enterRoom(scene)
                    if let page = pageInSight { place(page, scene, atOnce: true) }
                }
            }
            return
        }
        let start = place(page) ?? stagedStart.flatMap { $0 == Boathouse.start ? nil : $0 } ?? Start.all[0]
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
        scene.boathouse.tied = false
        scene.boathouse.lamps = .zero
        scene.kayak.unmanned = false
        if stagedStart != start || show.lesson != nil { scene.begin(at: start) }
        stagedStart = start
        scene.camera.select(.menu)
        if let page = pageInSight { place(page, scene, atOnce: true) }
        chart(SIMD2(start.place.x, start.place.y), scene.lake)
    }

    private func light(_ page: Interface.Page) -> Light {
        switch page {
        case .settings(.world): .chosen(settings.outing.opening)
        case .boat: .studio
        default: .day
        }
    }

    private func weather(_ page: Interface.Page) -> Weather {
        switch light(page) {
        case .studio: Self.studio
        case .day: Self.day
        case .chosen(let weather): weather
        }
    }

    /// Where the boat lies for the row in focus. Nil leaves it where it is.
    private func place(_ page: Interface.Page) -> Start? {
        switch page {
        case .settings(.world): interface.start
        default: nil
        }
    }

    // MARK: The camera

    private func frame(_ page: Interface.Page, _ scene: Scene, _ dt: Float) {
        // The trip waits. Only the camera leaves it, and comes back.
        let away = waitingView ?? scene.camera.view
        let wanted =
            page == .settings(.view) ? previewed : journey == nil || page.turnsBoat || page == .map ? .menu : away
        if journey != nil { waitingView = wanted == away ? nil : away }
        let isFresh = scene.camera.view != wanted
        if isFresh { scene.camera.select(wanted) }
        if wanted == .menu {
            place(page, scene, atOnce: isFresh)
        } else {
            let half = tan(48 * Float.pi / 360) * interface.aspect
            let aside = page.isList ? -atan(Float(interface.layout.share) * half) : 0
            let share = settings.reading.reduceMotion || interface.isStill || isFresh ? 1 : 1 - exp(-dt * 6)
            scene.camera.aside += (aside - scene.camera.aside) * share
        }
    }

    /// Stands the camera where the page is, once the boat lies there too.
    private func place(_ page: Interface.Page, _ scene: Scene, atOnce: Bool) {
        // On the way through the dark the old picture stays as it is.
        guard journey != nil || page.isIndoors == (stagedStart == Boathouse.start) else { return }
        if journey == nil || page == .map, stand(page, scene, atOnce: atOnce) { return }
        scene.camera.menu.show(framing(page, scene), atOnce: atOnce)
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
        guard rows.indices.contains(interface.row) else { return .seated }
        switch rows[interface.row].title {
        case "Bow: width": return .bow
        case "Beside: width": return .beside
        case "Behind: width", "Distance", "Height", "Follows closely": return .chase
        case "A trip starts": return settings.cameras.view
        default: return .seated
        }
    }

    private func framing(_ page: Interface.Page, _ scene: Scene) -> MenuCamera.Framing {
        // The middle of what the page leaves free.
        let shift = page.isList && !interface.isPeeking ? Float(interface.layout.share) : 0
        let course = scene.start.heading * 180 / .pi
        func boat(_ around: Float, _ above: Float, _ distance: Float, _ aim: V3, _ fov: Float = 34)
            -> MenuCamera.Framing
        {
            // With large text or a narrow window less of the picture is left, so the camera steps back.
            let room = max(0.38, interface.aspect * (1 - shift) / 0.85)
            return MenuCamera.Framing(
                around: around, above: above, distance: distance / min(1, room), aim: aim, fov: fov, shift: shift,
                indoors: journey == nil && page.isIndoors)
        }
        func lake(_ turn: Float, up: Float, _ distance: Float, height: Float, fov: Float, shift: Float)
            -> MenuCamera.Framing
        {
            MenuCamera.Framing(
                around: course + turn, above: up, distance: distance, aim: [0, height, 0], fov: fov, shift: shift,
                onLake: true)
        }
        switch page {
        case .settings(.world): return lake(0, up: 2, 9, height: 2.4, fov: 44, shift: shift)
        case .boat: return packing(boat)
        case .keys(.strokes):
            // The table of strokes needs the lower third.
            return settings.controlMode == .advanced
                ? boat(146, 46, 6.8, [0, -1.4, 0]) : boat(146, 42, 5.3, [0, -0.3, 0])
        case .keys: return boat(162, 12, 5.6, [0, 0.4, 0])
        // The forest, the ridge and the open water, since those are what the graphics change.
        case .settings(.picture), .settings(.finer): return lake(38, up: 4, 8, height: 1.9, fov: 46, shift: shift)
        default: return lake(10, up: 3, 7, height: 1.8, fov: 42, shift: shift)
        }
    }

    /// Close to what the row in focus changes.
    private func packing(_ boat: (Float, Float, Float, V3, Float) -> MenuCamera.Framing) -> MenuCamera.Framing {
        if let piece = MenuBook(director: self).piece {
            let spot = piece.load.moment / piece.load.mass
            if piece == .deckLines { return boat(62, 24, 5.4, [0, 0.2, 0], 34) }
            if journey == nil, !outfits.worn.gear.contains(piece), let ashore = GearAshore.place(piece) {
                // Over the boat to the planks on its right side, halfway between the two places of the thing.
                let there = SIMD2(ashore.spot.x - Boathouse.slip.x, Boathouse.slip.y - ashore.spot.y)
                return boat(-84, 34, 3.1, V3((there.x + spot.x) * 0.6, 0.28, (there.y + spot.z) / 2), 34)
            }
            let side: Float = spot.x < -0.05 ? -1 : 1
            // What lies ahead of the paddler is seen over the bow, the rest over the stern.
            return boat(
                side * (spot.z < 0 ? 52 : 128), 30, piece == .fishingRod || piece == .flag ? 3.4 : 2.7,
                V3(spot.x * 0.5, spot.y * 0.8, spot.z * 0.86), 34)
        }
        let row = rows.indices.contains(interface.row) ? rows[interface.row].title : ""
        switch interface.drawer {
        case .hatches: return boat(90, 9, 8.4, [0, 0.2, 0], 34)
        case .paddle: return boat(24, 14, 3.2, [0, 0.45, -0.2], 34)
        case .clothes:
            return row == "Cap" || row == "Sunglasses"
                ? boat(26, 5, 0.95, [0, 0.79, 0], 34)
                : row == "Gloves"
                    ? boat(30, 30, 1.3, [0, 0.35, -0.1], 34)
                    : row == "Spray deck"
                        ? boat(30, 34, 2.0, [0, 0.3, 0], 34) : boat(26, 8, 1.75, [0, 0.55, 0], 34)
        case .colours:
            switch row {
            case "Hull": return boat(66, 5, 7.0, [0, 0.12, 0], 34)
            case "Bags": return boat(132, 32, 3.6, [0, 0.2, 0.5], 34)
            default: return boat(42, 34, 6.2, [0, 0, -0.3], 34)
            }
        case .sets: return boat(48, 20, 6.8, [0, 0.2, 0], 34)
        case .deck, .longer, nil: return boat(48, 24, 5.0, [0, 0.2, 0], 34)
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
    fileprivate var isDay: Bool {
        self == .settings(.world)
    }
}
