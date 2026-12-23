// grid: boards
import AppKit
import SwiftUI
import TranscribeKit

/// Step 3, Recording (`V5-recording`, `V5-3-*`): two cards, your voice (the microphone) and the call (call audio), each with its grille,
/// what macOS answered, and a picture of the System Settings pane where it is turned on. Allow asks macOS (`AppModel.askPermissions`);
/// the answers are read again when the app or the window becomes active, and the cards follow (decision 15).
/// First visit, nothing asked: the picture explains once as the step opens, card B `Move.explainSecondCard` after card A (macOS asks in that order):
/// the pointer comes and travels to the switch (`Move.pointer`), clicks, the switch turns on, the grille wakes (`Move.holeWake`).
/// An answer wakes its grille and strikes its lamp. With Reduce Motion, and in snapshots, the still at once (decision 14).
struct RecordingStep: OnboardingStepView {
    static let snapshotStates = ["V5-recording", "V5-3-asking-microphone", "V5-3-both-allowed", "V5-3-both-not-allowed", "V5-3-call-not-allowed",
                                 "V5-3-lid-closed", "V5-3-microphone-blocked", "V5-3-no-microphone", "V5-3-not-now"]

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The explanation's place for each card; at its end unless it plays.
    @State private var demo = [Demo(), Demo()]
    /// The explanation plays: its grilles wake at its own pace (`explainWake`).
    @State private var explaining = false
    /// What the step showed as it opened: Allow pressed after the explanation keeps its end, dimmed, while macOS asks.
    @State private var opened: RecordingStepState.Kind?

    var body: some View {
        let state = model.recordingStep
        ZStack(alignment: .topLeading) {
            // No headline on this step: its first card is where VoiceOver starts.
            card(.microphone, state).offset(x: 24, y: 48).voiceOverStart()
            card(.callAudio, state).offset(x: 492, y: 48)
        }
        .frame(width: 960, height: 600, alignment: .topLeading)
        // Set before the first frame, so the still never flashes before the explanation.
        .onAppear {
            // Snapshots draw each state as it is, never one held from before.
            if Snapshot.voice == nil { opened = state.kind }
            if explains(state.kind) { (demo, explaining) = ([.start, .start], true) }
        }
        .task { await explain(state.kind) }
        // Allow stops the explanation where it is and shows its end; it never runs backwards.
        .onChange(of: state.kind) { old, now in
            if old == .notAsked, now == .asking { withAnimation(Move.count.animation(reduceMotion: reduceMotion)) { demo = [Demo(), Demo()] } }
        }
        .onChange(of: state.microphone) { old, now in announce(.microphone, old, now) }
        .onChange(of: state.callAudio) { old, now in announce(.callAudio, old, now) }
    }

    private func card(_ source: RecordingStepState.Source, _ state: RecordingStepState) -> some View {
        let still = reduceMotion || Snapshot.voice != nil
        let card = state.card(source, app: AppInfo.name)
        let held = opened == .notAsked && state.kind == .asking && source.pick(state.microphone, state.callAudio) == .notAsked
        let picture = held ? Self.picture(source, RecordingStepState(model.recordFacts)) : Self.picture(source, state)
        return RecordingCard(source: source, card: card, picture: picture, demo: demo[source.pick(0, 1)],
                             wake: explaining ? .explainWake : .holeWake, asking: held, reduceMotion: still)
            // A new card when the step opens: what is already answered strikes and wakes once, as an answer does (decision 14).
            .id(source)
    }

    // MARK: What each card's picture shows

    /// The switch, the pointer and the grille, from macOS's answer (the boards).
    struct Picture: Equatable {
        var on = false
        var pointer = false
        var dim = false
        var lit = false
        /// The lid is closed: the built-in microphone hears silence, one flat row.
        var silent = false
    }

    static func picture(_ source: RecordingStepState.Source, _ state: RecordingStepState) -> Picture {
        let grant = source.pick(state.microphone, state.callAudio)
        // Without a microphone the card shows only what is missing.
        if source == .microphone, state.kind == .noMicrophone { return Picture() }
        switch grant {
        case .allowed:
            return Picture(on: true, lit: true, silent: source == .microphone && state.kind == .lidClosed)
        case .blocked: return Picture(dim: true)
        case .notAllowed: return Picture(pointer: true)
        case .notAsked:
            switch state.kind {
            // Asking, macOS's alert shows over the step; Not Now asks nothing.
            case .asking, .notNow: return Picture()
            // The explanation's end: turned on, and what it brings.
            case .notAsked: return Picture(on: true, pointer: true, lit: true)
            default: return Picture(pointer: true)
            }
        }
    }

    // MARK: The explanation, once as the step opens

    /// Where a card's explanation is: each part changes once, on its own move.
    struct Demo {
        var pointer = SystemSettingsPicture.Pointer(shown: true, home: true, pressed: false)
        var on = true
        var lit = true
        static let start = Demo(pointer: .init(shown: false, home: false, pressed: false), on: false, lit: false)
    }

    private func explains(_ kind: RecordingStepState.Kind) -> Bool { kind == .notAsked && !reduceMotion && Snapshot.voice == nil }

