import CoreText
import SwiftUI

/// Colours of lamplight on old wood: warm dark behind the words, and the lamp itself where the hand is.
enum Palette {
    static let ink = Color(hex: 0x0B0704)
    static let words = Color(hex: 0xEEE4D6)
    /// What is chosen.
    static let chosen = Color(hex: 0xFFF3E2)
    /// Where the lamp shines.
    static let warm = Color(hex: 0xFFCF9A)
    /// What could be chosen, and words that only explain.
    static let quiet = words.opacity(0.66)

    /// The last light runs over the name of the game.
    static let alpenglow = LinearGradient(
        colors: [Color(hex: 0xF4E8D8), Color(hex: 0xFFDCB2), Color(hex: 0xFFA27A)], startPoint: .leading,
        endPoint: .trailing)
}

@MainActor
enum Typeface {
    private struct Cut: Hashable {
        let size: Double
        let weight: Double
    }
    private static var cuts: [Cut: CTFont] = [:]

    /// Makes the bundled font known to this process.
    static func register(_ resources: URL) {
        // On failure the system font takes over, which stays readable.
        CTFontManagerRegisterFontsForURL(
            resources.appendingPathComponent("Fonts/Ysabeau.ttf") as CFURL, .process, nil)
    }

    /// `weight` runs from 1 to 1000. 400 is regular, 700 is bold.
    static func words(_ size: Double, _ weight: Double = 470) -> Font { Font(cut(size, weight)) }

    /// Points that words take in one line, for things that are placed by hand.
    static func width(_ text: String, _ size: Double, _ weight: Double = 470) -> Double {
        (text as NSString).size(withAttributes: [.font: cut(size, weight) as NSFont]).width
    }

    private static func cut(_ size: Double, _ weight: Double) -> CTFont {
        let key = Cut(size: size, weight: weight)
        if let known = cuts[key] { return known }
        let axis = 0x7767_6874  // "wght"
        // Figures as tall as capitals and all of one width, so that a running number stands still.
        let figures = ["lnum", "tnum"].map {
            [kCTFontOpenTypeFeatureTag: $0, kCTFontOpenTypeFeatureValue: 1] as [CFString: Any]
        }
        let wanted = CTFontDescriptorCreateWithAttributes(
            [
                kCTFontFamilyNameAttribute: "Ysabeau", kCTFontVariationAttribute: [axis: weight],
                kCTFontFeatureSettingsAttribute: figures,
            ] as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(wanted, size, nil)
        // A window that is being pulled larger asks for a new size in every frame.
        if cuts.count > 400 { cuts = [:] }
        cuts[key] = font
        return font
    }
}

private struct TextScaleKey: EnvironmentKey { static let defaultValue = 1.0 }
private struct SolidGroundKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The player's text size times the size of the window.
    var textScale: Double {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }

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
            content.shadow(color: Palette.ink.opacity(0.6), radius: 1.2, y: 0.5)
                .shadow(color: Palette.ink.opacity(0.5), radius: 12)
        }
    }
}

extension View {
    func legible() -> some View { modifier(Legible()) }
}

struct Wordmark: View {
    let size: Double

    var body: some View {
        Text("Alpenglow").fixedSize().font(Typeface.words(size, 420)).tracking(-size * 0.012)
            .foregroundStyle(Palette.alpenglow)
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
            Text(label).font(Typeface.words(size, 650)).foregroundStyle(Palette.chosen)
                .padding(.horizontal, size * 0.5).frame(minWidth: size * 1.9, minHeight: size * 1.9)
                .background(RoundedRectangle(cornerRadius: size * 0.4).fill(Palette.ink.opacity(0.35)))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.4).strokeBorder(
                        Palette.words.opacity(0.62), lineWidth: 1.5))
        case .symbol(let name):
            Image(systemName: name).font(.system(size: size * 1.5, weight: .regular))
                .foregroundStyle(Palette.chosen)
        }
    }
}

extension Color {
    /// sRGB, as the paints are written.
    init(hex: UInt32) {
        self.init(
            red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
