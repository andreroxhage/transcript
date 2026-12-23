import Foundation

/// The Instrument's drawings as dots (docs/design/instrument/SPEC.md "Drawings"), from the boards' own code: `curve`, `paintMic`,
/// `paintCall` and `paint` in `tool.sh source S-1-start logic`, the speaker disc in SPEC.md. Size, loudness and time in, dots out; the
/// apps draw them. Places in points from the top left; a circle has rx == ry.
public struct InkDot: Sendable, Hashable {
    public var x, y, rx, ry: Double
    /// How much light: the ink's own share, 0…1, for most dots. The grille's lit holes (`Grille.voice`, `Grille.wake`) carry the
    /// launch film's light, which may pass 1 (`Grille.light` caps it, the bloom does not); its shown dots are 0…1.
    public var a: Double

    public init(x: Double, y: Double, rx: Double, ry: Double, a: Double = 1) { (self.x, self.y, self.rx, self.ry, self.a) = (x, y, rx, ry, a) }
    public init(x: Double, y: Double, r: Double, a: Double = 1) { self.init(x: x, y: y, rx: r, ry: r, a: a) }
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
        let offset = second ? 1.75 : 0
        var dots: [InkDot] = []
        var x = offset
        while x < width {
            let high = Self.high(at: x, width: width, height: height, loud: loud, time: time, second: second)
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

    /// How high the curve reaches at `x`, in a box `height` high: the halftone's column there, and the plate's lit holes.
    public static func high(at x: Double, width: Double, height: Double, loud: Double, time: Double, second: Bool = false) -> Double {
        let phase = second ? 2.1 : 0
        return height * 0.95 * loud * smooth(min(x, width - x) / (width * 0.22))
            * (0.6 + 0.25 * sin(x * 0.0125 - time * 0.7 + phase) + 0.15 * sin(x * 0.022 + time * 0.5 + phase * 2))
    }

    /// The display's plate lit from behind by the waves, as the launch film's talking wave (frames 182-270): the curve, in a band `wave`
    /// pt high along the plate's bottom, lights each of the plate's own holes under it, and nothing between them. As in the film, a lit
    /// hole is as bright up the hump and its dot shrinks toward the crest: 0.95 of the hole on the bottom row of a loud voice, 0.42 at
    /// the crest (the film's dots, a fifth larger than 0.8 and 0.35), the bottom row smaller too when the voice is low (the film: 0.53 under a three-row hump). The last 6 pt under the
    /// crest fade in. Where both channels reach a hole, the one that reaches higher there lights it. Each dot's `a`: 0…1, as `Grille.light`
    /// takes it.
    public static func holes(in plate: Plate, wave: Double = 260, mic: Double, call: Double?, time: Double) -> (mic: [InkDot], call: [InkDot]) {
        var lit: (mic: [InkDot], call: [InkDot]) = ([], [])
        let channels = [(mic, false), (call ?? 0, true)].filter { $0.0 >= 0.01 }
        guard !channels.isEmpty else { return lit }
        for hole in plate.dark {
            let up = plate.height - hole.y
            guard up < wave else { continue }
            var best: (dot: InkDot, call: Bool)?
            for (loud, second) in channels {
                let high = Self.high(at: hole.x, width: plate.width, height: wave, loud: loud, time: time, second: second)
                guard up < high else { continue }
                let k = min(0.95, 0.42 + 0.54 * (1 - up / high) * min(1, high / 120))
                if best.map({ k > $0.dot.rx / Plate.hole }) ?? true {
                    best = (InkDot(x: hole.x, y: hole.y, r: Plate.hole * k, a: clamp((high - up) / 6)), second)
                }
            }
            guard let best else { continue }
            if best.call { lit.call.append(best.dot) } else { lit.mic.append(best.dot) }
        }
        return lit
    }
}

/// The microphone's grille: holes round a dome and down a cylinder. The voice leaves the middle row's middle and runs out round it.
public struct Grille: Sendable {
    private struct Hole { let x, y, thin, tall: Double }

