import SwiftUI

/// What is being said, in two short lines above the lower edge. Its size and its ground are the player's choice and do
/// not follow the size of other words.
struct CaptionView: View {
    let text: String
    @Environment(\.windowScale) private var window
    @Environment(\.captionScale) private var size
    @Environment(\.captionGround) private var ground

    var body: some View {
        let scale = window * size
        Text(text).font(Typeface.words(28 * scale, 560)).lineSpacing(3 * scale)
            .multilineTextAlignment(.center).fixedSize()
            .legible()
            .padding(.horizontal, 30 * scale).padding(.vertical, 14 * scale)
            .background {
                switch ground {
                case .solid: RoundedRectangle(cornerRadius: 6 * scale).fill(Palette.ink.opacity(0.88))
                case .soft: softGround(scale)
                case .none: EmptyView()
                }
            }
    }

    /// A pool of shade, so white words hold over bright water.
    private func softGround(_ scale: Double) -> some View {
        EllipticalGradient(
            stops: [
                .init(color: Palette.ink.opacity(0.46), location: 0),
                .init(color: Palette.ink.opacity(0.34), location: 0.4),
                .init(color: Palette.ink.opacity(0.1), location: 0.75), .init(color: .clear, location: 1),
            ], center: .center
        )
        .padding(.vertical, -34 * scale).padding(.horizontal, -60 * scale)
    }
}

private struct CaptionGroundKey: EnvironmentKey { static let defaultValue = Settings.Reading.Backing.soft }

private struct CaptionScaleKey: EnvironmentKey { static let defaultValue = 1.0 }

private struct WindowScaleKey: EnvironmentKey { static let defaultValue = 1.0 }

extension EnvironmentValues {
    /// Points of this window for each point of the drawing, without the player's choice of text size.
    var windowScale: Double {
        get { self[WindowScaleKey.self] }
        set { self[WindowScaleKey.self] = newValue }
    }

    /// Caption size apart from the rest of the text.
    var captionScale: Double {
        get { self[CaptionScaleKey.self] }
        set { self[CaptionScaleKey.self] = newValue }
    }

    var captionGround: Settings.Reading.Backing {
        get { self[CaptionGroundKey.self] }
        set { self[CaptionGroundKey.self] = newValue }
    }
}
