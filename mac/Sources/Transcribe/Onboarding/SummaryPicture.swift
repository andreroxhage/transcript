// grid: boards
import SwiftUI
import TranscribeKit

/// Step 5's picture (`V5-summaries*`): a display, 496 × 424, whose holes light up as a conversation in two voices, white and the
/// call's blue, taking turns; it flows to the right and condenses into three short points on a page. Without a local AI app the page
/// stays empty; while the model downloads the turns flow toward it. Each hole wakes once (`Move.holeWake`, delayed by its place) as
/// the step opens, and the holes a change brings wake as it comes; those it takes away dim over `Move.lamp` (a download that fails).
/// With Reduce Motion and in snapshots it is the still.
struct SummaryPicture: View {
    enum Kind {
        /// Nothing to summarize with yet.
        case empty
        /// The model downloads.
        case flowing
        case summarized
    }

    let kind: Kind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Since when the holes in `waking` light up, each after its own delay; nil once they all have.
    @State private var since: Date?
    @State private var waking: [Int: Double] = [:]
    @State private var glowWakes = false
    /// The holes a change took away, dimming since `dimming`; empty once they are dark.
    @State private var going: [Hole] = []
    @State private var dimming: Date?

    var body: some View {
        let holes = Self.holes(kind)
        TimelineView(.animation(paused: since == nil && dimming == nil)) { timeline in
            let elapsed = since.map { timeline.date.timeIntervalSince($0) * 1000 }
            let dim = dimming.map { 1 - Move.lamp.curve.progress(at: timeline.date.timeIntervalSince($0) * 1000, duration: Move.lamp.ms) } ?? 0
            Canvas { context, _ in
                let glow = glowWakes ? elapsed.map { Move.pageGlow.curve.progress(at: $0, duration: Move.pageGlow.ms, delay: Move.pageGlow.delay) } ?? 1 : 1
                Self.drawGlow(in: context, opacity: glow)
                // Each hole's own light, then the hole itself: CSS's `box-shadow: 0 0 5px`, under its dot.
                let lit = holes.map { hole in
                    let wake = waking[hole.id].flatMap { delay in elapsed.map { Move.holeWake.curve.progress(at: $0, duration: Move.holeWake.ms, delay: delay) } } ?? 1
                    return (hole, wake)
                } + going.map { ($0, dim) }
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: 2.5))
                    for (hole, wake) in lit where wake > 0 { layer.fill(hole.dot(wake), with: .color(hole.color.opacity(hole.opacity * wake))) }
                }
                for (hole, wake) in lit where wake > 0 { context.fill(hole.dot(wake), with: .color(hole.color.opacity(hole.opacity * wake))) }
            }
        }
        .frame(width: 496, height: 424)
        .background { CutIn(shade: Instrument.Onboarding.glassCut, fill: CutIn.glass) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(kind == .summarized ? "A conversation in two voices condenses into three short points"
                            : "A conversation in two voices, and an empty page beside it")
        .onAppear { wake(holes.map(\.id), glow: true) }
        .onChange(of: kind) { old, new in
            let before = Set(Self.holes(old).map(\.id))
            wake(Self.holes(new).map(\.id).filter { !before.contains($0) }, glow: false)
            let after = Set(Self.holes(new).map(\.id))
            dim(Self.holes(old).filter { !after.contains($0.id) })
        }
        .task(id: dimming) {
            guard dimming != nil, (try? await Task.sleep(for: .milliseconds(Int(Move.lamp.ms + Move.settleSlack.delay)))) != nil else { return }
            (going, dimming) = ([], nil)
        }
        .task(id: since) {
            guard since != nil else { return }
            let last = (waking.values.max() ?? 0) + Move.holeWake.ms
            try? await Task.sleep(for: .milliseconds(Int(max(last, glowWakes ? Move.pageGlow.delay + Move.pageGlow.ms : 0) + Move.settleSlack.delay)))
            if !Task.isCancelled { (since, waking, glowWakes) = (nil, [:], false) }
        }
    }

    /// The holes `ids` light up, the first at once and the others after it by their places; the page's glow too, as the step opens.
    private func wake(_ ids: [Int], glow: Bool) {
        guard !reduceMotion, Snapshot.voice == nil, !ids.isEmpty else { return }
        let all = Dictionary(Self.holes(.summarized).map { ($0.id, $0.delay) } + Self.holes(.flowing).map { ($0.id, $0.delay) }) { first, _ in first }
        let first = glow ? 0 : ids.compactMap { all[$0] }.min() ?? 0
        waking = Dictionary(uniqueKeysWithValues: ids.map { ($0, (all[$0] ?? 0) - first) })
        glowWakes = glow
        since = .now
    }

    /// The holes a change took away go dark from where they are lit, as a lamp does.
    private func dim(_ holes: [Hole]) {
        guard !reduceMotion, Snapshot.voice == nil, !holes.isEmpty else { return }
        (going, dimming) = (holes, .now)
    }

    // MARK: - The board's holes


    struct Hole {
        let x, y: CGFloat
        let opacity: Double
        /// Its wait as the picture opens, in ms.
        let delay: Double
        let color: Color
        var id: Int { Int(x) * 1000 + Int(y) }

        /// 3.4 pt, from .4 of its size as it wakes.
        func dot(_ wake: Double) -> Path {
            let side = 3.4 * (0.4 + 0.6 * wake)
            return Path(ellipseIn: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side))
        }
    }

    private static let summarized = make(.summarized), flowing = make(.flowing), empty = make(.empty)

    static func holes(_ kind: Kind) -> [Hole] {
        switch kind {
        case .summarized: summarized
        case .flowing: flowing
        case .empty: empty
        }
    }

    /// The board's script, `renderVals`, as it is: the transcript's six turns, their flow along curves, the summary's three points and
    /// the page's faint edge, on the 8 pt pitch of the holes.
    private static func make(_ kind: Kind) -> [Hole] {
        let white = Instrument.Onboarding.voice, blue = Instrument.gb
        let turns: [(Color, [Double])] = [(white, [216, 184]), (blue, [224, 200, 120]), (white, [168]), (blue, [216, 192]),
                                          (white, [224, 208, 144]), (blue, [176])]
        var rows: [(y: Double, w: Double, c: Color, first: Bool, n: Int)] = [], middles: [Double] = []
        var y = 84.0
        for (color, widths) in turns {
            let top = y
            for (index, width) in widths.enumerated() {
                rows.append((y, width, color, index == 0, rows.count))
                y += 16
            }
            middles.append((top + y - 16) / 2)
            y += 16
        }
        let fade = { (y: Double) in 0.95 - 0.4 * pow(abs(y - 212) / 136, 2) }
        typealias Light = (o: Double, d: Double, c: Color)
        let transcript = { (x: Double, y: Double) -> Light? in
            guard let row = rows.first(where: { $0.y == y }) else { return nil }
            let delay = 120 + Double(row.n) * 70
            if x == 28 { return row.first ? (1, delay, row.c) : nil }
            guard x >= 44, x <= 44 + row.w, sin(x * 0.9 + y * 0.3 + 1) <= 0.86 else { return nil }
            return (fade(y), delay + (x - 44) * 1.1, row.c)
        }
        let groups: [(y: Double, w1: Double, w2: Double)] = [(148, 80, 56), (204, 72, 80), (260, 80, 48)]
        let summary = { (x: Double, y: Double) -> Light? in
            for (index, group) in groups.enumerated() {
                let delay = 1500 + Double(index) * 280
                if y == group.y, x == 348 { return (1, delay, white) }
                let width = y == group.y ? group.w1 : y == group.y + 16 ? group.w2 : 0
                if width > 0, x >= 364, x <= 364 + width, sin(x * 0.9 + y * 0.3 + 2) <= 0.86 { return (0.95, delay + 80 + (x - 364) * 1.4, white) }
            }
            return nil
        }
        let page = { (x: Double, y: Double) -> Light? in
            let (left, right, top, bottom) = (332.0, 460.0, 124.0, 300.0)
            let side = (x == left || x == right) && y > top && y < bottom, edge = (y == top || y == bottom) && x > left && x < right
            return side || edge ? (0.2, 1300 + abs(y - 212) * 2, white) : nil
        }
        let flow = { (x: Double, y: Double) -> Light? in
            guard x >= 276, x <= 324 else { return nil }
            let t = (x - 276) / 48, eased = t * t * (3 - 2 * t)
            for turn in 0..<6 {
                let to = groups[turn >> 1].y + 8, at = middles[turn] + (to - middles[turn]) * eased
                if abs(y - at) <= 4, !(abs(y - at) == 4 && at > y) { return (0.3 + 0.45 * t, 900 + Double(turn) * 60 + t * 450, t < 0.5 ? turns[turn].0 : white) }
            }
            return nil
        }
        var holes: [Hole] = []
        for y in stride(from: 4.0, to: 424, by: 8) {
            for x in stride(from: 4.0, to: 496, by: 8) {
                let light = transcript(x, y) ?? (kind == .empty ? nil : flow(x, y)) ?? (kind == .summarized ? summary(x, y) : nil) ?? page(x, y)
                guard let light else { continue }
                // The board rounds each opacity to two places, and starts a hole with the group of its 80 ms.
                holes.append(Hole(x: x, y: y, opacity: (light.o * 100).rounded() / 100, delay: min(39, (light.d.rounded() / 80).rounded()) * 80,
                                  color: light.c))
            }
        }
        return holes
    }

    /// The page's soft light, behind its edge: 200 × 232 from 296, 96.
    private static func drawGlow(in context: GraphicsContext, opacity: Double) {
        guard opacity > 0 else { return }
        var glow = context
        glow.opacity = opacity
        glow.translateBy(x: 396, y: 212)
        glow.scaleBy(x: 1, y: 232.0 / 200)
        glow.fill(Path(ellipseIn: CGRect(x: -100, y: -100, width: 200, height: 200)),
                  with: .radialGradient(Gradient(colors: [Instrument.Onboarding.voice.opacity(0.07), Instrument.Onboarding.voice.opacity(0)]), center: .zero, startRadius: 0, endRadius: 100))
    }
}
