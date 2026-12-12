import Foundation

/// The Instrument's drawings as dots (docs/design/instrument/SPEC.md "Drawings"), from the boards' own code: `curve`, `paintMic`,
/// `paintCall` and `paint` in `tool.sh source S-1-start logic`, the speaker disc in SPEC.md. Size, loudness and time in, dots out; the
/// apps draw them. Places in points from the top left; a circle has rx == ry.
public struct InkDot: Sendable, Hashable {
    public var x, y, rx, ry: Double

    public init(x: Double, y: Double, rx: Double, ry: Double) { (self.x, self.y, self.rx, self.ry) = (x, y, rx, ry) }
    public init(x: Double, y: Double, r: Double) { self.init(x: x, y: y, rx: r, ry: r) }
}

private func smooth(_ x: Double) -> Double {
    let t = min(1, max(0, x))
    return t * t * (3 - 2 * t)
}

private func clamp(_ x: Double) -> Double { min(1, max(0, x)) }

/// The recording's halftone: rows of dots up from the bottom edge, as high as the channel is loud now.
public enum Waves {
    /// `second`: the call's curve, which drifts with another phase and sits between the microphone's dots. `gap`: 5 on the screens, 4 on H-foundation.
    public static func dots(width: Double, height: Double, loud: Double, time: Double, gap: Double = 5, second: Bool = false) -> [InkDot] {
        guard loud >= 0.01, width > 0, height > 0 else { return [] }
        let (phase, offset) = second ? (2.1, 1.75) : (0, 0)
        var dots: [InkDot] = []
        var x = offset
        while x < width {
            let ends = smooth(min(x, width - x) / (width * 0.22))
            let high = height * 0.95 * loud * ends
                * (0.6 + 0.25 * sin(x * 0.0125 - time * 0.7 + phase) + 0.15 * sin(x * 0.022 + time * 0.5 + phase * 2))
            var up = offset
            while up < high {
                let r = gap * 0.4 * pow(1 - up / high, 0.9) * min(1, high / 20)
                if r >= 0.15 {
                    let shifted = Int(((up - offset) / gap).rounded()) % 2 == 1
                    dots.append(InkDot(x: x + (shifted ? gap / 2 : 0), y: height - up, r: r))
                }
                up += gap
            }
            x += gap
        }
        return dots
    }
}

/// The microphone's grille: holes round a dome and down a cylinder. The voice leaves the middle row and runs up and down.
public struct Grille: Sendable {
    private struct Hole { let x, y, thin, tall, across: Double; let row: Int }

    /// Seconds between two rows away from the middle: row v shows the loudness v × 60 ms ago.
    public static let step = 0.06
    /// Rows from the middle that light; past this the taper is 0.
    public static let reach = 17

    private let holes: [Hole]
    /// The holes as they stand, and their light lower edge, 0.9 pt under each.
    public let rim, dark: [InkDot]

    /// The boards' grille is 194 × 218 pt.
    public init(width: Double, height: Double) {
        let radius = width / 2, middle = 118.0, step = 6.4
        var rows: [(y: Double, half: Double, tall: Double)] = []
        var f = step / radius / 2
        while f < .pi / 2 - 0.07 {
            rows.append((radius - radius * sin(f), radius * cos(f), max(0.34, cos(f))))
            f += step / radius
        }
        var y = radius + step / 2
        while y < height + step {
            rows.append((y, radius, 1))
            y += step
        }
        rows.sort { $0.y < $1.y }
        var mid = 0
        for (i, row) in rows.enumerated() where abs(row.y - middle) < abs(rows[mid].y - middle) { mid = i }
        var holes: [Hole] = []
        for (i, row) in rows.enumerated() {
            let count = max(3, Int((Double.pi * row.half / step).rounded()))
            for j in 0..<count {
                let a = ((Double(j) + 0.5 * Double(i % 2) + 0.25) / Double(count) - 0.5) * .pi, thin = cos(a)
                guard thin >= 0.16 else { continue }
                let x = radius + row.half * sin(a)
                holes.append(Hole(x: x, y: row.y, thin: thin, tall: row.tall, across: abs(row.half * sin(a)) / (radius * 0.94), row: abs(i - mid)))
            }
        }
        self.holes = holes
        rim = holes.map { InkDot(x: $0.x, y: $0.y + 0.9, rx: 2.1 * $0.thin, ry: 2.1 * $0.tall) }
        dark = holes.map { InkDot(x: $0.x, y: $0.y, rx: 2.1 * $0.thin, ry: 2.1 * $0.tall) }
    }

