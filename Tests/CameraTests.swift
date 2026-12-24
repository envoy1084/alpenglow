import EngineCore
import Foundation
import simd

/// Every camera flies in free air, and nothing on screen jumps without a cut.
extension Trials {
    /// How a view behaves while the kayak is paddled for a while.
    private struct Flight {
        /// Room to the nearest thing, in metres. Below zero the camera is inside it.
        var room: Float = 9
        /// Largest change of its speed from one frame to the next, in m/s.
        var jolt: Float = 0
        var kinds: [FilmShot.Kind] = []
        private var last: Eye?
        private var step: V3?

        mutating func follow(_ scene: Scene) {
            let eye = scene.eye
            room = min(room, scene.subject.around.clearance(eye.position))
            if let last, last.shot == eye.shot {
                let now = eye.position - last.position
                if let step { jolt = max(jolt, length(now - step) * 60) }
                step = now
            } else {
                step = nil
                if let kind = scene.camera.film.shot?.kind, kinds.last != kind || last != nil {
                    kinds.append(kind)
                }
            }
            last = eye
        }
    }

    static func cameras() throws {
        let scene = try calm()
        for view in [CameraRig.View.chase, .beside] {
            // Out from between the jetties of Iseltwald, which stand all round the boat.
            scene.begin(at: Start(name: "", note: "", place: [-948, 611], heading: 1.6))
            scene.camera.select(view)
            scene.controls = Controls(drive: 1)
            var flight = Flight()
            run(scene, 20) { _ in flight.follow(scene) }
            check("\(view) view stays out of the jetty", flight.room, 0.05...9, "m")
            check("\(view) view glides round it", flight.jolt, 0...2, "m/s in a frame")
        }

        scene.begin(at: Start.all[1])
        scene.camera.select(.film)
        var film = Flight()
        run(scene, 75) { _ in film.follow(scene) }
        check("film camera stays in free air", film.room, 0.05...9, "m")
        check("film moves without a jump", film.jolt, 0...0.5, "m/s in a frame")
        check("film cuts", Float(film.kinds.count), 6...20, "shots")
        check(
            "no shot like the one before", zip(film.kinds, film.kinds.dropFirst()).contains(where: ==) ? 1 : 0,
            0...0, "")

        scene.weather = OpeningCamera.weather
        scene.begin(at: OpeningCamera.start)
        scene.camera.select(.title)
        var opening = Flight()
        run(scene, OpeningCamera.seconds + 0.1) { _ in opening.follow(scene) }
        check("opening flies in free air", opening.room, 0.5...9, "m")
        check("opening flies without a jump", opening.jolt, 0...1, "m/s in a frame")
        check("opening ends", scene.camera.opening.isOver ? 1 : 0, 1...1, "")
        check(
            "lands where the light is", angleDelta(scene.subject.course - OpeningCamera.start.heading), -0.2...0.2,
            "rad")
        let before = scene.eye
        scene.camera.sitDown()
        scene.update(1.0 / 60)
        check("sits down where the opening ends", distance(before.position, scene.eye.position), 0...0.08, "m")
        check("looks where the opening looked", dot(before.forward, scene.eye.forward), 0.9995...1.0001, "")

        // A menu page covers the right of the picture, so the boat has to stand on the left of it.
        scene.camera.select(.menu)
        for (onLake, around) in [(false, 40), (false, 150), (true, 60)] as [(Bool, Float)] {
            let framing = MenuCamera.Framing(
                around: around, above: 10, distance: 5, aim: .zero, fov: 40, shift: -0.4, onLake: onLake)
            scene.camera.menu.show(framing, atOnce: true)
            scene.update(1.0 / 60)
            let spot = EyeFrame(scene.eye, aspect: scene.camera.menu.aspect).spot(scene.kayak.position)
            check(
                "the boat stands beside the page, \(around) degrees round", spot?.x ?? 9, 0.27...0.33,
                "of the width")
        }
    }
}
