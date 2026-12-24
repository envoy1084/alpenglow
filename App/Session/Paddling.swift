import Foundation

extension Director {
    /// What the hands ask of the boat, with the help the player chose.
    func paddling(_ dt: Float, _ scene: Scene) -> Controls {
        let isAdvanced = settings.controlMode == .advanced
        var controls =
            isAdvanced
            ? board.update(dt, direct, kayak: scene.kayak, assist: settings.ride.assist)
            : strokes.update(dt, wish, kayak: scene.kayak, assist: settings.ride.assist)
        controls.assist = settings.ride.balance
        if let wind = settings.steering.skegWind, scene.weather.windSpeed > wind { controls.skeg = 1 }
        // Who calls every stroke makes the correcting ones too.
        keeper.update(dt, scene.kayak, level: settings.steering.level, sweeps: !isAdvanced, &controls)
        return controls
    }
}
