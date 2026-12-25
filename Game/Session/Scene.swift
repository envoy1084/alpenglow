import EngineCore
import Foundation
import simd

/// Everything in the world that moves, and the light it moves in.
final class Scene {
    let lake: LakeSurvey
    let kayak: Kayak
    let moorings: Moorings
    var boathouse: Boathouse { moorings.boathouse }
    let around: FreeSpace
    var steamer = Steamer()
    let wildlife: Fauna
    private(set) var body: Body
    let crowd: Crowd
    /// Who paddles ahead in a guided day.
    private(set) var lead: Lead?
    private let leadBones: Skeleton
    var controls = Controls()
    var camera = CameraRig()
    var days = DayCycle()
    var weather = Weather() {
        didSet {
            weather.windShare = lakeRules.wind
            if weather.windSpeed != oldValue.windSpeed || weather.windFrom != oldValue.windFrom {
                swell.follow(wind: weather.windSpeed, direction: weather.windDirection, atOnce: time == 0)
            }
        }
    }
    /// How much of wind, waves and life the player lets out on the lake.
    var lakeRules = LakeRules() {
        didSet {
            guard lakeRules != oldValue else { return }
            swell.current = LakeRules.outflow * lakeRules.current
            swell.share = lakeRules.waves
            weather.windShare = lakeRules.wind
            swell.follow(wind: weather.windSpeed, direction: weather.windDirection, atOnce: true)
        }
    }
    let farShore: FarShoreLife
    /// Set to hold the lamp ashore at one rate.
    var calledWarning: StormWarning?
    var warning: StormWarning { calledWarning ?? StormWarning(wind: weather.windSpeed) }
    private(set) var swell: Swell
    private(set) var time: Float = 0
    var lens = LensSettings()
    var grade = Grade()
    /// The film camera may let the distance go soft.
    var filmBlur = true
    /// The lanterns afloat, and the lane that leads to the next of them.
    var beacons: [Beacon] = []
    var lane: CalmLane?
    /// A fresh wind on its way over the lake. One sees it on the water before one feels it.
    var squall: Squall?
    /// What happens near the player, and when.
    var staging = Staging()
    /// Stops the boat and the water while the cameras keep working.
    var frozen = false
    private(set) var start = Start.all[0]
    /// How far the gusts have drifted.
    private(set) var airPath = SIMD2<Float>.zero
    /// How much the streams bring down after rain. It rises in minutes and settles in a quarter of an hour.
    private(set) var runoff: Float = 0
    /// Set to hold the view still for a capture.
    var fixedEye: Eye?
    private(set) var eye = Eye(position: [0, 1, 0], forward: [0, 0, -1])
    private var clock = FixedStep(hertz: 240)
    private var ticks = 0

    /// `around` hands on what an earlier scene found out about the same place.
    init(_ lake: LakeSurvey, assets: URL, around space: FreeSpace? = nil) throws {
        self.lake = lake
        farShore = try FarShoreLife(assets: assets, lake: lake)
        moorings = try Moorings(assets)
        around = try space ?? FreeSpace(lake, assets: assets)
        crowd = try Crowd(assets: assets, lake: lake, moorings: moorings)
        kayak = Kayak(
            try HullShape(assets.appendingPathComponent("Models/Kayak.hull")), at: Start.all[0].place,
            heading: Start.all[0].heading)
        body = Body(try Skeleton(assets.appendingPathComponent("Models/Paddler.person")))
        leadBones = try Skeleton(assets.appendingPathComponent("Models/Lena.person"))
        swell = Swell(wind: weather.windSpeed, direction: weather.windDirection)
        wildlife = try Fauna(lake, Forest(assets: assets), assets: assets)
        eye = look(0)
    }

    var subject: CameraSubject {
        CameraSubject(
            kayak: kayak, swell: swell, lake: lake, around: around, steamer: steamer,
            wind: weather.windDirection * weather.windSpeed, time: time, eyes: body.eyes)
    }

    /// The film camera sets its own lens. Everywhere else the player's settings hold.
    var optics: LensSettings {
        guard var set = eye.lens else { return lens }
        set.veil = lens.veil
        if !filmBlur { set.aperture = nil }
        return set
    }

    private func look(_ dt: Float) -> Eye {
        if let fixedEye { return fixedEye }
        around.update(moorings, steamer, near: kayak.position)
        return camera.update(dt, subject)
    }