    /// Points between two holes along a row, and between two rows.
    static let spacing = 6.4
    /// Seconds between two values of the past (SPEC "Drawings": the last 1.0 s, one value per 60 ms).
    public static let step = 0.06
    /// Values of the past `voice` shows, out to `span` from the middle; past that the voice is older than a second.
    public static let reach = 17
    /// Under this loudness the grille is dark (the launch film's quiet level).
    public static let quiet = 0.031
    /// Seconds: how fast what `voice` shows of the past dims with its age as it travels out.
    public static let fade = 0.35
    /// The past's light spread over about three steps (offset in steps, weight), so an attack's step in time is no hard edge in space.
    private static let feather: [(Double, Double)] = [(-2, 1), (-1, 2), (0, 3), (1, 2), (2, 1)].map { ($0.0, $0.1 / 9) }

    private let holes: [Hole]
    /// Each hole by its middle.
    private let index: [SIMD2<Double>: Int]
    /// The film's lattice, every other hole of every other row with the middle row among them (`coarse` in its `blender/scene.py`):
    /// the launch lights only these, at the film's pitch.
    private let lattice: [Hole]
    /// The lattice's places, for the tests.
    let lamps: Set<[Double]>
    /// The lamp the launch goes out on: where the film's voice lights (its `MIC_CORE`, 97 × 152 of its 194 × 218 grille).
    private let lastLamp: Hole?
    private let width, height: Double
    /// Where the voice is now, the row where the film's microphone lights, and how far one second of it runs out from there (the head's half width,
    /// inside its edge), in pt.
    private let source: (x: Double, y: Double), span: Double
    /// The holes as they stand, and their light lower edge, 0.9 pt under each.
    public let rim, dark: [InkDot]

    /// The boards' grille is 194 × 218 pt.
    public init(width: Double, height: Double) {
        let radius = width / 2, middle = 118.0, step = Self.spacing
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
        var holes: [Hole] = [], lattice: [Hole] = []
        for (i, row) in rows.enumerated() {
            let count = max(3, Int((Double.pi * row.half / step).rounded()))
            var k = 0
            for j in 0..<count {
                let a = ((Double(j) + 0.5 * Double(i % 2) + 0.25) / Double(count) - 0.5) * .pi, thin = cos(a)
                guard thin >= 0.16 else { continue }
                let x = radius + row.half * sin(a)
                let hole = Hole(x: x, y: row.y, thin: thin, tall: row.tall)
                holes.append(hole)
                if (i - mid) % 2 == 0, k % 2 == ((i - mid) / 2) & 1 { lattice.append(hole) }
                k += 1
            }
        }
        self.lattice = lattice
        lamps = Set(lattice.map { [$0.x, $0.y] })
        index = Dictionary(holes.indices.map { (SIMD2(holes[$0].x, holes[$0].y), $0) }, uniquingKeysWith: { a, _ in a })
        // The head is the boards' grille grown at the sides, so its dome and everything under it sit that much lower.
        let core = (x: radius, y: 152 + radius - 97)
        lastLamp = lattice.min { hypot($0.x - core.x, $0.y - core.y) < hypot($1.x - core.x, $1.y - core.y) }
        (self.width, self.height) = (width, height)
        // The voice lights where the film's microphone does, round `core`, not the head's middle.
        let low = rows.min { abs($0.y - core.y) < abs($1.y - core.y) }!.y
        (self.source, span) = ((radius, low), 0.94 * radius)
        self.holes = holes
        rim = holes.map { InkDot(x: $0.x, y: $0.y + 0.9, rx: 2.1 * $0.thin, ry: 2.1 * $0.tall) }
        dark = holes.map { InkDot(x: $0.x, y: $0.y, rx: 2.1 * $0.thin, ry: 2.1 * $0.tall) }
    }

