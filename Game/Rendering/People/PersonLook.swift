import EngineCore
import simd

/// Mirrors `Look` in Shaders/People/Person.metal.
struct PersonLook {
    /// Linear colour, w: which kind of surface.
    var color: V4
    /// Colour on the other side of a seam, w: strength of the weave.
    var trim: V4
    /// Roughness, repeats of the weave per metre, fuzz, height above the lake up to which it is wet.
    var finish: V4

    enum Kind: Float {
        case skin = 0
        case cloth, hard, hair, eye, steel, sheet, knit, dial
    }

    static func made(_ name: String) -> (PersonLook, map: String) {
        func linear(_ hex: UInt32) -> V3 {
            let c = V3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255
            return V3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2))
        }
        func cloth(
            _ color: UInt32, _ trim: UInt32, _ map: String, repeats: Float, roughness: Float = 0.7,
            fuzz: Float = 0.1,
            weave: Float = 0.8, wet: Float = 0.24
        ) -> (PersonLook, map: String) {
            (
                PersonLook(
                    color: V4(linear(color), Kind.cloth.rawValue), trim: V4(linear(trim), weave),
                    finish: V4(roughness, repeats, fuzz, wet)), map
            )
        }
        func plain(
            _ kind: Kind, _ color: UInt32, _ roughness: Float, _ map: String, painted: Bool = false
        ) -> (PersonLook, map: String) {
            (
                PersonLook(
                    color: V4(linear(color), kind.rawValue),
                    trim: V4(linear(color), kind == .hair ? (painted ? 1 : 0) : 0.4),
                    finish: V4(roughness, 30, 0, 0.24)), map
            )
        }
        switch name {
        case "Face", "Scalp", "Hands", "Arms": return plain(.skin, 0xFFFFFF, 0.46, name)
        case "Shirt":
            var (look, map) = cloth(
                0xA3A8A6, 0x8E9593, "Jersey", repeats: 24, roughness: 0.9, fuzz: 0.24, weave: 0.5, wet: 0.27)
            look.color.w = Kind.knit.rawValue
            return (look, map)
        case "Jacket":
            return cloth(
                0x23525C, 0x1B424B, "Shell", repeats: 7, roughness: 0.7, fuzz: 0.05, weave: 0.9, wet: 0.27)
        case "Cuff": return cloth(0x1B1D20, 0x1B1D20, "Jersey", repeats: 26, roughness: 0.84, fuzz: 0.2)
        case "Vest": return cloth(0x253F51, 0x1C3044, "Cordura", repeats: 16, roughness: 0.78)
        case "VestSide": return cloth(0x15232B, 0x15232B, "Cordura", repeats: 16, roughness: 0.8)
        case "Piping", "Webbing", "Zip": return cloth(0x1F2124, 0x1F2124, "Webbing", repeats: 40, roughness: 0.66)
        case "Glove": return plain(.hard, 0x1E2124, 0.8, "Jersey")
        case "Trousers": return cloth(0x273338, 0x141B22, "Ripstop", repeats: 12)
        case "Shoe": return cloth(0x24282A, 0x141718, "Jersey", repeats: 22)
        case "Reflector": return cloth(0xC9CEC3, 0x858E94, "Webbing", repeats: 32, roughness: 0.38)
        case "Loop": return cloth(0xC23A22, 0xC23A22, "Webbing", repeats: 40, roughness: 0.66)
        case "Neoprene":
            var (look, map) = cloth(
                0x282B30, 0x282B30, "Jersey", repeats: 20, roughness: 0.82, fuzz: 0.22, wet: 0.21)
            look.color.w = Kind.sheet.rawValue
            return (look, map)
        case "ShirtFloor", "JacketFloor":
            return cloth(0x4A4D4C, 0x4A4D4C, "Jersey", repeats: 20, roughness: 0.9, fuzz: 0.1)
        case "Cap": return cloth(0x4A595C, 0x4A595C, "Twill", repeats: 26, roughness: 0.88, fuzz: 0.16)
        case "Peak": return cloth(0x28393E, 0x28393E, "Twill", repeats: 26, roughness: 0.88, fuzz: 0.16)
        case "Tear": return plain(.hard, 0x9A7466, 0.22, "Jersey")
        case "Gums": return plain(.hard, 0x6E2A26, 0.3, "Jersey")
        case "Down", "ArmHair": return plain(.hair, 0x5A4532, 0.5, "Hair", painted: true)
        case "Beard": return plain(.hair, 0x43372C, 0.6, "Hair", painted: true)
        case "Hair": return plain(.hair, 0x302923, 0.42, "Hair")
        case "Brows": return plain(.hair, 0x46362A, 0.5, "Hair")
        case "Lashes": return plain(.hair, 0x1E1712, 0.5, "Hair")
        case "Eye": return plain(.eye, 0xFFFFFF, 0.08, "Jersey")
        // A mirror coating over dark glass.
        case "Lens": return plain(.steel, 0x5E5648, 0.055, "Jersey")
        case "Frame": return plain(.hard, 0x15171A, 0.36, "Jersey")
        case "Strap": return plain(.hard, 0x16181B, 0.55, "Jersey")
        case "Case": return plain(.steel, 0xA9ACB0, 0.24, "Jersey")
        case "Bezel": return plain(.hard, 0x0C1420, 0.16, "Jersey")
        // Under glass, so it shines like it.
        case "Dial": return plain(.dial, 0x0A0D12, 0.06, "Jersey")
        case "Lume": return plain(.hard, 0xC9D6C4, 0.5, "Jersey")
        case "Steel": return plain(.steel, 0xB8BABD, 0.32, "Jersey")
        case "Teeth": return plain(.hard, 0x8C7865, 0.45, "Jersey")
        default: return plain(.hard, 0x1C1E21, name == "Rubber" ? 0.5 : 0.42, "Jersey")
        }
    }

    /// The colours the player chose in place of the ones the parts came with. Seams stay darker than the cloth.
    func dressed(_ name: String, in clothes: Outfit) -> PersonLook {
        let paints: [String: (Paint, Float)] = [
            "Shirt": (clothes.shirt, 1), "Jacket": (clothes.shirt, 1), "Vest": (clothes.vest, 1),
            "Cap": (clothes.cap, 1),
            "Peak": (clothes.cap, 0.55),
        ]
        guard let (paint, share) = paints[name], paint != .asMade else { return self }
        // Cloth swallows more light than varnish of the same colour.
        let color = paint.linear * 0.68 * share
        var look = self
        look.color = V4(color, look.color.w)
        look.trim = V4(color * 0.5, look.trim.w)
        return look
    }
}
