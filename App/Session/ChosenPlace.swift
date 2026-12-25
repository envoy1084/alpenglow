import EngineCore
import simd

/// A place picked on the carved lake to paddle to, and the calm lane that shows the way there for a while.
struct ChosenPlace {
    let name: String
    let spot: SIMD2<Float>
    /// Over open water, from where the boat was when it was looked for.
    fileprivate(set) var way: [SIMD2<Float>] = []
    /// Seconds the lane can still be seen.
    fileprivate var shown: Float = 0
}

/// How long the key for the map is down.
struct MapHold {
    fileprivate(set) var held: Float = 0
    fileprivate(set) var hasShown = false
}

/// The way to a place of one's own choice. A tap on the key opens the map. Held down, it shows the way on the water.
extension Director {
    /// Seconds the lane stays.
    private static let shown: Float = 6
    private static let fading: Float = 1.2

    /// The places on the table that a boat can go to.
    var goals: [Interface.Mark] {
        interface.marks.filter { !$0.isPeak && Boathouse.isOnTable(SIMD2($0.place.x, $0.place.z)) }
    }

    func pick(_ index: Int) {
        sound?.touch(.move)
        choosePlace(index)
    }

    func choosePlace(_ index: Int) {
        let mark = goals[index]
        ride.goal =
            ride.goal?.name == mark.name
            ? nil : ChosenPlace(name: mark.name, spot: SIMD2(mark.place.x, mark.place.z))
        findWay()
        interface.goal = ride.goal
    }

    private func findWay() {
        guard let scene, let goal = ride.goal else { return }
        let half = scene.lake.basin.width / 2
        let here = SIMD2(scene.kayak.position.x, scene.kayak.position.z)
        ride.goal?.way = WaterWay(scene.lake, from: -SIMD2(half, half), to: SIMD2(half, half))
            .points(from: here, to: goal.spot)
    }

    func pressMap() { mapHold = MapHold() }

    func holdMap(_ dt: Float, isDown: Bool, _ scene: Scene) {
        if var press = mapHold {
            press.held += dt
            mapHold = press
            if !isDown {
                mapHold = nil
                if !press.hasShown { openMap() }
            } else if press.held > Self.hold, !press.hasShown {
                mapHold?.hasShown = true
                showWay()
            }
        }
        guard journey?.guide?.isFree ?? true else { return }
        layLane(dt, scene)
    }

    private func showWay() {
        guard journey?.guide?.isFree ?? true else { return }
        guard ride.goal != nil else { return say("Pick a place on the map first.") }
        findWay()
        ride.goal?.shown = Self.shown
    }

    private func layLane(_ dt: Float, _ scene: Scene) {
        scene.lane = nil
        guard let goal = ride.goal, goal.shown > 0, goal.way.count > 1 else { return }
        ride.goal?.shown = goal.shown - dt
        let kayak = scene.kayak
        let way = TripWay(goal.way)
        let here = SIMD2(kayak.position.x, kayak.position.z)
        var lane = CalmLane(
            way, from: here, heading: atan2(kayak.forward.x, -kayak.forward.z), along: way.locate(here).along,
            to: way.total)
        lane.strength = min(1, min(goal.shown, Self.shown - goal.shown + dt) / Self.fading)
        scene.lane = lane
    }
}
