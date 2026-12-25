import CoreGraphics
import Foundation
import ImageIO
import simd

/// One trip as the journal keeps it.
struct Day: Codable, Equatable, Identifiable {
    /// When it ended. No two trips end at the same moment.
    let when: Date
    /// Where it began, "Iseltwald".
    let from: String
    /// Metres and seconds.
    let distance, time: Float
    /// Hours of the lake at its start and its end.
    let begun, ended: Float
    let weather: Weather.Kind
    let season: Outing.Season
    let track: [SIMD2<Float>]
    /// Compass heading at the start, to begin there again.
    let heading: Float
    /// Names of the places that greeted the boat, in their order.
    let places: [String]
    /// Files in the folder of the days, the best one first.
    var pictures: [String]
    /// The chapter it began with, on a guided day.
    var chapter: Int?

    var id: Date { when }

    /// The way in words: what one met, not what one scored.
    var words: String {
        let met = places.filter { $0 != from }
        guard !met.isEmpty else { return "Out and about off \(from)." }
        return "Past \(met.prefix(4).formatted())."
    }
}

/// The pictures of the days, small enough to keep them all.
struct DayFolder {
    let folder: URL

    init(_ saves: SaveFolder) { folder = saves.folder.appendingPathComponent("Days", isDirectory: true) }

    func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    func write(_ image: CGImage) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString).jpg"
        try PictureFile.write(image, to: url(name))
        return name
    }

    /// A file that is gone already is no loss.
    func remove(_ names: [String]) {
        for name in names { try? FileManager.default.removeItem(at: url(name)) }
    }

    /// Pictures of a trip that never reached the journal, because the game stopped before it did.
    func clean(keeping days: [Day]) {
        let known = Set(days.flatMap(\.pictures))
        let there = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        remove(there.filter { !known.contains($0) })
    }

    /// `size` is the longest side in pixels.
    func image(_ name: String, size: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url(name) as CFURL, nil) else { return nil }
        let how =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: size,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, how)
    }
}
