extension Settings {
    /// What helps to see, read and stay comfortable.
    struct Reading: Codable, Equatable {
        enum Colours: String, Codable, CaseIterable {
            case usual, protan, deutan, tritan, grey

            /// Number of the filter in Shaders/Picture/Finish.h.
            var filter: Float { Float(Self.allCases.firstIndex(of: self)!) }
        }

        enum Backing: String, Codable, CaseIterable { case soft, solid, none }

        /// 0.85 to 1.5.
        var text: Float = 1
        var colours = Colours.usual
        var colourStrength: Float = 1
        var highContrast = false
        var reduceMotion = false
        var subtitles = true
        /// Thunder, a whistle or a knock on the hull in words.
        var soundWords = false
        var subtitleSize: Float = 1
        var subtitleBacking = Backing.soft
        /// Seconds a notice or a hint stays, against the usual time.
        var patience: Float = 1
    }
}
