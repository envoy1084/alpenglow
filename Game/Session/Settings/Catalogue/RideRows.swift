import Foundation

extension SettingRow {
    static let camera: [SettingRow] = [
        SettingRow(
            title: "Start in", note: "The view a trip starts in. You can change it any time on the water.",
            heading: "View",
            kind: .choice(
                CameraRig.View.riding.map(\.title),
                get: { CameraRig.View.riding.firstIndex(of: $0.cameras.view) ?? -1 },
                set: { $0.cameras.view = CameraRig.View.riding[$1] })),
        percent(
            "Width from behind", "Wider feels faster. Narrower brings the mountains closer.", "Width of view",
            \.cameras.chaseWidth, in: 0.7...1.4),
        amount(
            "Width from the seat", "Narrower is closer to what eyes see. Wider shows more of the boat.",
            "Width of view", \.cameras.seatAngle, in: Settings.Cameras.seatAngles, step: 1
        ) { "\(Int($0))°" },
        percent("Width on the bow", "", "Width of view", \.cameras.bowWidth, in: 0.7...1.4),
        percent("Width from beside", "", "Width of view", \.cameras.besideWidth, in: 0.7...1.4),
        amount(
            "Distance", "From the boat to the view behind and beside it.", "Behind the boat", \.cameras.distance,
            in: Settings.Cameras.distances, step: 0.4
        ) { String(format: "%.1f m", $0) },
        amount(
            "Height", "Raises the view from behind.", "Behind the boat", \.cameras.height, in: -0.4...2.5,
            step: 0.1
        ) { String(format: "%+.1f m", $0) },
        percent(
            "Stiffness", "How closely the view follows the boat's turns.", "Movement", \.cameras.stiffness,
            in: 0.4...2.5, step: 0.1),
        percent(
            "Camera shake", "The sway of a held camera and the knock of waves.", "Movement", \.cameras.shake,
            in: 0...1.5),
        percent(
            "Level horizon", "Keeps the horizon level in the seat and on the bow while the boat leans.",
            "Movement",
            \.cameras.levelHorizon),
        percent(
            "Speed sideways", "Mouse and right stick.", "Looking around", \.cameras.speedX, in: 0.2...3,
            step: 0.1),
        percent(
            "Speed up and down", "Mouse and right stick.", "Looking around", \.cameras.speedY, in: 0.2...3,
            step: 0.1),
        flag("Invert sideways", "", "Looking around", \.cameras.invertX),
        flag("Invert up and down", "", "Looking around", \.cameras.invertY),
        amount(
            "Look ahead again", "How long the view waits before it drifts back over the bow.", "Looking around",
            \.cameras.recentre, in: 0...10, step: 1
        ) { $0 == 0 ? "Never" : "\(Int($0)) s" },
    ]

    static let sound: [SettingRow] = [
        percent("Everything", "", "Loudness", \.volumes.master),
        percent("Water", "Waves, the hull and the shore.", "Loudness", \.volumes.water),
        percent("Paddle", "Blades, drips and strokes.", "Loudness", \.volumes.paddle),
        percent("Breath", "The paddler's own breathing.", "Loudness", \.volumes.voice),
        percent("Wildlife", "Birds, fish, cows and their bells.", "Loudness", \.volumes.wildlife),
        percent(
            "Wind and valley", "Wind, forest, falls, church bells, trains and thunder.", "Loudness",
            \.volumes.nature),
        percent("Music", "", "Loudness", \.volumes.music),
        percent("Menus", "", "Loudness", \.volumes.interface),
        pick(
            "Range", "Between quiet and loud. Night keeps drips audible and thunder low.", "Listening",
            \.volumes.range, ["Night", "Speakers", "Headphones"]),
        flag("One channel", "Both ears hear everything.", "Listening", \.volumes.mono),
        flag(
            "Quiet in the background", "Silent while another app is in front.", "Listening",
            \.volumes.silentInBackground),
    ]

    private static let noPad: (Machine) -> String? = { $0.hasPad ? nil : "Connect a controller to feel this." }

    static let controls: [SettingRow] = [
        pick("Paddling", "Hold the key, or press once and go on.", "Hold or press", \.hands.paddle, holds),
        pick("Leaning", "Hold the key, or press once and stay on edge.", "Hold or press", \.hands.lean, holds),
        pick("Paddling hard", "Hold the key, or press once.", "Hold or press", \.hands.sprint, holds),
        pick("Rudders", "Hold the key, or press once.", "Hold or press", \.hands.rudder, holds),
        pick("Bracing", "Hold the key, or press once.", "Hold or press", \.hands.brace, holds),
        percent(
            "Left stick dead zone", "Raise it if the boat turns by itself.", "Controller", \.hands.moveDead,
            in: 0...0.4, step: 0.02, missing: noPad),
        percent(
            "Right stick dead zone", "Raise it if the view drifts.", "Controller", \.hands.lookDead, in: 0...0.4,
            step: 0.02, missing: noPad),
        percent(
            "Trigger dead zone", "", "Controller", \.hands.triggerDead, in: 0...0.4, step: 0.02, missing: noPad),
        amount(
            "Left stick curve", "More gives finer control near the middle.", "Controller", \.hands.moveCurve,
            in: 1...3, step: 0.1, missing: noPad
        ) { String(format: "%.1f", $0) },
        amount(
            "Right stick curve", "More gives finer control near the middle.", "Controller", \.hands.lookCurve,
            in: 1...3, step: 0.1, missing: noPad
        ) { String(format: "%.1f", $0) },
        flag(
            "Swap sticks", "Steer with the right stick and look with the left.", "Controller", \.hands.swapSticks,
            missing: noPad),
        percent(
            "Rumble", "The catch of the blade, the landing of the hull and the stones under it.", "Controller",
            \.hands.rumble, missing: noPad),
    ]

