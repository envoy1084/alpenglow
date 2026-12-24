import CoreText
import SwiftUI

/// Colours of the hour after sunset: ink in the valley, snow in the text, the last light where it matters.
enum Palette {
    static let ink = Color(red: 0.027, green: 0.043, blue: 0.066)
    static let snow = Color(red: 0.965, green: 0.955, blue: 0.935)
    static let glow = Color(red: 1.0, green: 0.68, blue: 0.53)
    static let shade = Color(red: 0.62, green: 0.71, blue: 0.83)
    /// Ground of the row in focus.
    static let lit = glow.opacity(0.16)

    /// The light catches the tops first, as it does on the summits.
    static let summit = LinearGradient(
        stops: [
            .init(color: Color(red: 1.0, green: 0.60, blue: 0.44), location: 0.18),
            .init(color: Color(red: 1.0, green: 0.80, blue: 0.70), location: 0.42),
            .init(color: snow, location: 0.60),
            .init(color: Color(red: 0.74, green: 0.81, blue: 0.90), location: 0.86),
        ], startPoint: .top, endPoint: .bottom)
}

enum Typeface {
    /// Makes the bundled fonts known to this process.
    static func register(_ resources: URL) {
        for name in ["Jost.ttf", "Newsreader-Italic.ttf"] {
            // On failure the system font takes over, which stays readable.
            CTFontManagerRegisterFontsForURL(
                resources.appendingPathComponent("Fonts/\(name)") as CFURL, .process, nil)
        }
    }

    static func plain(_ size: Double, _ weight: Font.Weight = .regular) -> Font {
        .custom("Jost", fixedSize: size).weight(weight)
    }

    /// Points that words take in one line, for things that are placed by hand.
    static func width(_ text: String, _ size: Double) -> Double {
        let font = NSFont(name: "Jost", size: size) ?? .systemFont(ofSize: size)
        return (text as NSString).size(withAttributes: [.font: font]).width
    }

    /// The voice of the tour.
    static func spoken(_ size: Double) -> Font { .custom("Newsreader", fixedSize: size).italic() }
}

private struct TextScaleKey: EnvironmentKey { static let defaultValue = 1.0 }

extension EnvironmentValues {
    /// The player's text size times the size of the window.
    var textScale: Double {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}

private struct SolidGroundKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The player wants high contrast: a dark ground behind words, not only a shade.
    var solidGround: Bool {
        get { self[SolidGroundKey.self] }
        set { self[SolidGroundKey.self] = newValue }
    }
}

/// Text over a moving picture needs its own shade to stay readable.
struct Legible: ViewModifier {
    @Environment(\.solidGround) private var solid

    func body(content: Content) -> some View {
        if solid {
            content.background(RoundedRectangle(cornerRadius: 5).fill(Palette.ink.opacity(0.86)).padding(-8))
        } else {
            content.shadow(color: Palette.ink.opacity(0.55), radius: 1.2, y: 0.5)
                .shadow(color: Palette.ink.opacity(0.45), radius: 12)
        }
    }
}

extension View {
    func legible() -> some View { modifier(Legible()) }
}

struct Wordmark: View {
    let size: Double

    var body: some View {
        Text("Alpenglow").fixedSize().font(Typeface.plain(size, .light)).tracking(-size * 0.022)
            .foregroundStyle(Palette.summit)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A key cap or a controller symbol.
struct GlyphView: View {
    let glyph: Interface.Hint.Glyph
    let size: Double

    var body: some View {
        switch glyph {
        case .key(let label):
            Text(label).font(Typeface.plain(size * 0.86, .medium)).foregroundStyle(Palette.snow)
                .padding(.horizontal, size * 0.42).frame(minWidth: size * 1.6, minHeight: size * 1.6)
                .background(RoundedRectangle(cornerRadius: size * 0.3).fill(Palette.ink.opacity(0.35)))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.3).strokeBorder(
                        Palette.snow.opacity(0.55), lineWidth: 1))
        case .symbol(let name):
            Image(systemName: name).font(.system(size: size * 1.45, weight: .light)).foregroundStyle(Palette.snow)
        }
    }
}
