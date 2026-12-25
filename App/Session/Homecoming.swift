import CoreGraphics
import EngineCore
import Foundation
import Metal
import simd

/// The end of a trip, and what the boathouse keeps of it.
extension Director {
    /// Ends the trip and puts it on the table. Nil when it was too short to remember.
    func bankJourney() -> Day? {
        guard let journey else { return nil }
        self.journey = nil
        let (pictures, rest) = journey.keepsakes.choice()
        album.remove(rest)
        guard journey.distance > Progress.shortest, let scene else {
            album.remove(pictures)
            album.remove(progress.add(journey, as: nil))
            return nil
        }
        if !scene.kayak.capsized, scene.kayak.crew == .aboard { progress.rest = resting(journey, scene) }
        let day = Day(
            when: Date(), from: nearest(journey.track[0])?.name ?? "the open lake", distance: journey.distance,
            time: journey.time, begun: journey.begun.hour, ended: scene.weather.hour,
            weather: journey.guide?.trip.chapters[journey.begun.chapter ?? 0].sky.kind ?? settings.outing.weather,
            season: journey.guide == nil ? settings.outing.season : settings.outing.guidedSeason ?? .july,
            track: journey.track,
            heading: journey.begun.heading, places: journey.met, pictures: pictures, chapter: journey.begun.chapter
        )
        album.remove(progress.add(journey, as: day))
        return day
    }

    private func nearest(_ spot: SIMD2<Float>) -> Place? {
        let near = world?.places.filter { !$0.isPeak }.min {
            simd_distance($0.spot, spot) < simd_distance($1.spot, spot)
        }
        return near.flatMap { simd_distance($0.spot, spot) < 1200 ? $0 : nil }
    }

    private func resting(_ journey: Journey, _ scene: Scene) -> Progress.Rest {
        let kayak = scene.kayak
        let spot = SIMD2(kayak.position.x, kayak.position.z)
        let day = settings.outing
        let guide = journey.guide.flatMap { $0.isFree ? nil : $0 }
        return Progress.Rest(
            place: spot, heading: atan2(kayak.forward.x, -kayak.forward.z),
            near: nearest(spot).map { "off \($0.name)" } ?? "far out on the lake", hour: scene.weather.hour,
            weather: journey.guide.map { $0.trip.chapters[$0.chapter].sky.kind } ?? day.weather,
            season: journey.guide == nil ? day.season : day.guidedSeason ?? .july, when: Date(),
            chapter: guide.flatMap { $0.trip.isLesson ? nil : $0.chapter })
    }

    /// Who paddles in through the doors is home.
    func comeHome(_ trip: Journey, _ kayak: Kayak) {
        let spot = Boathouse.local(kayak.position)
        guard trip.distance > 60 || trip.guide?.isFree == true, spot.y < 0, spot.y > -8, abs(spot.x) < 1.6,
            !kayak.capsized,
            kayak.crew == .aboard, !fade.busy
        else { return }
        leave(home: true)
    }

    // MARK: Pictures

    /// Looks out for a moment worth a picture.
    func keepMoments(_ scene: Scene) {
        guard settings.ride.keepsakes, var trip = journey else { return }
        let calm = !scene.kayak.capsized && scene.kayak.crew == .aboard && !fade.busy
        if trip.keepsakes.wants(trip.time, sun: scene.weather.sun.y, calm: calm) { momentWanted = true }
        journey = trip
    }

    /// Copies the frame that is drawn next, if its texture can be read.
    func copyMoment(_ output: MTLTexture) {
        guard momentWanted, let world, let time = journey?.time else { return momentWanted = false }
        // The window opens its frames for reading when it is asked to.
        guard !output.isFramebufferOnly else { return }
        momentWanted = false
        // A picture brighter than white does not fit on paper.
        guard output.pixelFormat == .bgra8Unorm else { return }
        let device = world.renderer.device
        world.renderer.copy = try? PictureCopy(device, of: SIMD2(output.width, output.height)) {
            [weak self, album] texture in
            guard let image = try? PictureFile.image(texture), let name = try? album.write(image) else { return }
            let picture = Keepsakes.Picture(name: name, worth: Keepsakes.worth(image), time: time)
            DispatchQueue.main.async {
                // The trip may have ended in the meantime.
                if self?.journey == nil {
                    album.remove([name])
                } else {
                    self?.journey?.keepsakes.taken.append(picture)
                }
            }
        }
    }

    // MARK: The journal

    /// The newest first.
    var days: [Day] { progress.days.reversed() }

    func day(_ id: Date) -> Day? { progress.days.first { $0.id == id } }

    /// To where a day began, at its hour and in its weather.
    func repeatDay(_ day: Day) {
        var weather = Weather(day.weather, hour: day.begun)
        weather.dayOfYear = day.season.dayOfYear
        begin(
            at: Start(name: day.from, note: "", place: day.track[0], heading: day.heading), chapter: day.chapter,
            weather: weather)
    }

    /// Copies the pictures of a day to where the photo camera saves its own.
    func keepPictures(_ day: Day) {
        do {
            for name in day.pictures {
                let copy = try PictureFile.next().deletingPathExtension().appendingPathExtension("jpg")
                try FileManager.default.copyItem(at: album.url(name), to: copy)
            }
            say("Saved in Pictures, Alpenglow")
        } catch {
            say("The pictures were not saved. \(error.localizedDescription)")
        }
    }

    func throwAway(_ day: Day) {
        progress.days.removeAll { $0.id == day.id }
        album.remove(day.pictures)
        interface.close()
    }

    /// Hangs the pictures of the days on the wall, nine at a time.
    func hangPrints(_ page: Interface.Page?) {
        let first = page == .journal ? interface.row / PrintSheet.count * PrintSheet.count : 0
        let shown = Array(days.dropFirst(first).prefix(PrintSheet.count))
        guard shown.map(\.id) != hung, let room = world?.renderer.boathouse else { return }
        hung = shown.map(\.id)
        // Safe to send: the prints are the one thing `hang` touches, and they have a lock.
        nonisolated(unsafe) let boathouse = room
        DispatchQueue.global(qos: .userInitiated).async { [album] in
            guard let sheet = PrintSheet.draw(shown, album) else { return }
            boathouse.hang(sheet)
        }
    }
}
