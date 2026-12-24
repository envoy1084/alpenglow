/// The pages of the settings, in order.
enum SettingPage: String, CaseIterable {
    case display, graphics, camera, sound, controls, ride, reading, world

    /// The ones under one heading. How the controls feel stands with the keys, and the day with the places.
    static let tabs: [SettingPage] = [.display, .graphics, .camera, .sound, .ride, .reading]

    var title: String {
        switch self {
        case .ride: "Paddling"
        case .world: "Day and weather"
        default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }

    var rows: [SettingRow] {
        switch self {
        case .display: SettingRow.display
        case .graphics: SettingRow.graphics
        case .camera: SettingRow.camera
        case .sound: SettingRow.sound
        case .controls: SettingRow.controls
        case .ride: SettingRow.ride
        case .reading: SettingRow.reading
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
