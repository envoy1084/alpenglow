extension Settings {
    /// The window, the panel and how the finished picture is shown on it.
    struct Display: Codable, Equatable {
        enum FrameLimit: String, Codable, CaseIterable {
            case thirty, forty, sixty, eighty, ninety, oneTwenty, off

            /// Nil follows the display.
            private var frames: Int? {
                switch self {
                case .thirty: 30
                case .forty: 40
                case .sixty: 60
                case .eighty: 80
                case .ninety: 90
                case .oneTwenty: 120
                case .off: nil
                }
            }

            /// Pictures a second on a display that shows `refresh`. Forty is a third of 120. A display of 60 would
            /// show them by turns for one and for two of its beats, so it gets an even 30. Eighty needs a display that
            /// can hold a picture for one and a half beats of 120. `step` is the least by which it can hold one longer,
            /// in seconds: 0 for any time, nil where it shows every picture for whole beats.
            func rate(on refresh: Int, step: Double? = nil) -> Int {
                guard let frames, frames < refresh else { return refresh }
                switch self {
                case .forty: return refresh % 40 != 0 && refresh % 30 == 0 ? 30 : frames
                case .eighty:
                    let step = step ?? 1 / Double(refresh), steps = step > 0 ? 1 / 80 / step : 1
                    return abs(steps - steps.rounded()) < 0.01 ? frames : 60
                default: return frames
                }
            }
        }

        enum Resolution: String, Codable, CaseIterable {
            case automatic, lowest, low, medium, high, higher, full

            /// Share of the panel's width and height that is drawn. Nil follows the frame time, see `fewest`.
            var share: Float? {
                switch self {
                case .automatic: nil
                case .lowest: 0.33
                case .low: 0.42
                case .medium: 0.5
                case .high: 0.67
                case .higher: 0.85
                case .full: 1
                }
            }
        }

        enum Upscaling: String, Codable, CaseIterable {
            case performance, balanced, quality, panel

            /// Pixels across that the rebuild makes at most. Nil goes up to the panel's own.
            var width: Int? {
                switch self {
                case .performance: 1728
                case .balanced: 2304
                case .quality: 2880
                case .panel: nil
                }
            }
        }

        enum Readout: String, Codable, CaseIterable { case off, simple, full }

        var fullScreen = true
        var frameLimit = FrameLimit.forty
        /// Shows a made picture between each two drawn ones.
        var smoothMotion = false
        var verticalSync = true
        var resolution = Resolution.automatic
        /// How small the share may get by itself while a view is hard to draw.
        var fewest = Graphics.Level.high
        var upscaling = Upscaling.balanced
        var sharpening: Float = 0.2
        var brightness: Float = 0
        var contrast: Float = 1
        var saturation: Float = 1
        var warmth: Float = 0
        var highRange = false
        /// How far above paper white the brightest light may go, where the display can.
        var highlights: Float = 0.6
        var frames = Readout.off
        /// Milliseconds a frame of the opening takes on this Mac, once `FirstLook` has measured it.
        var pace: Double?
    }
}
