// grid: boards
import AppKit
import SwiftUI
import TranscribeKit

/// Step 5, Summaries (`V5-summaries*`): the local AI model that writes summaries. Without Ollama, or with Ollama stopped, a note says
/// what to do and the window asks Ollama every 2 s; with Ollama, the models to pull, the pull's ruler while it runs, and the model
/// that is ready. The picture beside it follows (`SummaryPicture`).
struct SummariesStep: OnboardingStepView {
    @Environment(AppModel.self) private var model
    /// The model whose "About" popover is open.
    @State private var aboutOpen: String?
    private var pull: SummaryPull { .shared }

    static let snapshotStates = ["V5-summaries", "V5-summaries-no-local-ai", "V5-summaries-not-running", "V5-summaries-low-memory",
                                 "V5-summaries-downloading", "V5-summaries-download-failed", "V5-summaries-ready"]

    static func snapshot(_ state: String, in model: AppModel) {
        let pull = SummaryPull.shared
        model.summaryModelChoice = nil
        (pull.name, pull.typed, pull.secondsLeft, pull.failure) = ("gemma4:12b", "", nil, nil)
        // 38 % of the bytes as Ollama names them while it pulls, which the catalog only rounds.
        pull.progress = OllamaPull.Progress(expected: 8_100_000_000)
        pull.progress.add(.part("sha256:model", bytes: 3_078_000_000, of: 8_100_000_000))
        // The boards' model, in the arguments' domain as Snapshot.swift does, so the shots never write the defaults. A step's own
        // trick until Snapshot.swift sets it for every V5 state.
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["ollamaModel"] = "gemma4:12b"
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        switch state {
        case "V5-summaries-no-local-ai": model.summaries = .noOllama
        case "V5-summaries-not-running": model.summaries = .notRunning
        case "V5-summaries-low-memory":
            model.thisMac = ThisMac(memory: 8 << 30, appleSilicon: true, freeDisk: 500_000_000_000)
            model.summaries = .lowMemory(recommended: SummaryModel.recommended(on: model.thisMac))
        case "V5-summaries-downloading":
            (model.summaries, model.summaryDownload, pull.secondsLeft) = (.downloading, .running(pull.progress.done), 300)
        case "V5-summaries-download-failed":
            (model.summaries, model.summaryDownload) = (.failed, .failed)
            pull.failure = Failure.pullStopped
        case "V5-summaries-ready": model.summaries = .ready
        default: model.summaries = .noModel
        }
    }

    /// "Browse models on ollama.com", also in the Window menu while the step shows (App.swift).
    static let moreModels = URL(string: "https://ollama.com/search")!

    /// Download and Try Again pull through `SummaryPull`, the one way a pull starts: exactly the model the key names.
    static func press(_ key: Onboarding.Key, in model: AppModel) -> Bool {
        switch key {
        case .downloadSummaryModel(let name): SummaryPull.shared.start(name, in: model)
        case .tryAgain: SummaryPull.shared.start(SummaryPull.shared.name ?? model.summaryModelName, in: model)
        default: return false
        }
        return true
    }

