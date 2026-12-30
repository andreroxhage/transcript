import CoreGraphics
import Foundation

/// The first launch's steps (S44): shown once to a new user, and again at the model step while no speech model is on disk.
public enum Onboarding {
    public static let key = "onboarded"

    /// A store with settings but no `onboarded` belongs to someone who used the app before onboarding: they never see it (S44-D5).
    /// `domain`: the store's own (for `.standard`, the bundle id). Call it before anything else writes the store.
    public static func markReturning(_ defaults: UserDefaults, domain: String) {
        guard defaults.object(forKey: key) == nil else { return }
        // An empty store is a new user: false keeps them new on the next launch, after the app has written the store.
        defaults.set(defaults.persistentDomain(forName: domain)?.isEmpty == false, forKey: key)
    }

    /// Done, skipped to the end, or closed: the rest is done later from Settings (S44-D6).
    public static func finish(_ defaults: UserDefaults) { defaults.set(true, forKey: key) }

    public static func shows(_ defaults: UserDefaults) -> Bool { !defaults.bool(forKey: key) }

    /// Whether Escape, and at a launch the close light, may end onboarding: nothing transcribes without a speech model (owner,
    /// 2026-12-15), but a Mac that fits none keeps its library.
    public static func mayClose(modelOnDisk: Bool, downloading: Bool, anyModelFits: Bool) -> Bool {
        modelOnDisk || downloading || !anyModelFits
    }
}

// MARK: Onboarding V5, in its own window (ADR 0004)

extension Onboarding {
    /// A step of onboarding V5, in order. Languages and the speech model share the number 2.
    public enum Step: Sendable, Hashable, CaseIterable {
        case welcome, languages, model, recording, projects, summaries, agents, ready
    }

    /// Where a launch starts: the welcome for a new user; the model step alone for anyone with no speech model.
    public static func start(_ defaults: UserDefaults, hasModel: Bool) -> Step? {
        shows(defaults) ? .welcome : hasModel ? nil : .model
    }

    /// Summaries' step shows only when summaries do not work yet (decision 5). `modelOnly`: Get Model…, or a launch with no model.
    public static func steps(summariesReady: Bool, modelOnly: Bool = false) -> [Step] {
        modelOnly ? [.model] : Step.allCases.filter { $0 != .summaries || !summariesReady }
    }

    /// The run's steps once Ollama's answer changes (decision 5): before the user reaches summaries, the step goes when summaries are
    /// ready and comes back when they are not. From the summaries step on, nothing changes under the user.
    public static func steps(_ steps: [Step], on step: Step, summariesReady: Bool) -> [Step] {
        guard steps != [.model], Step.allCases.prefix(while: { $0 != .summaries }).contains(step) else { return steps }
        return Self.steps(summariesReady: summariesReady)
    }

    /// "Step N of M": the welcome is 1, languages and the speech model are both 2. Nil for the model step alone.
    public static func dots(_ step: Step, in steps: [Step]) -> (number: Int, of: Int)? {
        let shared = steps.contains(.languages)
        let counted = steps.filter { $0 != .model || !shared }
        guard counted.count > 1, let index = counted.firstIndex(of: step == .model && shared ? .languages : step) else { return nil }
        return (index + 1, counted.count)
    }

    public static func next(after step: Step, in steps: [Step]) -> Step? {
        steps.firstIndex(of: step).flatMap { $0 + 1 < steps.count ? steps[$0 + 1] : nil }
    }

    /// A download's progress in words (owner, 2026-12-19): "about 4 min left"; before its pace is known, "0.4 of 3.1 GB", in decimal GB
    /// as Finder shows them.
    public static func downloaded(_ done: Double, of bytes: Int64, secondsLeft: Double?) -> String {
        if let secondsLeft { return "about \(max(1, Int((secondsLeft / 60).rounded()))) min left" }
        let gb = { (bytes: Double) in String(format: "%.1f", bytes / 1_000_000_000) }
        return "\(gb(done * Double(bytes))) of \(gb(Double(bytes))) GB"
    }

    /// Whether Ollama's `/api/tags` answer lists `model`; a name without a tag is Ollama's `:latest`.
    public static func ollamaHas(_ model: String, tags: Data) -> Bool {
        struct Tags: Decodable { struct Model: Decodable { let name: String }; let models: [Model] }
        let full = { (name: String) in name.contains(":") ? name : name + ":latest" }
        return (try? JSONDecoder().decode(Tags.self, from: tags))?.models.contains { full($0.name) == full(model) } ?? false
    }
}