    /// The board's loop, played once: card A from 0, card B `Move.explainSecondCard` later.
    private func explain(_ kind: RecordingStepState.Kind) async {
        guard explains(kind) else { return }
        defer { explaining = false }
        let steps: [(ms: Double, move: Animation?, change: (inout Demo) -> Void)] = [
            (0, Move.pointerIn.animation(reduceMotion: false), { $0.pointer.shown = true }),
            (Move.explainPointer.delay, Move.pointer.animation(reduceMotion: false), { $0.pointer.home = true }),
            (Move.explainPress.delay, Move.keyDown.animation(reduceMotion: false), { $0.pointer.pressed = true }),
            (Move.explainRelease.delay, Move.keyUp.animation(reduceMotion: false), { $0.pointer.pressed = false }),
            (Move.explainSwitch.delay, nil, { $0.on = true }),
            (Move.explainLight.delay, nil, { $0.lit = true }),
        ]
        let timeline = steps.indices.flatMap { at in [(card: 0, at: at, ms: steps[at].ms), (card: 1, at: at, ms: steps[at].ms + Move.explainSecondCard.delay)] }
            .sorted { $0.ms < $1.ms }
        var now = 0.0
        for event in timeline {
            guard (try? await Task.sleep(for: .milliseconds(Int(event.ms - now)))) != nil, model.recordingStep.kind == .notAsked else { return }
            now = event.ms
            let step = steps[event.at]
            withAnimation(step.move) { step.change(&demo[event.card]) }
        }
    }

    /// macOS's answer, said once (S-onboarding-v5 "Changes are said").
    private func announce(_ source: RecordingStepState.Source, _ old: Grant, _ now: Grant) {
        guard old != now, now == .allowed || now == .notAllowed else { return }
        AccessibilityNotification.Announcement("\(source.name) \(now == .allowed ? "allowed" : "not allowed")").post()
    }

    // MARK: The grille's holes (the board's `holes`, `voice`)

    struct Hole: Equatable {
        var x, y: Double
        var opacity: Double
        /// When it wakes, by its place: a wave left to right.
        var delay: Double
        var call: Bool
    }

    /// A voice, as the board draws it: the holes of the 8 pt grid lit under an envelope that swells and falls, centred on row 52.
    private static func voice(phase: Double, call: Bool) -> [Hole] {
        holes { x, y in
            let (x0, x1, cy, amp) = (24.0, 372.0, 52.0, 4.0)
            guard x >= x0, x <= x1 else { return nil }
            let t = (x - x0) / (x1 - x0), envelope = sin(.pi * t)
            let a = (envelope * amp * abs(sin(x * 0.07 + phase) * 0.6 + sin(x * 0.023 + phase * 2) * 0.4) + 0.4).rounded()
            let r = abs(y - cy) / 8
            guard r <= a else { return nil }
            return Hole(x: x, y: y, opacity: ((1 - 0.5 * r / max(a, 1)) * 100).rounded() / 100, delay: t * 500 + r * 40, call: call)
        }
    }

    private static func holes(_ hole: (Double, Double) -> Hole?) -> [Hole] {
        stride(from: 4.0, to: 96, by: 8).flatMap { y in stride(from: 4.0, to: 396, by: 8).compactMap { x in hole(x, y) } }
    }

    /// A card's holes: each keeps its own, lit or not, so an answer wakes them.
    static func holes(_ source: RecordingStepState.Source, silent: Bool) -> [Hole] {
        silent ? silence : source.pick(voiceA, voiceB)
    }

    private static let voiceA = voice(phase: 0.4, call: false)
    private static let voiceB = voice(phase: 1.7, call: true)
    private static let silence = holes { x, y in y == 52 && x >= 24 && x <= 372 ? Hole(x: x, y: y, opacity: 0.35, delay: (x - 24) * 1.4, call: false) : nil }

    // MARK: The contract

    static func barNote(_ model: AppModel) -> String? { model.recordingStep.note }

    static func snapshot(_ state: String, in model: AppModel) {
        var facts = model.recordFacts
        switch state {
        case "V5-3-asking-microphone": model.askingPermissions = true
        case "V5-3-both-allowed": (facts.microphone, facts.callAudio) = (.allowed, true)
        case "V5-3-both-not-allowed": (facts.microphone, facts.callAudio) = (.denied, false)
        case "V5-3-call-not-allowed": (facts.microphone, facts.callAudio) = (.allowed, false)
        case "V5-3-lid-closed": (facts.microphone, facts.callAudio, facts.builtInWithLidClosed) = (.allowed, true, true)
        case "V5-3-microphone-blocked": facts.microphone = .restricted
        case "V5-3-no-microphone": facts.inputs = 0
        case "V5-3-not-now": model.recordingNotNow = true
        default: break
        }
        model.recordFacts = facts
    }
}

