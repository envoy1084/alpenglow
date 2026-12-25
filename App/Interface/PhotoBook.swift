import EngineCore
import Foundation

/// The rows of the photo panel.
@MainActor
struct PhotoBook {
    let director: Director

    private static let apertures: [Float?] = [nil, 16, 11, 8, 5.6, 4, 2.8, 2, 1.4, 1]

    var rows: [MenuRow] {
        guard let scene = director.scene else { return [] }
        let photo = scene.camera.photo
        let lens = scene.lens
        // Focus moves in equal steps of closeness, as a lens ring does.
        let near = PhotoCamera.nearest
        return [
            .slide(
                "Closeness", photo.fov, in: PhotoCamera.angles, heading: "Lens",
                label: { "\(Int((12 / tan($0 * .pi / 360)).rounded())) mm" },
                set: {
                    scene.camera.photo.fov = $0; director.refreshPanel()
                }),
            .pick(
                "Opening", "", lens.aperture, from: Self.apertures, heading: "Lens",
                name: { $0.map { "f/\($0.formatted())" } ?? "All sharp" }
            ) {
                scene.lens.aperture = $0
                director.refreshPanel()
            },
            .slide(
                "Focus", 1 - near / max(near, lens.focus), in: 0...0.998, heading: "Lens",
                label: { value in
                    let metres = near / (1 - value)
                    return metres > 150 ? "Far" : String(format: metres < 10 ? "%.1f m" : "%.0f m", metres)
                },
                set: {
                    scene.lens.focus = near / (1 - $0); director.refreshPanel()
                }),
            .slide(
                "Tilt", photo.roll * 180 / .pi, in: -30...30, heading: "Lens", usual: 0,
                label: { String(format: "%.0f°", $0) },
                set: {
                    scene.camera.photo.roll = $0 * .pi / 180; director.refreshPanel()
                }),
            .slide(
                "Brightness", scene.grade.exposure, in: -2...2, heading: "Picture", usual: 0,
                label: { String(format: "%+.1f", $0) },
                set: {
                    scene.grade.exposure = $0; director.refreshPanel()
                }),
            MenuRow(
                title: "Film",
                kind: .choice(
                    FilmLook.allCases.map(\.name),
                    index: FilmLook.allCases.firstIndex { $0.grade.matches(scene.grade) }
                ) {
                    var grade = FilmLook.allCases[$0].grade
                    grade.exposure = scene.grade.exposure
                    grade.light = scene.grade.light
                    scene.grade = grade
                    director.refreshPanel()
                }, heading: "Picture"),
            .slide(
                "Hour", scene.weather.hour, in: 0...23.99, heading: "Picture", usual: director.hourBefore,
                label: { String(format: "%d:%02d", Int($0), Int($0 * 60) % 60) },
                set: {
                    scene.weather.hour = $0; director.refreshPanel()
                }),
            .flag("Paddler", "", !scene.kayak.unmanned, names: ["Away", "In the boat"], heading: "Picture") {
                scene.kayak.unmanned = !$0
                director.refreshPanel()
            },
            MenuRow(
                title: "Take the picture", kind: .go { director.pictureWanted = true }, apart: true,
                verb: "Take it"),
        ]
    }
}

extension Grade {
    /// The same film, whatever the exposure and the fade.
    func matches(_ other: Grade) -> Bool {
        var a = self
        a.exposure = other.exposure
        a.light = other.light
        return a == other
    }
}
