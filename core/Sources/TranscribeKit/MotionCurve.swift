/// The Instrument's curves (docs/design/instrument/SPEC.md "Motion"), to draw a move at any time of it.
public enum MotionCurve: Sendable {
    case out, travel, linear, smoothstep

    /// CSS's cubic-bezier(x1, y1, x2, y2).
    public var controls: (Double, Double, Double, Double) {
        switch self {
        case .out: (0.23, 1, 0.32, 1)
        case .travel: (0.77, 0, 0.175, 1)
        case .linear: (0, 0, 1, 1)
        case .smoothstep: (1.0 / 3, 0, 2.0 / 3, 1)
        }
    }

    /// 0…1 of the time to 0…1 of the move, as CSS does it.
    public func value(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        return Self.bezier(x, controls)
    }

    /// How far a move is, 0…1, so many ms after the press that starts it.
    public func progress(at elapsed: Double, duration: Double, delay: Double = 0) -> Double {
        duration > 0 ? value((elapsed - delay) / duration) : (elapsed < delay ? 0 : 1)
    }

    private static func bezier(_ x: Double, _ controls: (Double, Double, Double, Double)) -> Double {
        let (x1, y1, x2, y2) = controls
        func at(_ t: Double, _ a: Double, _ b: Double) -> Double { 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t }
        var low = 0.0, high = 1.0
        // x grows with t, so halving finds it; 50 halvings are as exact as a Double.
        for _ in 0..<50 {
            let mid = (low + high) / 2
            if at(mid, x1, x2) < x { low = mid } else { high = mid }
        }
        return at(high, y1, y2)
    }
}
