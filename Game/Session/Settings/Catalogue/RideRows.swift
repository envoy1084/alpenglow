import Foundation

extension SettingRow {
    static let camera: [SettingRow] = [
        SettingRow(
            title: "A trip starts", note: "You can change the view at any time on the water.", heading: "View",
            kind: .choice(
                CameraRig.View.riding.map(\.title),
                get: { CameraRig.View.riding.firstIndex(of: $0.cameras.view) ?? -1 },
                set: { $0.cameras.view = CameraRig.View.riding[$1] })),
        amount(
            "Seat: width", "Narrow is closer to what eyes see. Wide shows more of the boat.", "View",
            \.cameras.seatAngle, in: Settings.Cameras.seatAngles, step: 1
        ) { "\(Int($0))°" },
        percent(
            "Seat: level horizon", "Keeps the horizon level while the boat leans.", "View",
            \.cameras.levelHorizon),
        percent(
            "Sway", "The sway of a head or a held camera, and the knock of waves.", "View", \.cameras.shake,
            in: 0...1.5),
        percent(
            "Speed sideways", "For the mouse and the right stick.", "Looking around", \.cameras.speedX,
            in: 0.2...3, step: 0.1),
        percent(
            "Speed up and down", "For the mouse and the right stick.", "Looking around", \.cameras.speedY,
            in: 0.2...3, step: 0.1),
        flag("Left looks right", "Turns the look round from side to side.", "Looking around", \.cameras.invertX),
        flag("Up looks down", "Turns the look round from top to bottom.", "Looking around", \.cameras.invertY),
        amount(
            "Look ahead again", "How long the view waits before it drifts back over the bow.", "Looking around",
            \.cameras.recentre, in: 0...10, step: 1
        ) { $0 == 0 ? "Never" : "\(Int($0)) s" },
        percent(
            "Behind: width", "Wide feels faster. Narrow brings the mountains closer.", "From outside",
            \.cameras.chaseWidth, in: 0.7...1.4),
        amount(
            "Distance", "From the boat to the view behind and beside it.", "From outside", \.cameras.distance,
            in: Settings.Cameras.distances, step: 0.4
        ) { String(format: "%.1f m", $0) },
        amount(
            "Height", "Raises the view from behind.", "From outside", \.cameras.height, in: -0.4...2.5, step: 0.1
        ) { String(format: "%+.1f m", $0) },
        percent(
            "Follows closely", "How tightly the view follows the boat’s turns.", "From outside",
            \.cameras.stiffness, in: 0.4...2.5, step: 0.1),
        percent("Bow: width", "", "From outside", \.cameras.bowWidth, in: 0.7...1.4),
        percent("Beside: width", "", "From outside", \.cameras.besideWidth, in: 0.7...1.4),
    ]

    static let sound: [SettingRow] = [
        percent("Everything", "All sounds together.", "", \.volumes.master),
        percent("Lena", "What she says. Her words stay on the screen without it.", "", \.volumes.speech),
        percent("Water", "Waves, the hull and the shore.", "", \.volumes.water),
        percent("Paddle", "Blades, drips and strokes.", "", \.volumes.paddle),
        percent("Breath", "The paddler’s own breathing.", "", \.volumes.voice),
        percent("Animals", "Birds, fish, cows and their bells.", "", \.volumes.wildlife),
        percent("Valley", "Wind, forest, falls, church bells, trains and thunder.", "", \.volumes.nature),
        percent("Music", "", "", \.volumes.music),
        percent("Menu", "The sounds of these pages.", "", \.volumes.interface),
        pick(
            "Listening on", "Night keeps drips audible and thunder low.", "", \.volumes.range,
            ["Quiet night", "Speakers", "Headphones"]),
        flag("Same in both ears", "For one good ear, or one earphone.", "", \.volumes.mono),
        flag(
            "AirPods head tracking",
            "Sounds stay in place as you turn your head. Needs compatible headphones and motion access.", "",
            \.volumes.headTracking),
        flag("Silent when away", "No sound while another app is in front.", "", \.volumes.silentInBackground),
    ]

    private static let noPad: (Machine) -> String? = { $0.hasPad ? nil : "Connect a controller to use this." }