    /// How far a loudness lights, as a share of `span` from the middle: none at `quiet`, then in step with the loudness up to 0.72
    /// at 0.85, as the film's blob, whose radius follows its light (r90 = 23 + 48 × light). Quiet speech lights a few holes in
    /// the middle, ordinary speech (0.4-0.7) a broad blob, and a loud voice the film's 66-71 pt, never the dome. Its edge dims through `voice`'s Gaussian.
    static func extent(_ loud: Double) -> Double { 0.72 * clamp((loud - quiet) / 0.82) }

    /// The voice's light while recording: every hole may light, behind the metal. `past[v]`: the loudness v × `step` ago, 0…1
    /// (`Envelope.past`); missing ones are silence. A hole d of `span` from the middle shows what was heard d × `reach` steps ago, so
    /// each phrase leaves the middle as a round ring; the loudness now lights at once as far as it reaches (the film's one-frame
    /// attack), a round core inside the rings. Within the extent of its loudness a hole's light falls as a Gaussian from the middle, as
    /// the film's (`mic_field`): a bright plateau, then smaller and dimmer holes out to the edge. What was heard earlier dims with its
    /// age as it travels (`fade`), and is spread over about two steps, so a ring fades on its way out and ends softly, as the film's blob
    /// does, not as a bright band with a hard round edge. Only the voice moves it, never the clock. Each dot's `a` is the
    /// film's light, as `wake`'s.
    public func voice(past: [Double]) -> [InkDot] {
        guard let now = past.first, past.contains(where: { $0 > Self.quiet }) else { return [] }
        let heard = { (v: Int) in v < past.count ? past[max(0, v)] : 0 }
        let at = { (s: Double) -> Double in
            let v = Int(s.rounded(.down)), f = s - Double(v)
            return heard(v) + (heard(v + 1) - heard(v)) * f
        }
        let glow = { (loud: Double, d: Double) -> Double in
            let w = Self.extent(loud)
            guard w > 0 else { return 0 }
            let x = d / w / 0.51
            return (0.3 + loud) * exp(-x * x)
        }
        var dots: [InkDot] = []
        for hole in holes {
            let d = hypot(hole.x - source.x, hole.y - source.y) / span, s = d * Double(Self.reach)
            var then = 0.0
            for (o, w) in Self.feather { then += w * glow(at(max(0, s + o)), d) }
            // The dimmest holes ease out, so the blob's edge has no step where they stop.
            let full = max(glow(now, d), then * exp(-s * Self.step / Self.fade)), a = full * clamp((full - 0.02) / 0.06)
            guard a > 0.005 else { continue }
            // The light inside its hole, a third of it when dim to nearly all of it in the bright middle, as the film's dots grow
            // toward its middle; the bore stays a dark ring round it.
            let k = 0.35 + 0.6 * sqrt(clamp(a / 1.1))
            dots.append(InkDot(x: hole.x, y: hole.y, rx: 2.1 * hole.thin * k, ry: 2.1 * hole.tall * k, a: a))
        }
        return dots
    }

