import Foundation

/// What changes while a film records: the camera, the strokes, the hour and the boathouse doors.
struct FilmCourse {
    /// The first frames settle the picture and are not kept.
    static let settling = 8
    private var travel: CameraTravel?
    private let strokes: ControlScript?
    private let hours: ClosedRange<Float>?
    private let opening: [Float]
    private let seconds: Float
    /// Side and phase of the stroke at each frame kept.
    private var beats: [String] = []
    /// The sun runs, so every frame needs its own light.
    var isHurrying: Bool { hours != nil }

    @MainActor init(_ scene: Scene, frames: Int) throws {
        travel = try CameraTravel(scene)
        strokes = try Capture.value("play").map { try ControlScript($0) }
        let hour = scene.weather.hour
        hours = Capture.value("until").flatMap(Float.init).map { hour...max(hour, $0) }
        opening = (Capture.value("opens") ?? "").split(separator: "-").compactMap { Float($0) }
        seconds = Float(max(1, frames - Self.settling)) / 60
    }

    @MainActor mutating func lead(_ scene: Scene, _ index: Int) {
        let age = max(0, Float(index - Self.settling) / 60)
        if let strokes { scene.controls = strokes.controls(at: age) }
        if let hours {
            scene.weather.hour = hours.lowerBound + (hours.upperBound - hours.lowerBound) * age / seconds
        }
        if opening.count == 2 {
            let share = min(1, max(0, (age - opening[0]) / (opening[1] - opening[0])))
            scene.boathouse.doors = share * share * share * (share * (share * 6 - 15) + 10)
        }
        travel?.prepare(scene)
        travel?.apply(scene, age: age, isMoved: false)
    }

    @MainActor mutating func follow(_ scene: Scene, _ index: Int) {
        travel?.apply(scene, age: max(0, Float(index - Self.settling) / 60), isMoved: true)
        if index >= Self.settling {
            beats.append(
                String(
                    format: "%@ %.4f", scene.kayak.paddler.side == .left ? "left" : "right",
                    scene.kayak.paddler.phase))
        }
    }

    /// `--strokes list.txt` keeps where in the stroke each frame is, so that one film can take over from another.
    func write() throws {
        guard let path = Capture.value("strokes") else { return }
        try beats.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
