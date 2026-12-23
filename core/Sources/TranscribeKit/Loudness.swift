import Foundation

/// How loud the last second sounded, 0…1, for the recording's waves, grille and call strip: smoothed so it rises and sinks softly, and
/// exactly 0 from 0.9 s into a pause.
public struct Loudness {
    /// Seconds between samples.
    public static let step = 0.1
    /// The last 10 s as they came, and the last 6.4 s above the room's noise: the call strip looks 5 s back, each value over 0.9 s.
    private var levels: [Double] = []
    private var heard: [Double] = []
    /// The level a voice must pass: the room's noise and a margin, as of the newest sample.
    public private(set) var floor = 0.04
    /// The newest sample over `floor`, unsmoothed.
    public var newest: Double { heard.last ?? 0 }

    public init() {}

    /// `level`: the input level, 0…1, one per `step`.
    public mutating func add(_ level: Double) {
        levels = levels.suffix(99) + [level]
        // The room is what the quietest tenth of the last 10 s sounds like; capped, so a long talk without a pause still shows.
        let room = min(0.25, levels.sorted()[levels.count / 10])
        floor = max(0.04, room + 0.06)
        heard = heard.suffix(63) + [max(0, level - floor)]
    }

    /// `age`: seconds since the newest sample. One sample late, so there is always a next sample to glide to.
    public func value(age: Double) -> Double { values(age: age, step: 0, count: 1)[0] }

    /// The loudness at `age`, and `count - 1` more each `step` seconds further back (the grille, the call strip). Before the first sample: 0.
    public func values(age: Double, step: Double, count: Int) -> [Double] {
        guard heard.contains(where: { $0 > 0 }) else { return Array(repeating: 0, count: count) }
        let newest = Double(heard.count - 2) + min(1, max(0, age / Self.step))
        return (0..<count).map { back in
            let at = newest - Double(back) * step / Self.step
            var sum = 0.0
            for index in 0..<90 {
                sum += Self.weights[index] * level(at: at - Double(index) / 10)
            }
            return 1 - exp(-sum / Self.total * 2.1)
        }
    }

    private func level(at position: Double) -> Double {
        guard position >= 0 else { return 0 }
        let index = Int(position), part = position - Double(index)
        return heard[index] + (heard[min(index + 1, heard.count - 1)] - heard[index]) * part
    }

    /// In 10 ms steps back from now: rises over 0.2 s, sinks over 0.7 s.
    private static let weights = (0..<90).map { smooth(Double($0) / 20) * (1 - smooth((Double($0) - 20) / 70)) }
    private static let total = weights.reduce(0, +)

    private static func smooth(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
}