    /// The lit holes. `past[v]`: the loudness v × `step` ago, 0…1 (`Loudness.values`); missing ones are silence.
    public func lit(past: [Double], time: Double) -> [InkDot] {
        var dots: [InkDot] = []
        for hole in holes where hole.row < Self.reach && hole.row < past.count {
            let v = Double(hole.row)
            let loud = min(1, 1.3 * past[hole.row]) * sqrt(max(0, 1 - pow(v / Double(Self.reach), 2)))
            guard loud > 0.04, hole.across < loud else { continue }
            let q = 2.3 * pow(1 - hole.across / loud, 0.45) * (0.86 + 0.14 * sin(time * 5 + hole.x * 0.21 + v))
            if q > 0.35 { dots.append(InkDot(x: hole.x, y: hole.y, rx: q * hole.thin, ry: q * hole.tall)) }
        }
        return dots
    }
}

/// The call's strip on the microphone's base: columns of five dots, the newest at the right, as tall as the call was loud.
public enum CallStrip {
    /// Seconds between two columns: column i shows the loudness i × 110 ms ago.
    public static let step = 0.11
    /// Columns, for 5 s.
    public static let count = 46

    /// Every place, dark. The boards' strip is 260 × 30 pt.
    public static func places(width: Double, height: Double) -> [InkDot] {
        columns(width).flatMap { x in (-2...2).map { InkDot(x: x, y: height / 2 + Double($0) * 5, r: 0.8) } }
    }

    /// The lit dots. `past[i]`: the loudness i × `step` ago, 0…1.
    public static func lit(width: Double, height: Double, past: [Double]) -> [InkDot] {
        var dots: [InkDot] = []
        for (i, x) in columns(width).enumerated() {
            let loud = i < past.count ? past[i] : 0
            guard loud > 0.04 else { continue }
            for k in -2...2 {
                let q = 2.1 * clamp(loud * 3.2 - Double(abs(k)))
                if q > 0.35 { dots.append(InkDot(x: x, y: height / 2 + Double(k) * 5, r: q)) }
            }
        }
        return dots
    }

    private static func columns(_ width: Double) -> [Double] { Array(stride(from: width - 10, to: 8, by: -5.5).filter { $0 > 8 }) }
}

/// Test Microphone's meter (`.mtr` on `S-1-test-microphone`): a halftone of the last seconds, a column every 5 units from x 5, the newest
/// at the right. The board draws it as fixed dots; these are their rule, fitted (radius 2 at the bottom, shrinking to the column's top).
public enum Meter {
    /// Columns across the board's 360 units.
    public static let count = 71

    /// `columns[i]`: how high column i reaches, in units of `height` (the loudness then × `height`); 0 draws nothing.
    public static func dots(height: Double, columns: [Double]) -> [InkDot] {
        var dots: [InkDot] = []
        for (i, high) in columns.enumerated() {
            var k = 0.0
            while 5 * k < high {
                let r = 2 * pow(1 - 5 * k / high, 0.8)
                if r >= 0.1 { dots.append(InkDot(x: 5 * Double(i + 1) + k.truncatingRemainder(dividingBy: 2) * 2.5, y: height - 1 - 5 * k, r: r)) }
                k += 1
            }
        }
        return dots
    }
}

/// The file before its transcript, as a disc: one turn is the whole recording, the outer half of each ring the microphone, the inner
/// the call. Made once for a file; what is transcribed and how far the dots have grown are asked each time it is drawn.
public struct FileDisc: Sendable {
    private struct Place { let x, y, d, loud, f: Double }
    private let places: [Place]

    /// `size`: the disc's canvas, 542 pt on the boards. `outer` and `inner`: the loudness at a part of the recording, 0…1
    /// (`FileLoudness.outer(at:)`). It turns clockwise from 45° up right; the app turns it as a layer.
    public init(size: Double, outer: (Double) -> Double, inner: (Double) -> Double) {
        let radius = size / 2
        var places: [Place] = []
        for k in 0..<23 {
            let d = Double(k - 11) / 11, r = radius * (0.67 + 0.26 * d), isOuter = d >= 0
            let count = Int((2 * .pi * r / 7.2).rounded())
            for j in 0..<count {
                let f = (Double(j) + 0.5 * Double(k % 2)) / Double(count)
                let loud = isOuter ? outer(f) : inner(f)
                guard loud >= 0.04, abs(d) < loud else { continue }
                let a = -.pi / 4 - f * 2 * .pi
                places.append(Place(x: radius + r * cos(a), y: radius + r * sin(a), d: d, loud: loud, f: f))
            }
        }
        self.places = places
    }

