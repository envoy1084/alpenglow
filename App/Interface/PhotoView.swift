import SwiftUI

/// The camera's settings beside the stopped moment.
struct PhotoView: View {
    static let width = 400.0
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            HStack(spacing: 24 * scale) {
                ForEach(help) { HintView(hint: $0) }
            }
            .padding(34 * scale)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 0) {
                Text("Photo").font(Typeface.plain(34 * scale, .light)).padding(.bottom, 20 * scale)
                // Values live in the scene. The version tells this view that one changed.
                let _ = interface.panelVersion
                RowList(director: director, rows: PhotoBook(director: director).rows, size: 17)
            }
            .padding(.leading, 52 * scale).padding(.trailing, 34 * scale).padding(.vertical, 40 * scale)
            .frame(width: Self.width * scale)
            .frame(maxHeight: .infinity)
            .background(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0), .init(color: Palette.ink.opacity(0.62), location: 0.22),
                        .init(color: Palette.ink.opacity(0.72), location: 1),
                    ], startPoint: .leading, endPoint: .trailing))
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
            Interface.Hint(glyphs: [.symbol("computermouse")], label: "Drag to turn"),
            interface.hint([.readouts], "Hide panel"),
        ]
    }
}
