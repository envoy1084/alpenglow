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
                case .menu, .paused:
                    if let page = interface.page { PageView(director: director, page: page).transition(.opacity) }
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

/// The open page and what stands beside it.
struct PageView: View {
    let director: Director
    let page: Interface.Page
    @Environment(\.textScale) private var scale

    var body: some View {
        ZStack(alignment: .topTrailing) {
            switch page {
            case .main: MainMenuView(director: director).transition(.opacity)
            case .pause: PauseView(director: director).transition(.opacity)
            default:
                if page.turnsBoat { TurningView(director: director) }
                LinearGradient(colors: [.clear, Palette.ink.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 130 * scale).frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
                beside.frame(maxWidth: .infinity, maxHeight: .infinity)
                PanelView(director: director, page: page).transition(.opacity)
                FootView(director: director, page: page)
                    .padding(.leading, 64 * scale).padding(.bottom, 34 * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .animation(.easeOut(duration: 0.24), value: page)
    }

    @ViewBuilder private var beside: some View {
        switch page {
        case .boat(let part): BoatView(director: director, page: part).allowsHitTesting(false)
        case .controls(.strokes): StrokeView(director: director)
        default: Color.clear
        }
    }
}

/// Takes the drag that walks round the boat.
private struct TurningView: View {
    let director: Director
    @State private var before = CGSize.zero

    var body: some View {
        Color.clear.contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { drag in
                        let step = SIMD2(
                            Float(before.width - drag.translation.width),
                            Float(before.height - drag.translation.height))
                        before = drag.translation
                        director.scene?.camera.menu.turn(step * 0.0035)
                    }
                    .onEnded { _ in before = .zero })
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