extension Onboarding {
    /// A key of the bar, from the left; the ink key is last. Each says its own words.
    public enum Key: Sendable, Equatable {
        case `continue`, notNow, allow, tryAgain, getOllama, openOllama, addProject, getStarted
        /// The speech model's download: "Download 3.1 GB".
        case downloadModel(bytes: Int64)
        /// The summary model's pull through Ollama: "Download gemma4:12b".
        case downloadSummaryModel(String)

        public var title: String {
            switch self {
            case .continue: "Continue"
            case .notNow: "Not Now"
            case .allow: "Allow"
            case .tryAgain: "Try Again"
            case .getOllama: "Get Ollama"
            case .openOllama: "Open Ollama"
            case .addProject: "Add Project"
            case .getStarted: "Get Started"
            case .downloadModel(let bytes): "Download \(Size.disk(bytes))"
            case .downloadSummaryModel(let name): "Download \(name)"
            }
        }

        /// Where a key leaves the user after its own act: on the next step, out of onboarding, or on the same step, which then shows
        /// what changed (macOS's answer, a download, a new project).
        public enum Lead: Sendable { case next, end, stays }

        public var lead: Lead {
            switch self {
            // Download starts the download and goes on (decision 2); the model step alone then ends.
            case .continue, .notNow, .downloadModel: .next
            case .getStarted: .end
            case .allow, .tryAgain, .getOllama, .openOllama, .addProject, .downloadSummaryModel: .stays
            }
        }
    }
}

extension Onboarding {
    /// A key in the bar, drawn off (cap down, no wall) when it cannot act yet.
    public struct BarKey: Sendable, Equatable {
        public var key: Key
        public var enabled: Bool
        public init(_ key: Key, enabled: Bool = true) { (self.key, self.enabled) = (key, enabled) }

        /// Of this key on this step only, so keyboard focus never lands on the next step's key in the same place.
        public func id(on step: Step) -> String { "\(step) \(key)" }
    }

    /// The app's state that changes a step's keys, gathered so the choice of keys can be tested without the app.
    public struct State: Sendable {
        public var languages: SpokenLanguages
        public var modelOnDisk: Bool
        /// The chosen speech model downloads, or its download stopped: it is on its way either way.
        public var modelDownloading: Bool
        /// Nil: not in the catalog, so nothing to download.
        public var chosenModel: WhisperModel?
        /// Free disk and memory allow the chosen model (decision 25).
        public var chosenModelFits: Bool
        public var recording: RecordingStepState
        public var summaries: SummariesState
        /// The summary model the step would pull.
        public var summaryModel: String
        public var summaryModelFits: Bool

        public init(languages: SpokenLanguages, modelOnDisk: Bool, modelDownloading: Bool, chosenModel: WhisperModel?,
                    chosenModelFits: Bool, recording: RecordingStepState, summaries: SummariesState, summaryModel: String,
                    summaryModelFits: Bool) {
            (self.languages, self.modelOnDisk, self.modelDownloading, self.chosenModel, self.chosenModelFits) =
                (languages, modelOnDisk, modelDownloading, chosenModel, chosenModelFits)
            (self.recording, self.summaries, self.summaryModel, self.summaryModelFits) = (recording, summaries, summaryModel, summaryModelFits)
        }
    }

    /// The bar's keys from the left; the ink key is last. Every step a user can reach has a key that goes on, but the model step
    /// while no model can be had: nothing transcribes without one (owner, 2026-12-15).
    public static func keys(_ step: Step, _ state: State) -> [BarKey] {
        switch step {
        case .welcome, .agents: [BarKey(.continue)]
        case .languages: [BarKey(.continue, enabled: state.languages.continues)]
        case .model:
            state.modelOnDisk || state.modelDownloading ? [BarKey(.continue)]
                : state.chosenModel.map { [BarKey(.downloadModel(bytes: $0.bytes), enabled: state.chosenModelFits)] } ?? []
        case .recording: state.recording.keys.map { BarKey($0) }
        case .projects: [BarKey(.addProject), BarKey(.continue)]
        case .summaries:
            switch state.summaries {
            case .noOllama: [BarKey(.notNow), BarKey(.getOllama)]
            case .notRunning: [BarKey(.notNow), BarKey(.openOllama)]
            case .noModel, .lowMemory: [BarKey(.notNow), BarKey(.downloadSummaryModel(state.summaryModel), enabled: state.summaryModelFits)]
            case .failed: [BarKey(.notNow), BarKey(.tryAgain)]
            case .downloading: [BarKey(.continue)]
            // Not Now turns summaries off.
            case .ready: [BarKey(.notNow), BarKey(.continue)]
            }
        case .ready: [BarKey(.getStarted)]
        }
    }
}

