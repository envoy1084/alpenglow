/// What the settings mean for the renderer.
extension GraphicsQuality {
    init(_ graphics: Settings.Graphics, _ display: Settings.Display) {
        func pick<Value>(_ level: Settings.Graphics.Level, _ values: (Value, Value, Value, Value)) -> Value {
            switch level {
            case .low: values.0
            case .medium: values.1
            case .high: values.2
            case .ultra: values.3
            }
        }
        self.init()
        // Without a limit of its own the rebuild goes up to every pixel of any display.
        rebuiltWidth = display.upscaling.width ?? 16384
        drawn =
            display.resolution.share.map { $0...$0 }
            ?? pick(display.fewest, (0.33...0.50, 0.42...0.58, 0.46...0.67, 0.50...0.67))
        isMotionSmoothed = display.smoothMotion
        mirrorShare = pick(graphics.reflections, (0.35, 0.5, 0.7, 0.7))
        mirrorInterval = pick(graphics.reflections, (3, 2, 2, 2))
        shadowTexels = pick(graphics.shadows, (1024, 1536, 2048, 4096))
        bankShadowInterval = pick(graphics.shadows, (3, 2, 2, 2))
        treeReach = pick(graphics.treeDistance, (0.55, 0.75, 1, 1.5))
        treeShare = graphics.treeDensity
        groundReach = pick(graphics.ground, (0.45, 0.7, 1, 1.4))
        waterCells = pick(graphics.water, (64, 96, 128, 192))
        waterGrids = WaterGrids(
            wake: pick(graphics.waterSimulation, (512, 1024, 1024, 1024)),
            ripples: pick(graphics.waterSimulation, (256, 256, 512, 512)),
            caustics: pick(graphics.waterSimulation, (384, 768, 768, 1024)))
        sprayShare = pick(graphics.spray, (0.3, 0.6, 1, 1.8))
        cloudWidth = pick(graphics.clouds, (2560, 3840, 5120, 7680))
        nearLight =
            switch graphics.nearLight {
            case .off: nil
            case .shadows: NearRays(slices: 0, steps: 0)
            case .on: NearRays(slices: 2, steps: 6)
            case .fine: NearRays(slices: 3, steps: 8)
            }
        buildingReach = pick(graphics.buildings, (0.5, 0.75, 1, 1.7))
    }
}

extension Scene {
    func adopt(_ settings: Settings) {
        camera.taste = settings.cameras
        camera.reduceMotion = settings.reading.reduceMotion
        filmBlur = settings.graphics.depthOfField
        kayak.staysUpright = !settings.ride.capsize
        kayak.tires = settings.ride.tiredness
        lakeRules = LakeRules(
            wind: settings.ride.wind, waves: settings.ride.waves, current: settings.ride.current,
            wildlife: settings.outing.wildlife, company: settings.outing.company)
    }
}

extension Settings.Graphics {
    /// Halvings of every surface map before it is kept.
    var texturesHalved: Int {
        switch textures {
        case .low: 3
        case .medium: 2
        case .high: 1
        case .ultra: 0
        }
    }
}

extension Finish {
    /// `headroom` is how many times brighter than white the display can go now.
    init(_ settings: Settings, headroom: Float) {
        let (display, graphics, reading) = (settings.display, settings.graphics, settings.reading)
        self.init()
        brightness = display.brightness
        contrast = display.contrast
        saturation = display.saturation
        warmth = display.warmth
        sharpening = display.sharpening
        glare = graphics.glare
        vignette = graphics.vignette
        grain = graphics.filmGrain
        blurSamples =
            switch display.fewest {
            case .low: 0
            case .medium: 4
            case .high, .ultra: 8
            }
        blur = reading.reduceMotion || blurSamples == 0 ? 0 : graphics.motionBlur
        drops = graphics.lensDrops
        filter = reading.colours.filter
        strength = reading.colourStrength
        if display.highRange, headroom > 1.05 { peak = 1 + (headroom - 1) * display.highlights }
    }
}
