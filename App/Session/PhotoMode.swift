import simd

/// Stops the moment and hands the player a camera.
extension Director {
    func openPhoto() {
        guard let scene, interface.stage == .playing || interface.stage == .paused, !fade.busy else { return }
        cameFromPause = interface.stage == .paused
        hourBefore = scene.weather.hour
        leaveMenu(scene)
        ridingView = scene.camera.view
        scene.frozen = true
        scene.camera.photo.take(over: scene.eye)
        scene.camera.select(.photo)
        // A lens is in focus on a plane across its axis, not on a sphere around it.
        let paddler = scene.kayak.point(scene.subject.eyes) - scene.eye.position
        scene.lens.focus = max(PhotoCamera.nearest, simd_dot(paddler, scene.eye.forward))
        interface.stage = .photo
        interface.panelShown = true
        interface.prints = []
        interface.hints = []
        interface.show(.photo)
    }

    func closePhoto() {
        guard let scene, interface.stage == .photo else { return }
        scene.camera.select(ridingView)
        scene.lens = LensSettings()
        scene.grade = Grade()
        scene.kayak.unmanned = false
        // The sun of a picture is not the sun of the trip.
        scene.weather.hour = hourBefore
        if cameFromPause {
            interface.stage = .paused
            interface.show(.pause)
            return
        }
        scene.frozen = false
        interface.stage = .playing
        interface.show(nil)
        showReadouts()
    }

    /// The panel shows values that live in the scene, which views cannot watch.
    func refreshPanel() { interface.panelVersion += 1 }
}
