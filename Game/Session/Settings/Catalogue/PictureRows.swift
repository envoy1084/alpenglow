extension SettingRow {
    /// What most players want to change about the picture.
    static let picture: [SettingRow] = [
        SettingRow(
            title: "Look", note: "Your own mix, set one by one.", heading: "",
            kind: .choice(
                ["Smooth", "Balanced", "Beautiful", "Everything"],
                get: { settings in settings.look.flatMap(Settings.Graphics.Level.allCases.firstIndex) ?? -1 },
                set: { $0.choose(Settings.Graphics.Level.allCases[$1]) }),
            notes: [
                "The lightest picture. Moves freely on every Mac.",
                "Clear water and full woods, with some of the fine things left out.",
                "Rich water and deep woods, as the lake is meant to look.",
                "All there is, as fine as it goes. For strong Macs, and for pictures.",
            ], isPace: true),
        pick(
            "Movement",
            "Pictures a second, up to what the display can show. Fewer keep the Mac cool, more move more smoothly.",
            "", \.display.frameLimit, ["30", "40", "60", "80", "90", "120", "No limit"], isPace: true),
        flag(
            "Full screen", "The lake fills the display. A window can be any size.", "", \.display.fullScreen,
            risky: true),
        amount(
            "Brightness", "For a bright room or a dark one.", "", \.display.brightness, in: -1...1, step: 0.1,
            label: signed),
        percent("Contrast", "Between light and dark.", "", \.display.contrast, in: 0.7...1.3),
        percent("Colour", "The strength of all colours.", "", \.display.saturation, in: 0...1.5),
        amount(
            "Warmth", "Towards candlelight or towards snow.", "", \.display.warmth, in: -1...1, step: 0.1,
            label: signed),
        SettingRow(
            title: "Blur when moving", note: "What moves fast goes soft, as it does for a camera.", heading: "",
            kind: .choice(
                ["None", "A little", "Like a film"],
                get: { [0, 0.5, 1].firstIndex(of: $0.graphics.motionBlur) ?? -1 },
                set: { $0.graphics.motionBlur = [0, 0.5, 1][$1] })),
        pick(
            "Mirror in the water", "How finely the shore stands in the lake.", "", \.graphics.reflections,
            ["Simple", "Clear", "Fine", "Perfect"]),
    ]

    static func signed(_ value: Float) -> String {
        let tens = Int((value * 10).rounded())
        return tens > 0 ? "+\(tens)" : "\(tens)"
    }

    /// Everything the picture is made of.
    static let graphics: [SettingRow] = [
        level(
            "Distant trees", "How far whole trees stand before they become pictures of trees.", "Land",
            \.graphics.treeDistance),
        percent(
            "Trees in the woods", "Fewer trees let you see further in.", "Land", \.graphics.treeDensity,
            in: 0.6...1, step: 0.1),
        level("Grass and herbs", "How far from the eye small plants and stones lie.", "Land", \.graphics.ground),
        level(
            "Houses", "How far off houses, jetties and boats show every board.", "Land", \.graphics.buildings),
        level(
            "Surfaces", "How sharp bark, stone and boards are up close.", "Land", \.graphics.textures,
            needsRestart: true),
        level("Reflections", "How finely the shore stands in the lake.", "Water", \.graphics.reflections),
        level("Waves", "How fine the waves round the boat are.", "Water", \.graphics.water),
        level(
            "Ripples and wake", "How fine small waves, the wake and their light on the bed are.", "Water",
            \.graphics.waterSimulation),
        level("Spray", "The number of drops from blade and bow.", "Water", \.graphics.spray),
        level("Shadows", "How sharp the edges of the sun’s shadows are.", "Light", \.graphics.shadows),
        pick(
            "Light between things", "Things close together shade and light each other.", "Light",
            \.graphics.nearLight, ["Off", "Shadows", "On", "Fine"]),
        level("Clouds", "How fine the clouds are.", "Light", \.graphics.clouds),
        percent("Blur when moving", "What moves fast goes soft.", "Lens", \.graphics.motionBlur),
        flag(
            "Soft background", "The film camera keeps one thing sharp and lets the rest go soft.", "Lens",
            \.graphics.depthOfField),
        percent(
            "Glare", "Light that spreads round the sun and its glitter.", "Lens", \.graphics.glare, in: 0...2,
            step: 0.1),
        percent(
            "Dark corners", "The picture falls off towards its corners.", "Lens", \.graphics.vignette, in: 0...3,
            step: 0.25),
        percent("Film grain", "The fine grain of film.", "Lens", \.graphics.filmGrain),
        percent("Drops on the glass", "Rain and spray that land on the lens.", "Lens", \.graphics.lensDrops),
    ]

    /// How the finished picture gets to the display.
    static let drawing: [SettingRow] = [
        pick(
            "Pixels drawn", "Fewer are quicker, and the rest is filled in. By itself: as many as the Mac can.",
            "Sharpness", \.display.resolution, ["By itself", "33%", "42%", "50%", "67%", "85%", "100%"]),
        level(
            "Fewest pixels",
            "How sharp the picture stays when a view is hard and the pixels are chosen by itself.",
            "Sharpness", \.display.fewest),
        pick(
            "Filled in up to", "How fine the picture is after the missing pixels are filled in.", "Sharpness",
            \.display.upscaling, ["Simple", "Clear", "Fine", "Every pixel"]),
        percent(
            "Sharpening", "Crisper edges. Too much draws a line round them.", "Sharpness", \.display.sharpening),
        flag(
            "Pictures in between",
            "Draws every other picture and makes the ones between. Smoother, and a little later to answer.",
            "Display", \.display.smoothMotion,
            missing: { $0.canSmooth ? nil : "This Mac cannot make the pictures between." }),
        flag(
            "Wait for the display", "So that no picture is torn across the middle.", "Display",
            \.display.verticalSync),
        flag(
            "Brighter than white", "Sun glitter and sky shine as they do outside.", "Display",
            \.display.highRange, risky: true,
            missing: { $0.highRange ? nil : "This display cannot go brighter than white." }),
        percent(
            "Brightest light", "How far above white it may go.", "Display", \.display.highlights, in: 0.1...1,
            missing: { $0.highRange ? nil : "This display cannot go brighter than white." }),
        pick(
            "Count the pictures", "Shows in the corner how many pictures a second you see.", "Display",
            \.display.frames, ["Off", "Pictures a second", "With times"]),
    ]
}