    var body: some View {
        let state = model.summaries
        let rows: [ModelList.Row] = state.waitsForOllama ? [] : self.rows(state)
        let open = rows.firstIndex { $0.name == aboutOpen && $0.model != nil }
        ZStack(alignment: .topLeading) {
            StepHead(title: "Add short summaries", line: "A local AI model writes them on this Mac.")
            switch state {
            case .noOllama:
                Note(title: "Summaries need a local AI app",
                     line: "A free app that runs AI models on this Mac. Install it and open it once; this step finds it.")
                    .offset(x: 56, y: 160)
            case .notRunning:
                Note(title: "The local AI app is not running", line: "Open it, and this step goes on by itself.")
                    .offset(x: 56, y: 160)
            default:
                let chosen = rows.contains { $0.name == model.summaryModelName } ? model.summaryModelName : nil
                ModelList(rows: rows, chosen: chosen, typed: Binding { pull.typed } set: { pull.typed = $0; pull.choose($0, in: model) },
                          choose: { pull.choose($0 ?? pull.typed, in: model) }, openAbout: { aboutOpen = aboutOpen == $0 ? nil : $0 },
                          aboutOpen: $aboutOpen)
                    .offset(x: 56, y: 160)
                // The boards place what is under the list by its rows (one, and Another local model): the pull at 310, the link's
                // line at 298, each 62 lower a row more, and 36 lower while the name's field shows.
                UnderList(state: state, name: pull.name ?? model.summaryModelName)
                    .offset(x: 56, y: (state.showsPull ? 310 : 298) + CGFloat(rows.count - 1) * 62 + (chosen == nil ? 36 : 0))
            }
            SummaryPicture(kind: state.emptyPage ? .empty : state == .downloading ? .flowing : .summarized)
                .offset(x: 440, y: 48)
        }
        .frame(width: 960, height: 600, alignment: .topLeading)
        // "About <model>": the app's own popover beside the row's "i" key, as step 2's; Escape and a click outside close it.
        .ownDialog("About \(open.map { rows[$0].name } ?? "")", isOpen: Binding { open != nil } set: { if !$0 { aboutOpen = nil } }, width: 236,
                   at: .tip(.topLeading, EdgeInsets(top: 160 + 5 + CGFloat(open ?? 0) * 58 - 17, leading: 408, bottom: 0, trailing: 0))) {
            if let open, let entry = rows[open].model { AboutSummaryModel(model: entry) }
        }
        .onDisappear { aboutOpen = nil }
    }

    /// The model this Mac should have first, then those that do not fit it (off, saying why), and the one chosen.
    private func rows(_ state: SummariesState) -> [ModelList.Row] {
        let mac = model.thisMac, recommended = SummaryModel.recommended(on: mac), name = model.summaryModelName
        if state == .ready {
            return [.init(name: name, line: "On this Mac. Ready.", model: SummaryModel.named(name), ready: true)]
        }
        let shown = [recommended] + SummaryModel.catalog.filter { entry in
            guard entry != recommended else { return false }
            if case .doesNotFit = entry.fit(on: mac) { return true }
            return entry.name == name
        }
        return shown.map { entry in
            let fits = if case .doesNotFit = entry.fit(on: mac) { false } else { true }
            return .init(name: entry.name, line: entry.line(on: mac, installed: false), model: entry, off: !fits && entry != recommended)
        }
    }
}

/// What is under the list: the pull's ruler and its words, or where to find other models.
private struct UnderList: View {
    @Environment(AppModel.self) private var model
    let state: SummariesState
    /// The model pulled.
    let name: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var pull: SummaryPull { .shared }

    var body: some View {
        if state.showsPull {
            let fraction: Double = if case .running(let fraction) = model.summaryDownload { fraction } else { pull.progress.done }
            let downloading = state == .downloading
            VStack(alignment: .leading, spacing: 0) {
                // As the speech model's download line, so both downloads read the same.
                HStack(spacing: 8) {
                    // A model's tag tells its variants apart: cut the middle, never the end.
                    Typeset(downloading ? "Downloading \(name)" : name, .body, Instrument.ink2).lineLimit(1).truncationMode(.middle).help(name)
                    Spacer(minLength: 8)
                    Typeset(Onboarding.downloaded(fraction, of: pull.progress.total, secondsLeft: downloading ? pull.secondsLeft : nil),
                            .bodyDigits, Instrument.ink2)
                        .fixedSize()
                }
                ProgressRuler(downloading ? "Downloading \(name)" : name, value: fraction, running: downloading)
                    .frame(width: 340, height: 12)
                    .padding(.top, 8)
                if !downloading, let failure = pull.failure {
                    // The problem and its fix as one sentence each, in ink: a stop is not live, so not coral.
                    Typeset(failure.errorDescription ?? "", .body, Instrument.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                        .transition(.note(reduceMotion))
                }
            }
            .frame(width: 340, alignment: .leading)
        } else {
            Button { NSWorkspace.shared.open(SummariesStep.moreModels) } label: {
                Typeset("Browse models on ollama.com", .sheetNote, Instrument.blue)
            }
            .buttonStyle(.printedLink)
            .padding(.top, 12)
        }
    }
}

/// The summary model's pull through the local Ollama (decision 23), the one way a pull starts: it keeps going after the step and
/// after onboarding; another model chosen stops it, and the new one starts on its own Download press.
@Observable
final class SummaryPull {
    static let shared = SummaryPull()
    /// The model pulled last, how far it is, how long it has left once its pace is known, and why it stopped.
    var name: String?
    var progress = OllamaPull.Progress(expected: 0)
    var secondsLeft: Double?
    var failure: Failure?
    /// The name typed under "Another local model".
    var typed = ""
    /// The bytes Ollama has of each model pulled since the app opened. A pull that starts again keeps them, as Ollama does.
    @ObservationIgnored private(set) var fetched: [String: Int64] = [:]
    /// The setting (`ollamaModel`) as the pull started.
    @ObservationIgnored private var before = ""
    @ObservationIgnored private var pace = OllamaPull.Pace()
    @ObservationIgnored private var task: Task<Void, Never>?

