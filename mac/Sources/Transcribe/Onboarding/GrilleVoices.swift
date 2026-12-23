// grid: boards
import SwiftUI
import TranscribeKit

/// Step 2's display (`V5-language*`, `V5-model*`): the glass, 496 × 424, its holes every 8 pt, and holes lit as voices, one for each
/// spoken language, or as a voice that becomes lines of text. Each voice wakes once, as it first shows (`Move.holeWake`, every hole
/// delayed by its place); with Reduce Motion and in snapshots it stands lit at once. One picture, one label.
struct GrilleVoices: View {
    /// Holes lit together: a language's voice, or the lines of text. `until`: only the holes left of it show (a download so far).
    struct Voice: Identifiable {
        let id: String
        let holes: [Hole]
        var until = CGFloat.infinity
    }

    /// A lit hole: its middle, how bright, and how long after its voice shows it wakes (ms).
    struct Hole {
        let x, y: CGFloat
        let brightness, delay: Double
    }

    static let size = CGSize(width: 496, height: 424)

    let voices: [Voice]
    let label: String
    /// When each voice first showed, while one still wakes; and the voices shown, so a voice wakes only once.
    @State private var woke: [String: Date] = [:]
    @State private var wakes = 0
    @State private var shown: Set<String> = []
    /// Lines cut back (Download starts it again): the holes past the new `until`, up to where it was, fade from when it was cut.
    @State private var cut: [String: (from: CGFloat, at: Date)] = [:]
    @State private var cuts = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: woke.isEmpty && cut.isEmpty)) { timeline in
            Canvas { context, _ in
                for voice in voices {
                    let since = woke[voice.id].map { timeline.date.timeIntervalSince($0) * 1000 }
                    let gone = cut[voice.id].map { (from: $0.from, done: MotionCurve.out.progress(at: timeline.date.timeIntervalSince($0.at) * 1000,
                                                                                                   duration: Move.linesOut.ms)) }
                    for hole in voice.holes where hole.x < max(voice.until, gone?.from ?? 0) {
                        let done = since.map { MotionCurve.out.progress(at: $0, duration: Move.holeWake.ms, delay: hole.delay) } ?? 1
                        let left = hole.x < voice.until ? 1 : 1 - (gone?.done ?? 1)
                        guard done > 0, left > 0 else { continue }
                        context.drawLayer { layer in
                            layer.opacity = hole.brightness * done * left
                            // The board's `box-shadow: 0 0 5px`, measured against WebKit's.
                            layer.addFilter(.shadow(color: Instrument.Onboarding.voice, radius: 1.25))
                            let radius = 1.7 * (0.4 + 0.6 * done)
                            layer.fill(Path(ellipseIn: CGRect(x: hole.x - radius, y: hole.y - radius, width: 2 * radius, height: 2 * radius)),
                                       with: .color(Instrument.Onboarding.voice))
                        }
                    }
                }
            }
        }
        .background { CutIn(shade: Instrument.Onboarding.glassCut, fill: CutIn.glass) }
        .frame(width: Self.size.width, height: Self.size.height)
        .onChange(of: voices.map(\.id), initial: true) { _, ids in wake(ids) }
        .onChange(of: Dictionary(voices.map { ($0.id, $0.until) }, uniquingKeysWith: { a, _ in a })) { old, now in fade(old, now) }
        .task(id: cuts) {
            guard cuts > 0 else { return }
            try? await Task.sleep(for: .milliseconds(Int(Move.linesOut.ms + Move.settleSlack.delay)))
            if !Task.isCancelled { cut = [:] }
        }
        .task(id: wakes) {
            guard wakes > 0 else { return }
            let longest = voices.flatMap(\.holes).map(\.delay).max() ?? 0
            try? await Task.sleep(for: .milliseconds(Int(longest + Move.holeWake.ms + Move.settleSlack.delay)))
            if !Task.isCancelled { woke = [:] }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(label)
    }

    /// Voices that were not there before wake; a voice that goes, goes at once. Snapshots and Reduce Motion: lit at once.
    private func wake(_ ids: [String]) {
        defer { shown = Set(ids) }
        guard !reduceMotion, Snapshot.voice == nil else { return }
        let new = ids.filter { !shown.contains($0) }
        guard !new.isEmpty else { return }
        for id in new { woke[id] = .now }
        wakes += 1
    }

    /// Lines that lose holes fade them (`Move.linesOut`), not erase them in one frame. Snapshots: at once.
    private func fade(_ old: [String: CGFloat], _ now: [String: CGFloat]) {
        guard Snapshot.voice == nil, Move.linesOut.animation(reduceMotion: reduceMotion) != nil else { return }
        let shorter = now.compactMap { id, until in old[id].flatMap { $0 > until ? (id, $0) : nil } }
        guard !shorter.isEmpty else { return }
        for (id, from) in shorter { cut[id] = (from, .now) }
        cuts += 1
    }

    // MARK: The boards' holes (their `holes`, `voice` and `lines`)

    /// The holes of the glass that `lit` lights, every 8 pt from 4, 4.
    private static func holes(_ lit: (CGFloat, CGFloat) -> Hole?) -> [Hole] {
        stride(from: 4, to: size.height, by: 8).flatMap { y in stride(from: 4, to: size.width, by: 8).compactMap { x in lit(x, y) } }
    }

    /// A voice from `x0` to `x1` on the row `y`: holes lit under an envelope that swells and falls, `amp` holes up and down at most.
    static func voice(_ x0: CGFloat, _ x1: CGFloat, _ cy: CGFloat, amp: Double, phase: Double) -> [Hole] {
        holes { x, y in
            guard x >= x0, x <= x1 else { return nil }
            let t = Double((x - x0) / (x1 - x0)), envelope = sin(.pi * t)
            let wave = abs(sin(Double(x) * 0.07 + phase) * 0.6 + sin(Double(x) * 0.023 + phase * 2) * 0.4)
            let reach = (envelope * amp * wave + 0.4).rounded()
            let row = Double(abs(y - cy)) / 8
            guard row <= reach else { return nil }
            return Hole(x: x, y: y, brightness: ((1 - 0.5 * row / max(reach, 1)) * 100).rounded() / 100, delay: (t * 500 + row * 40).rounded())
        }
    }

    /// Lines of text from `x0`: each row so long, with gaps between its words.
    static func lines(_ x0: CGFloat, _ rows: [(y: CGFloat, length: CGFloat)], phase: Double) -> [Hole] {
        holes { x, y in
            guard let index = rows.firstIndex(where: { $0.y == y }), x >= x0, x <= x0 + rows[index].length,
                  sin(Double(x) * 0.9 + Double(y) * 0.3 + phase) <= 0.86 else { return nil }
            // The words start as the voice's wave reaches them.
            return Hole(x: x, y: y, brightness: 0.9, delay: (480 + Double(x - x0) * 1.2 + Double(index) * 120).rounded())
        }
    }

    /// Step 2a: one voice for each language, in the keys' order. One in the middle, two side by side, three or more one a row.
    /// A voice's id holds its place, so one that moves when a language is added or removed wakes again where it now is.
    static func voices(_ languages: SpokenLanguages) -> [Voice] {
        let codes = languages.codes
        switch codes.count {
        case 0: return []
        case 1: return [Voice(id: "\(codes[0]) alone", holes: voice(120, 376, 212, amp: 8, phase: 1.1))]
        case 2: return [Voice(id: "\(codes[0]) left", holes: voice(24, 232, 212, amp: 8, phase: 0.4)),
                        Voice(id: "\(codes[1]) right", holes: voice(256, 472, 212, amp: 6, phase: 2.3))]
        default:
            // Rows 64 apart from 52; seven keep to the glass at 56.
            let gap: CGFloat = codes.count > 6 ? 56 : 64
            return codes.enumerated().map { index, code in
                Voice(id: "\(code) row \(index) of \(gap)", holes: voice(index.isMultiple(of: 2) ? 24 : 64, [432, 452, 472][index % 3],
                                                                         52 + gap * CGFloat(index), amp: 3, phase: 0.4 + 0.9 * Double(index)))
            }
        }
    }

    /// Step 2b: a voice that becomes five lines of text. `written`: how far the lines are lit (a download so far); nil, no lines.
    static func speech(written: Double?) -> [Voice] {
        let voice = Voice(id: "voice", holes: voice(24, 184, 212, amp: 7, phase: 0.4))
        guard let written else { return [voice] }
        // From just left of the first column (x 212) to just right of the last (468).
        let text = lines(212, [(180, 248), (196, 200), (212, 256), (228, 168), (244, 232)], phase: 1)
        return [voice, Voice(id: "text", holes: text, until: 208 + 262 * written)]
    }
}