    /// `done`: 0…1 of the turn transcribed or played, read in another ink. `grown`: 0…1, the dots coming in after Stop.
    public func dots(done: Double = 1, grown: Double = 1) -> (done: [InkDot], left: [InkDot]) {
        var read: [InkDot] = [], left: [InkDot] = []
        for place in places {
            let q = 2.9 * pow(1 - abs(place.d) / place.loud, 0.75) * grown
            guard q >= 0.25 else { continue }
            let dot = InkDot(x: place.x, y: place.y, r: q)
            if place.f <= done { read.append(dot) } else { left.append(dot) }
        }
        return (read, left)
    }
}

/// The transcript as a disc of 286 pt (R 143), SPEC.md "Speaker disc": a dot of the color of who speaks, as far out as it is loud.
/// One list of dots for each speaker; `width` is the stroke of a round dot, its diameter.
public struct SpeakerDisc: Sendable {
    public struct Dot: Sendable, Hashable { public let x, y, width: Double }

    /// From this length it is a long meeting: one wedge a minute, the color of who speaks most in it.
    public static let long = 1800.0
    /// The size the numbers are in.
    public static let size = 286.0

    public let speakers: [[Dot]]
    /// A long meeting's marks on the edge, one each ten minutes: from, to.
    public let marks: [(from: (x: Double, y: Double), to: (x: Double, y: Double))]

    /// `turns`: when each turn starts and who speaks it (0, 1, …, in order of first appearance), in order; a turn lasts to the next one.
    /// `loudness`: how loud a second of the recording is, 0…1 (the file's, the louder channel); nil: the boards' made-up voice.
    public init(turns: [(start: Double, speaker: Int)], length: Double, loudness: ((Double) -> Double)? = nil) {
        let r0 = Self.size / 2, z = length / 44, long = length >= Self.long, minutes = length / 60
        var speakers = [[Dot]](repeating: [], count: (turns.map(\.speaker).max() ?? -1) + 1)
        guard length > 0, !speakers.isEmpty else { (self.speakers, marks) = ([], []); return }
        let ends = turns.indices.map { $0 + 1 < turns.count ? turns[$0 + 1].start : length }
        // Who speaks most in each minute, and for how much of it.
        let wedges: [(speaker: Int, share: Double)] = long ? (0..<Int(minutes.rounded(.up))).map { m in
            let a = Double(m) * 60, b = min(length, a + 60)
            var said = [Double](repeating: 0, count: speakers.count)
            for (i, turn) in turns.enumerated() { said[turn.speaker] += max(0, min(b, ends[i]) - max(a, turn.start)) }
            let most = said.indices.max { said[$0] < said[$1] || (said[$0] == said[$1] && $0 > $1) } ?? 0
            return (most, b > a ? said[most] / (b - a) : 0)
        } : []
        for k in 0...16 {
            let d = Double(k - 8) / 8, r = r0 * (0.36 + (long ? 0.53 : 0.57) * Double(k) / 16)
            let count = Int(2 * .pi * r / (0.037 * r0))
            for j in 0..<count {
                let f = (Double(j) + 0.5 * Double(k % 2)) / Double(count), t = f * length
                let speaker: Int, loud: Double
                if long {
                    let wedge = wedges[min(wedges.count - 1, Int(f * minutes))]
                    speaker = wedge.speaker
                    loud = (0.5 + 0.5 * wedge.share) * (0.82 + 0.18 * sin(1.9 * f * minutes + Double(speaker)))
                } else {
                    guard let i = turns.lastIndex(where: { $0.start <= t }) else { continue }
                    speaker = turns[i].speaker
                    let w = Double(speaker), voice = loudness?(t) ?? (0.52 + 0.26 * sin(2.9 * t / z + w) + 0.22 * sin(6.7 * t / z + 1.3 * w))
                    loud = clamp((t - turns[i].start - 0.25 * z) / (0.5 * z)) * clamp((ends[i] - 0.35 * z - t) / (0.6 * z)) * voice
                }
                guard loud > 0.05, abs(d) < loud else { continue }
                let q = min(5, max(1, (5 * pow(1 - abs(d) / loud, 0.8)).rounded(.up)))
                let a = (-45 - 360 * f) * .pi / 180
                speakers[speaker].append(Dot(x: r0 + r * cos(a), y: r0 + r * sin(a), width: 0.0062 * r0 * q))
            }
        }
        self.speakers = speakers
        marks = long ? stride(from: 0, to: minutes, by: 10).map { m in
            let a = (-45 - 360 * m / minutes) * .pi / 180
            return ((r0 + 0.925 * r0 * cos(a), r0 + 0.925 * r0 * sin(a)), (r0 + 0.972 * r0 * cos(a), r0 + 0.972 * r0 * sin(a)))
        } : []
    }
}

