/// The pages of the settings, in order.
enum SettingPage: String, CaseIterable {
    case picture, sound, controls, view, water, ease, finer, world

    /// The ones beside each other. `finer` opens from the picture, and the day stands with the trip.
    static let tabs: [SettingPage] = [.picture, .sound, .controls, .view, .water, .ease]

    var title: String {
        switch self {
        case .picture: "Picture"
        case .sound: "Sound"
        case .controls: "Controls"
        case .view: "View"
        case .water: "On the water"
        case .ease: "Easier to use"
        case .finer: "Everything one by one"
        case .world: "Weather and hour"
        }
    }

    var rows: [SettingRow] {
        switch self {
        case .picture: SettingRow.picture
        case .sound: SettingRow.sound
        case .controls: SettingRow.controls
        case .view: SettingRow.camera
        case .water: SettingRow.ride
        case .ease: SettingRow.reading
        case .finer: SettingRow.graphics + SettingRow.drawing
        case .world: SettingRow.world
        }
    }

    func reset(_ settings: inout Settings) { for row in rows { row.reset(&settings) } }

    /// Every row whose name, heading or note holds all the words, best matches first.
    static func search(_ words: String) -> [(page: SettingPage, row: SettingRow)] {
        let words = words.lowercased().split(separator: " ")
        guard !words.isEmpty else { return [] }
        let all = allCases.flatMap { page in page.rows.map { (page: page, row: $0) } }
        // From the start of a word, so that "tre" finds trees and not strength.
        func holds(_ text: String) -> Bool {
            let known = text.lowercased().split { !$0.isLetter && !$0.isNumber }
            return words.allSatisfy { word in known.contains { $0.hasPrefix(word) } }
        }
        let named = all.filter { holds($0.row.title) }
        let told = all.filter {
            !holds($0.row.title) && holds("\($0.row.title) \($0.row.heading) \($0.page.title) \($0.row.note)")
        }
        return named + told
    }
}