    static let controls: [SettingRow] = [
        pick(
            "Who picks the stroke", "The paddler: you say where to go. You: every stroke is yours.", "Paddling",
            \.controlMode, ["The paddler", "You"]),
        SettingRow(
            title: "Holds the course",
            note: "Keeps the bow where you pointed it, against wind and waves. Firm also lowers the skeg.",
            heading: "Paddling",
            kind: .choice(
                ["Off", "Light", "Steady", "Firm"],
                get: { Settings.Steering.allCases.firstIndex(of: $0.steering) ?? -1 },
                set: { $0.steering = Settings.Steering.allCases[$1] })),
        flag(
            "Follow the way", "On the day with Lena the bow bends gently along the shore while you paddle ahead.",
            "Paddling", \.ride.followsWay),
        pick(
            "Signs on the water", "What leads you to the next place on the day with Lena.", "Paddling",
            \.ride.signs, ["Lanterns and a calm lane", "Lanterns", "Nothing"]),
        percent(
            "Help with balance", "How well the paddler’s hips keep the boat upright.", "Paddling",
            \.ride.balance),
        flag(
            "Help with strokes", "The paddler braces and leans into turns unasked.", "Paddling",
            \.ride.strokeHelp),
        flag("Boat can turn over", "Off: it leans far, but always comes back.", "Paddling", \.ride.capsize),
        pick("Paddling", "Hold the key, or press once and go on.", "Hold or press", \.hands.paddle, holds),
        pick("Leaning", "Hold the key, or press once and stay on edge.", "Hold or press", \.hands.lean, holds),
        pick("Paddling hard", "Hold the key, or press once.", "Hold or press", \.hands.sprint, holds),
        pick("Rudders", "Hold the key, or press once.", "Hold or press", \.hands.rudder, holds),
        pick("Bracing", "Hold the key, or press once.", "Hold or press", \.hands.brace, holds),
        percent(
            "Left stick rests", "Raise it if the boat turns by itself.", "Controller", \.hands.moveDead,
            in: 0...0.4, step: 0.02, missing: noPad),
        percent(
            "Right stick rests", "Raise it if the view drifts.", "Controller", \.hands.lookDead, in: 0...0.4,
            step: 0.02, missing: noPad),
        percent(
            "Triggers rest", "Raise it if a trigger pulls by itself.", "Controller", \.hands.triggerDead,
            in: 0...0.4, step: 0.02, missing: noPad),
        amount(
            "Left stick finesse", "More gives finer control near the middle.", "Controller", \.hands.moveCurve,
            in: 1...3, step: 0.1, missing: noPad
        ) { String(format: "%.1f", $0) },
        amount(
            "Right stick finesse", "More gives finer control near the middle.", "Controller",
            \.hands.lookCurve, in: 1...3, step: 0.1, missing: noPad
        ) { String(format: "%.1f", $0) },
        flag(
            "Sticks swapped", "Steer with the right stick and look with the left.", "Controller",
            \.hands.swapSticks, missing: noPad),
        percent(
            "Rumble", "The catch of the blade, the landing of the hull and the stones under it.", "Controller",
            \.hands.rumble, missing: noPad),
    ]

    private static let holds = ["Hold", "Press once"]