/// What macOS answered for the microphone or for call audio (glossary "Grant").
public enum Grant: Sendable, Equatable {
    case notAsked, allowed, notAllowed, blocked

    public init(_ access: RecordGate.Access) {
        self = switch access {
        case .notAsked: .notAsked
        case .allowed: .allowed
        case .denied: .notAllowed
        case .restricted: .blocked
        }
    }

    /// Call audio's answer; nil is not asked, or unknown. Nobody but the owner turns it off, so it is never blocked.
    public init(callAudio: Bool?) { self = callAudio.map { $0 ? .allowed : .notAllowed } ?? .notAsked }
}

/// Step 2's speech model list (`V5-model*`): the recommendation from the spoken languages and this Mac's memory, each row's
/// line, and the chosen row, which follows the recommendation until the owner picks one by hand.
public struct SpeechModelChoice: Sendable, Equatable {
    public struct Row: Sendable, Equatable {
        public var model: WhisperModel
        public var line: String
        /// Disk and memory allow it. A row that does not fit can still be chosen; Download is then off.
        public var fits: Bool
    }

    public let recommended: WhisperModel
    public let chosen: WhisperModel
    /// In the catalog's order, as every board draws them, whichever is recommended.
    public let rows: [Row]
    /// In the link's place: the chosen model is ready, the disk's fix, or that it runs slowly.
    public let note: String?

    public var chosenFits: Bool { rows.first { $0.model == chosen }?.fits ?? false }

    /// `installed`: model names on this Mac. `chosenByHand`: the row the owner picked, if any.
    public init(languages: SpokenLanguages, mac: ThisMac, installed: Set<String>, chosenByHand: String?) {
        let catalog = WhisperModel.catalog
        let usual = WhisperModel.named(languages.recommendedModel)!
        let memoryFits = { (model: WhisperModel) in mac.memory >= 2 * model.memory }
        let fits = { (model: WhisperModel) in
            if case .doesNotFit = model.fit(on: mac, installed: installed.contains(model.name)) { false } else { true }
        }
        // Disk can be freed, memory cannot: only memory moves the recommendation.
        let recommended = memoryFits(usual) ? usual : catalog.first(where: memoryFits) ?? usual
        let chosen = chosenByHand.flatMap(WhisperModel.named) ?? recommended
        var saidMemory = false
        rows = catalog.map { model in
            let isInstalled = installed.contains(model.name)
            let lead = model == recommended ? (model == usual ? "Recommended. " : "Recommended for this Mac. ") : ""
            let line: String
            if !memoryFits(model) {
                line = [Self.purpose(model).short, "Needs \(Size.memory(2 * model.memory)) of memory.",
                        saidMemory ? nil : "This Mac has \(Size.memory(mac.memory))."].compactMap { $0 }.joined(separator: " ")
                saidMemory = true
            } else if !fits(model) {
                line = lead + "Needs \(Size.disk(mac.room(for: model.name, bytes: model.bytes))) free. This Mac has \(Size.disk(mac.freeDisk))."
            } else {
                let size = isInstalled ? "On this Mac." : "\(Size.disk(model.bytes))."
                line = lead + (model == recommended && model != usual ? "" : Self.purpose(model).long + " ") + size
            }
            return Row(model: model, line: line, fits: fits(model))
        }
        (self.recommended, self.chosen) = (recommended, chosen)
        if installed.contains(chosen.name) {
            note = "\(chosen.shortTitle) is ready"
        } else if !fits(chosen), memoryFits(chosen) {
            let short = Size.disk(mac.room(for: chosen.name, bytes: chosen.bytes) - mac.freeDisk)
            let other = catalog.first { $0 != chosen && fits($0) }
            note = "Free up \(short) on the disk" + (other.map { ", or choose \(Self.purpose($0).name)." } ?? ".")
        } else if fits(chosen), mac.memory < 4 * chosen.memory {
            note = "\(Self.purpose(chosen).name) runs slowly with \(Size.memory(mac.memory)) of memory."
        } else {
            note = nil
        }
    }

