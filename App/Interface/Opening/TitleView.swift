import SwiftUI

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
