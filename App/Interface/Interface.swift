import EngineCore
import Foundation
import GameController
import Observation
import simd

/// What is on screen over the picture. Views read it, the director writes it.
@MainActor @Observable
final class Interface {
    /// `leaving` is the way from the boathouse to the water.
    enum Stage { case loading, title, menu, leaving, opening, reel, playing, paused, photo }

    enum Page: Hashable {
        case main, trip(Trip), map, boat, journal, day(Date), credits, pause, photo, find, question
        case settings(SettingPage), keys(KeyPage)

        /// The pages that share one heading, in the order of their tabs. Empty for a page on its own.
        var tabs: [Page] {
            switch self {
            case .trip: Trip.allCases.map(Page.trip)
            case .settings(let page) where SettingPage.tabs.contains(page): SettingPage.tabs.map(Page.settings)
            case .keys: KeyPage.allCases.map(Page.keys)
            default: []
            }
        }

        /// Rows on the left, beside a live picture.
        var isList: Bool {
            switch self {
            case .settings, .keys, .boat, .find, .photo: true
            default: false
            }
        }

        /// The boat fills the picture beside the page, and the player can walk round it.
        var turnsBoat: Bool { self == .boat || self == .keys(.strokes) }
        /// The picture beside it answers to what is chosen, so the list can step aside.
        var canPeek: Bool {
            if case .settings = self { return true }
            return self == .boat
        }
    }

    /// Two ways to spend a day.
    enum Trip: CaseIterable { case guided, free }

    enum KeyPage: CaseIterable { case strokes, hands, pad }

    /// Asked before something is lost. The safe answer comes first.
    struct Question {
        let title: String
        var note = ""
        let no: String
        let yes: String
        /// Runs after the safe answer, when it means more than going back.
        var cancel: (() -> Void)?
        let run: () -> Void
    }

    /// A place or a peak that the picture can point at.
    struct Mark: Equatable {
        let name: String
        let place: V3
        let isPeak: Bool
    }

    /// The blade as the player of the advanced controls needs it.
    struct Blade: Equatable {
        /// Middles of the left and right blade seen from above, metres right and ahead of the cockpit.
        var left = SIMD2<Float>.zero
        var right = SIMD2<Float>.zero
        var isLeftWet = false
        var isRightWet = false
        /// Between 0 and 1.
        var effort: Float = 0
        var steepness: Float = 0
        /// From -1, closed, to 1, open.
        var pitch: Float = 0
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
        /// Name of the stroke in advanced controls.
        var stroke: String?
        var blade: Blade?
    }

    struct Name: Equatable {
        let title: String
        let note: String
    }

    var stage = Stage.loading
    /// Share of the game that is loaded. The doors of the boathouse stand open as far.
    var loaded: Double = 0
    /// What stands over the opening now.
    var openingWords = OpeningView.Words()
    var reelWords = ReelView.Words()
    /// The pictures of the day that a look back shows.
    var memories: [CGImage] = []
    /// White over the picture, as when one comes out of a dark house.
    var glare: Double = 0
    /// The open page is the last one. Going back closes it.
    var pages: [Page] = []
    /// Row in focus for each open page.
    var focus: [Int] = []
    /// First row that shows, for each open page.
    var tops: [Int] = []
    var question: Question?
    /// The group of the boat's things that is open.
    var drawer: Drawer? = .deck
    /// The page steps aside to show the picture.
    var isPeeking = false
    /// What the player types on the page that finds settings.
    var query = ""
    /// Where a trip from the menu starts, and the stop of the guided one.
    var start = Start.all[1]
    var chapter = 0
    /// Side that the stroke school shows.
    var side = Side.right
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
    /// Rows are read from the director, which no view can watch. Who reads them watches these instead, or a legend
    /// goes on offering to undo what has been undone.
    func watchChoices() { _ = (settings, bindingSets, outfits, progress, machine) }
    var machine = SettingRow.Machine()
    /// The controller in use, if there is one.
    var pad: GCExtendedGamepad?
    var credits: [CreditSection] = []

    /// Points of the window, and what the camera sees in it.
    var size = CGSize(width: 1512, height: 982)
    var aspect: Float { size.height > 0 ? Float(size.width / size.height) : 1.54 }
    /// Drawn once for a picture, so nothing may be on its way.
    var isStill = false
    var eye: EyeFrame?
    var skyline: Skyline?
    var marks: [Mark] = []
    /// The one the player wants to go to.
    var goal: ChosenPlace?
    /// Frames a second, for those who want to see them.
    var frames: String?
    var progress = Progress()
    var failure: String?

    var readout = Readout()
    var readoutsShown = false
    var compassShown = false
    /// Nothing but the lake, until the player asks for it again.
    var isQuiet = false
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
    /// The pictures taken since the photo camera was opened.
    var prints: [PrintPile.Print] = []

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

    /// A part of the controller as it is drawn on the one in use.
    func symbols(_ part: Trigger.Pad) -> [Hint.Glyph] { [Trigger.pad(part).glyph(pad)] }

    private func keyGlyphs(_ action: Action) -> [Hint.Glyph] {
        bindings.triggers(action, .hands).prefix(1).map { $0.glyph(nil) }
    }

    func hint(_ actions: [Action], _ label: String) -> Hint {
        var all: [Hint.Glyph] = []
        for glyph in actions.flatMap(glyphs) where !all.contains(glyph) { all.append(glyph) }
        return Hint(glyphs: all, label: label)
    }

    func setEye(_ next: EyeFrame?) { if eye != next { eye = next } }

    // Assigning an equal value would still redraw the views, sixty times a second.
    func setCaption(_ next: String?) { if caption != next { caption = next } }
    func setHints(_ next: [Hint]) { if hints != next { hints = next } }

    var layout: PageLayout {
        PageLayout(
            size: size, textSize: Double(settings.reading.text), hasNote: page != .photo,
            extra: page == .boat ? 116 : 0)
    }

    func open(_ page: Page, at row: Int = 0) {
        pages.append(page)
        focus.append(row)
        tops.append(0)
    }

    /// Another tab of the same page.
    func turn(to page: Page) {
        guard !pages.isEmpty else { return open(page) }
        pages[pages.count - 1] = page
        focus[focus.count - 1] = 0
        tops[tops.count - 1] = 0
        binding = nil
        isPeeking = false
    }

    func show(_ page: Page?) {
        pages = page.map { [$0] } ?? []
        focus = page == nil ? [] : [0]
        tops = focus
        binding = nil
        isPeeking = false
    }

    func close() {
        _ = pages.popLast()
        _ = focus.popLast()
        _ = tops.popLast()
        binding = nil
        isPeeking = false
    }

    func point(at row: Int) {
        guard !focus.isEmpty, focus[focus.count - 1] != row else { return }
        focus[focus.count - 1] = row
    }
}
