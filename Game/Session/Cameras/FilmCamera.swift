import EngineCore
import Foundation
import simd

/// Films the trip by itself: long lenses at the water, views from the bank, a drone. Each shot holds
/// for some seconds and then cuts.
struct FilmCamera {
    private enum Kind: CaseIterable { case waterline, beside, bank, drone, reveal, above }

    private var kind = Kind.waterline
    private var order: [Kind] = []
    private var left: Float = 0
    private var age: Float = 0
    private var place = V3.zero
    private var side: Float = 1
    private var heading: Float = 0
    private var aim: V3?
    private var hand = Handheld()
    private var seed = Seed(value: 4021)

    mutating func restart() { left = 0 }

    mutating func update(_ dt: Float, _ subject: CameraSubject, sway: Float, cut: inout Int) -> Eye {
        left -= dt
        age += dt
        let kayak = subject.kayak
        let gone = place != .zero && simd_distance(place, kayak.position) > 62
        if left <= 0 || gone {
            choose(subject)
            cut += 1
        }
        let target = kayak.position * V3(1, 0.3, 1) + V3(0, 0.5, 0) + V3(kayak.forward.x, 0, kayak.forward.z) * 0.8
        // The operator follows a moment late.
        let seen = aim.map { $0 + (target - $0) * (1 - exp(-dt * 3.2)) } ?? target
        aim = seen
        var eye = frame(subject, seen)
        let steady = kind == .drone || kind == .reveal || kind == .above
        Handheld.apply(hand.sway(dt, amount: (steady ? 0.0008 : 0.0045) * sway * eye.fov / 40), to: &eye)
        return eye
    }

    private mutating func choose(_ subject: CameraSubject) {
        if order.isEmpty {
            // Every kind once before any comes back.
            order = Kind.allCases
            for index in order.indices { order.swapAt(index, Int(seed.next() * Float(order.count))) }
        }
        kind = order.removeFirst()
        let kayak = subject.kayak
        let ahead = normalize(V3(kayak.forward.x, 0, kayak.forward.z))
        let across = V3(-ahead.z, 0, ahead.x)
        side = seed.next() < 0.5 ? 1 : -1
        heading = subject.course
        age = 0
        aim = nil
        left = 8 + seed.next() * 5
        // A resting boat needs no head start.
        let run = max(2, kayak.speed * 5.5)
        switch kind {
        case .waterline: place = kayak.position + ahead * run + across * side * (4 + seed.next() * 4)
        case .bank:
            guard let bank = Self.bank(subject) else {
                kind = .beside
                place = kayak.position
                return
            }
            place = bank
        default: place = kayak.position
        }
    }

    /// The nearest edge of dry land with a view of the boat.
    private static func bank(_ subject: CameraSubject) -> V3? {
        let from = subject.kayak.position
        for reach in stride(from: Float(12), through: 52, by: 4) {
            for step in 0..<24 {
                let angle = Float(step) / 24 * 2 * .pi
                let spot = from + V3(sin(angle), 0, -cos(angle)) * reach
                let ground = subject.lake.height(spot.x, spot.z)
                if ground > -0.5, ground < 0.35 { return V3(spot.x, max(0, ground) + 1.1, spot.z) }
            }
        }
        return nil
    }

    private func frame(_ subject: CameraSubject, _ aim: V3) -> Eye {
        let course = heading
        switch kind {
        case .waterline, .bank:
            var spot = place
            spot.y = max(place.y, subject.floor(place.x, place.z, water: 0.22, ground: 0.8))
            let away = simd_distance(aim, spot)
            return Eye(position: spot, forward: normalize(aim - spot), fov: min(48, max(9, 330 / away)))
        case .beside:
            // A second boat keeps pace and slowly falls back.
            let yaw = course + side * (1.15 + age * 0.05)
            var spot = aim + CameraSubject.direction(yaw, 0) * 7.2
            spot.y = max(0.75, subject.floor(spot.x, spot.z, water: 0.4))
            return Eye(position: spot, forward: normalize(aim - spot), fov: 32)
        case .drone:
            let yaw = course + side * (2.2 + age * 0.055)
            let spot = aim + CameraSubject.direction(yaw, 0) * 24 + V3(0, 9.5 + age * 0.25, 0)
            return level(subject.clear(spot, seeing: aim), aim, 36)
        case .reveal:
            // Starts on the boat and rises until the lake and its mountains fill the frame.
            let rise = ease(min(1, age / 11))
            let back = CameraSubject.direction(course, 0)
            let spot = aim - back * (8 + rise * 20) + V3(0, 1.6 + rise * 17, 0)
            return level(subject.clear(spot, seeing: aim), aim + back * (rise * 46) + V3(0, rise * 4, 0), 42)
        case .above:
            let spot = aim + V3(0, 15 + age * 0.4, 0)
            let up = CameraSubject.direction(course + side * (0.5 + age * 0.025), 0)
            return Eye(position: spot, forward: [0, -1, 0], up: up, fov: 34)
        }
    }

    private func level(_ spot: V3, _ aim: V3, _ fov: Float) -> Eye {
        Eye(position: spot, forward: normalize(aim - spot), fov: fov)
    }
}
