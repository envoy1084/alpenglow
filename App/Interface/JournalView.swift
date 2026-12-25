import EngineCore
import SwiftUI
import simd

/// The wall of the boathouse: a print for each trip, the newest first.
struct JournalView: View {
    let director: Director
    @Environment(\.textScale) private var scale
    private var interface: Interface { director.interface }

    var body: some View {
        let layout = interface.layout
        let days = director.days
        ZStack(alignment: .topLeading) {
            SideShade(reach: 0.5 * max(1, scale / layout.fit))
            TableView(interface: interface, view: .wall) { spots in prints(days, spots) }
            VStack(alignment: .leading, spacing: 0) {
                Text("Journal").font(Typeface.words(44 * scale, 480)).padding(.bottom, 40 * scale)
                    .accessibilityAddTraits(.isHeader)
                if days.indices.contains(interface.row) {
                    chosen(days[interface.row])
                } else {
                    Text("Nothing here yet.").font(Typeface.words(25 * scale, 480))
                    words("Every trip leaves a picture on this wall.").padding(.top, 10 * scale)
                }
                Spacer(minLength: 20 * scale)
                ForEach(totals, id: \.self) { line in words(line).padding(.bottom, 6 * scale) }
            }
            .frame(width: 400 * scale, alignment: .leading)
            .padding(.leading, layout.margin).padding(.top, (PageLayout.top - 8) * layout.fit)
            .padding(.bottom, (PageLayout.foot + 4) * layout.fit)
        }
    }

    private func words(_ line: String) -> some View {
        Text(line).font(Typeface.words(20 * scale, 480)).lineSpacing(4 * scale)
            .foregroundStyle(Palette.words.opacity(0.84)).fixedSize(horizontal: false, vertical: true)
    }

    private func chosen(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 7 * scale) {
            Text(day.from.prefix(1).uppercased() + day.from.dropFirst()).font(Typeface.words(40 * scale, 560))
                .foregroundStyle(Palette.chosen).lineLimit(1).minimumScaleFactor(0.5)
            words(DayView.date(day))
            words(day.words).padding(.top, 10 * scale)
            words("\(interface.settings.ride.units.distance(day.distance)), \(DayView.time(day.time))")
        }
    }

    /// The print in focus is held in the light. Each of them can be pointed at.
    private func prints(_ days: [Day], _ spots: TableSpots) -> some View {
        let first = interface.row / PrintSheet.count * PrintSheet.count
        return ForEach(Array(days.enumerated().dropFirst(first).prefix(PrintSheet.count)), id: \.element.id) {
            index, _ in
            let edge = spots.outline(Boathouse.prints[index - first], half: SIMD2(0.192, 0.132))
            ZStack {
                if index == interface.row {
                    edge.stroke(Palette.warm, lineWidth: 2.4 * scale)
                        .shadow(color: Color(hex: 0xFFAA5A).opacity(0.9), radius: 14 * scale)
                }
            }
            .contentShape(edge)
            .onHover { if $0 { director.hover(index) } }
            .onTapGesture { director.press(index) }
            .accessibilityElement().accessibilityLabel("Day \(index + 1)").accessibilityAddTraits(.isButton)
        }
    }

    private var totals: [String] {
        let progress = interface.progress
        guard progress.trips > 0 else { return [] }
        let far = interface.settings.ride.units.distance(progress.distance)
        var all = [progress.trips == 1 ? "One trip, \(far)." : "\(progress.trips) trips, \(far) in all."]
        let missing = interface.marks.filter { !$0.isPeak && !progress.places.contains($0.name) }.map(\.name)
        all.append(
            missing.isEmpty
                ? "You have been to every place round the lake." : "Still to find: \(missing.formatted()).")
        return all
    }
}
