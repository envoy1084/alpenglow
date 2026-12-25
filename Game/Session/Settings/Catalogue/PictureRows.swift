extension SettingRow {
    static let display: [SettingRow] = [
        flag(
            "Full screen", "Fills the display. A window can be any size.", "Screen", \.display.fullScreen,
            risky: true),
        pick(
            "Frame limit", "Fewer frames keep the Mac cool and quiet. More make every movement smoother.",
            "Screen",
            \.display.frameLimit, ["30", "60", "90", "120", "As the display"],
            missing: { $0.refresh < 90 ? "This display shows \($0.refresh) frames a second at most." : nil }),
        flag(
            "Smooth motion",
            "Draws every other picture and makes the ones between. Movement is smoother and answers a little later.",
            "Screen", \.display.smoothMotion,
            missing: { $0.canSmooth ? nil : "This Mac cannot make the pictures between." }),
        flag(
            "Vertical sync", "Waits for the display, so that no picture is torn across the middle.", "Screen",
            \.display.verticalSync),
        pick(
            "Resolution", "Share of the display's pixels that are drawn. Automatic follows the frame limit.",
            "Sharpness", \.display.resolution,
            ["Automatic", "33%", "42%", "50%", "67%", "85%", "100%"]),
        pick(
            "Upscaling", "How fine a picture is rebuilt from what was drawn. Display goes up to every pixel.",
            "Sharpness", \.display.upscaling, ["Performance", "Balanced", "Quality", "Display"]),
        percent(
            "Sharpening", "Crisper edges. Too much draws a line around them.", "Sharpness", \.display.sharpening),
        amount(
            "Brightness", "For a bright room or a dark one.", "Picture", \.display.brightness, in: -1...1,
            step: 0.1,
            label: signed),
        percent("Contrast", "Between light and dark.", "Picture", \.display.contrast, in: 0.7...1.3),
        percent("Colour", "Strength of all colours.", "Picture", \.display.saturation, in: 0...1.5),
        flag(
            "HDR", "Sun glitter and sky brighter than white paper, as they are outside.", "Picture",
            \.display.highRange, risky: true,
            missing: { $0.highRange ? nil : "This display cannot go brighter than white." }),
        percent(
            "HDR highlights", "How bright the brightest light may be.", "Picture", \.display.highlights,
            in: 0.1...1,
            missing: { $0.highRange ? nil : "This display cannot go brighter than white." }),
        pick(
            "Frame readout", "Frames a second in the corner. Full adds the time of each frame.", "Measure",
            \.display.frames, ["Off", "Simple", "Full"]),
    ]

    static func signed(_ value: Float) -> String {
        let tens = Int((value * 10).rounded())
        return tens > 0 ? "+\(tens)" : "\(tens)"
    }

    static let graphics: [SettingRow] = [
        SettingRow(
            title: "Preset", note: "Sets everything below but the lens.", heading: "All together",
            kind: .choice(
                Settings.Graphics.Level.allCases.map {
                    $0.rawValue.prefix(1).uppercased() + $0.rawValue.dropFirst()
                },
                get: { settings in
                    Settings.Graphics.Level.allCases.firstIndex {
                        $0.rawValue == settings.graphics.preset.rawValue
                    } ?? -1
                }, set: { $0.graphics.choose(Settings.Graphics.Level.allCases[$1]) })),
        level(
            "Tree distance", "How far whole trees stand before they become pictures of trees.", "Land",
            \.graphics.treeDistance),
        percent(
            "Tree density", "Share of the trees that stand. Fewer let you see further into the woods.", "Land",
            \.graphics.treeDensity, in: 0.6...1, step: 0.1),
        level("Grass and herbs", "How far from the eye small plants and stones lie.", "Land", \.graphics.ground),
        level(
            "Buildings", "How far off houses, jetties and boats show every board.", "Land", \.graphics.buildings),
        level(
            "Textures", "Sharpness of surfaces up close. Less needs less memory.", "Land", \.graphics.textures,
            needsRestart: true),
        level("Shadows", "Fineness of the sun's shadows.", "Light and water", \.graphics.shadows),
        flag(
            "Contact light", "Things close together shade and light each other.", "Light and water",
            \.graphics.nearLight),
        level("Reflections", "Fineness of the shore on the lake.", "Light and water", \.graphics.reflections),
        level("Water", "Fineness of the waves around the boat.", "Light and water", \.graphics.water),
        level(
            "Ripples and wake", "Fineness of small waves, the wake and the light they throw on the bed.",
            "Light and water", \.graphics.waterSimulation),
        level("Spray", "Number of drops from blade and bow.", "Light and water", \.graphics.spray),
        level("Clouds", "Fineness of the clouds.", "Light and water", \.graphics.clouds),
        percent("Motion blur", "Softens what moves fast, as a camera does.", "Lens", \.graphics.motionBlur),
        flag(
            "Depth of field", "The film camera keeps one thing sharp and lets the rest go soft.", "Lens",
            \.graphics.depthOfField),
        percent(
            "Glare", "Light that spreads around the sun and its glitter.", "Lens", \.graphics.glare, in: 0...2,
            step: 0.1),
        percent(
            "Dark corners", "The picture falls off towards its corners.", "Lens", \.graphics.vignette, in: 0...3,
            step: 0.25),
        percent("Film grain", "The fine grain of film.", "Lens", \.graphics.filmGrain),
        percent("Drops on the lens", "Rain and spray that land on the glass.", "Lens", \.graphics.lensDrops),
    ]
}
