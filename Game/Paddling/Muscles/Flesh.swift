import EngineCore
import simd

/// A rounded rod that belongs to a part. Bodies, sleeves and the shaft are made of these, and none may enter another.
struct Flesh {
    let part: Int
    /// Ends in the built pose. The same twice makes a ball.
    let from: V3
    let to: V3
    let radius: Float
}

/// Two rods that must not go into each other.
struct Touch {
    let a: Flesh
    let b: Flesh
    private static let friction: Float = 0.25

    /// `give` is how far skin and foam yield, in metres a newton.
    func part(_ parts: Parts, give: Float, _ h: Float) {
        let (a0, a1) = (parts[a.part].point(a.from), parts[a.part].point(a.to))
        let (b0, b1) = (parts[b.part].point(b.from), parts[b.part].point(b.to))
        let (p, q) = nearest(a0, a1, b0, b1)
        let between = q - p
        let far = length(between)
        let depth = a.radius + b.radius - far
        guard depth > 0, far > 1e-5 else { return }
        let way = between / far
        let (ra, rb) = (p - parts[a.part].place, q - parts[b.part].place)
        let push = depth / (parts[a.part].give(ra, way) + parts[b.part].give(rb, way) + give / (h * h))
        parts[a.part].push(way * -push, at: ra)
        parts[b.part].push(way * push, at: rb)
        rub(parts, ra, rb, way, push)
    }

    /// Skin on cloth drags.
    private func rub(_ parts: Parts, _ ra: V3, _ rb: V3, _ way: V3, _ push: Float) {
        func slid(_ i: Int, _ r: V3) -> V3 {
            let part = parts[i]
            return part.place + r - part.placeBefore - part.turnBefore.act(part.turn.inverse.act(r))
        }
        let slip = slid(b.part, rb) - slid(a.part, ra)
        let along = slip - way * dot(slip, way)
        let far = length(along)
        guard far > 1e-7 else { return }
        let line = along / far
        let give = parts[a.part].give(ra, line) + parts[b.part].give(rb, line)
        let drag = line * min(far / give, push * Self.friction)
        parts[a.part].push(drag, at: ra)
        parts[b.part].push(-drag, at: rb)
    }
}

/// The nearest points of two line segments.
private func nearest(_ a0: V3, _ a1: V3, _ b0: V3, _ b1: V3) -> (V3, V3) {
    let (u, v, w) = (a1 - a0, b1 - b0, a0 - b0)
    let (a, b, c) = (dot(u, u), dot(u, v), dot(v, v))
    let (d, e) = (dot(u, w), dot(v, w))
    guard a > 1e-8 || c > 1e-8 else { return (a0, b0) }
    guard a > 1e-8 else { return (a0, b0 + v * clamp01(e / c)) }
    guard c > 1e-8 else { return (a0 + u * clamp01(-d / a), b0) }
    let flat = a * c - b * b
    var s = flat > 1e-7 ? clamp01((b * e - c * d) / flat) : 0.5
    let t = clamp01((b * s + e) / c)
    s = clamp01((b * t - d) / a)
    return (a0 + u * s, b0 + v * t)
}

private func clamp01(_ x: Float) -> Float { min(1, max(0, x)) }