    static let ride: [SettingRow] = [
        SettingRow(
            title: "The lake is", note: "Your own mix of help, wind and waves.", heading: "",
            kind: .choice(
                ["Calm", "Natural", "Wild"],
                get: { settings in
                    Settings.Ride.Preset.allCases.firstIndex(of: settings.ride.preset).flatMap {
                        $0 < 3 ? $0 : nil
                    }
                        ?? -1
                }, set: { $0.ride.choose(Settings.Ride.Preset.allCases[$1]) }),
            notes: [
                "Soft wind, small waves, and a boat that never turns over.",
                "Wind and waves as the weather brings them, and a paddler who knows the boat.",
                "The same lake without any help. Every stroke counts.",
            ]),
        percent(
            "Wind", "How much of the wind the weather brings.", "", \.ride.wind, in: 0...1.5, step: 0.1),
        percent("Waves", "How high they stand for that wind.", "", \.ride.waves, in: 0...1.5, step: 0.1),
        amount(
            "Current", "The whole lake drifts west, towards Interlaken.", "", \.ride.current, in: 0...1,
            step: 0.1
        ) { $0 == 0 ? "None" : String(format: "%.1f km/h", $0 * 3.6) },
        flag("Getting tired", "Hard strokes use up strength, easy ones give it back.", "", \.ride.tiredness),
        flag("Hints", "Shows a key when it would help.", "", \.ride.hints),
        pick(
            "Speed and distance", "Low on the right while you paddle.", "", \.ride.readouts,
            ["Now and then", "Always", "Never"]),
        pick(
            "Compass", "The mountains ahead as a line, with the next lantern on it.", "", \.ride.compass,
            ["When you turn", "Always", "Never"]),
        flag(
            "Pictures of the day", "On a trip the game now and then takes a picture for your journal.", "",
            \.ride.keepsakes),
        flag("Names of places", "Stand over the water when you come to one.", "", \.ride.names),
        pick("Distances in", "", "", \.ride.units, ["Kilometres", "Miles", "Sea miles"]),
    ]

    static let reading: [SettingRow] = [
        percent("Size of words", "Everything that is written.", "", \.reading.text, in: 0.8...2, step: 0.1),
        flag("Strong contrast", "A dark ground behind all words.", "", \.reading.highContrast),
        percent(
            "Time to read", "How long notices and names of places stay.", "", \.reading.patience, in: 0.5...3,
            step: 0.25),
        flag("Subtitles", "What is said stands on the screen.", "", \.reading.subtitles),
        flag("Sounds in words", "Thunder, a steamer’s whistle or a knock on the hull.", "", \.reading.soundWords),
        percent("Size of subtitles", "", "", \.reading.subtitleSize, in: 0.8...2, step: 0.1),
        pick("Behind subtitles", "", "", \.reading.subtitleBacking, ["Soft shade", "Dark ground", "Nothing"]),
        pick(
            "Hard to see", "Colours that look alike to you move apart.", "", \.reading.colours,
            ["None", "Red", "Green", "Blue", "All colours"]),
        percent("How far apart", "The strength of the change in colours.", "", \.reading.colourStrength),
        flag("Less movement", "No sway in the view, and plain fades in the menu.", "", \.reading.reduceMotion),
    ]

    static let world: [SettingRow] = [
        SettingRow(
            title: "Time of day", note: "Sun and moon stand where they really would.", heading: "",
            kind: .choice(
                ["Dawn", "Morning", "Midday", "Afternoon", "Low sun", "Evening", "Dusk", "Night"],
                get: { $0.outing.clock == nil ? Outing.Moment.allCases.firstIndex(of: $0.outing.moment)! : -1 },
                set: {
                    $0.outing.moment = Outing.Moment.allCases[$1]
                    $0.outing.clock = nil
                })),
        amount("Hour", "To the quarter of an hour.", "", \.outing.hour, in: 0...23.75, step: 0.25) {
            String(format: "%d:%02d", Int($0), Int(($0 * 60).rounded()) % 60)
        },
        pick(
            "Time of year", "How high the sun climbs and how long the day is.", "", \.outing.season,
            ["May", "July", "September", "October"]),
        pick(
            "Let time pass", "Slowly: an hour on the water is eight hours of the day.", "", \.outing.passing,
            ["No", "As it does", "Slowly", "Quickly"]),
        pick(
            "Weather", "Wind, waves, cloud and light all follow from it.", "", \.outing.weather, Weather.Kind.names
        ),
        flag("May change", "The weather turns by itself while time passes.", "", \.outing.changing),
        percent(
            "Animals", "How many birds, fish and grazing animals are about.", "", \.outing.wildlife,
            step: 0.1),
        percent("Boats and people", "How many others are out.", "", \.outing.company, step: 0.1),
    ]
}

extension Weather.Kind {
    static let names = ["Clear", "A few clouds", "Breezy", "Mist", "Grey", "Rain"]
    var name: String { Self.names[Self.allCases.firstIndex(of: self)!] }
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
        case .reel: "Reel"
        }
    }
}