    /// The setting once the step is left: the chosen row's model. One of the owner's own (outside the catalog, its file on this Mac) has
    /// no row to be chosen, so it stays; picking a row by hand has saved that row already.
    public func setting(saved: String, installed: Set<String>) -> String {
        WhisperModel.named(saved) == nil && installed.contains(saved) ? saved : chosen.name
    }

    /// The saved model (`whisperModel`) as onboarding opens: one the languages do not recommend was picked by hand, and stays chosen.
    /// Nil: the row follows the languages. So does a model this Mac has too little memory for, which could never download.
    public static func held(saved: String, languages: SpokenLanguages, mac: ThisMac) -> String? {
        byHand(saved, languages: languages, mac: mac)
    }

    /// The row Get Model… opens on, beside the app: the saved model, or the one the open file's language (nil: no file) needs in its
    /// place and this Mac lacks (`TranscriptionSettings.model`). Nil, as in `held`: the row follows the languages.
    public static func needed(saved: String, languages: SpokenLanguages, fileLanguage: String?, mac: ThisMac, installed: Set<String>) -> String? {
        let forFile = fileLanguage.map { TranscriptionSettings.model(saved, language: $0) } ?? saved
        return byHand(installed.contains(forFile) ? saved : forFile, languages: languages, mac: mac)
    }

    /// The model, when it is in the catalog, this Mac has the memory for it, and the languages recommend another.
    private static func byHand(_ name: String, languages: SpokenLanguages, mac: ThisMac) -> String? {
        let following = SpeechModelChoice(languages: languages, mac: mac, installed: [], chosenByHand: nil).recommended
        guard let model = WhisperModel.named(name), mac.memory >= 2 * model.memory, model != following else { return nil }
        return name
    }

    /// The boards' words for each model: its name in a sentence, its purpose, and the purpose kept beside a memory reason.
    private static func purpose(_ model: WhisperModel) -> (name: String, long: String, short: String?) {
        switch model.name {
        case "kb-whisper-large": ("KB-Whisper", "For Swedish.", "For Swedish.")
        case "whisper-large-v3-turbo": ("Turbo", "Fast, for other languages.", nil)
        default: (model.shortTitle, "Most accurate, other languages.", nil)
        }
    }
}

