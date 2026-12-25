import CoreGraphics
import Foundation
import ImageIO
import simd

/// The photographs on the wall of the boathouse, all on one sheet as the model wants them.
enum PrintSheet {
    static let count = 9
    private static let side = 512
    /// Where on the sheet each print finds its picture, for the prints from the upper left to the lower right.
    /// See Art/Boathouse/furnish.py.
    private static let cells = [0, 1, 2, 7, 4, 5, 6, 8, 3]

    /// Days without a picture show their way over the lake. Places without a day keep the picture they came with.
    static func draw(_ days: [Day], _ album: DayFolder) -> CGImage? {
        let size = side * 3
        guard
            let paper = CGContext(
                data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        paper.interpolationQuality = .high
        if let url = Bundle.main.url(forResource: "Prints", withExtension: "jpg", subdirectory: "Pictures"),
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let usual = CGImageSourceCreateImageAtIndex(source, 0, nil)
        {
            paper.draw(usual, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        for (day, cell) in zip(days, cells) {
            let place = CGRect(x: cell % 3 * side, y: (2 - cell / 3) * side, width: side, height: side)
            paper.saveGState()
            paper.clip(to: place)
            if let name = day.pictures.first, let image = album.image(name, size: 1024) {
                // The cell is square and the print half as wide again as high.
                let wide = CGFloat(image.width) / CGFloat(image.height) / 1.5
                let width = place.width * max(1, wide)
                let height = place.height * max(1, 1 / wide)
                paper.draw(
                    image,
                    in: CGRect(x: place.midX - width / 2, y: place.midY - height / 2, width: width, height: height)
                )
            } else {
                way(day.track, in: place, paper)
            }
            paper.restoreGState()
        }
        return paper.makeImage()
    }

    private static func way(_ track: [SIMD2<Float>], in place: CGRect, _ paper: CGContext) {
        paper.setFillColor(red: 0.80, green: 0.74, blue: 0.63, alpha: 1)
        paper.fill(place)
        guard track.count > 1 else { return }
        let low = track.reduce(track[0], simd_min)
        let high = track.reduce(track[0], simd_max)
        let reach = max(200, max((high.x - low.x) / 1.5, high.y - low.y)) * 1.4
        let middle = (low + high) / 2
        paper.setStrokeColor(red: 0.62, green: 0.17, blue: 0.12, alpha: 1)
        paper.setLineWidth(7)
        paper.setLineJoin(.round)
        paper.setLineCap(.round)
        paper.addLines(
            between: track.map {
                let at = ($0 - middle) / reach
                return CGPoint(
                    x: place.midX + CGFloat(at.x / 1.5) * place.width, y: place.midY - CGFloat(at.y) * place.height
                )
            })
        paper.strokePath()
    }
}
