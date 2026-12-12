/// The ruler (docs/design/instrument/SPEC.md "Kinds", "Drawings"): where its ticks stand, what a press and a key make of its value.
public enum Ruler {
    public struct Tick: Sendable {
        public let x: Double
        public let long: Bool
    }

    /// Points between ticks, and ticks between long ones.
    private static let step = 8.0, long = 10
    /// The cap's width.
    public static let cap = 18.0

    public static func ticks(width: Double) -> [Tick] {
        (0..<count(width)).map { Tick(x: Double($0) * step, long: $0.isMultiple(of: long)) }
    }

    /// How far a ruler that shows a part, 0…1, is lit: to the end of a tick.
    public static func lit(_ part: Double, width: Double) -> Double {
        let count = count(width)
        return count == 0 ? 0 : (min(1, max(0, part)) * Double(count - 1)).rounded() * step + 1
    }

    /// Ticks that fit whole, 1 pt wide.
    private static func count(_ width: Double) -> Int { width < 1 ? 0 : Int((width - 1) / step) + 1 }

    public enum Step: Sendable { case back, forward, pageBack, pageForward, start, end }

    /// A key on a ruler of seconds.
    public static func move(_ step: Step, from value: Double, length: Double) -> Double {
        let to = switch step {
        case .back: value - 1
        case .forward: value + 1
        case .pageBack: value - 10
        case .pageForward: value + 10
        case .start: 0.0
        case .end: length
        }
        return min(max(0, length), max(0, to))
    }

    /// Where on the cap, from its middle, a press takes it. Beside the cap it is taken by its middle, so it comes to the pointer.
    public static func hold(at x: Double, cap middle: Double) -> Double {
        abs(x - middle) <= cap / 2 ? x - middle : 0
    }

    public static func value(at x: Double, held: Double, width: Double, length: Double) -> Double {
        width > 0 ? min(1, max(0, (x - held) / width)) * max(0, length) : 0
    }

    /// A click near a mark (a star, a minute) lands on it, so a minute's ruler can be hit to the second.
    public static func snap(_ value: Double, to marks: [Double], within: Double) -> Double {
        marks.min { abs($0 - value) < abs($1 - value) }.flatMap { abs($0 - value) <= within ? $0 : nil } ?? value
    }
}
