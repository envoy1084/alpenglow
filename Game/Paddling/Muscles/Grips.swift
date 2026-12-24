import EngineCore
import simd

/// How each hand holds the shaft. The hand that pulls closes on it. The hand that pushes steers it with thumb and first
/// finger while the others open, and both close a moment before a blade goes in.
struct Grips {
    /// 0 a light hold, 1 a tight one, left then right.
    private(set) var tight = SIMD2<Float>(0.4, 0.4)
    /// 1 with a blade in the water.
    private(set) var wet: Float = 0
    /// How far the fingers have opened, 0 to 1.
    var open: SIMD2<Float> { simd_clamp(1.15 - tight * 1.35, .zero, .one) }

    mutating func update(_ dt: Float, _ kayak: Kayak) {
        let paddler = kayak.paddler
        let inWater = kayak.bladeDepth.contains { $0 > 0.02 }
        wet += ((inWater ? 1 : 0) - wet) * min(1, dt * 16)
        for side in Side.allCases {
            let i = side.rawValue
            let wanted: Float
            if let pulled = paddler.pulled {
                let works = side == paddler.side
                let pulling = pulled < 1 && paddler.phase > 0.12
                wanted = works ? (pulling ? 0.95 : 0.30) : (pulling ? 0.18 : 0.42)
            } else {
                wanted = paddler.stroke == .rest ? 0.30 : 0.85
            }
            tight[i] += (wanted - tight[i]) * min(1, dt * (wanted > tight[i] ? 15 : 7))
        }
    }
}