    /// The setting once the pull is in.
    var setting: String { SummaryModel.setting(to: name ?? "", from: before, now: UserDefaults.standard.string(forKey: "ollamaModel") ?? "") }

    /// Forgets what Ollama had, unless a pull runs; false when there was nothing.
    func forget(in model: AppModel) -> Bool {
        if case .running = model.summaryDownload { return false }
        defer { fetched = [:] }
        return !fetched.isEmpty
    }

    func start(_ name: String, in model: AppModel) {
        task?.cancel()
        (self.name, progress, pace, secondsLeft, failure) = (name, OllamaPull.Progress(expected: SummaryModel.named(name)?.bytes ?? 0), OllamaPull.Pace(), nil, nil)
        before = UserDefaults.standard.string(forKey: "ollamaModel") ?? ""
        (model.summaryDownload, model.summaries) = (.running(0), .downloading)
        task = Task {
            do {
                try await Engine.pull(name) { line in Task { @MainActor in self.heard(line, in: model) } }
                guard !Task.isCancelled else { return }
                // Only now: a mistyped name, or a pull that failed, never becomes the model summaries use.
                UserDefaults.standard.set(setting, forKey: "ollamaModel")
                model.summaryDownload = .done
            } catch {
                guard !Task.isCancelled else { return }
                let failure = error as? Failure ?? Failure.pullStopped
                (self.failure, model.summaryDownload) = (failure, .failed)
                let why = failure.failureReason == OllamaPull.stopped.problem ? failure.recoverySuggestion : failure.errorDescription
                AccessibilityNotification.Announcement(Onboarding.downloadStopped(.summary, why ?? "")).post()
            }
            await model.checkSummaries()
        }
    }

    /// A model chosen on the step: one other than the pull's stops it, and the step asks Ollama what it now needs.
    func choose(_ chosen: String, in model: AppModel) {
        if chosen != name, model.summaryDownload != nil {
            task?.cancel()
            task = nil
            model.summaryDownload = nil
        }
        model.summaryModelChoice = chosen
        Task { await model.checkSummaries() }
    }

    private func heard(_ line: OllamaPull.Line, in model: AppModel) {
        guard case .running = model.summaryDownload else { return }
        progress.add(line)
        if let name { fetched[name] = max(fetched[name] ?? 0, progress.bytes) }
        model.summaryDownload = .running(progress.done)
        secondsLeft = pace.secondsLeft(progress.done)
    }
}

/// The models to choose from: a choice of one whose options are rows (title and line) in a cut-in well; the chosen one stands up.
private struct ModelList: View {
    struct Row {
        let name: String
        let line: String
        var model: SummaryModel?
        var ready = false
        /// It does not fit this Mac: drawn faint, not choosable.
        var off = false
    }

    let rows: [Row]
    /// Nil: "Another local model".
    let chosen: String?
    @Binding var typed: String
    /// A row's model, or nil for "Another local model".
    let choose: (String?) -> Void
    let openAbout: (String) -> Void
    @Binding var aboutOpen: String?

