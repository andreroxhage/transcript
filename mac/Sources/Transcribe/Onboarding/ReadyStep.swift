// grid: boards
import SwiftUI
import TranscribeKit

/// Step 7, Ready (`V5-first*`): the rig powers up once (`ReadyPicture`), one large ink key, Get Started, centred, ends onboarding
/// (decision 13), and under it one line: the speech model's download or its lack, else what is not set up yet (decisions 7, 12, 27,
/// 28). No bar; the contract is at the top of OnboardingWindow.swift.
struct ReadyStep: OnboardingStepView {
    @Environment(AppModel.self) private var model
    /// Settings may name another summary model while onboarding is open.
    @AppStorage("ollamaModel") private var summaryModel = ""
    static let snapshotStates = ["V5-first", "V5-first-no-mic", "V5-first-no-call-audio", "V5-first-no-summaries", "V5-first-several-skipped",
                                 "V5-first-downloading", "V5-first-download-stopped", "V5-first-no-model", "V5-first-pressed", summaryDownloading] + PlugPose.states
    private static let summaryDownloading = "onboarding-summary-downloading"
    static let showsBar = false

    var body: some View {
        let ready = model.readyState
        ZStack(alignment: .topLeading) {
            ReadyPicture(lamps: ready.lamps, status: ready.status, label: ReadyWords.label(ready),
                         posed: SnapshotPress.shared.plug, posedLift: SnapshotPress.shared.lifted)
                .voiceOverStart()
            // It works from the first frame (Return); it shows once the rig is up.
            Button { OnboardingWindow.press(.getStarted, in: model) } label: { KeyLabel(Onboarding.Key.getStarted.title) }
                .buttonStyle(.key(.bar, .ink))
                .keyboardShortcut(.defaultAction)
                .environment(\.forcedState, SnapshotPress.shared.getStarted ? .pressed : nil)
                .arriving(.getStartedIn, y: PowerUp.keyRise, fades: true, on: Snapshot.voice == nil)
                .placed(y: 498)
            FootLine(ready: ready)
        }
        .onChange(of: summaryModel, initial: true) { model.checkSummaryModel() }
        .onChange(of: ready.lamps.summary) { if ready.lamps.summary { model.sayOverHeadline("Summaries are ready.") } }
    }

    /// Each board's facts: microphone allowed, call audio allowed, summaries, the speech model (on disk, else its download). The summary
    /// model still downloading has no board.
    private static let facts: [String: (microphone: Bool, callAudio: Bool, summaries: ReadyState.Summaries, model: ReadyState.Model)] = [
        "V5-first": (true, true, .ready, .ready), "V5-first-pressed": (true, true, .ready, .ready),
        "V5-first-no-mic": (false, true, .ready, .ready), "V5-first-no-call-audio": (true, false, .ready, .ready),
        "V5-first-no-summaries": (true, true, .off, .ready), "V5-first-several-skipped": (false, false, .off, .ready),
        "V5-first-downloading": (true, true, .ready, .downloading), "V5-first-download-stopped": (true, true, .ready, .stopped),
        "V5-first-no-model": (true, true, .ready, .noModel), summaryDownloading: (true, true, .downloading, .ready),
    ]

    static func snapshot(_ state: String, in model: AppModel) {
        // The easter egg's frames have every part set up.
        guard let board = facts[PlugPose.states.contains(state) ? "V5-first" : state] else { return }
        var record = model.recordFacts
        record.microphone = board.microphone ? .allowed : .denied
        record.callAudio = board.callAudio
        model.recordFacts = record
        (model.summaries, model.summaryDownload) = switch board.summaries {
        case .ready: (.ready, .done)
        case .downloading: (.downloading, .running(0.4))
        case .off: (.noModel, nil)
        }
        // The pull brings, or brought, the setting's own model.
        SummaryPull.shared.name = UserDefaults.standard.string(forKey: "ollamaModel") ?? ""
        Snapshot.modelMissing = board.model != .ready
        model.download = switch board.model {
        // The board's "1.2 of 3.1 GB": its pace not known yet.
        case .downloading: (chosenModel, 1.2 / 3.1, nil)
        case .stopped: (chosenModel, 0.4, "No internet connection.")
        case .ready, .noModel: nil
        }
        SnapshotPress.shared.getStarted = state == "V5-first-pressed"
        SnapshotPress.shared.plug = PlugPose.plug(state)
        SnapshotPress.shared.lifted = state == PlugPose.hover
    }
}

/// The speech model chosen in Settings (or by onboarding's model step).
private var chosenModel: String { UserDefaults.standard.string(forKey: "whisperModel") ?? "" }

/// Snapshot mode's `V5-first-pressed`, Get Started drawn held down, and `V5-first-egg-*`, the microphone's plug.
@Observable private final class SnapshotPress {
    static let shared = SnapshotPress()
    var getStarted = false
    var plug: LoosePlug?
    var lifted = false
}

private extension View {
    /// Centred in the 960 pt window, its top `y` points down.
    func placed(y: CGFloat) -> some View { frame(width: 960).offset(y: y) }
}

/// The line under Get Started (`.p7-note`, top 562): the speech model's download with its ruler, a stopped one with Try Again, no
/// model with Download, else the one note of what is not set up. The download's two lines stand 8 higher, away from the window's edge.
private struct FootLine: View {
    @Environment(AppModel.self) private var model
    let ready: ReadyState

    var body: some View {
        let entry = WhisperModel.named(chosenModel)
        Group {
            switch ready.model {
            case .downloading:
                if let download = model.download, let entry {
                    // The ruler's ticks stand on the line's middle.
                    HStack(alignment: .top, spacing: 12) {
                        Typeset("Downloading \(entry.shortTitle)", .body, Instrument.ink2).padding(.top, 10)
                        ProgressRuler("Download", value: download.done, running: true).frame(width: 120)
                        Typeset(Onboarding.downloaded(download.done, of: entry.bytes, secondsLeft: model.downloadLeft), .bodyDigits, Instrument.ink2)
                            .padding(.top, 10)
                    }
                    .placed(y: 544)
                }
            case .stopped:
                row(Onboarding.downloadStopped(model.download?.failure ?? ""), key: Onboarding.Key.tryAgain.title, enabled: true) {
                    model.fetchModel(chosenModel)
                }
            case .noModel:
                row("No speech model yet", key: Onboarding.Key.downloadModel(bytes: entry?.bytes ?? 0).title, enabled: model.canFetch(chosenModel)) {
                    model.fetchModel(chosenModel)
                }
            case .ready:
                if let note = ready.note { Typeset(note, .body, Instrument.ink2).placed(y: 562) }
            }
        }
    }

    /// A line and its small key, the line on the key's middle.
    private func row(_ line: String, key: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Typeset(line, .body, Instrument.ink2).padding(.top, 5)
            Button(action: action) { KeyLabel(key) }
                .buttonStyle(.key(.small))
                .disabled(!enabled)
        }
        .placed(y: 562)
    }
}
