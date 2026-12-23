import SwiftUI

/// Everything drawn over the picture.
struct RootView: View {
    let director: Director
    private var interface: Interface { director.interface }

    /// Size of text and spacing for a window. Laid out for 1386 by 900 points.
    static func fit(_ window: CGSize) -> Double {
        min(1.5, max(0.6, min(window.height / 900, window.width / 1386)))
    }

    var body: some View {
        GeometryReader { space in
            let fit = Self.fit(space.size)
            ZStack {
                switch interface.stage {
                case .loading: LoadingView(interface: interface).transition(.opacity)
                case .title: TitleView(interface: interface).transition(.opacity)
                case .menu, .paused: MenuView(director: director).transition(.opacity)
                case .playing: WaterView(interface: interface).transition(.opacity)
                case .photo: PhotoView(director: director).transition(.opacity)
                }
                NoticeView(notice: interface.notice)
                ShutterBlink(pictures: interface.pictures)
            }
            .frame(width: space.size.width, height: space.size.height)
            .environment(\.textScale, fit * Double(interface.settings.reading.text))
            .environment(\.solidGround, interface.settings.reading.highContrast)
            .environment(\.captionGround, interface.settings.reading.subtitleBacking)
            .environment(\.captionScale, Double(interface.settings.reading.subtitleSize))
            .animation(
                .easeInOut(duration: interface.settings.reading.reduceMotion ? 0.2 : 0.6), value: interface.stage)
        }
        .foregroundStyle(Palette.snow)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

/// The last light creeps along the skyline of the lake while the world loads.
struct LoadingView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale
    @State private var lit = 0.0

    var body: some View {
        ZStack {
            Palette.ink
            VStack(spacing: 44 * scale) {
                ZStack {
                    if let skyline = interface.skyline {
                        Ridge(skyline: skyline, centre: 1.05, span: 2.7, rise: 0.66)
                            .stroke(Palette.shade.opacity(0.35), lineWidth: 1)
                        Ridge(skyline: skyline, centre: 1.05, span: 2.7, rise: 0.66)
                            .trim(from: 0, to: lit)
                            .stroke(Palette.glow, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                            .shadow(color: Palette.glow.opacity(0.7), radius: 9)
                    }
                }
                .frame(height: 210 * scale)
                Wordmark(size: 58 * scale)
                Text(interface.failure ?? "Carrying the boat to the water")
                    .font(Typeface.plain(16 * scale)).foregroundStyle(Palette.snow.opacity(0.72))
                    .multilineTextAlignment(.center).frame(maxWidth: 520 * scale)
            }
            .padding(.horizontal, 60)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 6)) { lit = 0.94 }
        }
    }
}

struct TitleView: View {
    let interface: Interface
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * scale) {
            Spacer()
            Wordmark(size: 132 * scale).legible()
            HStack(spacing: 10 * scale) {
                if interface.pad != nil {
                    ForEach(interface.glyphs(.sprint), id: \.self) { GlyphView(glyph: $0, size: 15 * scale) }
                    Text("to begin")
                } else {
                    Text("Press any key")
                }
            }
            .font(Typeface.plain(19 * scale)).foregroundStyle(Palette.snow.opacity(0.88)).legible()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 84 * scale).padding(.bottom, 84 * scale)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, Palette.ink.opacity(0.62)], startPoint: .top, endPoint: .bottom)
                .frame(height: 420 * scale)
        }
    }
}

struct NoticeView: View {
    let notice: String?
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack {
            if let notice {
                Text(notice).font(Typeface.plain(17 * scale)).legible().padding(.top, 116 * scale)
                    .transition(.opacity)
            }
            Spacer()
        }
        .animation(.easeOut(duration: 0.3), value: notice)
    }
}

/// The picture goes dark for a moment when the shutter opens.
struct ShutterBlink: View {
    let pictures: Int
    @State private var dark = 0.0

    var body: some View {
        Color.black.opacity(dark).allowsHitTesting(false)
            .onChange(of: pictures) {
                dark = 0.85
                withAnimation(.easeOut(duration: 0.45)) { dark = 0 }
            }
    }
}