/// A card of step 3, 444 × 424: the grille, the title with macOS's answer, the lines, the fix key, the picture of macOS.
private struct RecordingCard: View {
    let source: RecordingStepState.Source
    let card: RecordingStepState.Card
    let picture: RecordingStep.Picture
    let demo: RecordingStep.Demo
    let wake: Move
    /// macOS asks: the explanation's end, dimmed.
    let asking: Bool
    let reduceMotion: Bool
    /// macOS's answer as the card shows it: the lamp and the grille follow `card` and `picture`, B's 120 ms after A's (the boards).
    @State private var lamp: Bool
    @State private var woke: Bool

    init(source: RecordingStepState.Source, card: RecordingStepState.Card, picture: RecordingStep.Picture, demo: RecordingStep.Demo,
         wake: Move, asking: Bool, reduceMotion: Bool) {
        (self.source, self.card, self.picture, self.demo, self.wake, self.asking, self.reduceMotion) = (source, card, picture, demo, wake, asking, reduceMotion)
        // Still: as answered at once. Else dark, so the answer already there strikes and wakes as the step opens.
        _lamp = State(initialValue: reduceMotion && card.lit)
        _woke = State(initialValue: reduceMotion && picture.lit)
    }

    var body: some View {
        let lit = demo.lit && woke
        ZStack(alignment: .topLeading) {
            Grille(holes: RecordingStep.holes(source, silent: picture.silent), lit: lit, wake: wake, reduceMotion: reduceMotion)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("\(source.name), \(card.status?.lowercased() ?? (card.lines.count > 1 ? "none found" : "not asked"))")
                .opacity(asking ? 0.45 : 1)
                .animation(Move.count.animation(reduceMotion: reduceMotion), value: asking)
                .offset(x: 24, y: 24)
            Typeset(card.title, TypeStyle.Onboarding.sourceTitle, Instrument.ink)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
                .offset(x: 24, y: 148)
            // The lamp is always there, unseen before an answer, so it strikes when the answer comes.
            HStack(spacing: 7) {
                Lamp(on: lamp, width: 7, color: Instrument.ready).opacity(card.status == nil ? 0 : 1)
                if let status = card.status { Typeset(status, TypeStyle.Onboarding.sourceStatus, Instrument.ink).fixedSize() }
            }
            .frame(width: 396, alignment: .trailing)
            .offset(x: 24, y: 151)
            // By their words, so an answer's line and key come in as news and the old ones fade.
            ForEach(Array(card.lines.enumerated()), id: \.element) { index, line in
                Typeset(line, .body, Instrument.ink2).fixedSize().offset(x: 24, y: 174 + 18 * CGFloat(index)).transition(.note(reduceMotion))
            }
            if let fix = card.fix {
                Button { NSWorkspace.shared.open(fix.settings) } label: { KeyLabel(fix.title) }
                    .buttonStyle(.key(.small))
                    .offset(x: 24, y: 204)
                    .transition(.note(reduceMotion))
            }
            SystemSettingsPicture(source: source, on: picture.on && demo.on, dim: picture.dim,
                                  pointer: picture.pointer ? demo.pointer : .init(shown: false), slide: Move.switchSlide.animation(reduceMotion: reduceMotion))
                .opacity(asking ? 0.45 : 1)
                .animation(Move.count.animation(reduceMotion: reduceMotion), value: asking)
                .offset(x: 24, y: 249)
        }
        .frame(width: 444, height: 424, alignment: .topLeading)
        .background { CutIn() }
        .accessibilityElement(children: .contain)
        .task(id: Answer(lamp: card.lit, woke: picture.lit)) {
            guard !reduceMotion else { return (lamp, woke) = (card.lit, picture.lit) }
            if source == .callAudio, (try? await Task.sleep(for: .milliseconds(Int(Move.answerLag.delay)))) == nil { return }
            (lamp, woke) = (card.lit, picture.lit)
        }
    }

    private struct Answer: Equatable { let lamp, woke: Bool }

}

/// The grille display, 396 × 96: the perforated glass, 8 pt pitch, and the lit holes of a voice (yours warm white, the call blue).
private struct Grille: View {
    let holes: [RecordingStep.Hole]
    let lit: Bool
    let wake: Move
    let reduceMotion: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            CutIn(shade: Instrument.Onboarding.glassCut, fill: CutIn.glass)
            ForEach(Array(holes.enumerated()), id: \.offset) { _, hole in
                let color = hole.call ? Instrument.gb : Instrument.Onboarding.voice
                Circle().fill(color)
                    .frame(width: 3.4, height: 3.4)
                    .shadow(color: color, radius: 2.5)
                    .scaleEffect(lit ? 1 : 0.4)
                    .opacity(lit ? hole.opacity : 0)
                    .animation(wake(hole.delay), value: lit)
                    .position(x: hole.x, y: hole.y)
            }
        }
        .frame(width: 396, height: 96)
    }

    /// `wake`, delayed by the hole's place.
    private func wake(_ delay: Double) -> Animation? { wake.after(delay).animation(reduceMotion: reduceMotion) }
}

extension RecordingStepState.Source {
    /// The microphone's value, or call audio's.
    func pick<Value>(_ microphone: Value, _ callAudio: Value) -> Value { self == .microphone ? microphone : callAudio }

    /// As VoiceOver says it.
    var name: String { pick("Microphone", "Call audio") }
}