/// A speaker's strip in the machine: their turns along the recording, in 2 pt ticks every 4 pt; a long meeting's: 21 bars, as tall
/// as how much of that time they speak.
public enum SpeakerLane {
    /// A part of the strip, in points: lit or silent, `height` 0…1 of the strip, from its bottom.
    public struct Part: Sendable, Hashable {
        public let x, width, height: Double
        public let lit: Bool
    }

    public static func parts(width: Double, turns: [(start: Double, speaker: Int)], length: Double, speaker: Int) -> [Part] {
        guard width > 0, length > 0 else { return [] }
        let ends = turns.indices.map { $0 + 1 < turns.count ? turns[$0 + 1].start : length }
        let mine = turns.indices.filter { turns[$0].speaker == speaker }.map { i -> (Double, Double) in
            // The boards' gradient stops, to a tenth of a percent.
            let place = { (t: Double) in (min(1, max(0, t / length)) * 1000).rounded() / 1000 * width }
            return (place(turns[i].start), place(ends[i]))
        }
        if length >= SpeakerDisc.long { return bars(width: width, turns: turns, ends: ends, length: length, speaker: speaker) }
        var parts: [Part] = []
        for x in stride(from: 0, to: width, by: 4) {
            let end = min(x + 2, width)
            var cuts = [x, end]
            for (a, b) in mine { cuts += [a, b].filter { $0 > x && $0 < end } }
            cuts.sort()
            for (a, b) in zip(cuts, cuts.dropFirst()) where b > a {
                let lit = mine.contains { $0.0 <= a && b <= $0.1 }
                if let last = parts.last, last.lit == lit, last.x + last.width == a, last.height == 1 {
                    parts[parts.count - 1] = Part(x: last.x, width: b - last.x, height: 1, lit: lit)
                } else {
                    parts.append(Part(x: a, width: b - a, height: 1, lit: lit))
                }
            }
        }
        return parts
    }

    /// `lmLane` in S-4-long-meeting: a bar from 4 % up, over a 1 pt line of silence.
    private static func bars(width: Double, turns: [(start: Double, speaker: Int)], ends: [Double], length: Double, speaker: Int) -> [Part] {
        let count = 21, step = length / Double(count)
        var parts: [Part] = []
        for k in 0..<count {
            let a = Double(k) * step, b = a + step
            let said = turns.indices.filter { turns[$0].speaker == speaker }.reduce(0.0) { $0 + max(0, min(b, ends[$1]) - max(a, turns[$1].start)) }
            let x = (Double(k) / Double(count - 1) * 1000).rounded() / 1000 * (width - 2), high = min(100, said / step * 100)
            parts.append(Part(x: x, width: 2, height: 0, lit: false))
            if high >= 4 { parts.append(Part(x: x, width: 2, height: high.rounded() / 100, lit: true)) }
        }
        return parts
    }
}

extension Ruler {
    /// A long meeting's ruler: a tick a minute, a longer one and a number every ten.
    public struct Minute: Sendable, Hashable {
        public let x: Double
        /// The ten minutes it stands at; nil for the others and for 0.
        public let number: Int?
        public let long: Bool
    }

    public static func minutes(width: Double, length: Double) -> [Minute] {
        guard length >= 60, width > 0 else { return [] }
        // Typed apart: Swift 6.2 (Xcode 26, the CI's) gives up on it as one expression.
        return (0...Int(length / 60)).map { (m: Int) -> Minute in
            let x: Double = Double(m) * 60 / length * width
            let ten = m % 10 == 0
            return Minute(x: x, number: m > 0 && ten ? m : nil, long: ten)
        }
    }
}
