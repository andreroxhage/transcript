import Foundation
import Testing
@testable import TranscribeKit

/// The boards' own dots, within 0.05 pt. Fixtures/golden.json is a part of what docs/design/instrument/golden.js prints: four of the eight waves
/// (each loudness, width and phase once), the grille's holes once (they do not change), everything else whole. Numbers only, dots flat: a circle is x, y, r, a hole x, y, rx, ry.
/// To make it again: `node golden.js /tmp/Transcribe-design/boards` there, then keep waves 0, 3, 4 and 7 and flatten each layer's dots.
struct Golden: Decodable {
    struct Wave: Decodable { let width, height, loud, t, phase, offset: Double, dots: [Double] }
    struct GrilleCase: Decodable { let width, height, t: Double, live: Bool, past: [Double], rim, holes: [Double]?, lit: [Double] }
    struct Call: Decodable { let width, height: Double, live: Bool, past: [Double], off: [Double]?, on: [Double] }
    struct Disc: Decodable { let size, done, outer, inner: Double, read, left: [Double] }
    struct Speakers: Decodable { let board: String, length: Double, turns: [Double], layers: [[Double]] }
    /// Per speaker: x % of the lane less a bar, height %, lit 0 or 1.
    struct Lanes: Decodable { let board: String, length: Double, turns: [Double], speakers: [[Double]] }
    let wave: [Wave], grille: [GrilleCase], call: [Call], disc: [Disc], speakerDisc: [Speakers], lanes: Lanes

    static let boards: Golden = {
        let url = Bundle.module.url(forResource: "golden", withExtension: "json")!
        return try! JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }()
}

/// Equal dot by dot, in order. `numbers`: how many the fixture has for each dot.
private func expect(_ dots: [InkDot], are flat: [Double], numbers: Int = 3, _ name: Comment, location: SourceLocation = #_sourceLocation) {
    #expect(dots.count == flat.count / numbers, name, sourceLocation: location)
    guard dots.count == flat.count / numbers else { return }
    let off = dots.indices.filter { i in
        let dot = dots[i], want = flat[i * numbers ..< (i + 1) * numbers]
        return zip([dot.x, dot.y, dot.rx, dot.ry], want).contains { abs($0 - $1) > 0.05 } || (numbers == 3 && dot.rx != dot.ry)
    }
    #expect(off.isEmpty, name, sourceLocation: location)
}

@Suite struct DrawingTests {
    @Test func wavesAreTheBoards() {
        #expect(Golden.boards.wave.count == 4)
        for wave in Golden.boards.wave {
            let dots = Waves.dots(width: wave.width, height: wave.height, loud: wave.loud, time: wave.t, second: wave.phase > 0)
            expect(dots, are: wave.dots, "loud \(wave.loud), \(wave.width) wide")
        }
    }

    @Test func wavesDrawNothingInAPause() {
        #expect(Waves.dots(width: 736, height: 260, loud: 0.009, time: 0).isEmpty)
        #expect(Waves.dots(width: 0, height: 260, loud: 1, time: 0).isEmpty)
    }

    @Test func theGrilleIsTheBoards() {
        let cases = Golden.boards.grille, grille = Grille(width: 194, height: 218)
        expect(grille.rim, are: cases[0].rim!, numbers: 4, "rim")
        expect(grille.dark, are: cases[0].holes!, numbers: 4, "holes")
    }