    /// The light of the launch, `progress` 0…1 of it (the app's `Move.wake`): the launch film's ending (`endingLight` in its
    /// `remotion/src/mid.mjs`, frames 862-1008) in 1200 ms. Each lattice hole comes up over 0.164, the bottom row first and the top
    /// row 0.287 later, each a little apart; the bottom rows brightest, then down the middle. The whole grille holds until 0.712, then a
    /// ring closes on the lamp where the voice will light, which goes out last. Each disc is the film's size and brighter than the
    /// film's. Dark at 0 and from 1 on. `dark`: on the dark-mode head, whose metal is darker.
    public func wake(at progress: Double, dark: Bool = false) -> [InkDot] {
        guard progress > 0, progress < 1, let lastLamp, let low = lattice.map(\.y).max(), let high = lattice.map(\.y).min(), low > high else { return [] }
        let pitch = 2 * Self.spacing, far = lattice.map { hypot($0.x - lastLamp.x, $0.y - lastLamp.y) }.max()! + 2 * pitch
        let x = clamp((progress - 0.712) / 0.288)
        let ring = far * (1 - (1 - (1 + 4 * x) * exp(-4 * x)) / (1 - 5 * exp(-4.0)))
        var dots: [InkDot] = []
        for hole in lattice {
            let u = (low - hole.y) / (low - high)
            let share = pow(clamp(1 - u / 0.306), 1.3)
            let centre = 1 - 0.45 * min(1, hypot((hole.x - width / 2) / (width / 2), 0.8 * (hole.y - height / 2) / (height / 2)))
            let level = 0.65 * share + 0.4 * centre * (1 - share)
            let up = smooth((progress - 0.287 * u - 0.027 * Self.hash(hole.x, hole.y)) / 0.164)
            let keep = progress < 0.712 ? 1 : smooth((ring - hypot(hole.x - lastLamp.x, hole.y - lastLamp.y)) / (1.5 * pitch))
            let o = level * up * keep
            guard o > 0.004 else { continue }
            // The film's `o` is how much of its dot shows, 0.71 of the hole. Its blue on a black plate reads as light; coral that dim
            // on the head's lighter metal reads as brown specks. So the dot keeps the film's size and shows √o on the bottom rows and
            // o^0.45 above them, where the metal is lighter (as light: `light`'s inverse below its knee): it stands out from the metal
            // as the film's does from its plate, and the bottom rows stay the brightest (the rows above about 0.7 of them). The dark
            // head's metal is darker still, so there the rows above show o^0.68 and lead the film's way, at about 0.55 of the bottom rows.
            let above = dark ? 0.68 : 0.45, shown = above + (0.5 - above) * share
            dots.append(InkDot(x: hole.x, y: hole.y, rx: 2.1 * hole.thin * 0.71, ry: 2.1 * hole.tall * 0.71,
                               a: Self.unlifted(Self.peak * pow(o, 2.2 * shown))))
        }
        return dots
    }

    /// What goes dark round the light: each lit hole's bore, 0.4 pt past its light and the hole, over its own lip; nothing past it,
    /// so the metal between the holes stays the head's own. `shown`: `light(_:).edge`. Each dot's `a`: how dark.
    public func veil(_ shown: [InkDot]) -> [InkDot] {
        shown.compactMap { dot in
            guard var bore = bore(dot) else { return nil }
            bore.a = min(1, 1.5 * dot.a)
            return bore
        }
    }

    /// How much of a lit hole's light its halo puts in its bore: the film's bore shows up to a tenth of the core at the hole's rim.
    static let boreLight = 0.12

    /// The light escaping a lit hole into its bore: each lit hole's bore at `boreLight` of its light, in the light's colour, over the
    /// bore's dark. `shown`: `light(_:).edge`.
    public func halo(_ shown: [InkDot]) -> [InkDot] {
        shown.compactMap { dot in
            guard var bore = bore(dot) else { return nil }
            bore.a = Self.boreLight * dot.a
            return bore
        }
    }

    /// The discs as drawn over their halo and rims (in the same colour), so each one's middle shows its own light, not their sum.
    /// `edge`: `light(_:).edge`.
    public static func over(_ edge: [InkDot]) -> [InkDot] { over(edge, under: [boreLight] + rims.map(\.share)) }

    /// `under`: each disc under one, as its share of that one's light, every one covering its middle.
    static func over(_ edge: [InkDot], under shares: [Double]) -> [InkDot] {
        edge.map { dot in
            var drawn = dot
            let under = shares.reduce(1) { $0 * (1 - $1 * dot.a) }
            drawn.a = dot.a >= 1 ? 1 : max(0, 1 - (1 - dot.a) / under)
            return drawn
        }
    }

