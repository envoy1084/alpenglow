import EngineCore
import Foundation
import GameController
import Observation
import simd

/// What is on screen over the picture. Views read it, the director writes it.
@MainActor @Observable
final class Interface {
    enum Stage { case loading, title, menu, playing, paused, photo }

    enum Page: Hashable {
        case main, places, tour, settings, page(SettingPage), boat, outfit(OutfitPage), credits, pause, photo
        case controls, bindings(Bindings.Device), keys(Action.Group, Bindings.Device)
    }

    /// A key or button with what it does.
    struct Hint: Equatable, Identifiable {
        enum Glyph: Hashable {
            case key(String)
            case symbol(String)
        }
        let glyphs: [Glyph]
        let label: String
        var id: String { label }
    }

    struct Readout: Equatable {
        var speed: Float = 0
        var distance: Float = 0
        /// Compass heading in radians.
        var heading: Float = 0
        /// Compass bearing and metres to the next lantern.
        var next: SIMD2<Float>?
        var place = SIMD2<Float>.zero
        var hour: Float = 12
        var skegDown = false
        /// Name of the stroke in advanced controls, and how hard it pulls.
        var stroke: String?
    }

    struct Name: Equatable {
        let title: String
        let note: String
    }

    var stage = Stage.loading
    /// The open page is the last one. Going back closes it.
    var pages: [Page] = []
    /// Row in focus for each open page.
    var focus: [Int] = []
    /// One of the places for keys that an action has.
    struct Slot: Equatable {
        let action: Action
        let device: Bindings.Device
        let place: Int
    }
    /// The place that waits for a new key.
    var binding: Slot?
    /// Which of its two places the row in focus shows as chosen.
    var place = 0
    /// Seconds until a change to the display goes back by itself.
    var trialLeft: Int?

    var settings = Settings()
    var bindingSets = BindingSets()
    var outfits = OutfitBook()
    var bindings: Bindings { bindingSets[settings.controlMode] }
    var machine = SettingRow.Machine()
    /// The controller in use, if there is one.
    var pad: GCExtendedGamepad?
    var credits: [CreditSection] = []

    var skyline: Skyline?
    var failure: String?

    var readout = Readout()
    var readoutsShown = false
    var hints: [Hint] = []
    var name: Name?
    var caption: String?
    var notice: String?
    /// The photo panel can step out of the picture.
    var panelShown = true
    /// Rises when a value in the photo panel changes.
    var panelVersion = 0
    /// Rises with every picture taken, for the shutter blink.
    var pictures = 0

    var page: Page? { pages.last }
    var row: Int { focus.last ?? 0 }

    /// Glyphs for the device in the player's hands.
    func glyphs(_ action: Action) -> [Hint.Glyph] {
        guard let pad else { return keyGlyphs(action) }
        if let trigger = bindings.triggers(action, .pad).first { return [trigger.glyph(pad)] }
        // What has no button of its own is made of two others.
        let together: [Action: [Action]] = [
            .roll: [.leanLeft, .leanRight], .braceLeft: [.brace, .leanLeft], .braceRight: [.brace, .leanRight],
            .sideLeft: [.sideways, .pullLeft], .sideRight: [.sideways, .pullRight],
        ]
        let parts = (together[action] ?? []).map { bindings.triggers($0, .pad).first }
        guard !parts.isEmpty, !parts.contains(nil) else { return keyGlyphs(action) }
        return parts.compactMap { $0?.glyph(pad) }
    }

    private func keyGlyphs(_ action: Action) -> [Hint.Glyph] {
        bindings.triggers(action, .hands).prefix(1).map { $0.glyph(nil) }
    }

    func hint(_ actions: [Action], _ label: String) -> Hint {
        var all: [Hint.Glyph] = []
        for glyph in actions.flatMap(glyphs) where !all.contains(glyph) { all.append(glyph) }
        return Hint(glyphs: all, label: label)
    }

    // Assigning an equal value would still redraw the views, sixty times a second.
    func setCaption(_ next: String?) { if caption != next { caption = next } }
    func setHints(_ next: [Hint]) { if hints != next { hints = next } }

    func open(_ page: Page, at row: Int = 0) {
        pages.append(page)
        focus.append(row)
    }

    func show(_ page: Page?) {
        pages = page.map { [$0] } ?? []
        focus = page == nil ? [] : [0]
        binding = nil
    }

    func close() {
        _ = pages.popLast()
        _ = focus.popLast()
    }

    func point(at row: Int) {
        guard !focus.isEmpty, focus[focus.count - 1] != row else { return }
        focus[focus.count - 1] = row
    }
}
