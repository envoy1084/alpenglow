import SwiftUI

/// Everything drawn over the picture.
struct RootView: View {
    let director: Director
    private var interface: Interface { director.interface }

    var body: some View {
        GeometryReader { space in
            let fit = PageLayout.fit(space.size)
            ZStack {
                switch interface.stage {
                case .loading: LoadingView(interface: interface).transition(.opacity)
                case .title: TitleView(interface: interface).transition(.opacity)
                case .menu, .paused:
                    if let page = interface.page { PageView(director: director, page: page).transition(.opacity) }
                case .leaving: Color.clear
                case .opening: OpeningView(interface: interface).transition(.opacity)
                case .reel: ReelView(interface: interface)
                case .playing: WaterView(interface: interface).transition(.opacity)
                case .photo: PhotoView(director: director).transition(.opacity)
                }
                Color(hex: 0xFFF7EA).opacity(interface.glare).allowsHitTesting(false)
                NoticeView(notice: interface.notice)
                if let frames = interface.frames { FramesView(words: frames) }
                ShutterBlink(pictures: interface.pictures)
            }
            .frame(width: space.size.width, height: space.size.height)
            .environment(\.textScale, fit * Double(interface.settings.reading.text))
            .environment(\.windowScale, fit)
            .environment(\.solidGround, interface.settings.reading.highContrast)
            .environment(\.captionGround, interface.settings.reading.subtitleBacking)
            .environment(\.captionScale, Double(interface.settings.reading.subtitleSize))
            .animation(
                .easeInOut(duration: interface.settings.reading.reduceMotion ? 0.2 : 0.6), value: interface.stage)
        }
        .foregroundStyle(Palette.words)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

/// Takes the drag that walks round the boat.
struct TurningView: View {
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

/// For those who count.
private struct FramesView: View {
    let words: String
    @Environment(\.textScale) private var scale

    var body: some View {
        Text(words).font(Typeface.words(17 * scale, 600)).legible().padding(22 * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).allowsHitTesting(false)
    }
}

struct NoticeView: View {
    let notice: String?
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack {
            if let notice {
                Text(notice).font(Typeface.words(21 * scale, 540)).legible().padding(.top, 116 * scale)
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