    /// A lit hole's bore: 0.4 pt past its light or the hole, and its own lip, 0.9 pt under it.
    private func bore(_ dot: InkDot) -> InkDot? {
        guard let hole = index[SIMD2(dot.x, dot.y)].map({ holes[$0] }) else { return nil }
        return InkDot(x: dot.x, y: dot.y + 0.45, rx: max(2.1 * hole.thin, dot.rx) + 0.4 * hole.thin,
                      ry: max(2.1 * hole.tall, dot.ry) + 0.4 * hole.tall + 0.45)
    }

    /// The film's light at its cap (`MIC_PEAK` in its `blender/scene.py`): a hole this lit or more shows its full brightness.
    public static let peak = 0.68
    /// What the film's haze sheet and glow add to each of its microphone's dots. The app leaves them out, since they wash the metal,
    /// and gives their light to the dot: the film's frame 202 shows pale peach dots out to 4 lattice pitches, where its bare light is 0.25.
    public static let lift = 2.3

    /// The light with `lift`, given in full only toward the knee: a dim hole at the blob's edge keeps its own light, so the blob is a
    /// broad plateau with a firm edge, as the film's, not a wide bright skirt.
    public static func lifted(_ a: Double) -> Double { a * (1 + (lift - 1) * smooth(a / 0.25)) }

    /// The light that `lifted` turns into `a`.
    private static func unlifted(_ a: Double) -> Double {
        var (low, high) = (0.0, max(0, a))
        for _ in 0..<30 {
            let mid = (low + high) / 2
            if lifted(mid) < a { low = mid } else { high = mid }
        }
        return (low + high) / 2
    }

    /// A lit hole as the launch film's plate lights it from behind (`HoleLight` in its `blender/scene.py`): the disc sits inside the
    /// hole, its brightness the light (with `lift`) capped at the film's knee (`mic_cap`), so a peak stays coral and the middle of a loud
    /// voice is one broad bright plateau. A hole lit past 0.55 (toward the middle of a loud voice) has a pale core: 0.70 of the disc
    /// from 1.1, 0.58 held, graded out into the coral as four discs, the largest first and faintest. `rim`: the disc's soft edge, two
    /// for each disc (a tenth wider at 0.55 of its light, a fifth wider at a quarter), drawn under it, so it falls off as a light
    /// does, not as a sticker. `lit`: from `voice` or `wake`. Each dot's `a`: 0…1.
    /// The disc's soft edge, drawn under it: how much wider than the disc, and how much of its light.
    static let rims: [(wider: Double, share: Double)] = [(1.1, 0.55), (1.22, 0.25)]

    public static func light(_ lit: [InkDot]) -> (edge: [InkDot], core: [InkDot], rim: [InkDot]) {
        let (knee, peak) = (0.5, Self.peak)
        var edge: [InkDot] = [], core: [InkDot] = [], rim: [InkDot] = []
        for dot in lit {
            let a = min(Self.lifted(dot.a), 1.7), capped = a <= knee ? a : knee + (peak - knee) * tanh((a - knee) / (peak - knee))
            // The film's light is linear; the dot's share of it on the screen is not.
            let shown = pow(max(0, capped) / peak, 1 / 2.2)
            edge.append(InkDot(x: dot.x, y: dot.y, rx: dot.rx, ry: dot.ry, a: shown))
            for (wider, share) in Self.rims {
                rim.append(InkDot(x: dot.x, y: dot.y, rx: dot.rx * wider, ry: dot.ry * wider, a: share * shown))
            }
            let k = 0.70 * pow(min(1, dot.a / 1.1), 1.5)
            guard k >= 0.25 else { continue }
            // The film's core: 212, 206 and 197 to 184 at 0.75 of the dot.
            for (part, share) in [(1.0, 0.3), (0.75, 0.5), (0.5, 0.75), (0.25, 1.0)] {
                core.append(InkDot(x: dot.x, y: dot.y, rx: dot.rx * k * part, ry: dot.ry * k * part, a: shown * share))
            }
        }
        return (edge, core, rim)
    }

