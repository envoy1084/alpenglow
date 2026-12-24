import Foundation
import Metal
import QuartzCore
import os

/// Shows finished pictures at an even pace while the game draws the next ones. A layer has only three drawables, so
/// a game that makes two pictures a frame cannot hold them while it draws. It draws into the pacer's own pictures,
/// and a display link copies one to the screen at each tick.
public final class PicturePacer: NSObject, CAMetalDisplayLinkDelegate, @unchecked Sendable {
    /// The picture between two frames, and the frame itself.
    public struct Pair {
        public let between, frame: MTLTexture
        fileprivate let places: [Int]
    }

    private struct Line {
        var pictures: [MTLTexture] = []
        var free: [Int] = []
        /// Drawn or being drawn, oldest first.
        var waiting: [(place: Int, drawing: MTLCommandBuffer)] = []
        /// Counts how often the pictures were made anew, so that late news of an old one is ignored.
        var age = 0
        var shown = 0
    }

    /// Two frames being drawn and one being shown.
    private static let room = 6

    private let commands: MTLCommandQueue
    private let line = OSAllocatedUnfairLock(uncheckedState: Line())
    private let link: CAMetalDisplayLink

    /// `rate` is how many pictures a second reach the screen.
    public init(_ layer: CAMetalLayer, device: MTLDevice, rate: Float) throws {
        guard let commands = device.makeCommandQueue() else { throw PacerFailure.noQueue }
        self.commands = commands
        // The pictures are copied to the drawables, which the display could not allow otherwise.
        layer.framebufferOnly = false
        link = CAMetalDisplayLink(metalLayer: layer)
        super.init()
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        link.delegate = self
        let thread = Thread { [link] in
            link.add(to: .current, forMode: .default)
            while !Thread.current.isCancelled, RunLoop.current.run(mode: .default, before: .distantFuture) {}
        }
        thread.name = "Picture pacer"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    public var isPaused: Bool {
        get { link.isPaused }
        set { link.isPaused = newValue }
    }

    /// Pictures that reached the screen so far.
    public var shown: Int { line.withLock { $0.shown } }

    /// Ends the thread. The pacer shows nothing after this.
    public func stop() { link.invalidate() }

    /// Two pictures to draw into, or nil while the screen has not caught up.
    public func pair(like drawable: (width: Int, height: Int, format: MTLPixelFormat)) throws -> Pair? {
        try line.withLockUnchecked { line in
            let first = line.pictures.first
            if first?.width != drawable.width || first?.height != drawable.height
                || first?.pixelFormat != drawable.format
            {
                let spec = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: drawable.format, width: drawable.width, height: drawable.height, mipmapped: false)
                spec.usage = [.renderTarget, .shaderRead]
                spec.storageMode = .private
                line.pictures = try (0..<Self.room).map { _ in
                    guard let picture = commands.device.makeTexture(descriptor: spec) else {
                        throw PacerFailure.noPicture
                    }
                    picture.label = "Paced picture"
                    return picture
                }
                line.free = Array(line.pictures.indices)
                line.waiting = []
                line.age += 1
            }
            guard line.free.count >= 2 else { return nil }
            let places = [line.free.removeFirst(), line.free.removeFirst()]
            return Pair(between: line.pictures[places[0]], frame: line.pictures[places[1]], places: places)
        }
    }

    /// Lines the pair up for the screen. `drawing` makes both pictures.
    public func show(_ pair: Pair, after drawing: MTLCommandBuffer) {
        line.withLockUnchecked { line in line.waiting += pair.places.map { ($0, drawing) } }
    }

    public func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        let next = line.withLockUnchecked { line -> (place: Int, picture: MTLTexture, age: Int)? in
            guard let first = line.waiting.first, first.drawing.status.rawValue >= 4 else { return nil }
            line.waiting.removeFirst()
            line.shown += 1
            return (first.place, line.pictures[first.place], line.age)
        }
        // Without a new picture the last one stays on screen.
        guard let next else { return }
        let drawable = update.drawable
        let isSame =
            drawable.texture.width == next.picture.width && drawable.texture.height == next.picture.height
            && drawable.texture.pixelFormat == next.picture.pixelFormat
        if isSame, let command = commands.makeCommandBuffer(), let copy = command.makeBlitCommandEncoder() {
            copy.copy(from: next.picture, to: drawable.texture)
            copy.endEncoding()
            command.addCompletedHandler { [weak self] _ in self?.release(next.place, next.age) }
            command.present(drawable)
            command.commit()
        } else {
            release(next.place, next.age)
        }
    }

    private func release(_ place: Int, _ age: Int) {
        line.withLockUnchecked { line in if line.age == age { line.free.append(place) } }
    }
}

enum PacerFailure: LocalizedError {
    case noQueue, noPicture

    var errorDescription: String? {
        switch self {
        case .noQueue: "The graphics chip gave no queue to show pictures with."
        case .noPicture: "The graphics memory has no room for the pictures between frames."
        }
    }
}
