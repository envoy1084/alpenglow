import SwiftUI

/// The camera's settings beside the stopped moment. The panel can step out of the picture.
struct PhotoView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            HStack(spacing: 22 * scale) {
                ForEach(help) { hint in
                    HStack(spacing: 6 * scale) {
                        ForEach(hint.glyphs, id: \.self) { GlyphView(glyph: $0, size: 12.5 * scale) }
                        Text(hint.label).font(Typeface.plain(17 * scale)).fixedSize()
                    }
                }
            }
            .legible()
            .padding(.leading, 64 * scale).padding(.bottom, 34 * scale)
            Spacer(minLength: 0)
            // Values live in the scene. The version tells this view that one changed.
            let _ = interface.panelVersion
            PanelView(director: director, page: .photo)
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