/// What steps 2a and 2b share: the column and places of their boards, and the language keys.
enum StepTwo {
    /// The column the steps' words and keys stand in, from the left; the model list's top.
    static let left: CGFloat = 56
    static let column: CGFloat = 340
    static let listTop: CGFloat = 262
    /// The display's place.
    static let display = CGPoint(x: 440, y: 48)

    /// The language keys at 56, 156: saved as they change; the model follows them unless it was chosen by hand.
    struct Languages: View {
        @Environment(AppModel.self) private var model

        var body: some View {
            // A closure, not `set: choose`: Swift 6.3 (Xcode 26) crashes compiling the method reference as a Binding setter.
            Choices("Languages in your meetings", selection: Binding(get: { Set(model.spokenLanguages.codes) }, set: { choose($0) }),
                    options: SpokenLanguages.keys.map { .init(SpokenLanguages.name($0), $0) })
                .frame(width: 360, alignment: .leading)
                .offset(x: left, y: 156)
        }

        private func choose(_ codes: Set<String>) {
            // A model that downloads stays chosen, as if picked by hand: the languages would else choose another and offer its
            // download beside the one that runs.
            if model.speechModelByHand == nil, let download = model.download, download.failure == nil { model.speechModelByHand = download.model }
            model.setSpokenLanguages(SpokenLanguages(codes))
        }
    }
}