    func restart() {
        kayak.reset(at: start.place, heading: start.heading, current: swell.current)
        camera.cut()
    }

    /// The boat is under way already, and starts again from there another time.
    func adopt(_ start: Start) { self.start = start }

    func begin(at start: Start) {
        self.start = start
        restart()
    }

    /// Puts the guide's boat on the water, or moves it when it is there.
    func meet(at place: SIMD2<Float>, heading: Float) {
        if let lead, distance(lead.spot, place) < 8 { return }
        if lead == nil { lead = Lead(kayak.shape, leadBones, at: place, heading: heading) }
        lead?.move(to: place, heading: heading)
    }

    func part() { lead = nil }

    /// Puts boats, light and weather where the next shot of a reel wants them.
    private func stageReel(_ dt: Float) {
        let begins = camera.advanceReel(dt)
        guard let reel = camera.reel else { return }
        let shot = reel.shot
        if begins {
            if let boat = shot.boat {
                let speed: Float = shot.isPaddling ? 1.3 : 0
                kayak.reset(at: boat.place, heading: boat.heading, current: swell.current, speed: speed)
                let there = kayak.point([shot.lead.y, 0, -shot.lead.x])
                lead?.move(to: [there.x, there.z], heading: boat.heading + 0.05, speed: speed)
                let far = kayak.point([shot.lead.y, 0, -400])
                lead?.post = [far.x, far.z]
            }
            if let sky = shot.sky {
                let day = weather.dayOfYear
                weather = Weather(sky, hour: weather.hour)
                weather.dayOfYear = day
                weather.windSpeed = shot.wind
            }
        }
        if let hour = reel.hour { weather.hour = weather.hour(like: hour) }
        controls = Controls(drive: shot.isPaddling ? 0.7 : 0, skeg: 1)
    }

    /// Hulls that sail on their own.
    private var hulls: [Obstacle] {
        let first = moorings.bodies.count
        return crowd.obstacles(first: first) + (lead?.obstacles(body: first + crowd.boats.count) ?? [])
    }

    /// What the player's kayak did to them comes back to them.
    private func handOutShoves() {
        for shove in moorings.takeShoves() {
            if shove.boat < crowd.boats.count {
                crowd.shove(shove.boat, shove.impulse, at: shove.place)
            } else {
                lead?.kayak.shove(shove.impulse, at: shove.place)
            }
        }
    }

    /// Waves the wake grid holds around the hull, read after a frame was drawn.
    func hear(_ reading: Echo.Reading, over dt: Float) { swell.echo.hear(reading, over: dt) }

    func update(_ dt: Float) {
        if !frozen {
            if camera.view == .title {
                controls = camera.opening.helm(kayak)
                (weather.hour, weather.mist) = (weather.hour(like: camera.opening.hour), camera.opening.mist)
            }
            if camera.view == .reel { stageReel(dt) }
            for _ in 0..<clock.advance(dt) {
                swell.advance(clock.seconds)
                ticks += 1
                steamer.watch(for: [kayak.position.x, kayak.position.z])
                steamer.advance(to: Float(ticks) * clock.seconds)
                swell.wash = steamer.wash
                moorings.update(
                    clock.seconds, swell: swell, weather: weather, steamer: steamer, others: hulls,
                    kayak: kayak.position)
                kayak.update(clock.seconds, controls, scene: self)
                handOutShoves()
                lead?.paddle(clock.seconds, scene: self)
                crowd.sail(clock.seconds, scene: self)
            }
            if boathouse.tied {
                let p = Boathouse.berth
                kayak.hold(at: [p.x, p.z], heading: Boathouse.bearing, dt)
            }
            time += dt
            wildlife.update(dt, scene: self)
            airPath += weather.windDirection * weather.windSpeed * 0.6 * dt
            days.advance(dt, &weather)
            runoff += (weather.rain - runoff) * (1 - exp(-dt / (weather.rain > runoff ? 240 : 900)))
            farShore.update(dt, weather)
            body.update(dt, kayak, weather)
            lead?.update(dt, scene: self)
            crowd.update(dt, scene: self)
            stageEvents(dt)
        }
        camera.lure = staging.director.lure
        eye = look(dt)
    }
}
