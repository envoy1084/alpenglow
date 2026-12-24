extension Settings {
    /// Where the player looks from, and how the view moves.
    struct Cameras: Codable, Equatable {
        /// The view a trip starts in.
        var view = CameraRig.View.seated
        /// Widens or narrows each kind of view.
        var chaseWidth: Float = 1
        var bowWidth: Float = 1
        var besideWidth: Float = 1
        /// Height of the view from the seat in degrees.
        var seatAngle: Float = 58
        static let seatAngles: ClosedRange<Float> = 55...80
        static let distances: ClosedRange<Float> = 3.2...14
        /// Metres behind the boat.
        var distance: Float = 5.6
        /// Metres added to the height of the view from behind.
        var height: Float = 0
        /// How closely the view follows the boat's turns. 1 is the usual spring.
        var stiffness: Float = 1
        /// Share of the hand held movement.
        var shake: Float = 1
        /// Keeps the horizon level when the boat leans.
        var levelHorizon: Float = 0
        var speedX: Float = 1
        var speedY: Float = 1
        var invertX = false
        var invertY = false
        /// Seconds until the view drifts back ahead. 0 leaves it where the player put it.
        var recentre: Float = 3

        func width(_ view: CameraRig.View) -> Float {
            switch view {
            case .seated: 1
            case .bow: bowWidth
            case .beside: besideWidth
            default: chaseWidth
            }
        }
    }
}