/// Step 3, Recording (`V5-recording`, `V5-3-*`): the two grants and the record guard's facts (decision 15).
public struct RecordingStepState: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case notAsked, asking, bothAllowed, callNotAllowed, microphoneNotAllowed, bothNotAllowed, noMicrophone, lidClosed,
             microphoneBlocked, notNow
    }

    /// The step's two cards: your voice (the microphone) and the call (call audio).
    public enum Source: Sendable { case microphone, callAudio }

    public struct Card: Sendable, Equatable {
        public var title: String
        /// Beside the lamp once macOS has answered: "Allowed", "Not allowed", "Blocked".
        public var status: String?
        /// The lamp is lit (green) only when allowed.
        public var lit: Bool
        public var lines: [String]
        /// The small plain key under the lines, with the record guard's words.
        public var fix: RecordGate.Fix?
    }

    public let kind: Kind
    public let microphone: Grant
    public let callAudio: Grant
    private let noInput: Bool

    /// `asking`: Allow was pressed and macOS's prompts show. `notNow`: Not Now was pressed; the step moves on.
    public init(_ facts: RecordGate.Facts, asking: Bool = false, notNow: Bool = false) {
        let (microphone, callAudio) = (Grant(facts.microphone), Grant(callAudio: facts.callAudio))
        (self.microphone, self.callAudio, noInput) = (microphone, callAudio, facts.inputs == 0)
        kind = asking ? .asking : notNow ? .notNow
            : microphone == .blocked ? .microphoneBlocked
            : facts.inputs == 0 ? .noMicrophone
            // As the record guard: a refused microphone comes first; the lid shows whatever else macOS has answered.
            : microphone != .notAllowed && facts.builtInWithLidClosed ? .lidClosed
            : microphone == .notAsked || callAudio == .notAsked ? .notAsked
            : microphone == .allowed ? (callAudio == .allowed ? .bothAllowed : .callNotAllowed)
            : callAudio == .allowed ? .microphoneNotAllowed : .bothNotAllowed
    }

    /// Not Now and Allow while macOS has something left to ask (a blocked microphone is not asked), else Continue.
    public var keys: [Onboarding.Key] {
        let toAsk = [microphone, callAudio].contains(.notAsked)
        return kind == .asking || kind == .notNow || toAsk ? [.notNow, .allow] : [.continue]
    }

    /// Whether Allow has macOS ask for `source` now: not what it has answered, and nothing more once Not Now was pressed.
    public func asks(_ source: Source) -> Bool { kind != .notNow && (source == .microphone ? microphone : callAudio) == .notAsked }

    /// The lid changes without telling the app: read it again every 2 s while it shows, as the record guard does.
    public var checksAgain: Bool { kind == .lidClosed }

    /// In the bar after Not Now.
    public var note: String? { kind == .notNow ? "macOS asks the first time you press Record." : nil }

    public func card(_ source: Source, app: String) -> Card {
        switch source {
        case .microphone:
            var card = Self.card("Your voice", microphone, ask: "Turn on \(app) under Microphone.",
                                 notAllowed: "Without it, you can only transcribe files.", fix: .allowMicrophone)
            if microphone == .blocked {
                card.lines = ["The person who manages this Mac has turned the microphone off.", "You can still transcribe files."]
            } else if noInput {
                card = Card(title: card.title, status: nil, lit: false,
                            lines: ["No microphone found. Connect one to record your voice.", "You can still transcribe files."], fix: nil)
            } else if kind == .lidClosed {
                card.lines = ["The lid is closed, so the built-in microphone is off.", "Open the lid, or choose another microphone when you record."]
            }
            return card
        case .callAudio:
            return Self.card("The call", callAudio, ask: "Turn on \(app) under System Audio Recording.",
                             notAllowed: "Without it, only your side is recorded.", fix: .allowCallAudio)
        }
    }

    private static func card(_ title: String, _ grant: Grant, ask: String, notAllowed: String, fix: RecordGate.Fix) -> Card {
        switch grant {
        case .notAsked: Card(title: title, status: nil, lit: false, lines: [ask], fix: nil)
        case .allowed: Card(title: title, status: "Allowed", lit: true, lines: [], fix: nil)
        case .notAllowed: Card(title: title, status: "Not allowed", lit: false, lines: [notAllowed], fix: fix)
        case .blocked: Card(title: title, status: "Blocked", lit: false, lines: [], fix: nil)
        }
    }
}

/// Step 4's picture: where each project's folder stands in the well (496 × 424), in points from its top left.
public struct ProjectsLayout: Sendable, Equatable {
    /// Each folder's box: its tab's top to its bottom.
    public var folders: [CGRect]
    /// The front face's height, from the folder's bottom.
    public var front: CGFloat
    /// From six projects: the smaller folder (name 12/16, padding 12) and cards.
    public var small: Bool
    /// More than two rows: the well scrolls.
    public var scrolls: Bool

    /// The step's list of projects: rows of 61 (60 and the line between) and the closing line. Past 280 it scrolls (`V5-4-many`),
    /// 220 high when a problem shows under it: both cut a row at the foot, so the list shows that it scrolls.
    public static func listScrolls(_ count: Int, problem: Bool = false) -> Bool { CGFloat(count) * 61 + 1 > listHeight(problem: problem) }
    public static func listHeight(problem: Bool) -> CGFloat { problem ? 220 : 280 }

    /// 1: one wide folder in the middle; 2 to 5: a row across the well; 6 and more: a grid of four a row.
    public static func `for`(count: Int) -> ProjectsLayout {
        let inside: CGFloat = 448, left: CGFloat = 24
        switch count {
        case ...1:
            return ProjectsLayout(folders: count < 1 ? [] : [CGRect(x: 124, y: 226, width: 248, height: 166)], front: 132,
                                  small: false, scrolls: false)
        case 2...5:
            let gap: CGFloat = count == 2 ? 32 : count == 3 ? 20 : 16
            let width = (inside - gap * CGFloat(count - 1)) / CGFloat(count)
            return ProjectsLayout(folders: (0..<count).map { CGRect(x: left + CGFloat($0) * (width + gap), y: 238, width: width, height: 154) },
                                  front: 120, small: false, scrolls: false)
        default:
            let pitch: CGFloat = 112 + 24
            return ProjectsLayout(folders: (0..<count).map { CGRect(x: left + CGFloat($0 % 4) * 116, y: 150 + CGFloat($0 / 4) * pitch,
                                                                    width: 100, height: 112) },
                                  front: 84, small: true, scrolls: count > 8)
        }
    }
}

