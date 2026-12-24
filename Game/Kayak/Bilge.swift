import EngineCore
import Foundation
import simd

/// Lake water inside the cockpit after a wet exit. It weighs the boat down and runs to the low side.
struct Bilge {
    /// Left in a sea kayak with bulkheads once it is turned back up. Full cockpits hold 40 to 60 litres.
    private static let flooded: Float = 45
    /// A hand pump at a steady pace: 30 litres a minute.
    private static let pumping: Float = 0.5
    /// With a cup and a sponge.
    private static let bailing: Float = 0.12
    /// Litres that the cockpit takes with somebody in it.
    private static let brim: Float = 60

    private(set) var litres: Float = 0
    private(set) var isPumping = false
    /// How far the pump is through its stroke, 0 to 1, one stroke a second. The first 0.55 is the pull that throws water.
    private(set) var stroke: Float = 0

    var weight: Float { litres * HullShape.gravity }

    mutating func flood() { litres = Self.flooded }

    mutating func take(_ water: Float) { litres = min(Self.brim, litres + water) }

    /// The pump takes both hands, so it only runs while the paddle rests.
    mutating func update(_ dt: Float, handsFree: Bool, hasPump: Bool) {
        isPumping = handsFree && hasPump && litres > 0
        if handsFree, !hasPump { litres = max(0, litres - Self.bailing * dt) }
        stroke = isPumping ? (stroke + dt).truncatingRemainder(dividingBy: 1) : 0
        if isPumping { litres = max(0, litres - Self.pumping * dt) }
    }

    /// Middle of the water in kayak axes: 0.2 m sideways per radian of heel, until it lies along one side.
    func centre(heel: Float) -> V3 { V3(min(0.15, max(-0.15, 0.2 * heel)), -0.02, 0) }
}
