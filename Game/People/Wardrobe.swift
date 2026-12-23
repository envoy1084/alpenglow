import EngineCore
import simd

/// Picks skin, hair and summer colours for one person.
enum Wardrobe {
    private static let skins: [UInt32] = [0xE8BFA4, 0xDDAE8F, 0xCF9A78, 0xB9805C, 0x8F5C3E, 0x5E3A28]
    private static let hairs: [UInt32] = [0x2A1D16, 0x3E2A1D, 0x5B3D28, 0x8A6640, 0xB08E5C, 0x1A1514, 0x6E3A22]
    private static let grey: [UInt32] = [0xA8A49C, 0xC9C5BC, 0x7C7770]
    private static let tops: [UInt32] = [
        0xE9E6DE, 0xC8D6DF, 0x3F5F7F, 0xB5483A, 0x6F8F72, 0xE3B84F, 0x2F3438, 0xD98F7A, 0x7FA7B8, 0x8C7AA0,
        0xF1EDE4,
    ]
    private static let bottoms: [UInt32] = [0x9C8B6E, 0x39424E, 0x5C6B7A, 0xC9BDA3, 0x4A4F45, 0x2B2D31, 0x7A6A55]
    private static let bathing: [UInt32] = [0x1F3F66, 0xB23A48, 0x1C1D22, 0x2D7F83, 0xE07A3F]
    private static let shoes: [UInt32] = [0xE6E3DC, 0x3A3B3E, 0x6B4A33, 0x8A8F96]

    private static func linear(_ hex: UInt32) -> V3 {
        let c = V3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255
        return V3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2))
    }

    /// Colour and roughness by `Figure.Kind`. Above 1 the top is striped.
    static func colors(_ who: String, _ seed: inout Seed) -> [V4] {
        func pick(_ list: [UInt32]) -> V3 {
            linear(list[min(list.count - 1, Int(seed.next() * Float(list.count)))])
        }
        let skin = pick(skins)
        let dark = skin.x < 0.35
        var hair = who == "elder" || who == "stout" ? pick(grey) : pick(hairs)
        if dark { hair = linear(0x1A1514) }
        var top = V4(pick(tops), 0.95)
        if seed.next() < 0.25 { top.w += 1 }
        var bottom = V4(pick(bottoms), 1)
        var hat = V4(pick([0xD9C79A, 0xE8E2D2, 0x34506B, 0x8B3A34]), 0.8)
        var trim = V4(pick([0x2B2D31, 0x7A3A2E, 0x2F4A5C]), 0.7)
        switch who {
        case "captain":
            top = V4(linear(0xF2F1EC), 0.8)
            bottom = V4(linear(0x1B2230), 0.8)
            hat = V4(linear(0xF2F1EC), 0.6)
            trim = V4(linear(0x14161B), 0.4)
        case "swimmer", "bather": bottom = V4(pick(bathing), 0.6)
        case "paddler", "rower": trim = V4(pick([0xD8452B, 0xE0A526, 0x2F7F8C]), 0.7)
        default: break
        }
        return [
            V4(skin, 0.60), V4(hair * 0.7, 0.6), V4(pick([0x4A6B7A, 0x5B3D28, 0x3B2A1E, 0x5F7355]), 0.1),
            V4(hair, 0.72),
            top, bottom, V4(pick(shoes), 0.7), V4(linear(0xD8D5CC), 0.8), hat, trim,
            V4(linear(0x26282B), 0.75),
        ]
    }
}
