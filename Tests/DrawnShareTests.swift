import Foundation

/// What a player sees of the share that is drawn: frames come in time soon after a view gets hard, and the picture
/// does not keep changing its sharpness.
extension Trials {
    static func drawnShare() {
        // As on low: a third of the frames draws the mirror, and the news of a frame comes two frames later.
        var steering = DrawnShare(0.5)
        let (range, aim) = (Float(0.33)...Float(0.5), 0.0145)
        var underway: [(Double, Float, Int)] = []
        var (frame, late, changes) = (0, 0, [(frame: Int, share: Float)]())
        func run(_ frames: Int, _ cost: Double, saving: Double = 0) {
            for _ in 0..<frames {
                let (share, relief) = (steering.share, steering.relief)
                steering.steer(within: range, aim: aim)
                if steering.share != share || steering.relief != relief { changes.append((frame, steering.share)) }
                let size = Double(steering.share * steering.share) / 0.25
                let time =
                    cost * (0.6 + 0.4 * size) * (frame % (3 + steering.relief) == 0 ? 1.12 : 0.97)
                    * (1 - saving * Double(steering.relief))
                underway.append((time, steering.share, steering.relief))
                if time > 1.0 / 60 { late += 1 }
                if underway.count > 2 {
                    let (seconds, share, relief) = underway.removeFirst()
                    steering.add(seconds, share: share, relief: relief)
                }
                frame += 1
            }
        }
        run(300, 0.012)
        check("share in an easy view", steering.share, 0.5...0.5, "")
        let hard = frame
        run(120, 0.0165)
        let first = changes.first { $0.frame >= hard }?.frame ?? 1000
        check("frames until it reacts to a hard view", Float(first - hard), 1...10, "")
        check("frames until it is there", Float((changes.last?.frame ?? 1000) - hard), 1...40, "")
        // A minute that is easy and hard by turns.
        (late, changes) = (0, [])
        for turn in 0..<12 { run(300, turn % 2 == 0 ? 0.012 : 0.0165) }
        check("late frames in a changing minute", Float(late), 0...70, "of 3600")
        var lasting = (longest: 0, now: 0)
        for (a, b) in zip(changes, changes.dropFirst()) where b.frame - a.frame < 45 {
            // Down, up and down again within a second and a half is a swing.
            lasting.now = b.share > a.share ? lasting.now + 1 : 0
            lasting.longest = max(lasting.longest, lasting.now)
        }
        check("climbs in a hurry", Float(lasting.longest), 0...0, "")
        // A view on the edge between two steps.
        changes = []
        run(3600, 0.0146)
        check("changes in a minute on the edge", Float(changes.count), 0...14, "")
        run(400, 0.03)
        check("the smallest share is kept", steering.share, 0.33...0.33, "")
        check("and the mirror waits longer", Float(steering.relief), 2...2, "frames")
        // A view that is easy only as long as the mirror waits.
        changes = []
        run(3600, 0.021, saving: 0.1)
        check("changes in a minute that needs the wait", Float(changes.count), 0...20, "")
        run(900, 0.010)
        check("until there is room again", Float(steering.relief), 0...0, "frames")
        let share = steering.share
        // Loading a place may stop one frame for long.
        run(1, 0.09)
        run(10, 0.010)
        check("one hitch costs no sharpness", steering.share - share, 0...1, "")
    }
}
