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
        for test in cases {
            expect(test.live ? grille.lit(past: test.past, time: test.t) : [], are: test.lit, numbers: 4, "lit, live \(test.live)")
        }
        #expect(cases[1].lit.count == 450 * 4)
        #expect(grille.lit(past: [], time: 2).isEmpty)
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
