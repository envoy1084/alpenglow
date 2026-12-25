import AppKit
import SwiftUI

/// The dark boathouse. Its doors open as far as the game has loaded, and the first live picture goes on from there.
struct LoadingView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale
    @State private var line = Self.lines.randomElement()!

    /// How far the doors stand open when everything is loaded.
    static let ajar: Float = 0.3
    /// Taken in the game by Art/Interface/doors.sh, from shut to ajar.
    private static let pictures: [NSImage] = (0..<9).compactMap {
        Bundle.main.image(forResource: "Doors\($0).jpg")
    }
    private static let lines = [
        "In the morning the lake is still. The wind comes after noon.",
        "Turn from the hips. The arms only hold the paddle.",
        "Listen for the steamer. Its waves reach the shore a minute later.",
        "Lean to one side, and the boat turns to the other.",
        "The water is green from rock dust that the glaciers send down.",
        "A red lamp on the shore blinks before a storm. Stay close to land then.",
        "Let the boat glide between two strokes.",
    ]

    var body: some View {
        let share = max(0, min(1, interface.loaded)) * Double(max(1, Self.pictures.count - 1))
        ZStack {
            Palette.ink
            // Always as tall as the window, as the lens of the live picture is.
            GeometryReader { space in
                ForEach(Array(Self.pictures.enumerated()), id: \.offset) { index, picture in
                    Image(nsImage: picture).resizable().scaledToFill()
                        .frame(width: space.size.width, height: space.size.height).clipped()
                        .opacity(index == 0 ? 1 : max(0, min(1, share - Double(index) + 1)))
                }
            }
            .animation(interface.isStill ? nil : .easeInOut(duration: 1.1), value: interface.loaded)
            Text(interface.failure ?? line).font(Typeface.words(22 * scale, 480))
                .foregroundStyle(Palette.words.opacity(0.84)).legible()
                .padding(.leading, interface.layout.margin).padding(.bottom, 58 * interface.layout.fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }
}

/// The doors swing wide, and the name catches the light for a moment.
struct TitleView: View {
    let interface: Interface
    @State private var isLit = false

    var body: some View {
        let fit = interface.layout.fit
        Wordmark(size: 150 * fit)
            .shadow(color: Color(hex: 0xFFAA5A).opacity(0.35), radius: 40 * fit)
            .opacity(isLit || interface.isStill ? 1 : 0)
            .padding(.leading, interface.layout.margin - 6 * fit).padding(.top, 300 * fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onAppear { withAnimation(.easeOut(duration: 1.7).delay(0.5)) { isLit = true } }
    }
}
