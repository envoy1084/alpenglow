import EngineCore
import Foundation

/// The first half minute of the guided day, from the boathouse to the first stroke.
extension Director {
    /// Whether a trip begins with the opening: the whole day, from its first chapter, in its own light.
    func opens(_ chapter: Int?, _ weather: Weather?) -> Bool {
        chapter == 0 && weather == nil && !interface.isStill
    }

    func showOpening() {
        interface.show(nil)
        fade.through { [self] in
            guard let scene else { return }
            stopJourney()
            departure = nil
            settings.outing.apply(to: &scene.days)
            prepare(scene)
            scene.weather = world?.trip.chapters[0].sky.weather ?? scene.weather
            scene.begin(at: OpeningCamera.start)
            scene.part()
            scene.camera.select(.title)
            interface.stage = .opening
        }
    }

    /// Runs in every frame of the opening.
    func stageOpening(_ scene: Scene) {
        let opening = scene.camera.opening
        let words = OpeningView.words(opening.age)
        if interface.openingWords != words { interface.openingWords = words }
        if opening.age > 19.5, let guide = firstGuide(scene) {
            // Lena comes up from behind on the left and paddles through the picture to where she waits.
            if scene.lead == nil {
                let there = scene.kayak.point([-12, 0, -4])
                let bow = scene.kayak.forward
                scene.meet(at: [there.x, there.z], heading: atan2(bow.x, -bow.z))
            }
            scene.lead?.post = guide.post
        }
        if opening.isOver { takeSeat(scene) }
    }

    private func firstGuide(_ scene: Scene) -> TripGuide? {
        let spot = SIMD2(scene.kayak.position.x, scene.kayak.position.z)
        return world.map { TripGuide($0.trip, from: 0, at: spot) }
    }

    private func takeSeat(_ scene: Scene) {
        guard let world else { return }
        scene.adopt(world.trip.chapters[0].start)
        scene.camera.sitDown()
        if settings.cameras.view != .seated { scene.camera.select(settings.cameras.view) }
        start(scene, guide: firstGuide(scene))
        // Nothing stands over the first light.
        (readoutsLeft, compassLeft) = (0, 0)
        shownHeading = atan2(scene.kayak.forward.x, -scene.kayak.forward.z)
    }

    /// A stroke, a key or a click during the opening. A stroke goes to the seat once the kayak is close.
    func openingKey(skips: Bool) {
        guard interface.stage == .opening, !fade.busy else { return }
        if scene?.camera.hurryDown() == true || !skips { return }
        dip { [self] in
            guard let world, interface.stage == .opening else { return }
            let first = world.trip.chapters[0]
            world.scene.weather = first.sky.weather
            world.scene.begin(at: first.start)
            world.scene.part()
            world.scene.camera.select(.seated)
            takeSeat(world.scene)
        }
    }
}
