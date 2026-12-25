import CoreGraphics
import SwiftUI

/// Pictures of this visit to the photo camera, each on paper. A new one falls on the pile.
struct PrintPile: View {
    /// Only the ones on top can be seen.
    static let deep = 4

    struct Print: Identifiable {
        let id: Int
        let image: CGImage

        /// Small enough to lie in a corner of the screen.
        init(_ id: Int, of image: CGImage) {
            self.id = id
            let width = 640, height = width * image.height / max(1, image.width)
            let paper = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            paper?.interpolationQuality = .high
            paper?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            self.image = paper?.makeImage() ?? image
        }
    }

    let prints: [Print]
    let isCalm: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        ZStack {
            ForEach(prints.suffix(Self.deep)) { print in
                Image(decorative: print.image, scale: 2).resizable().aspectRatio(1.5, contentMode: .fill)
                    .frame(width: 178 * scale, height: 119 * scale).clipped()
                    .padding(5 * scale).background(Color(hex: 0xE9E1D2))
                    .shadow(color: .black.opacity(0.6), radius: 9 * scale, x: 3 * scale, y: 6 * scale)
                    // No two lie the same way.
                    .rotationEffect(.degrees([-3.2, 2.1, -0.8, 4.3, -5][print.id % 5]))
                    .offset(
                        x: [0, 9, -6, 4, 12][print.id % 5] * scale, y: [0, -5, 4, 8, -2][print.id % 5] * scale
                    )
                    .transition(
                        isCalm
                            ? .opacity
                            : .asymmetric(
                                insertion: .modifier(active: Fall(), identity: Fall(share: 1)), removal: .opacity))
            }
        }
        .animation(.easeIn(duration: isCalm ? 0.2 : 0.42).delay(isCalm ? 0 : 0.25), value: prints.last?.id)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A sheet that comes down flat, turning a little.
private struct Fall: ViewModifier {
    var share = 0.0
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        content.scaleEffect(1.5 - 0.5 * share).rotationEffect(.degrees(14 * (1 - share)))
            .offset(x: 60 * (1 - share) * scale, y: -190 * (1 - share) * scale).opacity(min(1, share * 3))
    }
}