    private static let holds = ["Hold", "Press once"]

    static let ride: [SettingRow] = [
        SettingRow(
            title: "Feel", note: "Sets help, wind and waves together.", heading: "All together",
            kind: .choice(
                ["Calm", "Natural", "Expert"],
                get: { settings in
                    Settings.Ride.Preset.allCases.firstIndex(of: settings.ride.preset).flatMap {
                        $0 < 3 ? $0 : nil
                    }
                        ?? -1
                }, set: { $0.ride.choose(Settings.Ride.Preset.allCases[$1]) })),
        pick(
            "Strokes", "Simple: you say where to go. Advanced: you choose side and stroke.", "Paddling",
            \.controlMode, ["Simple", "Advanced"]),
        percent(
            "Help with balance", "How well the paddler's hips keep the boat upright.", "Paddling",
            \.ride.balance),
        flag(
            "Help with strokes", "The paddler braces and edges into turns unasked.", "Paddling",
            \.ride.strokeHelp),
        SettingRow(
            title: "Steering help",
            note: "Keeps the bow where you pointed it, against wind and waves. Firm also lowers the skeg.",
            heading: "Paddling",
            kind: .choice(
                ["Off", "Light", "Steady", "Firm"],
                get: { Settings.Steering.allCases.firstIndex(of: $0.steering) ?? -1 },
                set: { $0.steering = Settings.Steering.allCases[$1] })),
        flag("The boat can go over", "Off: it leans far, but always comes back.", "Paddling", \.ride.capsize),
        flag(
            "Tiredness", "Hard strokes use up strength, easy ones give it back.", "Paddling", \.ride.tiredness),
        percent("Wind", "Share of the wind that the weather brings.", "Lake", \.ride.wind, in: 0...1.5, step: 0.1),
        percent("Waves", "Height of the waves for that wind.", "Lake", \.ride.waves, in: 0...1.5, step: 0.1),
        amount(
            "Current", "The whole lake drifts west, towards Interlaken.", "Lake", \.ride.current, in: 0...1,
            step: 0.1
        ) { $0 == 0 ? "None" : String(format: "%.1f km/h", $0 * 3.6) },
        flag("Hints", "Shows a key when it would help.", "On screen", \.ride.hints),
        pick(
            "Readouts", "Fading shows speed and course only when something changes.", "On screen",
            \.ride.readouts, ["Fading", "Always", "Hidden"]),
        pick("Units", "", "On screen", \.ride.units, ["km/h, km", "mph, miles", "Knots, nautical miles"]),
    ]

    static let reading: [SettingRow] = [
        percent("Text size", "Everything written.", "Text", \.reading.text, in: 0.85...1.5),
        flag("High contrast", "Darker ground behind text, and no thin type.", "Text", \.reading.highContrast),
        percent(
            "Time to read", "How long notices, names of places and readouts stay.", "Text", \.reading.patience,
            in: 0.5...3,
            step: 0.25),
        flag("Subtitles", "The guided tour is told in text.", "Subtitles", \.reading.subtitles),
        percent("Subtitle size", "", "Subtitles", \.reading.subtitleSize, in: 0.75...1.75),
        pick("Subtitle ground", "", "Subtitles", \.reading.subtitleBacking, ["Soft shade", "Solid"]),
        pick(
            "Colour vision", "Moves colours that look alike to you apart.", "Colour", \.reading.colours,
            ["Usual", "Red weak", "Green weak", "Blue weak", "Grey"]),
        percent("Filter strength", "", "Colour", \.reading.colourStrength),
        flag(
            "Reduce motion", "No sway or shake in the cameras, a still title, and plain fades.", "Motion",
            \.reading.reduceMotion),
    ]

    static let world: [SettingRow] = [
        SettingRow(
            title: "Time of day", note: "Sun and moon stand where they really would.", heading: "Day",
            kind: .choice(
                ["Dawn", "Morning", "Midday", "Afternoon", "Low sun", "Evening", "Dusk", "Night"],
                get: { $0.outing.clock == nil ? Outing.Moment.allCases.firstIndex(of: $0.outing.moment)! : -1 },
                set: {
                    $0.outing.moment = Outing.Moment.allCases[$1]
                    $0.outing.clock = nil
                })),
        amount("Hour", "To the quarter of an hour.", "Day", \.outing.hour, in: 0...23.75, step: 0.25) {
            String(format: "%d:%02d", Int($0), Int(($0 * 60).rounded()) % 60)
        },
        pick(
            "Season of light", "How high the sun climbs and how long the day is.", "Day", \.outing.season,
            ["May", "July", "September", "October"]),
        pick(
            "Let time pass", "Slow: an hour on the water is eight hours of the day.", "Day", \.outing.passing,
            ["Stands still", "Real", "Slow", "Quick"]),
        pick("Weather", "", "Weather", \.outing.weather, ["Clear", "Fair", "Breezy", "Mist", "Overcast", "Rain"]),
        flag("Changing weather", "The weather turns by itself while time passes.", "Weather", \.outing.changing),
        percent(
            "Wildlife", "How many birds, fish and grazing animals are about.", "Life", \.outing.wildlife,
            step: 0.1),
        percent("Boats and people", "How many others are out.", "Life", \.outing.company, step: 0.1),
    ]
}

extension CameraRig.View {
    var title: String {
        switch self {
        case .chase: "Behind the boat"
        case .seated: "From the seat"
        case .bow: "On the bow"
        case .beside: "Beside the boat"
        case .film: "Film"
        case .photo: "Photo"
        case .title: "Title"
        case .menu: "Menu"
        }
    }
}