    var body: some View {
        VStack(spacing: 4) {
            ForEach(rows, id: \.name) { row in
                RowView(chosen: chosen == row.name, off: row.off, choose: { choose(row.name) }) {
                    Words(title: row.name, line: row.line)
                } below: { EmptyView() } trailing: {
                    if row.ready { ReadyLamp() }
                    if row.model != nil {
                        // Option C of `V5-info-options`, as step 2's: the Instrument's key at 24, its letter at 600 12 pt in `ink2`.
                        Button { openAbout(row.name) } label: { Typeset("i", TypeStyle.Onboarding.infoLetter, Instrument.ink2) }
                            .buttonStyle(.key(.mini, square: true))
                            // Its wall hangs under the row's middle, as the board's shadow does.
                            .padding(.bottom, -KeySize.mini.travel)
                            .opens(Binding { aboutOpen == row.name } set: { aboutOpen = $0 ? row.name : nil })
                            .accessibilityLabel("About \(row.name)")
                    }
                }
            }
            RowView(chosen: chosen == nil, off: false, choose: { choose(nil) }) {
                Words(title: "Another local model", line: chosen == nil ? nil : "Type its name, such as llama3.2.")
            } below: {
                if chosen == nil { Field("Name of the model", text: $typed, prompt: "llama3.2") }
            } trailing: { EmptyView() }
        }
        .padding(5)
        .frame(width: 340)
        .background { CutIn() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Model")
    }

    private struct Words: View {
        let title: String
        let line: String?

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Typeset(title, .label, Instrument.ink)
                if let line { Typeset(line, .body, Instrument.ink2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// One option. Chosen, it is a key's cap on a wall of 3, radius 12; the others lie flat in the well.
    private struct RowView<Content: View, Below: View, Trailing: View>: View {
        let chosen: Bool
        let off: Bool
        let choose: () -> Void
        @ViewBuilder let content: Content
        /// Under the row's words, not in its button: a field in a button's label is out of the keyboard's and VoiceOver's reach.
        @ViewBuilder let below: Below
        @ViewBuilder let trailing: Trailing
        private static var size: KeySize { KeySize(cap: 54, travel: 3, corner: 12, inset: 0, gap: 0, type: .label) }

        /// A row pressed shows nothing of its own: the cap shows what is chosen, and a row that does not fit is faint by its opacity.
        private struct RowPress: ButtonStyle {
            func makeBody(configuration: Configuration) -> some View { configuration.label }
        }

        var body: some View {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Button(action: choose) { content.contentShape(Rectangle()).opacity(off ? 0.45 : 1) }
                        .buttonStyle(RowPress())
                        .disabled(off)
                        .accessibilityAddTraits(chosen ? [.isSelected] : [])
                        .accessibilityHint(off ? "" : "Chooses this model")
                    below
                }
                trailing
            }
            .padding(EdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 10))
            .frame(minHeight: 54)
            .background {
                if chosen {
                    KeyCap(size: Self.size)
                        .padding(.bottom, Self.size.travel)
                        .background { KeyWall(size: Self.size) }
                        .padding(.bottom, -Self.size.travel)
                }
            }
        }
    }
}

/// What the "About <model>" popover says: the model's name, what it is, its download and the memory it uses.
private struct AboutSummaryModel: View {
    let model: SummaryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Typeset(model.name, .label, Instrument.ink).accessibilityAddTraits(.isHeader)
            Typeset(Self.words(model), .body, Instrument.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    static func words(_ model: SummaryModel) -> String {
        let size = String(format: "%.1f GB", Double(model.bytes) / 1_000_000_000)
        let what = model == SummaryModel.catalog.first ? "Google’s Gemma 4, the size that writes the best summaries." : "Google’s Gemma 4, a smaller size for less memory."
        return "\(what) Download: \(size). Needs \(model.memory >> 30) GB of memory."
    }
}

/// The local AI app is missing or stopped: what to do, cut in where the list would be.
private struct Note: View {
    let title: String
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Typeset(title, .label, Instrument.ink)
            Typeset(line, .body, Instrument.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .frame(width: 340, alignment: .leading)
        .background { CutIn() }
        .accessibilityElement(children: .combine)
    }
}

/// The model is in Ollama: a green lamp, 8 pt, as a done step's dot.
private struct ReadyLamp: View {
    var body: some View {
        Circle()
            .fill(Instrument.ready.shadow(.inner(color: Instrument.dotShade, radius: 0.5, y: 1)))
            .frame(width: 8, height: 8)
            .accessibilityElement()
            .accessibilityLabel("On this Mac")
            .accessibilityAddTraits(.isImage)
    }
}
