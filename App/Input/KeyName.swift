import Carbon.HIToolbox
import EngineMac
import Foundation

extension Key {
    /// What is printed on the key on the keyboard in use, so a Swiss keyboard shows Y where a US one shows Z.
    var label: String {
        switch self {
        case .space: return "Space"
        case .tab: return "Tab"
        case .enter: return "Return"
        case .escape: return "Esc"
        case .delete: return "Delete"
        case .shift, .rightShift: return "Shift"
        case .control, .rightControl: return "Control"
        case .option, .rightOption: return "Option"
        case .capsLock: return "Caps"
        case .left: return "←"
        case .right: return "→"
        case .up: return "↑"
        case .down: return "↓"
        default: return printed ?? "Key \(rawValue)"
        }
    }

    private var printed: String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let layout = CFDataGetBytePtr(data) else { return nil }
        var dead: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = layout.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) {
            UCKeyTranslate(
                $0, rawValue, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, characters.count, &length, &characters)
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }
}
