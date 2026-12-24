extension Raft {
    struct Habit {
        let wings: WingHabit
        /// Metres per second at ease and in haste on the water.
        let cruise: Float
        let haste: Float
        let length: Float
        /// Metres to the kayak at which it swims off, and at which it gives up the water.
        let wary: Float
        let alarm: Float
        var dives = false
        var dabbles = false
        var flies = true
        /// Metres the body lies deeper than its model does, for a bird at ease on small waves.
        var sits: Float = 0

        static let mallard = Habit(
            wings: .mallard, cruise: 0.42, haste: 1.1, length: 0.55, wary: 11, alarm: 4.5, dabbles: true,
            sits: 0.012)
        static let mother = Habit(
            wings: .mallard, cruise: 0.34, haste: 1.0, length: 0.55, wary: 13, alarm: 0, dabbles: true,
            flies: false, sits: 0.012)
        static let duckling = Habit(
            wings: .mallard, cruise: 0.36, haste: 1.05, length: 0.16, wary: 13, alarm: 0, dabbles: true,
            flies: false, sits: 0.015)
        static let goosander = Habit(
            wings: .goosander, cruise: 0.53, haste: 1.4, length: 0.63, wary: 14, alarm: 5, dives: true,
            flies: false)
        static let chick = Habit(
            wings: .goosander, cruise: 0.54, haste: 1.4, length: 0.17, wary: 14, alarm: 0, flies: false,
            sits: 0.013)
        static let tufted = Habit(
            wings: .tufted, cruise: 0.38, haste: 1.2, length: 0.43, wary: 12, alarm: 5, dives: true)
        static let coot = Habit(
            wings: .coot, cruise: 0.38, haste: 1.0, length: 0.38, wary: 10, alarm: 4, dives: true)
        static let grebe = Habit(
            wings: .grebe, cruise: 0.45, haste: 1.1, length: 0.48, wary: 12, alarm: 7, dives: true, flies: false)
        static let swan = Habit(
            wings: .swan, cruise: 0.45, haste: 0.9, length: 1.45, wary: 9, alarm: 2.5, dabbles: true)
    }

    struct Member {
        let kind: AnimalKind
        let model: String
        let habit: Habit

        func plumage(_ day: Float) -> String {
            switch model {
            case "MallardDrake" where (185...263).contains(day): "MallardEclipse"
            case "TuftedDrake" where (200...275).contains(day): "TuftedEclipse"
            case "GoosanderDrake" where (170...266).contains(day): "Goosander"
            case "Grebe" where !(55...274).contains(day): "GrebeWinter"
            default: model
            }
        }
    }
}
