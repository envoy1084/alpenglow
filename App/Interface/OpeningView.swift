import SwiftUI

/// The name on the left while the picture goes over the village, and how to get past the opening.
struct OpeningView: View {
    struct Words: Equatable {
        var isNamed = false
        var canSkip = true
    }

    /// `age` in seconds of the opening.
    static func words(_ age: Float) -> Words {
        Words(isNamed: (21.5..<26).contains(age), canSkip: age < OpeningCamera.handover)
    }

    let interface: Interface
    @Environment(\.textScale) private var scale

    var body: some View {
        let (words, fit) = (interface.openingWords, interface.layout.fit)
        ZStack {
            Wordmark(size: 92 * fit).legible()
                .opacity(words.isNamed ? 1 : 0)
                .padding(.leading, interface.layout.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .animation(.easeInOut(duration: 1.2), value: words.isNamed)
            LegendButton(glyphs: interface.pad == nil ? [.key("Esc")] : interface.symbols(.east), label: "Skip")
                .legible().opacity(words.canSkip ? 0.7 : 0)
                .padding(.trailing, interface.layout.margin).padding(.bottom, 40 * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .animation(.easeOut(duration: 0.8), value: words.canSkip)
                .allowsHitTesting(false)
        }
    }
}