    /// The launch's light (`Grille.wake`) is the launch film's ending (`endingLight` in its `remotion/src/mid.mjs`, frames 862-1008)
    /// in 1200 ms: each lattice hole rises over 0.164 of it, the bottom row first and the top row 0.287 later; the whole grille holds
    /// until 0.712; then a ring closes on one hole, low in the middle, which goes out last. Each dot is the film's size, 0.71 of the
    /// hole, but the film's blue on a black plate reads as light where coral at its brightness on the head's lighter metal reads as brown
    /// specks: the coral dot shows √ of the film's light, `o`, so it stands out from the metal as the film's does, and more
    /// (o^0.45) above the bottom rows, where the metal is lighter, while the bottom rows stay the brightest.
    @Test func theGrilleWakesAsTheFilmsEnding() {
        let grille = Grille(width: 216, height: 238)
        for p in [-0.2, 0, 1, 1.5] { #expect(grille.wake(at: p).isEmpty) }
        let holes = Dictionary(grille.dark.map { ([$0.x, $0.y], $0) }, uniquingKeysWith: { a, _ in a })
        let lamps = grille.lamps
        // The film's light `o`: the dot shows √o.
        let shown = { (p: Double) in
            Dictionary(Grille.light(grille.wake(at: p)).edge.map { ([$0.x, $0.y], $0.a * $0.a) }, uniquingKeysWith: max)
        }
        let frames = (0...240).map { Double($0) / 240 }
        var runs: [[Double]: [Double]] = [:]
        for p in frames {
            let lit = grille.wake(at: p), light = shown(p)
            for dot in lit {
                // Only the film's lattice, each dot round in its hole at the film's size.
                #expect(lamps.contains([dot.x, dot.y]))
                let hole = holes[[dot.x, dot.y]]!
                #expect(abs(dot.rx / hole.rx - 0.71) < 1e-9 && abs(dot.ry / hole.ry - 0.71) < 1e-9)
            }
            for lamp in lamps { runs[lamp, default: []].append(light[lamp] ?? 0) }
        }
        #expect(runs.values.allSatisfy { $0.contains { $0 > 0 } })
        // Up once, hold, down once: never back up after it falls.
        for (lamp, run) in runs {
            let peak = run.firstIndex(of: run.max()!)!
            #expect(zip(run[..<peak], run[1...peak]).allSatisfy { $0 <= $1 + 1e-12 }, "up at \(lamp)")
            #expect(zip(run[peak...], run[(peak + 1)...]).allSatisfy { $0 >= $1 - 1e-12 }, "down at \(lamp)")
        }
        let ys = lamps.map { $0[1] }, (top, bottom) = (ys.min()!, ys.max()!)
        let held = shown(0.6)
        // The bottom row is full by 0.191 (0.164 rise + 0.027 jitter); the top row is still dark at 0.28 and full by 0.48.
        let bottomRow = lamps.filter { $0[1] == bottom }, topRow = lamps.filter { $0[1] == top }
        let early = shown(0.192), late = shown(0.28), up = shown(0.48)
        #expect(bottomRow.allSatisfy { abs((early[$0] ?? 0) - held[$0]!) < 1e-9 })
        #expect(topRow.allSatisfy { late[$0] == nil })
        #expect(topRow.allSatisfy { abs((up[$0] ?? 0) - held[$0]!) < 1e-9 })
        // At 0.1 only the lowest third has begun.
        #expect(shown(0.1).keys.allSatisfy { (bottom - $0[1]) / (bottom - top) < 0.1 / 0.287 })
        // Brighter than the film's own dots, so the coral reads as light: at the hold a middle dot shows at least half again its light,
        // and none so bright that the bottom rows read as solid buttons.
        let brightness = Dictionary(Grille.light(grille.wake(at: 0.6)).edge.map { ([$0.x, $0.y], $0.a) }, uniquingKeysWith: max)
        #expect(held.keys.allSatisfy { brightness[$0]! > 1.1 * held[$0]! } && held.keys.contains { brightness[$0]! > 1.5 * held[$0]! })
        #expect(brightness.values.allSatisfy { $0 < 0.85 })
        // Above the bottom rows the head's metal is lighter (L36-55), so those dots show o^0.45, not √o: none dimmer than
        // 0.45, so the upper half reads as lit holes, not faint specks. But the bottom rows stay the brightest, as the film's
        // (its top band 0.56 of its bottom rows): the upper half on average 0.62-0.78 of the bottom row.
        let upper = brightness.filter { (bottom - $0.key[1]) / (bottom - top) > 0.35 }.map(\.value)
        #expect(upper.allSatisfy { $0 >= 0.45 })
        let base = bottomRow.map { brightness[$0]! }.reduce(0, +) / Double(bottomRow.count)
        let ratio = upper.reduce(0, +) / Double(upper.count) / base
        #expect(ratio > 0.62 && ratio < 0.78, "upper over bottom \(ratio)")
        // On the dark head (metal L8-24 against light's 22-51) the lift above the bottom rows overshoots, so the bottom rows
        // lead less than the film's: there the upper half shows less of its light, on average 0.5-0.6 of the bottom row (the film's 0.56),
        // the bottom row as bright as in light mode.
        let dark = Dictionary(Grille.light(grille.wake(at: 0.6, dark: true)).edge.map { ([$0.x, $0.y], $0.a) }, uniquingKeysWith: max)
        #expect(Set(dark.keys) == Set(brightness.keys))
        #expect(bottomRow.allSatisfy { abs(dark[$0]! - brightness[$0]!) < 1e-9 })
        let darkUpper = dark.filter { (bottom - $0.key[1]) / (bottom - top) > 0.35 }.map(\.value)
        let darkRatio = darkUpper.reduce(0, +) / Double(darkUpper.count) / base
        #expect(darkRatio > 0.5 && darkRatio < 0.6, "dark upper over bottom \(darkRatio)")
        #expect(darkUpper.allSatisfy { $0 >= 0.3 })
        for p in [-0.2, 0, 1, 1.5] { #expect(grille.wake(at: p, dark: true).isEmpty) }
        // The hold: still from 0.48 to 0.71.
        #expect(Set(grille.wake(at: 0.48)) == Set(grille.wake(at: 0.71)))
        // Peak: the bottom rows at the film's 0.65 of full, the rest 0.22-0.40, brightest down the middle.
        #expect(bottomRow.allSatisfy { abs(held[$0]! - 0.65) < 0.03 })
        #expect(held.values.allSatisfy { $0 > 0.2 && $0 < 0.66 })
        let row = lamps.filter { abs($0[1] - 119) < 7 }
        let off = { (hole: [Double]) -> Double in abs(hole[0] - 108) }
        let centre = row.min { off($0) < off($1) }!, side = row.max { off($0) < off($1) }!
        #expect(held[side]! < held[centre]! - 0.05)
        // The ring: half closed at 0.822, the farthest hole out and the last one full; from 0.96 only the last one, low in the middle.
        let from = { (hole: [Double], x: Double, y: Double) -> Double in hypot(hole[0] - x, hole[1] - y) }
        let last = lamps.min { from($0, 108, 163) < from($1, 108, 163) }!
        let far = lamps.max { from($0, last[0], last[1]) < from($1, last[0], last[1]) }!
        let half = shown(0.822)
        #expect(half[far] == nil && abs(half[last]! - held[last]!) < 1e-9)
        #expect(Set(shown(0.96).keys) == [last])
        #expect(Set(shown(0.995).keys).isSubset(of: [last]))
    }

    /// The head of the start and recording screens, and the row where the voice is now: where the film's microphone lights (its
    /// `MIC_CORE`, 152 of its 218 pt grille, so 163 on the head, which sits 11 pt lower), not the head's middle.
    private let head = Grille(width: 216, height: 238)
    private var middle: Double { Set(head.dark.map(\.y)).min { abs($0 - 163) < abs($1 - 163) }! }

    /// The voice lights the film's blob: round the film's light, a loud voice reaches about 66-71 pt (the film's r90) and
    /// never the dome, ordinary speech less.
    @Test func theVoiceLightsWhereTheFilmsMicrophoneDoes() {
        let loud = head.voice(past: steady(0.85)), ordinary = head.voice(past: steady(0.55))
        let centre = loud.max { $0.a < $1.a }!
        #expect(abs(centre.x - 108) < 4 && abs(centre.y - middle) < 4)
        #expect(reach(loud) > 60 && reach(loud) < 76, "reach \(reach(loud))")
        #expect(loud.filter { $0.y < 108 }.allSatisfy { $0.a < 0.1 * centre.a }, "the dome stays dark")
        #expect(reach(ordinary) < 0.8 * reach(loud))
    }
    /// The same loudness for the whole last second.
    private func steady(_ loud: Double) -> [Double] { Array(repeating: loud, count: Grille.reach) }

    /// While recording the grille follows the voice and nothing else (owner, 2026-12-18): what was heard in the last second, so the
    /// same voice draws the same holes at any hour. The clock adds no wander and no flicker.
    @Test func theVoiceDependsOnlyOnWhatWasHeard() {
        let heard = [0.0, 0.5, 0.7, 0.6, 0.2, 0.05, 0.4, 0.8, 0.3, 0.1, 0.6, 0.6, 0.5, 0.45, 0.7]
        var (early, late) = (Grille.Envelope(), Grille.Envelope())
        for (i, level) in heard.enumerated() {
            early.add(level, at: 10 + Double(i) / 24)
            late.add(level, at: 3 * 86_400 + 0.37 + Double(i) / 24)
        }
        #expect(early.past.count == Grille.reach && zip(early.past, late.past).allSatisfy { abs($0 - $1) < 1e-9 })
        let (one, two) = (head.voice(past: early.past), head.voice(past: late.past))
        #expect(!one.isEmpty && one.count == two.count)
        #expect(zip(one, two).allSatisfy { $0.x == $1.x && $0.y == $1.y && abs($0.a - $1.a) < 1e-6 && abs($0.rx - $1.rx) < 1e-6 })
    }

    /// How far from the middle the voice now runs, in `span`s (the head's half width inside its edge), and the farthest a lit hole is.
    private func from(_ dot: InkDot) -> Double { hypot(dot.x - 108, dot.y - middle) / (0.94 * 108) }
    private func reach(_ lit: [InkDot]) -> Double { lit.map { hypot($0.x - 108, $0.y - middle) }.max() ?? 0 }

    /// A louder voice lights more holes, and brighter: quiet speech only a few in the middle, a loud voice most of the head. The blob's
    /// radius grows in step with the loudness, as the film's (r90 = 23 + 48 × light), so it breathes with the voice and does
    /// not pump: ordinary speech (about 0.4-0.7 on `Envelope`'s scale) is well short of the top.
    @Test func aLouderVoiceLightsMoreHolesBrighter() {
        let lit = stride(from: 0.05, through: 0.9, by: 0.05).map { head.voice(past: steady($0)) }
        for (a, b) in zip(lit, lit.dropFirst()) {
            #expect(a.count <= b.count)
            #expect(b.isEmpty || a.map(\.a).reduce(0, +) < b.map(\.a).reduce(0, +))
        }
        let quiet = head.voice(past: steady(0.15)), ordinary = head.voice(past: steady(0.55)), loud = head.voice(past: steady(0.85))
        #expect(quiet.count >= 1 && quiet.count <= 20, "\(quiet.count) lit")
        #expect(quiet.allSatisfy { hypot($0.x - 108, $0.y - middle) < 15 })
        #expect(loud.count > 8 * quiet.count, "\(loud.count) of \(head.dark.count) lit")
        #expect(ordinary.count > 4 * quiet.count && Double(ordinary.count) < 0.7 * Double(loud.count), "\(ordinary.count) lit")
        // The radius in step with the loudness: as much wider from 0.45 to 0.65 as from 0.25 to 0.45, and 0.45 more than 0.4 of 0.85's.
        let r = { (loud: Double) in self.reach(self.head.voice(past: self.steady(loud))) }
        #expect(abs((r(0.65) - r(0.45)) / (r(0.45) - r(0.25)) - 1) < 0.25 && r(0.45) > 0.4 * r(0.85))
        // Brightest and biggest in the middle, dimmer and smaller toward the edge.
        let near = loud.min { hypot($0.x - 108, $0.y - middle) < hypot($1.x - 108, $1.y - middle) }!
        let edge = loud.max { hypot($0.x - 108, $0.y - middle) < hypot($1.x - 108, $1.y - middle) }!
        #expect(near.a > 3 * edge.a && near.rx > edge.rx)
        #expect(loud.map(\.a).max()! > ordinary.map(\.a).max()!)
    }

    /// The last second travels out from the middle (SPEC "Drawings": one value per 60 ms), round it: what was heard v × 60 ms ago
    /// lights the holes v / `reach` of the way out, every way, so each phrase leaves the middle as a ring.
    @Test func theLightTravelsOutward() {
        for k in [2, 5, 7] {
            var past = steady(0)
            for v in (k - 1)...(k + 1) { past[v] = 0.85 }
            let lit = head.voice(past: past)
            #expect(!lit.isEmpty && lit.allSatisfy { abs(from($0) * Double(Grille.reach) - Double(k)) < 4 }, "heard \(k) steps ago")
            let ring = 3 * Double(k)
            #expect(lit.contains { $0.y < middle - ring } && lit.contains { $0.y > middle + ring })
            #expect(lit.contains { $0.x < 108 - ring } && lit.contains { $0.x > 108 + ring })
        }
        // A louder phrase a moment ago still shows farther out while the voice now is quieter, as a ring round a smaller middle.
        var past = steady(0.3)
        for v in 6...9 { past[v] = 0.85 }
        let lit = head.voice(past: past)
        #expect(lit.contains { abs(from($0) - 7.5 / Double(Grille.reach)) < 0.05 && abs($0.x - 108) > 40 })
        #expect(lit.contains { abs(from($0) - 7.5 / Double(Grille.reach)) < 0.05 && abs($0.y - middle) > 40 })
        #expect(lit.filter { $0.y == middle }.contains { abs($0.x - 108) < 20 })
        // The voice now lights at once as far as it reaches: a syllable's attack is one frame.
        var attack = steady(0)
        attack[0] = 0.85
        #expect(reach(head.voice(past: attack)) > 60)
    }

    /// Older light dims as it travels out, so a phrase's ring fades on its way to the edge, as the film's blob fades at its edge:
    /// a moment ago a ring keeps most of its light, half a second ago at most a third of it, a second ago next to none.
    @Test func olderLightDimsAsItTravels() {
        let light = { (lit: [InkDot]) in Dictionary(lit.map { ([$0.x, $0.y], $0.a) }, uniquingKeysWith: max) }
        let full = light(head.voice(past: steady(0.85)))
        for (k, low, high) in [(3, 0.5, 1.0), (7, 0.05, 0.35)] {
            var past = steady(0)
            for v in (k - 2)...(k + 2) { past[v] = 0.85 }
            let ring = head.voice(past: past).filter { abs(from($0) * Double(Grille.reach) - Double(k)) < 0.5 }
            #expect(!ring.isEmpty, "heard \(k) steps ago")
            for dot in ring {
                let share = dot.a / full[[dot.x, dot.y]]!
                #expect(share >= low && share <= high, "heard \(k) steps ago: \(share) of its light")
            }
        }
        var old = steady(0)
        for v in 14...16 { old[v] = 0.85 }
        #expect(head.voice(past: old).allSatisfy { $0.a < 0.05 })
    }

    /// A syllable's ring ends softly, not as a hard round edge: from the ring out to the dark, the light a hole gives on the
    /// middle row (its brightness times its dot's share of the hole) falls over four holes or more, never by more than 0.4 of the
    /// ring's in one (or a tenth of the full light, for a dim ring far out). The last lit hole is dim and small, as the film's blob's last holes.
    @Test func aRingEndsSoftly() {
        let holes = Dictionary(head.dark.map { ([$0.x, $0.y], $0) }, uniquingKeysWith: { a, _ in a })
        for (start, end) in [(3, 7), (5, 9), (1, 5)] {
            var past = steady(0.05)
            for v in start...end { past[v] = 0.85 }
            let gives = Dictionary(Grille.light(head.voice(past: past)).edge.map { dot in
                ([dot.x, dot.y], dot.a * pow(dot.rx / holes[[dot.x, dot.y]]!.rx, 2))
            }, uniquingKeysWith: max)
            let row = head.dark.filter { $0.y == middle && $0.x > 108 }.sorted { $0.x < $1.x }.map { gives[[$0.x, $0.y]] ?? 0 }
            let top = row.indices.max { row[$0] < row[$1] }!, out = Array(row[top...])
            // A dim ring far out may stop over one hole: no more than a tenth of the full light, too little to read as an edge.
            #expect(zip(out, out.dropFirst()).allSatisfy { $0 - $1 <= max(0.4 * row[top], 0.1) }, "heard \(start)-\(end) steps ago: \(out)")
        }
    }

    /// Every hole of the grille may light, not only the film's lattice: the light is as fine as the display's.
    @Test func everyHoleMayLight() {
        let loud = head.voice(past: steady(0.85))
        let lit = Set(loud.map { [$0.x, $0.y] })
        #expect(lit.isSubset(of: Set(head.dark.map { [$0.x, $0.y] })))
        #expect(lit.subtracting(head.lamps).count > lit.count / 2)
        let row = loud.filter { $0.y == middle }.map(\.x).sorted()
        #expect(row.count > 12 && zip(row, row.dropFirst()).allSatisfy { $1 - $0 < 7 })
    }

    /// Nothing draws at rest or in silence: no history, a silent second, under the film's quiet level, a pause.
    @Test func nothingLightsAtRestOrInSilence() {
        #expect(head.voice(past: []).isEmpty)
        #expect(head.voice(past: steady(0)).isEmpty)
        #expect(head.voice(past: steady(0.03)).isEmpty)
        var envelope = Grille.Envelope()
        #expect(envelope.past == steady(0))
        for i in 0..<48 { envelope.add(0, at: Double(i) / 24) }
        #expect(head.voice(past: envelope.past).isEmpty)
    }

    /// Reduce Motion: the grille is given only the loudness now, smoothed as the waves' (`Loudness`), and no past. It lights a still
    /// round core, brightest in the middle, as a steady voice of that loudness does: no ring travels out, and it grows with the voice.
    @Test func theLoudnessAloneLightsAStillRoundCore() {
        let core = head.voice(past: [0.6])
        let out = core.sorted { from($0) < from($1) }
        #expect(!core.isEmpty && zip(out, out.dropFirst()).allSatisfy { $0.a >= $1.a })
        #expect(core == head.voice(past: steady(0.6)))
        #expect(head.voice(past: [0.3]).count < core.count && head.voice(past: [0.02]).isEmpty)
    }

    /// A lit hole as the film's plate lights it from behind (`HoleLight` in its `blender/scene.py`): a disc inside the hole, never past
    /// it; a pale core 0.70 of the disc at the peak, 0.58 held, none when quiet or far out, graded out to the coral; a soft edge. The
    /// light saturates early and is capped at the film's knee, so the middle of a loud voice is a broad bright plateau.
    @Test func aLitHoleShowsItsLightInsideTheHole() {
        let holes = Dictionary(head.dark.map { ([$0.x, $0.y], $0) }, uniquingKeysWith: { a, _ in a })
        let lit = head.voice(past: steady(0.8))
        let (edge, core, rim) = Grille.light(lit)
        let cored = Set(core.map { [$0.x, $0.y] }).count
        #expect(edge.count == lit.count && rim.count == 2 * lit.count && cored > 0 && cored < lit.count / 3)
        for e in edge {
            let hole = holes[[e.x, e.y]]!
            #expect(e.rx / hole.rx >= 0.35 - 1e-9 && e.rx <= 0.95 * hole.rx + 1e-9 && e.ry <= 0.95 * hole.ry + 1e-9)
            #expect(e.a > 0 && e.a <= 1)
        }
        // Its soft edge stays in its bore (0.4 pt past the hole): a little light escapes the hole, no further.
        for r in rim { #expect(r.rx <= holes[[r.x, r.y]]!.rx + 0.4 + 1e-9) }
        // The bright plateau: a good share of the lit holes near full.
        let bright = edge.filter { $0.a >= 0.9 }.count
        #expect(bright >= edge.count / 5, "\(bright) bright of \(edge.count)")
        // Cores only toward the middle.
        let far = edge.map { hypot($0.x - 108, $0.y - middle) }.max()!
        #expect(core.allSatisfy { hypot($0.x - 108, $0.y - middle) < 0.6 * far })
        let one = { (a: Double) in Grille.light([InkDot(x: 0, y: 0, r: 1.5, a: a)]) }
        #expect(abs(one(1.4).core[0].rx - 0.70 * 1.5) < 1e-9 && one(1.4).edge[0].a > 0.97)
        #expect(abs(one(0.968).core[0].rx - 0.58 * 1.5) < 0.01)
        #expect(one(0.5).core.isEmpty && one(0.3).core.isEmpty)
        // The pale core grades into the coral (the film's 212, 206, 197 to 184 at 0.75 of the dot): four discs, the largest first and
        // faintest, the middle in full.
        let graded = one(1.4).core
        #expect(graded.count == 4 && graded.map(\.rx) == graded.map(\.rx).sorted(by: >) && graded.map(\.a) == graded.map(\.a).sorted())
        #expect(abs(graded[3].rx - graded[0].rx / 4) < 1e-9 && abs(graded[3].a - one(1.4).edge[0].a) < 1e-9 && graded[0].a < 0.45 * graded[3].a)
        // The disc's edge falls off softly (the film's 184, 133 over its rim): a tenth wider at a little over half its light, a fifth
        // wider at a quarter.
        let soft = one(1.4).rim, shown = one(1.4).edge[0].a
        #expect(abs(soft[0].rx - 1.1 * 1.5) < 1e-9 && abs(soft[0].a - 0.55 * shown) < 1e-9)
        #expect(abs(soft[1].rx - 1.22 * 1.5) < 1e-9 && abs(soft[1].a - 0.25 * shown) < 1e-9)
        #expect(one(0.14).edge[0].a > 0.6 && one(0.045).edge[0].a > 0.25 && one(0.045).edge[0].a < 0.36)
        #expect(Grille.lifted(0.035) < 0.042 && abs(Grille.lifted(0.3) - 0.3 * Grille.lift) < 1e-9)
        // Past the knee a hole gets only a little brighter: the cores stay coral.
        #expect(one(1.7).edge[0].a - one(0.4).edge[0].a < 0.06)
        #expect(Grille.light([]).edge.isEmpty)
    }

    /// The grille's own loudness, as the film's microphone follows its voice: up within a frame, down with tau 0.29 s while talking, and
    /// the last second kept, one value per `Grille.step`. A pause goes dark as the film's gate, in 100 ms (3 of its frames), from
    /// wherever it is, and forgets the phrase.
    @Test func theGrilleFollowsTheVoiceAtOnce() {
        var envelope = Grille.Envelope()
        envelope.add(0, at: 0)
        #expect(envelope.past == steady(0))
        // A syllable at a speaking level: full at once.
        envelope.add(0.7, at: 1 / 24)
        let full = 1 - exp(-2.1 * 0.7)
        #expect(abs(envelope.loud - full) < 1e-9 && abs(envelope.past[0] - full) < 1e-9)
        #expect(head.voice(past: envelope.past).count > 80)
        // Between two syllables the level drops but is still heard: down with tau 0.29 s; the past still holds the louder moment.
        envelope.add(0.7, at: 2 / 24)
        envelope.add(0.05, at: 2 / 24 + 0.29)
        #expect(abs(envelope.loud - full * exp(-1)) < 0.01)
        #expect(envelope.past[4] > envelope.past[0] + 0.1)
        // The next syllable's attack: up at once.
        let start = 2 / 24 + 0.29 + 1 / 24
        envelope.add(0.7, at: start)
        #expect(abs(envelope.loud - full) < 1e-9)
        let talking = head.voice(past: envelope.past).map(\.a).reduce(0, +)
        // A pause: dimmer at its first frame, dark by its third (125 ms at 24 frames a second).
        envelope.add(0, at: start + 1 / 24)
        let first = head.voice(past: envelope.past).map(\.a).reduce(0, +)
        #expect(first > 0 && first < 0.8 * talking)
        envelope.add(0, at: start + 2 / 24)
        envelope.add(0, at: start + 3 / 24)
        #expect(head.voice(past: envelope.past).isEmpty)
        // A late or repeated frame changes nothing.
        let before = envelope.past
        envelope.add(0.9, at: start)
        #expect(envelope.past == before)
        // Speaking again lights only the new syllable: the pause forgot the phrase before it.
        envelope.add(0.5, at: start + 4 / 24)
        #expect(envelope.past[0] > 0 && envelope.past.dropFirst().allSatisfy { $0 == 0 })
    }

    /// Only each lit hole goes dark round its light: its bore and its own lip, nothing past them, so the metal between the holes stays
    /// the head's own (owner, 2026-12-18: no dark field, no well round the light). A little of the light escapes into the bore.
    @Test func theDarkGoesNoFurtherThanEachLitHolesLip() {
        #expect(head.veil([]).isEmpty)
        let holes = Dictionary(head.dark.map { ([$0.x, $0.y], $0) }, uniquingKeysWith: { a, _ in a })
        for lit in [head.voice(past: steady(0.8)), head.wake(at: 0.6)] {
            let edge = Grille.light(lit).edge, veil = head.veil(edge)
            #expect(!edge.isEmpty && veil.count == edge.count)
            for (bore, dot) in zip(veil, edge) {
                let hole = holes[[dot.x, dot.y]]!
                // Over the light and the hole's own lip (0.9 pt under it)…
                #expect(bore.x == dot.x && bore.rx > max(dot.rx, hole.rx) && bore.y + bore.ry >= dot.y + 0.9 + hole.ry)
                // …and no more: 0.4 pt past the hole, 0.5 pt past its lip.
                #expect(bore.rx <= hole.rx + 0.4 + 1e-9 && bore.y + bore.ry <= dot.y + 0.9 + hole.ry + 0.5 && bore.y - bore.ry >= dot.y - hole.ry - 0.45)
                #expect(bore.a > 0 && bore.a <= 1)
            }
            let halo = head.halo(edge)
            #expect(halo.count == edge.count)
            for (glow, (bore, dot)) in zip(halo, zip(veil, edge)) {
                #expect(glow.x == bore.x && glow.y == bore.y && glow.rx == bore.rx && glow.ry == bore.ry && abs(glow.a - 0.12 * dot.a) < 1e-9)
            }
            // Drawn over its halo and rims in the same colour, the disc's middle still shows its own light, not more.
            let rims = Grille.light(lit).rim, drawn = Grille.over(edge)
            for i in edge.indices {
                let under = (1 - halo[i].a) * (1 - rims[2 * i].a) * (1 - rims[2 * i + 1].a)
                #expect(abs(1 - under * (1 - drawn[i].a) - edge[i].a) < 1e-9)
                #expect(drawn[i].rx == edge[i].rx && drawn[i].a <= edge[i].a)
            }
        }
        #expect(head.halo([]).isEmpty)
    }

    /// The bloom is light escaping the holes, as the film's plate: a Gaussian 1.5 hole radii wide, at most a tenth of the core at the
    /// hole's rim and 3 % on the metal between two lit holes of the launch's lattice; nothing in the dark. It follows the uncapped light,
    /// so it fades first. While recording every hole may light, so its bloom is finer: no wash over the metal between them.
    @Test func theBloomStaysAtTheLitHoles() {
        let dark = Grille.Haze(of: [], width: 216, height: 238)
        #expect(dark.values.allSatisfy { $0 == 0 })
        #expect(dark.columns * dark.rows == dark.values.count)
        let one = Grille.Haze(of: [InkDot(x: 100, y: 100, r: 1.5, a: 1.4)], width: 216, height: 238)
        let at = { (haze: Grille.Haze, x: Double, y: Double) in
            haze.values[min(haze.rows - 1, Int(y / haze.cell)) * haze.columns + min(haze.columns - 1, Int(x / haze.cell))]
        }
        #expect(at(one, 100 + 2.1, 100) <= 0.115 && at(one, 100 + 2.1, 100) >= 0.05)
        #expect(at(one, 100 + 6.4, 100) <= 0.02)
        #expect(at(one, 100 + 12, 100) < 0.002)
        let pair = Grille.Haze(of: [InkDot(x: 100, y: 100, r: 1.5, a: 1.4), InkDot(x: 112.8, y: 100, r: 1.5, a: 1.4)], width: 216, height: 238)
        #expect(at(pair, 106.4, 100) <= 0.035)
        #expect(pair.values.allSatisfy { $0 >= 0 && $0 <= 1 })
        // The voice: round its middle hole a tenth of the light at the rim, a few percent on the metal halfway to the next hole.
        let voice = head.voice(past: steady(0.8)), fine = Grille.Haze.fine(of: voice, width: 216, height: 238)
        let row = voice.filter { $0.y == middle }.sorted { abs($0.x - 108) < abs($1.x - 108) }
        let (a, b) = (row[0], voice.filter { $0.y == middle && abs($0.x - row[0].x) < 7 && $0.x != row[0].x }[0])
        #expect(at(fine, a.x + (b.x > a.x ? 2.1 : -2.1), a.y) >= 0.05 && at(fine, a.x + (b.x > a.x ? 2.1 : -2.1), a.y) <= 0.13)
        #expect(at(fine, (a.x + b.x) / 2, a.y) <= 0.06)
        #expect(fine.values.allSatisfy { $0 >= 0 && $0 <= 1 })
        // The voice falls from 1 to 0.5: the brightest bloom falls by more than the brightest hole.
        let (high, low) = (head.voice(past: steady(1)), head.voice(past: steady(0.5)))
        let bloom = { (lit: [InkDot]) in Grille.Haze.fine(of: lit, width: 216, height: 238).values.max()! }
        let shown = { (lit: [InkDot]) in Grille.light(lit).edge.map(\.a).max()! }
        #expect(bloom(low) / bloom(high) < shown(low) / shown(high) - 0.1)
    }

    /// The display's plate: a staggered grid of holes over its whole face, inside its rounded corners, the same at every size.
    @Test func theDisplayIsAPerforatedPlate() {
        let (width, height, corner) = (735.0, 500.0, 30.0)
        let plate = Plate(width: width, height: height, corner: corner)
        #expect(plate.dark.count == plate.rim.count && plate.dark.count > 600)
        let r = Plate.hole
        for h in plate.dark {
            #expect(h.x - r >= 0 && h.x + r <= width && h.y - r >= 0 && h.y + r <= height)
            #expect(h.rx == r && h.ry == r)
            // Clear of the rounded corners.
            let cx = min(max(h.x, corner), width - corner), cy = min(max(h.y, corner), height - corner)
            #expect(hypot(h.x - cx, h.y - cy) + r <= corner)
        }
        for (d, l) in zip(plate.dark, plate.rim) { #expect(l.x == d.x && l.y > d.y && l.y - d.y < r) }
        // Rows a pitch apart, every other row half a pitch across.
        let rows = Set(plate.dark.map(\.y)).sorted()
        #expect(zip(rows, rows.dropFirst()).allSatisfy { abs($1 - $0 - Plate.pitch) < 1e-9 })
        let first = plate.dark.filter { $0.y == rows[0] }.map(\.x).min()!, second = plate.dark.filter { $0.y == rows[1] }.map(\.x).min()!
        #expect(abs(abs(first - second) - Plate.pitch / 2) < 1e-9)
        // Centred: as much room left as right.
        let xs = plate.dark.map(\.x)
        #expect(abs(xs.min()! - (width - xs.max()!)) < Plate.pitch / 2 + 1e-9)
        #expect(Plate(width: 10, height: 10, corner: 4).dark.isEmpty)
    }

    /// The display's plate lit from behind by the waves, as the launch film's talking wave (frames 182-270): each lit dot sits in one of
    /// the plate's own holes and never past it; nothing lights between them.
    @Test func theWavesLightOnlyThePlatesHoles() {
        let plate = Plate(width: 735, height: 500, corner: 30)
        let holes = Set(plate.dark.map { [$0.x, $0.y] })
        let lit = Waves.holes(in: plate, mic: 0.8, call: 0.6, time: 3)
        #expect(!lit.mic.isEmpty && !lit.call.isEmpty)
        for dot in lit.mic + lit.call {
            #expect(holes.contains([dot.x, dot.y]))
            #expect(dot.rx == dot.ry && dot.rx >= 0.42 * Plate.hole - 1e-9 && dot.rx <= 0.95 * Plate.hole + 1e-9)
            #expect(dot.a > 0 && dot.a <= 1)
        }
    }

    /// The hump is the waves' own curve (`Waves.high`) sampled at the holes: a hole lights when it is under the curve, its dot smaller
    /// toward the crest (the film: 0.95 of the hole on the bottom row, about 0.5 at the top of a loud voice), as bright everywhere.
    @Test func theLitHolesFollowTheWavesCurve() {
        let plate = Plate(width: 735, height: 500, corner: 30), (loud, time) = (0.7, 2.0)
        let lit = Waves.holes(in: plate, mic: loud, call: nil, time: time)
        #expect(lit.call.isEmpty)
        let shown = Dictionary(uniqueKeysWithValues: lit.mic.map { ([$0.x, $0.y], $0) })
        for hole in plate.dark {
            let up = plate.height - hole.y, high = Waves.high(at: hole.x, width: plate.width, height: 260, loud: loud, time: time)
            #expect((shown[[hole.x, hole.y]] != nil) == (up < high), "hole at \(hole.x), \(hole.y)")
        }
        // The curve is the halftone's: its tallest column reaches no higher than the curve there, and as high but for its smallest dots.
        let dots = Waves.dots(width: plate.width, height: 260, loud: loud, time: time)
        let x = dots.max { $0.y > $1.y }!.x, top = 260 - dots.filter { $0.x == x }.map(\.y).min()!
        let curve = Waves.high(at: x, width: plate.width, height: 260, loud: loud, time: time)
        #expect(top < curve && curve - top <= 5 + 0.08 * curve)
        // Up the crest, row by row (the plate's columns stagger): smaller toward the top.
        let crest = lit.mic.max { $0.y > $1.y }!.x
        let column = Dictionary(grouping: lit.mic.filter { abs($0.x - crest) <= Plate.pitch / 2 }, by: \.y)
            .map { $0.value.min { abs($0.x - crest) < abs($1.x - crest) }! }.sorted { $0.y > $1.y }
        #expect(column.count >= 6)
        #expect(zip(column, column.dropFirst()).allSatisfy { $0.rx > $1.rx })
        // The film's dots (half-max radius 0.10-0.15 of the pitch, about 1.2 times the app's before).
        #expect(column.first!.rx > 0.85 * Plate.hole && column.last!.rx < 0.6 * Plate.hole && column.last!.rx > 0.42 * Plate.hole - 1e-9)
        // A loud voice lights the bottom row nearly from end to end, as the film's does.
        let bottom = plate.dark.map(\.y).max()!, row = plate.dark.filter { $0.y == bottom }
        #expect(Double(lit.mic.filter { $0.y == bottom }.count) >= 0.7 * Double(row.count))
    }

    /// A lit plate hole's light escapes a little round it (the film: 8 % of the core just past the hole, nothing past 2 hole radii).
    @Test func aLitPlateHolesLightEscapesALittle() {
        let plate = Plate(width: 735, height: 500, corner: 30)
        let edge = Grille.light(Waves.holes(in: plate, mic: 0.8, call: nil, time: 3).mic).edge
        let halo = Plate.halo(edge)
        #expect(halo.count == 3 * edge.count)
        for dot in halo {
            #expect(edge.contains { $0.x == dot.x && $0.y == dot.y })
            #expect(dot.rx <= 2 * Plate.hole && dot.a <= 0.08 && dot.a >= 0)
        }
        #expect(Plate.halo([]).isEmpty)
        // Drawn over its halo and rims, the disc's middle still shows its own light, not more: every halo disc and rim covers it.
        let rims = Grille.light(Waves.holes(in: plate, mic: 0.8, call: nil, time: 3).mic).rim, drawn = Plate.over(edge)
        for i in edge.indices {
            let under = halo[(3 * i)..<(3 * i + 3)].reduce(1) { $0 * (1 - $1.a) } * (1 - rims[2 * i].a) * (1 - rims[2 * i + 1].a)
            #expect(abs(1 - under * (1 - drawn[i].a) - edge[i].a) < 1e-9)
            #expect(drawn[i].rx == edge[i].rx && drawn[i].a <= edge[i].a)
        }
    }

    @Test func silenceLightsNoHole() {
        let plate = Plate(width: 735, height: 500, corner: 30)
        let lit = Waves.holes(in: plate, mic: 0.005, call: 0, time: 1)
        #expect(lit.mic.isEmpty && lit.call.isEmpty)
        #expect(Waves.holes(in: plate, mic: 0, call: nil, time: 1).mic.isEmpty)
    }

    /// Two channels: each lit hole is the microphone's or the call's, never both; where both reach, the one that reaches higher there.
    @Test func eachLitHoleIsOneChannels() {
        let plate = Plate(width: 735, height: 500, corner: 30), time = 4.0
        let both = Waves.holes(in: plate, mic: 0.6, call: 0.6, time: time)
        let (mic, call) = (Set(both.mic.map { [$0.x, $0.y] }), Set(both.call.map { [$0.x, $0.y] }))
        #expect(mic.isDisjoint(with: call))
        let alone = (Set(Waves.holes(in: plate, mic: 0.6, call: nil, time: time).mic.map { [$0.x, $0.y] }),
                     Set(Waves.holes(in: plate, mic: 0, call: 0.6, time: time).call.map { [$0.x, $0.y] }))
        #expect(mic.union(call) == alone.0.union(alone.1))
        for dot in both.call {
            let high = { (second: Bool) in Waves.high(at: dot.x, width: plate.width, height: 260, loud: 0.6, time: time, second: second) }
            #expect(high(true) >= high(false) || !alone.0.contains([dot.x, dot.y]))
        }
        #expect(Waves.holes(in: plate, mic: 0, call: 0.6, time: time).mic.isEmpty)
    }

    @Test func theCallStripIsTheBoards() {
        let cases = Golden.boards.call
        expect(CallStrip.places(width: 260, height: 30), are: cases[0].off!, "places")
        for test in cases {
            expect(test.live ? CallStrip.lit(width: 260, height: 30, past: test.past) : [], are: test.on, "lit, live \(test.live)")
        }
        #expect(CallStrip.lit(width: 260, height: 30, past: []).isEmpty)
    }

    /// `S-1-test-microphone`'s meter is static dots; its column at x 70 is one 31.8 high.
    @Test func theMetersColumnIsTheBoards() {
        let dots = Meter.dots(height: 48, columns: Array(repeating: 0, count: 13) + [31.8])
        expect(dots, are: [70, 47, 2.0, 72.5, 42, 1.74, 70, 37, 1.48, 72.5, 32, 1.2, 70, 27, 0.9, 72.5, 22, 0.58, 70, 17, 0.2], "x 70")
        // Below a row: the bottom dot alone. Silence: nothing.
        expect(Meter.dots(height: 24, columns: [3]), are: [5, 23, 2.0], "low")
        #expect(Meter.dots(height: 48, columns: Array(repeating: 0, count: 71)).isEmpty)
    }

    /// The boards draw it turned as far as it is transcribed, round its middle; the app turns it as a layer.
    @Test func theFileDiscIsTheBoards() {
        for test in Golden.boards.disc {
            let disc = FileDisc(size: test.size, outer: { test.outer * SampleVoice.ripple($0) }, inner: { test.inner * SampleVoice.ripple($0) })
            let (read, left) = test.done > 0 ? disc.dots(done: test.done) : disc.dots(done: 1)
            let turn = test.done * 2 * .pi, middle = test.size / 2
            let onBoard = { (dots: [InkDot]) in
                dots.map { dot in
                    let (x, y) = (dot.x - middle, dot.y - middle)
                    return InkDot(x: x * cos(turn) - y * sin(turn), y: x * sin(turn) + y * cos(turn), r: dot.rx)
                }
            }
            expect(onBoard(read), are: test.read, "read, done \(test.done)")
            expect(onBoard(left), are: test.left, "left, done \(test.done)")
        }
    }

    /// A real file's disc has no ripple of its own: an even loudness gives rings of even dots.
    @Test func aFileDiscDrawsOnlyItsLoudness() {
        let dots = FileDisc(size: 542, outer: { _ in 0.6 }, inner: { _ in 0.3 }).dots().done
        let rings = Dictionary(grouping: dots) { (hypot($0.x - 271, $0.y - 271) * 100).rounded() }
        #expect(rings.count > 1)
        for ring in rings.values {
            #expect(Set(ring.map(\.rx)).count == 1)
            // Every place of the ring is there: none is left out where a ripple would dip.
            #expect(ring.count == Int((2 * .pi * hypot(ring[0].x - 271, ring[0].y - 271) / 7.2).rounded()))
        }
    }

    @Test func aFileDiscGrowsAndIsEmptyInSilence() {
        let disc = FileDisc(size: 542, outer: { _ in 0.6 }, inner: { _ in 0.3 })
        #expect(disc.dots(grown: 0).done.isEmpty)
        #expect(disc.dots(grown: 0.5).done.count < disc.dots().done.count)
        // Only the first place of every other ring is at 0.
        #expect(disc.dots(done: 0).done.count <= 12)
        #expect(FileDisc(size: 542, outer: { _ in 0 }, inner: { _ in 0.03 }).dots().done.isEmpty)
    }

    /// The boards' SVG keeps a tenth of a point.
    @Test func theSpeakerDiscIsTheBoards() {
        for test in Golden.boards.speakerDisc {
            let turns = stride(from: 0, to: test.turns.count, by: 2).map { (start: test.turns[$0], speaker: Int(test.turns[$0 + 1])) }
            let disc = SpeakerDisc(turns: turns, length: test.length)
            #expect(disc.speakers.count == test.layers.count, "\(test.board)")
            for (speaker, want) in zip(disc.speakers, test.layers) {
                // The board writes each speaker's dots by size, in the order they come.
                let dots = speaker.enumerated().sorted { ($0.element.width, $0.offset) < ($1.element.width, $1.offset) }.map(\.element)
                let got = dots.map { InkDot(x: $0.x, y: $0.y, r: $0.width) }
                expect(got, are: want, "\(test.board)")
            }
            #expect(disc.marks.count == (test.length >= 1800 ? 7 : 0), "\(test.board)")
        }
    }

    /// S-4-long-meeting's marks: 0.925 R to 0.972 R, every ten minutes from the needle.
    @Test func aLongMeetingHasAMarkEveryTenMinutes() {
        let disc = SpeakerDisc(turns: [(0, 0)], length: 3852)
        let first = disc.marks[0]
        #expect(abs(first.from.x - 236.5) < 0.05 && abs(first.from.y - 49.5) < 0.05)
        #expect(abs(first.to.x - 241.3) < 0.05 && abs(first.to.y - 44.7) < 0.05)
        let last = disc.marks[6]
        #expect(abs(last.from.x - 266.1) < 0.05 && abs(last.to.y - 92.2) < 0.05)
    }

    @Test func aSpeakerDiscWithoutTurnsIsEmpty() {
        #expect(SpeakerDisc(turns: [], length: 44).speakers.isEmpty)
        #expect(SpeakerDisc(turns: [(0, 0)], length: 0).speakers.isEmpty)
        // Before the first turn nobody speaks.
        let late = SpeakerDisc(turns: [(30, 0)], length: 44)
        #expect(late.speakers[0].allSatisfy { atan2($0.y - 143, $0.x - 143) != 0 })
        // The file's loudness in place of the made-up voice: silence draws nothing.
        let silent = SpeakerDisc(turns: [(0, 0), (20, 1)], length: 44, loudness: { _ in 0 })
        #expect(silent.speakers.allSatisfy { $0.isEmpty })
    }

    /// S-4-transcript: Alva 0 to 11 and 24 to 32 of 44 s, in ticks of 2 pt every 4 pt; the board's stops are 25.0 %, 54.5 % and 72.7 %.
    @Test func aLaneIsLitWhereTheSpeakerTalks() {
        let turns: [(start: Double, speaker: Int)] = [(0, 0), (11, 1), (24, 0), (32, 1)]
        let parts = SpeakerLane.parts(width: 100, turns: turns, length: 44, speaker: 0)
        let lit: Double = parts.filter(\.lit).map(\.width).reduce(0, +)
        #expect(abs(lit - (6 * 2 + 1 + 4 * 2 + 0.7)) < 1e-9)
        #expect(parts.first == .init(x: 0, width: 2, height: 1, lit: true))
        #expect(parts.contains(.init(x: 24, width: 1, height: 1, lit: true)) && parts.contains(.init(x: 25, width: 1, height: 1, lit: false)))
        #expect(parts.contains { $0.lit && $0.x == 72 && abs($0.width - 0.7) < 1e-9 })
        #expect(parts.allSatisfy { $0.x.truncatingRemainder(dividingBy: 4) < 2 && $0.x + $0.width <= 100 })
        #expect(SpeakerLane.parts(width: 100, turns: turns, length: 44, speaker: 2).allSatisfy { !$0.lit })
        #expect(SpeakerLane.parts(width: 0, turns: turns, length: 44, speaker: 0).isEmpty)
    }

    /// S-4-long-meeting's `lmLane`: 21 bars of 2 pt, the first at 0 and the last at the end, from 4 % up, each over a line of silence.
    @Test func aLongMeetingsLaneIsBars() {
        let turns: [(start: Double, speaker: Int)] = [(0, 0), (1800, 1), (2700, 0)]
        let parts = SpeakerLane.parts(width: 82, turns: turns, length: 3600, speaker: 0)
        let silent = parts.filter { !$0.lit }, bars = parts.filter(\.lit)
        #expect(silent.count == 21 && silent.first?.x == 0 && silent.last?.x == 80)
        #expect(silent.map(\.x) == (0...20).map { Double($0) * 4 })
        #expect(bars.count == 17 && bars.filter { $0.height == 1 }.count == 15)
        // 1800 s is in bar 10 of 21 (1714 to 1886 s): half of it is Alva's.
        #expect(bars.contains { $0.x == 40 && $0.height == 0.5 })
        #expect(bars.contains { $0.x == 60 && $0.height == 0.25 })
        #expect(SpeakerLane.parts(width: 82, turns: turns, length: 3600, speaker: 1).filter(\.lit).count == 6)
    }

    /// S-4-long-meeting's `lmLane` for each speaker, in its 86 pt lane.
    @Test func aLongMeetingsLanesAreTheBoards() {
        let test = Golden.boards.lanes, width = 86.0
        let turns = stride(from: 0, to: test.turns.count, by: 2).map { (start: test.turns[$0], speaker: Int(test.turns[$0 + 1])) }
        for (n, want) in test.speakers.enumerated() {
            // Typed apart: Swift 6.2 (Xcode 26, the CI's) gives up on these as one expression.
            let got = SpeakerLane.parts(width: width, turns: turns, length: test.length, speaker: n)
                .map { (part) -> [Double] in [part.x, part.height * 18, part.lit ? 1 : 0] }
            let wanted = stride(from: 0, to: want.count, by: 3).map { (i: Int) -> [Double] in
                let x: Double = want[i] / 100 * (width - 2)
                let height: Double = want[i + 1] / 100 * 18
                return [x, height, want[i + 2]]
            }
            let order = { (a: [Double], b: [Double]) in (a[0], a[2]) < (b[0], b[2]) }
            #expect(got.count == wanted.count, "speaker \(n)")
            for (a, b) in zip(got.sorted(by: order), wanted.sorted(by: order)) {
                #expect(zip(a, b).allSatisfy { abs($0 - $1) <= 0.05 }, "speaker \(n): \(a) is not \(b)")
            }
        }
    }

    /// S-4-long-meeting's ruler, 64 min: ticks at 15.58 of 1000 apart, long ones and numbers at 10 to 60.
    @Test func aLongRulerHasATickAMinute() {
        let minutes = Ruler.minutes(width: 1000, length: 3852)
        #expect(minutes.count == 65)
        #expect(abs(minutes[1].x - 15.58) < 0.005 && abs(minutes[10].x - 155.76) < 0.005)
        #expect(minutes.filter(\.long).map(\.x).count == 7)
        #expect(minutes.compactMap(\.number) == [10, 20, 30, 40, 50, 60])
        #expect(Ruler.minutes(width: 1000, length: 59).isEmpty)
    }
}