/// Step 7, Ready (`V5-first*`, decision 28): the rig's lamps, the speech model's state in the display's glass, and one note.
public struct ReadyState: Sendable, Equatable {
    /// The speech model: on disk, downloading, stopped (the download failed), or none (none on disk and none downloads).
    public enum Model: Sendable, Equatable {
        case ready, downloading, stopped, noModel

        public init(onDisk: Bool, downloading: Bool, failed: Bool) {
            self = onDisk ? .ready : failed ? .stopped : downloading ? .downloading : .noModel
        }
    }

    /// Summaries: their model is there, still downloads, or neither.
    public enum Summaries: Sendable, Equatable {
        case ready, downloading, off

        /// Of the model summaries will use: `there` (`SummaryModel.isThere`), or `coming` with the download that runs.
        public init(there: Bool, coming: Bool) { self = there ? .ready : coming ? .downloading : .off }
    }

    /// The display's MIC lamp is the microphone, the meter's LEVEL lamp call audio, the Ready lamp in the glass the speech model, the
    /// printer's SUMMARY lamp the summary model.
    public struct Lamps: Sendable, Equatable {
        public var microphone, level, ready, summary: Bool
        public init(microphone: Bool, level: Bool, ready: Bool, summary: Bool) {
            (self.microphone, self.level, self.ready, self.summary) = (microphone, level, ready, summary)
        }
    }

    public let lamps: Lamps
    public let model: Model
    /// What is not set up, in step order (microphone, call audio, summaries), else that the summary model still downloads; never two
    /// notes.
    public let note: String?

    public init(microphone: Grant, callAudio: Grant, model: Model, summaries: Summaries) {
        lamps = Lamps(microphone: microphone == .allowed, level: callAudio == .allowed, ready: model == .ready, summary: summaries == .ready)
        self.model = model
        // A blocked microphone is turned on only by whoever manages the Mac: no setting is promised for it (V5-3-microphone-blocked).
        let blocked = microphone == .blocked
        let missing = [microphone == .allowed || blocked ? nil : "microphone", callAudio == .allowed ? nil : "call audio",
                       summaries == .off ? "summaries" : nil].compactMap { $0 }
        let rest: String? = switch missing {
        case []: summaries == .downloading && !blocked ? "The summary model is still downloading. Summaries work when it is here." : nil
        case ["microphone"]: "No microphone access. You can allow it later in System Settings."
        case ["call audio"]: "No call audio access. You can allow it later in System Settings."
        case ["summaries"]: "Summaries are off. You can set them up later in Settings."
        default: "Not set up yet: \(ReadyWords.list(missing)). You can do it later in Settings."
        }
        note = blocked ? "The person who manages this Mac has turned the microphone off. " + (rest ?? "You can still transcribe files.") : rest
    }

    /// Beside the Ready lamp in the glass.
    public var status: String {
        switch model {
        case .ready: "Ready"
        case .downloading: "Downloading"
        case .stopped: "Stopped"
        case .noModel: "No speech model"
        }
    }
}

/// What summaries need that this Mac lacks (S48 G6): onboarding's summaries step shows only when it is not `.ready`.
public enum SummariesState: Sendable, Equatable {
    case ready, noOllama, noModel
    /// Ollama is on this Mac but its service does not answer.
    case notRunning
    case downloading, failed
    /// The usual model does not fit this Mac's memory: a smaller one is offered.
    case lowMemory(recommended: SummaryModel)

    /// `ollamaAnswers`: its local service answered. `hasModel`: it lists the chosen model, or has just pulled it.
    public init(ollamaInstalled: Bool, ollamaAnswers: Bool, hasModel: Bool, download: SummaryDownload?, on mac: ThisMac) {
        let recommended = SummaryModel.recommended(on: mac)
        self = !ollamaAnswers ? (ollamaInstalled ? .notRunning : .noOllama)
            : hasModel ? .ready
            : download == .failed ? .failed
            : download != nil && download != .done ? .downloading
            : recommended != SummaryModel.catalog[0] ? .lowMemory(recommended: recommended)
            : .noModel
    }
}