    /// The bloom: the light escaping the lit holes, as the film's plate shows it (its compositor's Fog Glow). A Gaussian `spread` pt
    /// wide round each hole (1.5 hole radii), `bloom` of the hole's light at its middle, so about a tenth of the core at its rim and a
    /// few percent on the metal between two lit holes. It follows the uncapped light, so it fades before the capped cores. On cells of
    /// `cell` pt, so the app draws it stretched for next to nothing. 0…1: how much of the light's colour covers a place.
    public struct Haze: Sendable {
        /// At a hole's middle, per unit of the film's light.
        public static let bloom = 0.09
        public let columns, rows: Int
        public let cell: Double
        /// Row by row from the top left.
        public let values: [Double]

        public init(of lit: [InkDot], width: Double, height: Double, cell: Double = 1.6, spread: Double = 3.15, bloom: Double = Self.bloom) {
            let (columns, rows) = (Int((width / cell).rounded(.up)), Int((height / cell).rounded(.up)))
            var values = [Double](repeating: 0, count: columns * rows)
            let reach = 3 * spread, width = 2 * spread * spread
            // The Gaussian is a row's times a column's: a hole's bloom costs a row and a column of exp, not one per cell.
            var across = [Double](repeating: 0, count: columns)
            for dot in lit where dot.a > 0 {
                let (i0, i1) = (max(0, Int((dot.x - reach) / cell)), min(columns - 1, Int((dot.x + reach) / cell)))
                let (j0, j1) = (max(0, Int((dot.y - reach) / cell)), min(rows - 1, Int((dot.y + reach) / cell)))
                guard i0 <= i1, j0 <= j1 else { continue }
                for i in i0...i1 {
                    let dx = (Double(i) + 0.5) * cell - dot.x
                    across[i] = exp(-dx * dx / width)
                }
                for j in j0...j1 {
                    let dy = (Double(j) + 0.5) * cell - dot.y, down = dot.a * exp(-dy * dy / width), row = j * columns
                    for i in i0...i1 { values[row + i] += down * across[i] }
                }
            }
            for k in values.indices where values[k] > 0 { values[k] = min(1, bloom * values[k]) }
            (self.columns, self.rows, self.cell, self.values) = (columns, rows, cell, values)
        }

        /// While recording, when every hole may light 6.4 pt apart: a finer bloom, so the light escapes round each hole and does not
        /// wash the metal between them.
        public static func fine(of lit: [InkDot], width: Double, height: Double) -> Haze {
            Haze(of: lit, width: width, height: height, cell: 0.8, spread: 1.5, bloom: 0.2)
        }
    }

    /// The grille's own loudness, as the launch film's microphone follows its voice (attack in one frame, decay tau about
    /// 0.29 s, a pause dark in 0.1 s), and the last second of it for `voice`. `Loudness` is smoothed over 0.9 s for the waves and the
    /// strip, which would blur the film's syllables; this one is fed every frame.
    public struct Envelope: Sendable {
        /// Seconds: the fall while talking; how long a pause takes to go dark (the film's gate, linear from wherever it is).
        public static let release = 0.29, gate = 0.1
        public private(set) var loud = 0.0
        private var last: Double?, quiet = 0.0
        /// The loudness at each frame of the last second and the frame before it, oldest first.
        private var heard: [(time: Double, loud: Double)] = []

        public init() {}

        /// `level`: the level over the room's floor now (`Loudness.floor`), 0…1, on `Loudness`'s scale; `time` in seconds.
        public mutating func add(_ level: Double, at time: Double) {
            if let last, time <= last { return }
            let dt = last.map { min(0.5, time - $0) } ?? 0
            last = time
            quiet = level > 0 ? 0 : quiet + dt
            loud = max(1 - exp(-2.1 * level), loud * exp(-dt / Self.release))
            // A pause forgets the phrase: the next one starts from the middle.
            guard quiet < Self.gate else { return (loud, heard) = (0, []) }
            heard.append((time, loud))
            let kept = time - Double(Grille.reach) * Grille.step
            while heard.count > 1, heard[1].time <= kept { heard.removeFirst() }
        }

