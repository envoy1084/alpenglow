import Foundation

extension Director {
    /// What the hands ask of the boat, with the help the player chose.
    func paddling(_ dt: Float, _ scene: Scene) -> Controls {
        let isAdvanced = settings.controlMode == .advanced
        var controls =
            isAdvanced
            ? board.update(dt, direct, kayak: scene.kayak, assist: settings.ride.assist)
            : strokes.update(dt, wish, kayak: scene.kayak, assist: settings.ride.assist)
        let guide = journey?.guide
        controls.assist = guide?.balance(settings.ride.balance) ?? settings.ride.balance
        let steering = guide?.steering(settings.steering) ?? settings.steering
        if let wind = steering.skegWind, scene.weather.windSpeed > wind, guide?.dropsSkeg ?? true {
            controls.skeg = 1
        }
        // Who calls every stroke makes the correcting ones too.
        keeper.update(
            dt, scene.kayak, level: steering.level, sweeps: !isAdvanced,
            way: settings.ride.followsWay ? guide?.course : nil, &controls)
        return controls
    }
}
