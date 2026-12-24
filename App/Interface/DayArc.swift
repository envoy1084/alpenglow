import SwiftUI

/// The way of the sun over this day. The player drags it to the hour they want.
struct DayArc: View {
    let hour: Float
    let dayOfYear: Float
    let lit: Bool
    let set: (Float) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 4 * scale) {
            HStack(alignment: .firstTextBaseline, spacing: 12 * scale) {
                Text(MenuBook.clock(hour)).font(Typeface.plain(25 * scale, lit ? .medium : .regular))
                    .monospacedDigit()
                    .foregroundStyle(lit ? Palette.glow : Palette.snow)
                Text(light).font(Typeface.plain(17.5 * scale)).opacity(0.88)
            }
            GeometryReader { space in
                let size = space.size
                ZStack(alignment: .topLeading) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: line(size)))
                        path.addLine(to: CGPoint(x: size.width, y: line(size)))
                    }
                    .stroke(Palette.snow.opacity(0.4), lineWidth: 1)
                    way(size).stroke(Palette.snow.opacity(0.35), style: StrokeStyle(lineWidth: 1.4, dash: [2, 5]))
                    way(size).stroke(Palette.snow, lineWidth: 1.8 * scale)
                        .mask(alignment: .top) { Rectangle().frame(height: line(size)) }
                    if let rise = crossing(from: 0, to: 12) { tick(rise, size) }
                    if let down = crossing(from: 12, to: 24) { tick(down, size) }
                    Circle().fill(height(hour) > 0 ? Palette.glow : Palette.shade)
                        .frame(width: 17 * scale, height: 17 * scale)
                        .shadow(color: Palette.glow.opacity(height(hour) > 0 ? 0.9 : 0), radius: 9 * scale)
                        .offset(x: x(hour, size) - 8.5 * scale, y: y(hour, size) - 8.5 * scale)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged {
                        let share = Float($0.location.x / max(1, size.width))
                        set(min(23.75, max(0, (share * 24 * 4).rounded() / 4)))
                    })
            }
        }
        .padding(.vertical, 6 * scale)
    }

    /// Sine of the sun's height over the horizon.
    private func height(_ hour: Float) -> Float {
        var day = Weather()
        day.hour = hour
        day.dayOfYear = dayOfYear
        return day.sun.y
    }

    /// Where the horizon lies in the drawing.
    private func line(_ size: CGSize) -> Double { size.height * 0.70 }
    private func x(_ hour: Float, _ size: CGSize) -> Double { size.width * Double(hour) / 24 }
    private func y(_ hour: Float, _ size: CGSize) -> Double {
        line(size) - Double(height(hour)) * size.height * 0.70
    }

    private func way(_ size: CGSize) -> Path {
        Path { path in
            for step in 0...96 {
                let hour = Float(step) / 4
                let point = CGPoint(x: x(hour, size), y: y(hour, size))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }

    /// The hour at which the sun passes the horizon.
    private func crossing(from: Float, to: Float) -> Float? {
        var (low, high) = (from, to)
        guard (height(low) > 0) != (height(high) > 0) else { return nil }
        for _ in 0..<12 {
            let middle = (low + high) / 2
            if (height(middle) > 0) == (height(low) > 0) { low = middle } else { high = middle }
        }
        return low
    }

    private func tick(_ hour: Float, _ size: CGSize) -> some View {
        Text(MenuBook.clock(hour)).font(Typeface.plain(15 * scale)).monospacedDigit().opacity(0.88).fixedSize()
            .frame(width: 60 * scale)
            .offset(x: x(hour, size) - 30 * scale, y: line(size) + 7 * scale)
    }

    private var light: String {
        let sun = height(hour)
        let isMorning = hour < 12
        return sun < -0.15
            ? "Night, by the moon"
            : sun < 0
                ? (isMorning ? "First light" : "Dusk")
                : sun < 0.16
                    ? (isMorning ? "Sunrise light" : "Sunset light")
                    : sun < 0.5 ? (isMorning ? "Morning" : "Low sun") : "High sun"
    }
}
