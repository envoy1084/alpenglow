import SwiftUI

/// The camera's settings beside the stopped moment. The panel can step out of the picture.
struct PhotoView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        // Values live in the scene. The version tells this view that one changed.
        let _ = interface.panelVersion
        ZStack(alignment: .bottomTrailing) {
            PageView(director: director, page: .photo)
            PrintPile(prints: interface.prints, isCalm: interface.settings.reading.reduceMotion)
                .padding(.leading, interface.layout.margin + 330 * scale)
                .padding(.bottom, (PageLayout.foot + 26) * interface.layout.fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            HStack(spacing: 24 * scale) {
                ForEach(help) { hint in
                    HStack(spacing: 6 * scale) {
                        ForEach(hint.glyphs, id: \.self) { GlyphView(glyph: $0, size: 15 * scale) }
                        Text(hint.label).font(Typeface.words(17.5 * scale, 540)).fixedSize()
                    }
                }
            }
            .legible().allowsHitTesting(false)
            .padding(.trailing, 60 * interface.layout.fit)
            .padding(.bottom, (PageLayout.foot + 6) * interface.layout.fit)
        }
        .opacity(interface.panelShown ? 1 : 0)
        .animation(.easeOut(duration: 0.2), value: interface.panelShown)
    }

    private var help: [Interface.Hint] {
        if interface.pad != nil {
            return [
                interface.hint([.left], "Move"), interface.hint([.lookLeft], "Turn"),
                interface.hint([.back, .forward], "Down, up"), interface.hint([.camera], "Hide panel"),
            ]
        }
        let keys: [Action] = [.forward, .left, .back, .right]
        return [
            interface.hint(keys, "Move"), interface.hint([.leanLeft, .leanRight], "Down, up"),
            Interface.Hint(glyphs: [.symbol("computermouse")], label: "Turn"),
            interface.hint([.readouts], "Hide panel"),
        ]
    }
}