        /// The loudness now and each `Grille.step` back, `Grille.reach` of them, as `voice` takes them; nothing before the first frame.
        public var past: [Double] {
            let open = 1 - quiet / Self.gate
            return (0..<Grille.reach).map { v in
                guard let last, let first = heard.first else { return 0 }
                let t = last - Double(v) * Grille.step
                guard t >= first.time else { return 0 }
                guard let after = heard.firstIndex(where: { $0.time >= t }) else { return open * heard[heard.count - 1].loud }
                guard after > 0 else { return open * heard[0].loud }
                let (a, b) = (heard[after - 1], heard[after])
                return open * (a.loud + (b.loud - a.loud) * (t - a.time) / (b.time - a.time))
            }
        }
    }

    /// 0…1 for a place, the same each launch: the film's `hash` in `board.mjs`.
    private static func hash(_ x: Double, _ y: Double) -> Double {
        let s = sin(x * 12.9898 + y * 78.233) * 43758.5453
        return s - s.rounded(.down)
    }
}

/// The display's plate, as the launch film draws it: a perforated metal plate, a staggered grid of holes over the whole face, each with
/// a light lower lip. Places in points from the display's top left; drawn once for a size.
public struct Plate: Sendable {
    /// Points between two holes in a row and between two rows; a hole's radius. The film: 36 holes across its display.
    public static let pitch = 20.0, hole = 3.6
    /// The holes as they stand, and their light lower lip, 1.2 pt under each.
    public let rim, dark: [InkDot]
    public let width, height: Double

    /// `corner`: the display's corner radius; no hole is cut into a rounded corner.
    public init(width: Double, height: Double, corner: Double) {
        let (p, r) = (Self.pitch, Self.hole)
        (self.width, self.height) = (width, height)
        let columns = Int(((width - 2 * r - p / 2) / p).rounded(.down)) + 1, rows = Int(((height - 2 * r) / p).rounded(.down)) + 1
        let x0 = (width - Double(columns - 1) * p - p / 2) / 2, y0 = (height - Double(rows - 1) * p) / 2
        var dark: [InkDot] = []
        for i in 0..<max(0, rows) {
            for j in 0..<max(0, columns) {
                let (x, y) = (x0 + Double(i % 2) * p / 2 + Double(j) * p, y0 + Double(i) * p)
                let (cx, cy) = (min(max(x, corner), width - corner), min(max(y, corner), height - corner))
                guard x - r >= 0, x + r <= width, y - r >= 0, y + r <= height, hypot(x - cx, y - cy) + r <= corner else { continue }
                dark.append(InkDot(x: x, y: y, r: r))
            }
        }
        self.dark = dark
        rim = dark.map { InkDot(x: $0.x, y: $0.y + 1.2, r: r) }
    }

    /// The light round a lit hole (`Waves.holes`), as the launch film's plate shows it: a little in the hole's bore (0.14 of the core at its
    /// rim), and a little escaping past it, about 8 % of the core to 1.35 hole radii and 2.5 % to 1.9, then nothing: the metal between
    /// the holes stays dark. Widest first; in the light's colour, under its disc. `edge`: `Grille.light(_:).edge`.
    public static func halo(_ edge: [InkDot]) -> [InkDot] {
        edge.flatMap { dot in glow.map { InkDot(x: dot.x, y: dot.y, r: hole * $0.radius, a: $0.share * dot.a) } }
    }

    /// `halo`'s discs: their radius in hole radii, and how much of the light.
    private static let glow: [(radius: Double, share: Double)] = [(1.9, 0.025), (1.35, 0.05), (1.0, 0.08)]

    /// The discs as drawn over their halo and rims, so each one's middle shows its own light, not their sum (`Grille.over`).
    public static func over(_ edge: [InkDot]) -> [InkDot] { Grille.over(edge, under: glow.map(\.share) + Grille.rims.map(\.share)) }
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
