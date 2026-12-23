/// The pages of the settings, in order.
enum SettingPage: String, CaseIterable {
    case display, graphics, camera, sound, controls, ride, reading, world

    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// What is on the page, in a few words.
    var summary: String {
        switch self {
        case .display: "Window, frame rate, sharpness, brightness, HDR"
        case .graphics: "Trees, water, shadows, clouds, lens"
        case .camera: "Width, distance, movement, looking around"
        case .sound: "Eight volumes, range, one channel"
        case .controls: "Hold or press once, sticks, triggers, rumble"
        case .ride: "Help, wind, waves, current, readouts"
        case .reading: "Text size, subtitles, colour vision, motion"
        case .world: "Hour, season, weather, animals, boats"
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
        func holds(_ text: String) -> Bool { words.allSatisfy { text.lowercased().contains($0) } }
        let named = all.filter { holds($0.row.title) }
        let told = all.filter {
            !holds($0.row.title) && holds("\($0.row.title) \($0.row.heading) \($0.page.title) \($0.row.note)")
        }
        return named + told
    }
}
