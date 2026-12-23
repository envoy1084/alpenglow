import EngineCore
import Foundation

/// The rows of each settings page.
extension MenuBook {
    /// Writes one setting. The director applies and saves it.
    private func set<Value>(_ path: WritableKeyPath<Settings, Value>) -> (Value) -> Void {
        { director.settings[keyPath: path] = $0 }
    }

    private var now: Settings { director.settings }

    var picture: [MenuRow] {
        [
            .pick(
                "Sharpness", "Automatic draws as finely as this Mac can keep up with", now.sharpness,
                name: Self.named, set: set(\.sharpness)),
            MenuRow(
                title: "Frame rate", note: "120 needs a ProMotion display and a fast Mac",
                kind: .choice(value: "\(now.framesPerSecond)") { _ in
                    director.settings.framesPerSecond = now.framesPerSecond == 60 ? 120 : 60
                }),
            .flag("Full screen", "", now.fullScreen, set: set(\.fullScreen)),
        ]
    }

    var view: [MenuRow] {
        let views = CameraRig.View.riding
        let index = views.firstIndex(of: now.view) ?? 0
        return [
            MenuRow(
                title: "Camera", note: "You can change it any time on the water",
                kind: .choice(value: Self.camera(now.view)) {
                    director.settings.view = views[(index + $0 + views.count) % views.count]
                }),
            .slide(
                "Width of view", "Wider feels faster, narrower brings the mountains closer", now.fieldOfView,
                in: 0.8...1.3, label: Self.percent, set: set(\.fieldOfView)),
            .pick(
                "Readouts", "Fading shows them for a moment when something changes", now.readouts, apart: true,
                name: Self.named, set: set(\.readouts)),
            .pick(
                "Units", "", now.units, name: { $0 == .metric ? "km/h, km" : "Knots, nautical miles" },
                set: set(\.units)),
        ]
    }

    static func camera(_ view: CameraRig.View) -> String {
        switch view {
        case .chase: "Behind the boat"
        case .seated: "From the seat"
        case .bow: "On the bow"
        case .beside: "Beside the boat"
        case .film: "Film"
        case .photo: "Photo"
        case .title: "Title"
        }
    }

    var sound: [MenuRow] {
        [
            .slide("Everything", "", now.volumes.master, label: Self.percent, set: set(\.volumes.master)),
            .slide(
                "Water and paddle", "", now.volumes.water, apart: true, label: Self.percent,
                set: set(\.volumes.water)),
            .slide(
                "Wind, birds and forest", "", now.volumes.nature, label: Self.percent, set: set(\.volumes.nature)),
            .slide("Music", "", now.volumes.music, label: Self.percent, set: set(\.volumes.music)),
        ]
    }

    var paddling: [MenuRow] {
        let help =
            switch now.assist {
            case .steady: "The boat keeps its line and catches itself before it tips"
            case .natural: "A quick brace when you are about to go over. The rest is up to you"
            case .full: "No help at all. The boat does what the water and your paddle make it do"
            }
        return [
            .pick("Help", help, now.assist, name: { $0 == .full ? "None" : Self.named($0) }, set: set(\.assist)),
            .slide(
                "Look speed", "", now.lookSpeed, in: 0.3...2, apart: true, label: Self.percent,
                set: set(\.lookSpeed)),
            .flag("Invert up and down", "", now.invertLook, set: set(\.invertLook)),
            .slide(
                "Rumble", "Feel the catch of the blade, the landing of the hull and the stones", now.rumble,
                label: Self.percent, set: set(\.rumble)),
        ]
    }

    var comfort: [MenuRow] {
        [
            .flag(
                "Reduce motion", "Still title, no sway in the cameras, plain fades", now.reduceMotion,
                set: set(\.reduceMotion)),
            .pick("Text size", "", now.textSize, name: Self.named, set: set(\.textSize)),
            .flag(
                "Tour captions", "The tour is told in text", now.subtitles, apart: true, set: set(\.subtitles)),
            .pick("Caption size", "", now.subtitleSize, name: Self.named, set: set(\.subtitleSize)),
        ]
    }
}
