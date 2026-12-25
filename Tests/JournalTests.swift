import CoreGraphics
import Foundation

/// What the journal keeps of a trip, on the disk and in the menu.
extension Trials {
    @MainActor static func journal() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Journal-\(getpid())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let saves = SaveFolder(folder: folder)
        let album = DayFolder(saves)
        let paper = CGContext(
            data: nil, width: 30, height: 20, bitsPerComponent: 8, bytesPerRow: 120,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let image = paper.makeImage()!

        var moments = Keepsakes()
        for (time, worth) in [(40, 0.2), (45, 0.9), (50, 0.8), (200, 0.5), (400, 0.1), (600, 0.6)] {
            moments.taken.append(
                Keepsakes.Picture(name: try album.write(image), worth: Float(worth), time: Float(time)))
        }
        let (kept, rest) = moments.choice()
        check(
            "the best pictures of different minutes", kept == [1, 5, 3].map { moments.taken[$0].name } ? 1 : 0,
            1...1, "")
        album.remove(rest)

        // Three strokes and forty metres of glide, twice. Only the first is news.
        var feats = Feats()
        let told = (0..<2).flatMap { round in
            (0..<60).compactMap { second in
                let strokes = round * 3 + min(3, second)
                return feats.update(
                    1,
                    Feats.Moment(
                        place: [Float(max(0, second - 3)), 0], speed: second < 43 ? 1 : 0.2, strokes: strokes,
                        isPulling: second < 3))
            }
        }
        check("best glide", told.first?.value ?? 0, 39...41, "m")
        check("times it was told", Float(told.count), 1...1, "")

        var progress = Progress()
        for index in 0..<201 {
            let trip = Trials.journey()
            let day = Day(
                when: Date(timeIntervalSince1970: Double(index)), from: "Iseltwald", distance: 90, time: 60,
                begun: 9, ended: 9.1, weather: .fair, season: .july, track: trip.track, heading: 1, places: [],
                pictures: index == 0 ? kept : [])
            album.remove(progress.add(trip, as: day))
        }
        check("days in the journal", Float(progress.days.count), 200...200, "")
        let files = try FileManager.default.contentsOfDirectory(atPath: album.folder.path)
        check("pictures left of a day that made room", Float(files.count), 0...0, "")

        try saves.write(progress, as: "Progress")
        let director = Director(saves: saves)
        check("days after a restart", Float(director.days.count), 200...200, "")
        director.interface.show(.main)
        director.interface.open(.journal)
        director.step(.down)
        director.step(.right)
        director.step(.choose)
        check(
            "down and right on the wall open the fifth print",
            director.interface.page == .day(Date(timeIntervalSince1970: 196)) ? 1 : 0, 1...1, "")
    }

    /// It only has to have begun somewhere.
    private static func journey() -> Journey {
        Journey(from: .zero, begun: Journey.Start(hour: 9, heading: 1))
    }
}
