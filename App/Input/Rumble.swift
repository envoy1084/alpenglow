import CoreHaptics
import EngineCore
import GameController
import simd

/// Lets the hands feel the water: the catch and pull of each blade, waves and knocks on the hull, stones under it.
@MainActor
final class Rumble {
    private var engine: CHHapticEngine?
    private weak var controller: GCController?
    private var deep = [false, false]
    private var fall: Float = 0
    private var rest: Float = 0
    private var before = V3.zero
    var strength: Float = 0.8

    func attach(_ next: GCController?) {
        guard next !== controller else { return }
        engine?.stop()
        engine = nil
        controller = next
        // A controller without motors has no haptics. The game plays on without them.
        guard let made = next?.haptics?.createEngine(withLocality: .default) else { return }
        made.isAutoShutdownEnabled = true
        made.resetHandler = { [weak made] in try? made?.start() }
        engine = made
    }

    func update(_ dt: Float, _ kayak: Kayak) {
        guard engine != nil, strength > 0 else { return }
        rest -= dt
        for side in 0..<2 {
            let now = kayak.bladeDepth[side] > 0.05
            if now, !deep[side], kayak.paddler.stroke != .rest {
                let speed = min(1, length(kayak.bladeSpeed[side]) / 2.6)
                play(0.22 + 0.4 * speed, sharpness: 0.35)
            }
            deep[side] = now
        }
        let sink = kayak.pointVelocity(.zero).y
        if fall < -0.35, sink > fall * 0.35 { play(min(1, -fall * 0.9), sharpness: 0.12, seconds: 0.16) }
        fall = min(sink, fall * exp(-dt * 8))
        // A jetty or another boat takes speed away at once. A stroke changes it by less than 3 m/s2.
        let knock = length((kayak.velocity - before) * SIMD3(1, 0, 1)) / max(dt, 1.0 / 240)
        before = kayak.velocity
        if knock > 6 { play(min(1, knock / 25), sharpness: 0.6, seconds: 0.1) }
        guard rest <= 0 else { return }
        let load = max(length(kayak.bladeForce[0]), length(kayak.bladeForce[1]))
        if kayak.aground, length(kayak.velocity) > 0.08 {
            play(min(1, 0.3 + kayak.grounding.scrape / 500), sharpness: 0.8, seconds: 0.09)
            rest = 0.11
        } else if load > 60 {
            // The pull hums in the hands, stronger with the water's push on the blade.
            play(min(0.5, load / 500), sharpness: 0.08, seconds: 0.09)
            rest = 0.09
        }
    }

    private func play(_ intensity: Float, sharpness: Float, seconds: TimeInterval = 0.06) {
        guard let engine else { return }
        let event = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity * strength),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                CHHapticEventParameter(parameterID: .decayTime, value: 0.1),
            ], relativeTime: 0, duration: seconds)
        do {
            try engine.start()
            let player = try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // The controller went away between two frames. The next one attaches afresh.
            self.engine = nil
            controller = nil
        }
    }
}
