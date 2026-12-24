import SwiftUI

/// The trip stands still and stays in sight. Everything else is one step away.
struct PauseView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        let rows = MenuBook(director: director).rows(.pause)
        let fit = interface.layout.fit
        // Every row shows, also in large text.
        let height = min(
            42 * scale, (interface.size.height - 180 * fit - 140 * scale) / Double(max(1, rows.count)))
        VStack(alignment: .leading, spacing: 0) {
            Text("Paused").font(Typeface.plain(46 * fit, .light)).tracking(-0.8 * fit)
                .accessibilityAddTraits(.isHeader)
            Text(trip).font(Typeface.plain(18.5 * scale)).monospacedDigit().foregroundStyle(Palette.shade)
                .padding(.top, 4 * scale).padding(.bottom, 24 * scale)
            ForEach(rows.indices, id: \.self) { index in
                if rows[index].apart { Color.clear.frame(height: 16 * scale) }
                row(rows[index], height, lit: interface.row == index)
                    .onHover { if $0 { interface.point(at: index) } }
            }
            Spacer(minLength: 0)
            if rows.indices.contains(interface.row) {
                Text(rows[interface.row].note).font(Typeface.plain(18.5 * scale))
                    .frame(maxWidth: 380 * scale, alignment: .leading)
            }
        }
        .padding(.leading, 72 * scale).padding(.vertical, 52 * fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            LinearGradient(
                stops: [
                    .init(color: Palette.ink.opacity(0.88), location: 0),
                    .init(color: Palette.ink.opacity(0.66), location: 0.24),
                    .init(color: .clear, location: min(0.9, 0.52 * scale)),
                ], startPoint: .leading, endPoint: .trailing)
        }
    }

    private var trip: String {
        let readout = interface.readout
        return
            "\(interface.settings.ride.units.distance(readout.distance)) on this trip, \(MenuBook.clock(readout.hour))"
    }

    private func row(_ row: MenuRow, _ height: Double, lit: Bool) -> some View {
        Text(row.title).font(Typeface.plain(25 * scale, lit ? .medium : .regular))
            .foregroundStyle(lit ? Palette.glow : Palette.snow)
            .frame(width: 320 * scale, height: height, alignment: .leading)
            .padding(.horizontal, 14 * scale)
            .background(RoundedRectangle(cornerRadius: 7 * scale).fill(lit ? Palette.lit : .clear))
            .padding(.leading, -14 * scale)
            .contentShape(Rectangle())
            .onTapGesture { director.step(.choose) }
            .accessibilityAddTraits(lit ? [.isButton, .isSelected] : .isButton)
    }
}
