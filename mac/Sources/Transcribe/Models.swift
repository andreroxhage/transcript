import AppKit
import AVFoundation
import SwiftUI
import Synchronization
import TranscribeKit
import UniformTypeIdentifiers

/// A recording, its transcript, or both, in the library folder. They share a file name.
struct LibraryItem: Identifiable, Hashable {
    let id: String
    var audio: URL?
    var markdown: URL?
    var date = Date.distantFuture
    /// The transcript's heading. Empty until transcribed.
    var title = ""
    var summarized = false
    var duration: TimeInterval?
    /// The whole file, `LibrarySearch.folded`, for search.
    var searchText = ""
    /// What was said and the summary, as written: the search's excerpt comes from here.
    var spoken = ""
    /// `spoken`, `LibrarySearch.folded`: kept, so that an excerpt is found in a long meeting within a frame.
    var spokenFolded = ""
    /// The shareable copy that `AppModel.write` writes.
    var anonymized: Bool { id.hasSuffix(AppModel.anonymizedSuffix) }
    /// For an original: the id its anonymized copy gets, made from its saved mapping as `AppModel.prepare` makes it.
    var copyID: String?

    /// The given title, or the time for a recording nobody named yet.
    var displayTitle: String { LibraryGroups.title(id: id, title: title, time: Format.time(date)) }
}

/// How far a library item got, as its row says it (board `S-7-every-kind-of-row`).
enum LibraryStage: Equatable {
    case recording, transcribing(Int?), summarizing, recorded, transcribed, summarized, anonymized
    /// Rows only the board `S-7-every-kind-of-row` still draws: since S46 the app makes neither.
    case waiting, notTranscribed

    var word: String {
        switch self {
        case .recording: "Recording"
        case .waiting: "Waiting"
        case .transcribing(let percent): percent.map { "Transcribing \($0) %" } ?? "Transcribing"
        case .summarizing: "Summarizing"
        case .recorded: "Recorded"
        case .transcribed: "Transcribed"
        case .summarized: "Summarized"
        case .anonymized: "Anonymized"
        case .notTranscribed: "Not transcribed"
        }
    }
}

/// An anonymized copy as the owner checks it, before anything is written (`AppModel.prepare`, then `write`).
struct AnonymizedCopy {
    let people: [Person]
    let saved: Transcript.Saved
    /// The file name without the suffix.
    let base: String
    /// The file it is made from.
    let original: URL
    /// What is checked; `Leftover.first` counts in it.
    let text: String
    let leftovers: [Leftover]

    init(of saved: Transcript.Saved, people: [Person], base: String, original: URL) {
        (self.people, self.base, self.original) = (people, base, original)
        self.saved = Anonymizer.anonymize(saved, people: people)
        text = Anonymizer.text(of: self.saved, fileName: base)
        leftovers = Anonymizer.leftovers(in: text, people: people)
    }
}

/// The library, and the one recording that is open: its transcript, speaker names, and summary.
/// Every change to a transcript is saved at once as Markdown next to its recording.
@Observable
final class AppModel {
    var file: URL?
    /// Where the open transcript is saved.
    private(set) var markdownURL: URL?
    var title = ""
    /// 0 lets the diarizer decide.
    var speakerCount = 0
    /// Busy with a recording's transcription. A summary is not: it saves into its own transcript, whatever is open then (#62).
    var busy = false { didSet { renameIfWaiting() } }
    /// Busy with whisper and the diarizer.
    var transcribing = false
    /// The transcript the local model is summarizing, open or not. One at a time.
    var summarizingURL: URL? { didSet { renameIfWaiting() } }
    /// The transcript whose new title waits for its run or summary to end before it renames the files (S56-G9).
    private var renameWaiting: URL?
    /// Drops a summary of turns that Transcribe Again replaced.
    private var summaryRun = 0
    /// The open transcript is being summarized.
    var summarizing: Bool { summarizingURL != nil && summarizingURL == markdownURL }
    var turns: [Turn] = [] { didSet { followTurn() } }
    /// "Speaker 1" -> "Anna". Empty names keep the label.
    var names: [String: String] = [:]
    /// A name typed and not saved yet: saving per key took 85 ms on a long meeting (S39). Saves on Return, when the field lets go, or before another transcript opens.
    var namesChanged = false
    var summary = ""
    /// The open transcript's anonymization mapping, saved with it, so Anonymize Again keeps the labels.
    var people: [Person] = []
    /// Where the open transcript's copy in the notes folder is, saved with it, so a rename moves the copy.
    private var notesCopy: String?
    var anonymizing = false
    /// The alert: its problem is the title, its fix the message. At launch: why the library could not move (S50-D2).
    var error: Failure? = DataMove.atLaunch.failure
    /// Why Summarize failed, shown in the summary's place instead of an alert. Only for the open transcript.
    var summaryError: Failure?
    /// Shows the transcription settings for an open recording, also when it has a transcript.
    var preparing = false
    /// The open file's last transcription found no turns. Nothing is saved, so reopening it shows File ready.
    var noSpeech = false
    /// What a drag over the window holds, while it hovers (boards `S-3-drop-*`).
    var dropping: Dropping?
    var showingSpeakers = true
    /// Choose Folder… on a project with recordings asks first (S56-G10).
    var folderChange: FolderChange?
    /// A library row being dragged: the projects show, to drop it on one (board `S-12-drag-to-project`).
    var draggingRow: LibraryItem?
    var settingsTab: SettingsTab = .general
    /// The language the current transcript was made with.
    private(set) var language = "auto"

    var library: [LibraryItem] = [] { didSet { searchIndex = nil } }
    /// What a search key needs of the library, made once for it: titles folded, and the items' places grouped by day.
    @ObservationIgnored private var searchIndex: (titles: [String], texts: [String], days: [LibraryGroups.Group<Int>])?
    /// The sidebar's search; on the model so snapshot mode can show a search with no match.
    var search = ""
    /// The search the library list shows: `search` once typing pauses.
    var shownSearch = ""
    /// Edit > Search Transcripts: each press gives the search field focus.
    var searchRequests = 0
    var selection: String?
    static var folder: URL { Microphone.folder }
    static let audioTypes: Set = ["caf", "m4a", "mp3", "wav", "aiff", "aif", "mp4", "mov", "m4v"]

    /// Speaker labels in order of first appearance, except that the "Speaker N" labels take their own places by N: a name keeps its
    /// place (a saved transcript keeps its colors), and moving a turn keeps the numbered speakers' colors (and `S-4-long-meeting`'s).
    var speakers: [String] {
        func number(_ label: String) -> Int? { label.hasPrefix("Speaker ") ? Int(label.dropFirst(8)) : nil }
        var order = turns.reduce(into: [String]()) { if !$0.contains($1.speaker) { $0.append($1.speaker) } }
        let places = order.indices.filter { number(order[$0]) != nil }
        for (place, label) in zip(places, places.map { order[$0] }.sorted { number($0)! < number($1)! }) { order[place] = label }
        return order
    }
    var namedTurns: [Turn] { Transcript.named(turns, names: names) }
    var talkShare: [String: Double] { Transcript.talkShare(turns) }
    var item: LibraryItem? { library.first { $0.id == selection } }
    var isAnonymized: Bool { markdownURL?.deletingPathExtension().lastPathComponent.hasSuffix(Self.anonymizedSuffix) == true }
    static let anonymizedSuffix = " (anonymized)"
    /// The anonymized copy's original, when it is in the library.
    var original: LibraryItem? { isAnonymized ? library.first { $0.copyID == selection } : nil }
    /// The copy's file name without the suffix. The file name is shared too, and a "/" in a label would make it a folder.
    static func anonymizedBase(_ name: String, people: [Person]) -> String {
        Anonymizer.apply(people, to: name).replacingOccurrences(of: "/", with: "-")
    }
    var canAnonymize: Bool { !turns.isEmpty && !busy && !isAnonymized && recordingStarted == nil }
    /// Where the running transcription is; nil when none runs.
    var phase: RunPhase?
    /// The running transcription, so Cancel can stop it. True if it ran to its end, false if cancelled.
    @ObservationIgnored private var run: Task<Bool, Never>?
    /// Counts the runs, so a late progress report of a cancelled one does not land on the next.
    @ObservationIgnored private var runs = 0
    /// The Whisper models in the models folder: read when a file opens and when the app comes to the front, not at every drawing.
    var installedModels = Engine.installedModels()
    /// Memory, chip and free disk for the models' fit; read with `installedModels`. Snapshots set a made-up Mac.
    var thisMac = Engine.thisMac()
    /// The model downloading now, how far (0…1), or why it stopped (S43-D5). One at a time.
    var download: (model: String, done: Double, failure: String?)?
    @ObservationIgnored private var downloading: Task<Void, Never>?
    /// Counts the downloads, so a stopped one that ends late does not land on the next.
    @ObservationIgnored private var downloads = 0
    /// When the running download started and how far it was then, for its time left.
    @ObservationIgnored private var downloadStart: (date: Date, done: Double)?
    /// Seconds until the running download ends, from its pace so far; nil until it has one. Snapshots set it.
    var downloadLeft: Double?
    /// The display's status while a model downloads: "Downloading KB-Whisper Large · 42 %" (S48 G3).
    var downloadWord: String? {
        guard let download, download.failure == nil else { return nil }
        return "Downloading \(WhisperModel.named(download.model)?.shortTitle ?? download.model) · \(Int(download.done * 100)) %"
    }
    /// Try a Sample before the model is in (S48 G4): this recording transcribes on its own when the download ends.
    var waitingSample: URL?

    func displayName(_ speaker: String) -> String {
        let name = names[speaker]?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? speaker : name
    }

    /// The diarizer gets some turns wrong. This moves one turn to another speaker.
    func reassign(at index: Int, to speaker: String) {
        guard turns.indices.contains(index) else { return }
        turns[index].speaker = speaker
        save()
    }

    /// Whisper mishears words and names. This fixes one turn's text; Edit > Undo puts it back.
    func edit(at index: Int, from old: String, to new: String, undoManager: UndoManager?) {
        guard let edited = Transcript.edit(turns, at: index, from: old, to: new) else { return }
        turns = edited
        save()
        let text = turns[index].text
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] in
            $0.edit(at: index, from: text, to: old, undoManager: undoManager)
        }
        undoManager?.setActionName("Edit Text")
    }

    /// Stars a turn that matters, or removes the star; Edit > Undo puts it back.
    func toggleStar(at index: Int, undoManager: UndoManager?) {
        guard turns.indices.contains(index) else { return }
        setStar(!turns[index].starred, at: index, text: turns[index].text, undoManager: undoManager)
    }

    /// Undo goes by position and another transcript may be open by now, so the turn must still say `text`.
    private func setStar(_ starred: Bool, at index: Int, text: String, undoManager: UndoManager?) {
        guard turns.indices.contains(index), turns[index].text == text, turns[index].starred != starred else { return }
        turns[index].starred = starred
        save()
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] in
            $0.setStar(!starred, at: index, text: text, undoManager: undoManager)
        }
        // While undoing, this names the redo, which repeats the original action: the opposite of the current state.
        undoManager?.setActionName(Turn.starAction(starred: starred == (undoManager?.isUndoing == true)))
    }

    /// The starred turns as quotes, with the speakers' current names.
    var highlightsText: String { Transcript.highlights(namedTurns) }
    /// Shows only the starred turns. Off for every transcript that opens.
    var starredOnly = false
    /// The turn whose text has focus, for Transcript > Star Turn.
    var editingTurn: Int?

    /// The turn being played, or the one where playback stopped. Stored, so its readers redraw when the turn changes, not each step of time.
    private(set) var currentTurn: Int?

    private func followTurn() {
        let turn = playing || currentTime > 0 ? turns.indices.last { turns[$0].start <= currentTime } : nil
        if turn != currentTurn { currentTurn = turn }
    }

    var newSpeaker: String { "Speaker \((1...).first { !speakers.contains("Speaker \($0)") }!)" }

    // MARK: Library

    /// The items whose title or file holds the folded needle, by day (`S-7-search`).
    func found(_ needle: String) -> [LibraryGroups.Group<LibraryItem>] {
        // shortcut: the day names are those of when the library last changed, as the list's "Today" (LibraryList.groups).
        let index = searchIndex ?? (library.map { LibrarySearch.folded($0.displayTitle) }, library.map(\.searchText),
                                    LibraryGroups.group(Array(library.indices), date: { self.library[$0].date },
                                                        now: Snapshot.library == nil ? .now : Snapshot.boardDay, calendar: .current, byDay: true))
        searchIndex = index
        let inTitle = LibrarySearch.found(needle, in: index.titles), inFile = LibrarySearch.found(needle, in: index.texts)
        return index.days.compactMap { day in
            let items = day.items.filter { inTitle[$0] || inFile[$0] }.map { library[$0] }
            return items.isEmpty ? nil : LibraryGroups.Group(title: day.title, byDay: true, items: items)
        }
    }

    func refreshLibrary() { library = Snapshot.library.map { $0.groups.flatMap(\.items) + $0.unlisted } ?? Self.scan(Self.folder) }

    /// The library folder as items, newest first, for the sidebar.
    static func scan(_ folder: URL) -> [LibraryItem] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
        var items: [String: LibraryItem] = [:]
        for url in urls {
            let type = url.pathExtension.lowercased()
            guard type == "md" || Self.audioTypes.contains(type) else { continue }
            let id = url.deletingPathExtension().lastPathComponent
            var item = items[id] ?? LibraryItem(id: id)
            if type == "md" {
                item.markdown = url
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                let saved = Transcript.parse(markdown: text)
                item.title = saved.title
                item.summarized = !saved.summary.isEmpty
                item.searchText = LibrarySearch.folded(text)
                item.spoken = (saved.turns.map(\.text) + [saved.summary]).joined(separator: "\n")
                item.spokenFolded = LibrarySearch.folded(item.spoken)
                if !item.anonymized { item.copyID = Self.anonymizedBase(id, people: saved.people) + Self.anonymizedSuffix }
                if item.audio == nil, let path = saved.recording, FileManager.default.fileExists(atPath: path) {
                    item.duration = Self.duration(of: URL(fileURLWithPath: path))
                }
            } else {
                item.audio = url
                item.duration = Self.duration(of: url)
            }
            item.date = min(item.date, (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now)
            items[id] = item
        }
        return items.values.sorted { $0.date > $1.date }
    }

    static func duration(of url: URL) -> TimeInterval? {
        (try? AVAudioFile(forReading: url)).map { Double($0.length) / $0.processingFormat.sampleRate }
    }

    /// The library row's one status word (DESIGN.md "Library row").
    func stage(of item: LibraryItem) -> LibraryStage {
        if let stage = Snapshot.library?.stages[item.id] { return stage }
        if let recordingURL, recordingStarted != nil, item.audio == recordingURL { return .recording }
        // An anonymized copy reads "Anonymized" first, even while it is summarized.
        if item.anonymized { return .anonymized }
        if item.markdown != nil, item.markdown == summarizingURL { return .summarizing }
        if let waitingSample, item.audio == waitingSample { return .waiting }
        if busy, item.id == selection {
            return .transcribing(phase?.fraction.map { Int(($0 * 100).rounded()) })
        }
        // A recording with no transcript is ready to transcribe, also a phone upload that never ran (S46-D3).
        guard item.markdown != nil else { return .recorded }
        return item.summarized ? .summarized : .transcribed
    }

    func select(_ id: String?) {
        guard let item = library.first(where: { $0.id == id }), let url = item.markdown ?? item.audio else {
            // The boards' made-up rows have no files: the choice still moves, and a transcript's row shows a page, as in use (the keyboard's walk).
            if let made = Snapshot.library, let id, let stage = made.stages[id] {
                selection = id
                turns = [.summarized, .transcribed].contains(stage) ? [Turn(speaker: "Speaker 1", start: 0, text: "Hej.")] : []
            }
            return
        }
        open(url)
    }

    /// Opens a recording or a saved transcript. A recording that was transcribed before opens with its transcript.
    func open(_ url: URL) {
        commitNames()
        InPlaceField.endEditing()
        stop()
        endArrival()
        refreshModels()
        turns = []
        names = [:]
        summary = ""
        summaryError = nil
        people = []
        notesCopy = nil
        preparing = false
        noSpeech = false
        starredOnly = false
        editingTurn = nil
        language = UserDefaults.standard.string(forKey: "language") ?? "sv"
        if url.pathExtension.lowercased() == "md" {
            file = nil
            markdownURL = url
        } else {
            file = url
            markdownURL = transcriptURL(for: url)
        }
        // A file URL's name can come decomposed ("o" and a combining mark); the title is the composed one people type.
        title = markdownURL?.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping ?? ""
        if let markdownURL, let text = try? String(contentsOf: markdownURL, encoding: .utf8) {
            let saved = Transcript.parse(markdown: text)
            turns = saved.turns
            summary = saved.summary
            people = saved.people
            notesCopy = saved.notesCopy
            if !saved.title.isEmpty { title = saved.title }
            language = Language.code(english: saved.language)
            if file == nil, let path = saved.recording, FileManager.default.fileExists(atPath: path) {
                file = URL(fileURLWithPath: path)
            }
        }
        makePlayer()
        selection = markdownURL?.deletingPathExtension().lastPathComponent
    }

    func close() {
        commitNames()
        InPlaceField.endEditing()
        stop()
        endArrival()
        file = nil
        markdownURL = nil
        turns = []
        names = [:]
        summary = ""
        summaryError = nil
        people = []
        notesCopy = nil
        preparing = false
        noSpeech = false
        starredOnly = false
        editingTurn = nil
        selection = nil
        makePlayer()
    }

    /// Another page opens: nothing still comes in.
    private func endArrival() {
        arrival?.cancel()
        (arrived, fileComesIn) = (false, false)
    }

    /// The chosen model's file is gone (`S-3-model-missing`). Snapshots show it on that board only, whatever this Mac has.
    func isMissing(_ model: String) -> Bool {
        Snapshot.voice == nil ? !installedModels.contains(model) : Snapshot.modelMissing
    }

    func refreshModels() {
        installedModels = Engine.installedModels()
        if Snapshot.voice == nil { thisMac = Engine.thisMac() }
    }

    /// What keeps a model from transcribing, as the display says it; nil when it can.
    enum ModelNote: Equatable { case downloading(Double), failed(String), doesNotFit(String), missing }

    func note(_ name: String) -> ModelNote? {
        if let download, download.model == name { return download.failure.map(ModelNote.failed) ?? .downloading(download.done) }
        if case .doesNotFit(let reason)? = WhisperModel.named(name)?.fit(on: thisMac, installed: !isMissing(name)) { return .doesNotFit(reason) }
        return isMissing(name) ? .missing : nil
    }

    /// The pickers' items: the models on this Mac, the chosen one even when its file is gone, then the catalog's others, each with its needs.
    func modelOptions(chosen: String) -> [KeyPicker<String>.Option] {
        let names = installedModels + [chosen] + WhisperModel.catalog.map(\.name)
        let unique = names.enumerated().filter { names.firstIndex(of: $0.element) == $0.offset }.map(\.element)
        return unique.map { name in
            .init(Format.model(name), name, detail: WhisperModel.named(name)?.needs(on: thisMac, installed: installedModels.contains(name)))
        }
    }

    /// Starts a picked model's download when it is in the catalog, not on this Mac, and fits; a new pick stops the one running.
    func fetchModel(_ name: String) {
        guard Snapshot.voice == nil, download?.model != name || download?.failure != nil else { return }
        downloading?.cancel()
        download = nil
        guard let entry = WhisperModel.named(name), !installedModels.contains(name) else { return }
        if case .doesNotFit = entry.fit(on: thisMac, installed: false) { return }
        download = (name, 0, nil)
        (downloadStart, downloadLeft) = (nil, nil)
        downloads += 1
        let id = downloads
        let percent = Mutex(-1)
        downloading = Task {
            do {
                try FileManager.default.createDirectory(at: Engine.modelsDir, withIntermediateDirectories: true)
                // The voice-activity model first: under 1 MB, and whisper-cli transcribes without it, but with silences skipped.
                if !FileManager.default.fileExists(atPath: Engine.vadFile.path) {
                    try await ModelDownload.file(from: VoiceModel.silero.url, to: Engine.vadFile) { _ in }
                }
                try await ModelDownload.file(from: entry.url, to: Engine.modelsDir.appending(path: "\(name).bin")) { done in
                    // URLSession reports every few kilobytes; the display shows whole percents.
                    guard percent.withLock({ old in defer { old = Int(done * 100) }; return old != Int(done * 100) }) else { return }
                    Task { @MainActor in if self.downloads == id, self.download?.failure == nil { self.downloaded(done) } }
                }
                guard downloads == id else { return }
                download = nil
                refreshModels()
                await transcribeWaitingSample()
            } catch {
                guard !Task.isCancelled, downloads == id else { return }
                let reason = switch error {
                case ModelDownload.Failure.status(let code): "The server answered \(code)."
                case ModelDownload.Failure.incomplete: "The download ended before the whole file arrived."
                default: error.localizedDescription
                }
                download?.failure = reason
            }
        }
    }

    private func downloaded(_ done: Double) {
        download?.done = done
        guard let start = downloadStart else { downloadStart = (.now, done); return }
        let pace = (done - start.done) / Date.now.timeIntervalSince(start.date)
        downloadLeft = pace > 0 ? (1 - done) / pace : nil
    }

    /// The model has arrived: the sample that waited for it is transcribed, unless something else runs or records now.
    private func transcribeWaitingSample() async {
        guard let url = waitingSample else { return }
        waitingSample = nil
        // Busy with another run: the sample stays as it is, with its Transcribe key, rather than wait for good.
        guard !busy, recordingStarted == nil else { return }
        if file != url { open(url) }
        if turns.isEmpty { await transcribe() }
    }

    /// Try a Sample is making its audio: a second press waits for nothing and adds nothing.
    @ObservationIgnored private var makingSample = false

    /// File › Try a Sample (S47-D6): the made-up meeting, made once with this Mac's voices, joins the library and is transcribed.
    /// Before the model is in, it waits on its page and transcribes when the download ends. A sample transcribed before just opens.
    func trySample() async {
        guard !busy, !makingSample, recordingStarted == nil, !projectGone() else { return }
        makingSample = true
        defer { makingSample = false }
        let language = UserDefaults.standard.string(forKey: "language") ?? "sv"
        let url = Self.folder.appending(path: language == "sv" ? "Exempelmöte.caf" : "Sample meeting.caf")
        if !FileManager.default.fileExists(atPath: url.path) {
            // Made aside and moved in, so the library never lists half a file.
            let made = FileManager.default.temporaryDirectory.appending(path: "\(AppInfo.name)-sample-\(UUID().uuidString).caf")
            do {
                try await Sample.write(language: language, to: made)
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: made, to: url)
            } catch {
                try? FileManager.default.removeItem(at: made)
                self.error = Failure.of(error, problem: "Could not make the sample")
                return
            }
        }
        refreshLibrary()
        open(url)
        guard turns.isEmpty else { return }
        // The model is not in yet (S48 G4): the sample waits on its page, and the download starts if nothing fetches it.
        let chosen = UserDefaults.standard.string(forKey: "whisperModel") ?? ""
        // Never stops another model's download; a model that does not fit this Mac is never fetched, and Transcribe says so.
        if isMissing(chosen), download == nil || download?.failure != nil { fetchModel(chosen) }
        if download?.model == chosen {
            waitingSample = url
            return
        }
        await transcribe()
    }

    /// The display's Cancel: the model stays chosen, with Try Again.
    func cancelDownload() {
        guard let name = download?.model else { return }
        downloading?.cancel()
        downloads += 1
        download = (name, 0, "You cancelled it.")
    }

    /// Next to a recording in the library. A file from elsewhere gets its own name in the library.
    private func transcriptURL(for audio: URL) -> URL {
        let base = audio.deletingPathExtension().lastPathComponent
        if audio.deletingLastPathComponent().standardizedFileURL == Self.folder.standardizedFileURL {
            return Self.folder.appending(path: "\(base).md")
        }
        var number = 1
        while true {
            let url = Self.folder.appending(path: number == 1 ? "\(base).md" : "\(base) \(number).md")
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  Transcript.parse(markdown: text).recording != audio.path else { return url }
            number += 1
        }
    }

    func commitNames() {
        if namesChanged { save() }
    }

    /// Writes the open transcript to the library. Called after every change.
    func save() {
        namesChanged = false
        guard let markdownURL, !turns.isEmpty else { return }
        do {
            try saveFile(markdownURL)
        } catch {
            self.error = Failure("Could not save the transcript",
                                 fix: "\(error.localizedDescription) Check that the disk has free space. Your next change saves it again.")
        }
        refreshLibrary()
        selection = markdownURL.deletingPathExtension().lastPathComponent
    }

    private func saveFile(_ url: URL) throws {
        let date = itemDate
        // Before the library file, so the copy's new path is saved in the same write.
        let before = notesCopy
        let copy = copyToNotes(saved, anonymized: isAnonymized, date: date, duration: duration)
        notesCopy = copy?.name ?? before
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try markdown().write(to: url, atomically: true, encoding: .utf8)
        } catch {
            // The library file still names the old note: put it back there, or the next save makes a second one (#44).
            copy?.undo()
            notesCopy = before
            throw error
        }
        Self.setCreationDate(date, of: url)
    }

    /// A new title from the library's row: the page's title edit, so the notes copy moves with it. Only a transcript has a title.
    /// A rename finished by a click on another row renames its own row and leaves the choice on the row clicked.
    func rename(_ item: LibraryItem, to typed: String) {
        guard item.markdown != nil, let new = Transcript.renamed(typed, from: item.displayTitle) else { return }
        let chosen = selection
        if item.id != chosen { select(item.id) }
        // Not opened (its file is gone, or a made-up row): the title must not land on the transcript that is open.
        if markdownURL == item.markdown {
            title = new
            saveTitle()
        }
        if let chosen, chosen != item.id { select(chosen) }
    }

    /// Moves a recording, its transcript and its notes copy to the Trash. A file from elsewhere stays where it is.
    func moveToTrash(_ item: LibraryItem) {
        // Before the files go: closing after them would save a pending edit back into the library.
        InPlaceField.endEditing()
        if item.id == selection { namesChanged = false }
        var urls = [item.audio, item.markdown].compactMap(\.self)
        if let copy = Self.notesCopyURL(item.markdown.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            .flatMap { Transcript.parse(markdown: $0).notesCopy }), FileManager.default.fileExists(atPath: copy.path) {
            urls.append(copy)
        }
        do {
            for url in urls {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        } catch {
            self.error = Failure("Could not move “\(item.displayTitle)” to the Trash",
                                 fix: "\(error.localizedDescription) Show it in Finder and move it from there.")
        }
        if item.id == selection { close() }
        refreshLibrary()
    }

    /// Writes the note for a transcript to the notes folder, when the owner chose one, and returns it, with its file name to save
    /// with the transcript: a name, not a path, because the anonymized file is shared and a folder path can hold a client's name.
    /// A new title moves the old copy (S3-D4). Nil when nothing was written; a failed write shows the error and the library save goes on.
    private func copyToNotes(_ saved: Transcript.Saved, anonymized: Bool, date: Date, duration: TimeInterval?) -> NotesFolder.Copy? {
        let notes = ProjectStore.shared.notes
        let folder = notes.folder
        guard notes.enabled, !folder.isEmpty, anonymized || !notes.anonymizedOnly else { return nil }
        do {
            return try NotesFolder.write(saved, to: URL(fileURLWithPath: folder), date: date, duration: duration)
        } catch {
            self.error = Failure("Could not copy the transcript to the notes folder",
                                 fix: "\(error.localizedDescription) Check the folder in Settings > Projects.")
            return nil
        }
    }

    /// An atomic write makes a new file, dated today. The item's date comes from its files' creation dates,
    /// so this puts the date back: the item keeps its place in the library and its note keeps its name.
    private static func setCreationDate(_ date: Date, of url: URL) {
        var url = url
        var values = URLResourceValues()
        values.creationDate = date
        try? url.setResourceValues(values)
    }

    /// The saved copy, in the current notes folder. The library file keeps only the note's file name (`parse` accepts
    /// no path), so a rename or the Trash never reaches outside that folder.
    private static func notesCopyURL(_ name: String?) -> URL? {
        let folder = ProjectStore.shared.notes.folder
        guard let name, !folder.isEmpty else { return nil }
        return URL(fileURLWithPath: folder).appending(path: name)
    }

    func showLibrary() {
        // A missing project folder is never made: it may be on a drive that is not connected (S56-G6).
        guard !projectGone() else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.folder)
    }

    func showInFinder(_ item: LibraryItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.markdown, item.audio].compactMap(\.self))
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Recording and transcription

    /// When the microphone recording started, or nil when not recording.
    var recordingStarted: Date?
    /// Set by snapshot mode too, for the library's live recording row.
    var recordingURL: URL?
    private var startingRecording = false
    /// The first computer-audio recording waits in `ComputerAudio.start` (`AudioDeviceStart`) until the owner answers
    /// the macOS permission prompt; the detail says so meanwhile.
    var waitingForPermission = false
    /// The start view shows (ContentView.detail's last case): the Record card, or a file ready to transcribe.
    var showsStart: Bool { recordingStarted == nil && !waitingForPermission && !transcribing && (turns.isEmpty || preparing) }
    var showsTranscript: Bool { !turns.isEmpty && !preparing && !transcribing && recordingStarted == nil }
    /// A recording or transcript is open and nothing is being recorded or transcribed: New Recording leads back to the start page.
    var awayFromStart: Bool { (file != nil || markdownURL != nil) && recordingStarted == nil && !waitingForPermission && !transcribing }
    /// The last Record or Stop came from the keyboard, so the screens just cross-fade.
    private(set) var fromKeyboard = false
    /// Stop was pressed less than a double-click ago. Transcribe appears in its place, so a second click must not press it.
    private(set) var justStopped = false
    /// A run has just given the transcript: its page comes in as it appears (SPEC.md "Transcript arrives"). Set by snapshot mode too.
    var arrived = false
    @ObservationIgnored private var arrival: Task<Void, Never>?
    /// Stop or Cancel has just shown the file: its disc and settings come in (SPEC.md "Motion"); any other open shows them at once.
    var fileComesIn = false
    /// The board's `once`: the second click of a double-click lands on the key that has just appeared under the pointer, and presses nothing.
    static var secondClick: Bool {
        guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type) else { return false }
        return event.clickCount > 1
    }
    /// Whether the running recording includes the computer's audio (named in the recording view).
    var recordingComputerAudio = false
    /// The start card's Test Microphone popover shows, so its microphone is open. Recording turns it off.
    var testingMicrophone = false
    /// The first launch's step that shows (S48); nil once onboarding is done. Snapshot mode and the CLI never start it.
    var onboarding: OnboardingStep? = Snapshot.voice == nil && !CLI.requested && Onboarding.shows(.standard) ? .welcome : nil
    /// What summaries need that this Mac lacks (S48 G6): onboarding's summaries step shows only when it is not `.ready`.
    enum Summaries { case ready, noOllama, noModel }
    var summaries = Summaries.ready
    var onboardingSteps: [OnboardingStep] { Onboarding.steps(summariesReady: summaries == .ready) }

    /// Asks the local Ollama for its models. A server that does not answer, with Ollama on this Mac, is only stopped: the summary says so later.
    func checkSummaries() async {
        let model = UserDefaults.standard.string(forKey: "ollamaModel") ?? ""
        if let tags = await Engine.ollamaTags() {
            summaries = Onboarding.ollamaHas(model, tags: tags) ? .ready : .noModel
        } else {
            summaries = Engine.ollamaApp != nil || Engine.ollamaCLI ? .ready : .noOllama
        }
    }

    /// Download gemma4:12b (S48 G6): pulled through the local Ollama while onboarding goes on. A failure shows when a summary is asked for.
    func pullSummaryModel(_ model: String) {
        // Not checked again: onboarding has moved on, and a summary asked for later says the model is missing.
        Task { try? await Engine.pull(model) }
    }

    /// What macOS answered to onboarding's Allow (S48 G7); nil until it was pressed. Snapshots set it.
    var permissions: (microphone: Bool?, callAudio: Bool?)?

    /// The microphone first, then call audio; each prompt shows once macOS has answered the one before.
    func askPermissions() async {
        let microphone = await AVCaptureDevice.requestAccess(for: .audio)
        await ComputerAudio.ask()
        permissions = (microphone, ComputerAudio.allowed)
    }

    /// The next step, or the end after the last.
    func nextOnboardingStep() {
        guard let step = onboarding else { return }
        if let next = Onboarding.next(after: step, in: onboardingSteps) { onboarding = next } else { endOnboarding() }
    }

    /// Escape, a click outside, Done: the rest is done later from Settings (S44-D6). A step's key shows the next one after this.
    func endOnboarding() {
        onboarding = nil
        if Snapshot.voice == nil { Onboarding.finish(.standard) }
    }

    /// The start page's settings dialog shows; on the model so snapshot mode and the menu can open it.
    var editingSettings = false
    /// Snapshot mode's galleries over the whole window (Snapshot.swift): the parts, and the controls in every state.
    var showingPaper = false
    var showingStates = false

    /// Starts recording from the chosen microphone, or stops and transcribes the whole recording.
    func toggleRecording() async {
        let mic = Microphone.shared
        fromKeyboard = NSApp.currentEvent?.type == .keyDown
        if recordingStarted == nil {
            // Snapshot mode opens no microphone: its input "sample" is no device, and the default one would be the room's.
            // It records nothing and stops into the sample file, so `APP_SNAPSHOT_CLICKS` can press Record and Stop.
            guard Snapshot.voice == nil else {
                Snapshot.presses += 1
                (recordingURL, recordingStarted) = (Snapshot.audio, .now)
                return
            }
            // The first computer-audio start waits for the permission prompt; a second click must not start another recording.
            guard !startingRecording, !projectGone() else { return }
            let computerAudio = UserDefaults.standard.bool(forKey: CallAudio.key)
            guard !computerAudio || !ComputerAudio.refused else {
                self.error = .callAudioRefused
                return
            }
            startingRecording = true
            defer { startingRecording = false }
            do {
                stop()
                testingMicrophone = false
                try await mic.open(deviceID: UserDefaults.standard.string(forKey: "microphone") ?? "")
                // After a second only: a start that already has permission is quicker and must not flash the wait.
                let wait = computerAudio ? Task {
                    // A cancelled sleep throws: the start ended within the second.
                    guard (try? await Task.sleep(for: .seconds(1))) != nil, startingRecording else { return }
                    waitingForPermission = true
                } : nil
                defer { wait?.cancel(); waitingForPermission = false }
                recordingURL = try await mic.record(computerAudio: computerAudio)
                recordingComputerAudio = computerAudio
                recordingStarted = .now
                refreshLibrary()
            } catch {
                mic.close()
                self.error = Failure.of(error, problem: "Could not start recording")
            }
        } else {
            if Snapshot.voice != nil { Snapshot.presses += 1 }
            let problem = await mic.stopRecording()
            mic.close()
            justStopped = true
            Task {
                try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
                justStopped = false
            }
            recordingStarted = nil
            if let problem { error = problem }
            // The file-ready screen follows, so the settings can still change before Transcribe.
            if let recordingURL {
                open(recordingURL)
                fileComesIn = true
            }
        }
    }

    /// Asks for a file, then shows its transcription settings.
    func openPanel() {
        guard !projectGone() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.opens
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    /// What Transcribe File… and a drop open: audio and video.
    static let opens: [UTType] = [.audio, .movie]

    static func opens(_ url: URL) -> Bool {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension)
        return type.map { type in opens.contains { type.conforms(to: $0) } } ?? false
    }

    func transcribe() async {
        guard let file, !busy, !justStopped, !projectGone() else { return }
        commitNames()
        InPlaceField.endEditing()
        // The board's `transcribe`: playback stops and goes back to 0:00, so Cancel lifts the arm.
        stop()
        seek(to: 0)
        let defaults = UserDefaults.standard
        let language = defaults.string(forKey: "language") ?? "sv"
        let model = defaults.string(forKey: "whisperModel") ?? ""
        let heard = noSpeech
        // The summary being written is of the turns this run replaces.
        if summarizingURL == markdownURL { (summaryRun, summarizingURL) = (summaryRun + 1, nil) }
        runs += 1
        let id = runs
        fileComesIn = false
        busy = true
        transcribing = true
        preparing = false
        noSpeech = false
        phase = .starting
        defer { busy = false; transcribing = false; phase = nil; run = nil; refreshLibrary() }
        let run = Task { await transcribe(file, language: language, model: model, defaults: defaults, run: id) }
        self.run = run
        // Cancelled before it saved: the file as it was, ready to transcribe.
        let finished = await run.value
        if !finished { (noSpeech, fileComesIn) = (heard, turns.isEmpty) }
    }

    /// Stops whisper and the diarizer. Nothing is saved.
    func cancelTranscription() {
        run?.cancel()
    }

    private func transcribe(_ file: URL, language: String, model: String, defaults: UserDefaults, run id: Int) async -> Bool {
        do {
            let (found, heard) = try await Engine.transcribe(
                file: file, language: language, model: model, speakers: speakerCount == 0 ? nil : speakerCount,
                vocabulary: Vocabulary.terms(from: defaults.string(forKey: "vocabulary") ?? ""),
                progress: { phase in Task { @MainActor in if self.transcribing, self.runs == id { self.phase = phase } } })
            guard !Task.isCancelled else { return false }
            // Transcribe Again that hears nothing keeps the transcript it would have replaced.
            if found.isEmpty && !turns.isEmpty {
                self.error = Failure("No speech found", fix: "The transcript is unchanged.")
                return true
            }
            // A first transcript arrives; Transcribe Again replaces one in place (SPEC.md "Motion").
            let first = turns.isEmpty
            turns = found
            self.language = heard
            noSpeech = turns.isEmpty
            names = [:]
            summary = ""
            summaryError = nil
            save()
            if first, !turns.isEmpty {
                arrived = true
                arrival = Task {
                    // Until the last of the arrival's moves has ended.
                    guard (try? await Task.sleep(for: .milliseconds(Move.machineIn.delay + Move.machineIn.ms))) != nil else { return }
                    arrived = false
                }
            }
        } catch {
            guard !Task.isCancelled else { return false }
            self.error = Failure.of(error, problem: "Could not transcribe the recording")
        }
        return true
    }

    /// Saves the summary into the transcript it started from, also when another one is open by then (#62).
    func summarize() async {
        guard !turns.isEmpty, !busy, summarizingURL == nil, let url = markdownURL else { return }
        summaryRun += 1
        let id = summaryRun
        summarizingURL = url
        summaryError = nil
        defer { if summaryRun == id { summarizingURL = nil } }
        // Each state of the summary is said once, when it begins (`S-5-*`): the page changes where VoiceOver may not be.
        AccessibilityNotification.Announcement("Summarizing").post()
        do {
            let prompt = Transcript.summaryPrompt(
                transcript: Transcript.plain(namedTurns), language: Language.english(language))
            let written = try await Self.chat(prompt, UserDefaults.standard.string(forKey: "ollamaModel") ?? "")
            guard summaryRun == id else { return }
            if markdownURL == url {
                summary = written
                save()
            } else {
                try saveSummary(written, into: url)
            }
            AccessibilityNotification.Announcement("Summary written").post()
        } catch {
            guard summaryRun == id else { return }
            let failure = Failure.of(error, problem: "Could not write the summary")
            // In the summary's place when it is open; otherwise an alert, or nobody would know.
            if markdownURL == url { summaryError = failure } else { self.error = failure }
            // The alert this replaces was announced; the inline state must be too.
            AccessibilityNotification.Announcement(failure.errorDescription ?? "").post()
        }
    }

    /// The local model. The summary self-test puts its own here, so it runs with no model and answers when told.
    static var chat: (String, String) async throws -> String = { try await Engine.chat(prompt: $0, model: $1) }

    /// A summary for a transcript that is no longer open: into its file as it is now, and its note. A file gone meanwhile stays gone.
    private func saveSummary(_ summary: String, into url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        var saved = Transcript.parse(markdown: try String(contentsOf: url, encoding: .utf8))
        saved.summary = summary
        let item = library.first { $0.markdown == url }
        let date = item?.date ?? .now
        let copy = copyToNotes(saved, anonymized: item?.anonymized ?? false, date: date, duration: item?.duration)
        if let copy { saved.notesCopy = copy.name }
        do {
            try Transcript.markdown(saved).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            copy?.undo()
            throw error
        }
        Self.setCreationDate(date, of: url)
        refreshLibrary()
    }

    func markdown() -> String {
        Transcript.markdown(
            title: title.isEmpty ? "Transcript" : title, language: Language.english(language) ?? "Detected automatically",
            recording: file?.path, notesCopy: notesCopy, turns: namedTurns, summary: summary, people: people)
    }

    /// The open transcript as it is saved, with the speakers' names.
    private var saved: Transcript.Saved { Transcript.parse(markdown: markdown()) }
    private var baseName: String { markdownURL?.deletingPathExtension().lastPathComponent ?? "" }
    /// The open item's date in the library: the earliest creation date of its files.
    private var itemDate: Date { library.first { $0.id == baseName }?.date ?? .now }

    /// What the local model searches for names, and what the review sheet counts in.
    /// The file name too: the anonymized copy's name is made from it.
    var detectionText: String { Anonymizer.text(of: saved, fileName: baseName) }
    var knownPeople: [Person] { Anonymizer.known(in: saved) }

    /// Keeps the `known` people's forms and labels.
    func findPeople(known: [Person]) async throws -> [Person] {
        try await Engine.detectPeople(in: detectionText, known: known,
                                      model: UserDefaults.standard.string(forKey: "ollamaModel") ?? "")
    }

    /// A shareable copy of the open transcript, in memory only: every included person's forms replaced by their label,
    /// and no recording path.
    func prepare(_ people: [Person]) -> AnonymizedCopy? {
        guard let markdownURL, !turns.isEmpty else { return nil }
        return AnonymizedCopy(of: saved, people: people, base: Self.anonymizedBase(baseName, people: people), original: markdownURL)
    }

    /// Saves the mapping with the original, whose text stays as it is, and writes the copy next to it, as it was checked.
    /// Again, it overwrites that copy, never another transcript's. False when the copy is not in the library: `error` says why,
    /// and the mapping is as before unless `error` says that it is saved.
    func write(_ copy: AnonymizedCopy) -> Bool {
        let name = copy.original.deletingPathExtension().lastPathComponent
        guard markdownURL == copy.original, !turns.isEmpty else {
            error = Failure("The transcript is no longer open", fix: "Nothing was saved. Open “\(name)” and anonymize it again.")
            return false
        }
        defer { refreshLibrary() }
        let id = copy.base + Self.anonymizedSuffix
        let url = Self.folder.appending(path: id + ".md")
        // The Mac's disk takes "person a" and "Person A" as one file. Only the copy's own name in the error: the other's has a real one.
        if FileManager.default.fileExists(atPath: url.path),
           library.contains(where: { $0.id != name && $0.copyID?.caseInsensitiveCompare(id) == .orderedSame }) {
            error = Failure("Another transcript already has the copy “\(copy.base)”", fix: "Change the label in that name, then anonymize again.")
            return false
        }
        // The meeting's day, not the day it was anonymized.
        let date = library.first { $0.id == id }?.date ?? itemDate
        // Anonymize Again rewrites the copy and the note it made before, not a second one.
        let oldNote = (try? String(contentsOf: url, encoding: .utf8)).flatMap { Transcript.parse(markdown: $0).notesCopy }
        // An older note's other file name was never checked, and can hold a name.
        func checked(_ note: String?) -> String? {
            note.flatMap { Transcript.isNoteFileName($0, date: date, title: copy.saved.title) ? $0 : nil }
        }
        var shared = copy.saved
        shared.notesCopy = checked(oldNote)
        func writeCopy() throws {
            try Transcript.markdown(shared).write(to: url, atomically: true, encoding: .utf8)
            Self.setCreationDate(date, of: url)
        }
        let before = people
        var mapped = false
        do {
            people = copy.people
            try saveFile(copy.original)
            mapped = true
            try writeCopy()
        } catch {
            people = before
            var fix = "\(error.localizedDescription) Check that the disk has free space."
            if mapped {
                do {
                    try saveFile(copy.original)
                } catch {
                    people = copy.people
                    fix += " The labels are saved in “\(name)”: anonymize it again."
                }
            }
            self.error = Failure("Could not save the anonymized transcript", fix: fix)
            return false
        }
        // The note last: the notes folder never has a copy that the library does not have.
        var noted = shared
        noted.notesCopy = oldNote
        let note = checked(copyToNotes(noted, anonymized: true, date: date, duration: nil)?.name ?? oldNote)
        if let oldNote, note == nil {
            let lost = "The copy no longer names its old note “\(oldNote)”, whose name was not checked. Find that file and move it to the Trash."
            error = Failure(error?.failureReason ?? "The old note was not moved", fix: [error?.recoverySuggestion, lost].compactMap(\.self).joined(separator: " "))
        }
        guard note != shared.notesCopy else { return true }
        shared.notesCopy = note
        do {
            try writeCopy()
        } catch {
            // A new note that the library file does not name would never be found again.
            if oldNote == nil, let new = Self.notesCopyURL(note) { try? FileManager.default.removeItem(at: new) }
            self.error = Failure("Could not copy the transcript to the notes folder",
                                 fix: "\(error.localizedDescription) Check that the disk has free space.")
        }
        return true
    }

    func exportPanel() {
        guard !turns.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = (title.isEmpty ? "Transcript" : title) + ".md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try markdown().write(to: url, atomically: true, encoding: .utf8) } catch {
            self.error = Failure("Could not save the copy", fix: error.localizedDescription)
        }
    }

    // MARK: Playback

    var playing = false { didSet { followTurn() } }
    var currentTime: Double = 0 { didSet { followTurn() } }
    /// A long meeting's page follows the playback until the owner scrolls away; seek, Play and the back key follow again.
    var follow = Follow()
    var duration: Double?
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    private func makePlayer() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        (timeObserver, endObserver) = (nil, nil)
        currentTime = 0
        follow = Follow()
        duration = file.flatMap(Self.duration(of:))
        player = file.map { AVPlayer(url: $0) }
        timeObserver = player?.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentTime = time.seconds
                self.playing = (self.player?.rate ?? 0) > 0
            }
        }
        // At the end it goes back to the start, as on the boards (`S-3-playing-the-file`, `S-4-transcript`): the arm lifts off the disc.
        endObserver = player.map {
            NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: $0.currentItem, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.stop()
                    self?.seek(to: 0)
                }
            }
        }
    }

    /// Plays the recording from a point, so you can hear who a speaker is or check a word.
    func play(from seconds: Double) {
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = seconds
        player?.play()
        playing = true
    }

    func togglePlay() {
        follow = Follow()
        if playing { stop() } else { play(from: currentTime >= (duration ?? .infinity) - 0.1 ? 0 : currentTime) }
    }

    func seek(to seconds: Double) {
        follow = Follow()
        currentTime = seconds
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// The back key: the page goes to the playing turn and follows again.
    func showPlayingTurn() {
        starredOnly = false
        follow = Follow()
    }

    /// The running head's title: the page goes to its top, all turns, and stays there (`lmUp`).
    func showTop() {
        starredOnly = false
        follow = Follow(top: true)
    }

    func stop() {
        player?.pause()
        playing = false
    }
}

/// A drag over the window: one file it opens, several, or a file that is not audio or video.
enum Dropping {
    case file, several, wrongType
}

/// A project's new folder, waiting for the owner's answer: move its recordings, or leave them (board `S-12-folder-change`).
struct FolderChange {
    let project: UUID
    let folder: URL
    let count: Int
    let from: String
    /// The Settings window asks; onboarding's dialog is in the main window.
    let inSettings: Bool
}

// MARK: Projects (S56)

extension AppModel {
    /// Choose Folder… and Locate Folder…: a folder that has recordings asks whether they move along.
    func chooseFolder(for id: UUID, inSettings: Bool) {
        guard let project = ProjectStore.shared.projects.list.first(where: { $0.id == id }) else { return }
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories) = (true, false, true)
        panel.prompt = "Choose"
        panel.message = "Choose the folder for “\(project.name)”."
        if Projects.state(of: project.folder) == .present { panel.directoryURL = URL(filePath: project.folder, directoryHint: .isDirectory) }
        guard panel.runModal() == .OK, let url = panel.url,
              url.standardizedFileURL.path(percentEncoded: false) != URL(filePath: project.folder, directoryHint: .isDirectory).standardizedFileURL.path(percentEncoded: false)
        else { return }
        let count = Projects.state(of: project.folder) == .present ? Self.recordings(in: project.folder).filter { !$0.anonymized }.count : 0
        if count > 0 {
            folderChange = FolderChange(project: id, folder: url, count: count, from: project.folder, inSettings: inSettings)
        } else {
            setFolder(of: id, to: url, move: false)
        }
    }

    /// Add Project: a folder, named after it; the name changes in Settings › Projects.
    func addProject() {
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories) = (true, false, true)
        panel.prompt = "Add Project"
        panel.message = "Choose the folder that this project's recordings go to."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let store = ProjectStore.shared
        let name = url.lastPathComponent
        let names = Set(store.projects.list.map { $0.name.lowercased() })
        let free = ([name] + (2...99).map { "\(name) \($0)" }).first { !names.contains($0.lowercased()) } ?? name
        do {
            try store.change { _ = try $0.add(name: free, folder: url.path) }
        } catch {
            self.error = .projectProblem(error)
        }
    }

    func renameProject(_ id: UUID, to name: String) {
        do { try ProjectStore.shared.change { try $0.rename(id, to: name) } } catch { self.error = .projectProblem(error) }
    }

    /// Takes a project off the list; its files stay. Removing the current one opens the first.
    func removeProject(_ id: UUID) {
        let store = ProjectStore.shared
        let current = id == store.current.id
        if current { guard canSwitchProject else { return }; close() }
        do { try store.change { try $0.remove(id) } } catch { self.error = .projectProblem(error) }
        if current { refreshLibrary() }
    }

    func setNotes(of id: UUID, _ change: (inout Project.Notes) -> Void) {
        guard var notes = ProjectStore.shared.projects.list.first(where: { $0.id == id })?.notes else { return }
        change(&notes)
        ProjectStore.shared.change { $0.setNotes(id, to: notes) }
    }

    /// A recording or a transcription goes on into the folder it started in: the switch waits for it.
    var canSwitchProject: Bool { recordingStarted == nil && !busy && !waitingForPermission }

    func switchProject(to id: UUID) {
        guard canSwitchProject, id != ProjectStore.shared.current.id else { return }
        close()
        ProjectStore.shared.change { $0.select(id) }
        selection = nil
        refreshLibrary()
    }

    /// Record, Transcribe File… and Try a Sample need the project's folder: when it is gone, the alert says so and nothing starts.
    func projectGone() -> Bool {
        let store = ProjectStore.shared
        store.check()
        guard store.unavailable else { return false }
        error = .projectGone(store.current.name)
        return true
    }

    /// A new title names the files too (S56-G9): "2026-12-12 Kickoff". The recording in the library and the anonymized copy
    /// follow; a recording from elsewhere stays where it is.
    func saveTitle() {
        save()
        guard let old = markdownURL, !isAnonymized, old.deletingLastPathComponent().standardizedFileURL == Self.folder.standardizedFileURL,
              recordingURL == nil || recordingURL != file,
              // The boards' made-up library keeps its names from one shot to the next.
              ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil else { return }
        // A summary or a run saves into the file it started with: the files keep their names until it ends.
        guard summarizingURL != old, !busy else { renameWaiting = old; return }
        renameWaiting = nil
        let base = baseName
        let copyID = library.first { $0.id == base }?.copyID
        let taken = Set(library.map(\.id)).subtracting([base, copyID].compactMap(\.self))
        let new = FileNames.base(date: itemDate, title: title, taken: taken)
        guard new != base else { return }
        var moves = [(old, Self.folder.appending(path: new + ".md"))]
        if let file, file.deletingLastPathComponent().standardizedFileURL == Self.folder.standardizedFileURL,
           file.deletingPathExtension().lastPathComponent == base {
            moves.append((file, Self.folder.appending(path: new + "." + file.pathExtension)))
        }
        let newCopy = Self.anonymizedBase(new, people: people) + Self.anonymizedSuffix
        if let copyID, let copy = library.first(where: { $0.id == copyID })?.markdown,
           !taken.contains(where: { $0.caseInsensitiveCompare(newCopy) == .orderedSame }) {
            moves.append((copy, Self.folder.appending(path: newCopy + ".md")))
        }
        do {
            try Self.move(moves)
        } catch {
            self.error = Failure("Could not rename the files of “\(title)”", fix: "\(error.localizedDescription) The title is saved; the files keep their names.")
            return
        }
        if let audio = moves.first(where: { $0.0 == file })?.1 { file = audio }
        markdownURL = moves[0].1
        // The transcript names its recording by path.
        save()
    }

    private func renameIfWaiting() {
        guard let waiting = renameWaiting, !busy, summarizingURL == nil else { return }
        renameWaiting = nil
        if waiting == markdownURL { saveTitle() }
    }

    /// Moves a recording's files to another project's folder, under names that are free there (S56-G5).
    func move(_ item: LibraryItem, to id: UUID) {
        let store = ProjectStore.shared
        guard let target = store.projects.list.first(where: { $0.id == id }), id != store.current.id,
              recordingURL == nil || item.audio != recordingURL, !(busy && item.id == selection),
              item.markdown == nil || item.markdown != summarizingURL else { return }
        guard Projects.state(of: target.folder) != .notAFolder, Projects.state(of: target.folder) == .present
                || target.folder == Engine.support.appending(path: "Recordings").path else {
            error = .projectGone(target.name)
            return
        }
        if item.id == selection { close() }
        let copy = item.copyID.flatMap { id in library.first { $0.id == id } }
        do {
            try Self.moveFiles(of: item, copy: copy, to: URL(filePath: target.folder, directoryHint: .isDirectory),
                               notes: target.notes.folder == store.notes.folder)
        } catch {
            self.error = Failure("Could not move “\(item.displayTitle)” to “\(target.name)”",
                                 fix: "\(error.localizedDescription) Show it in Finder and move it from there.")
        }
        refreshLibrary()
    }

    /// The recordings in a project's folder, for the question before its folder changes (S56-G10).
    static func recordings(in folder: String) -> [LibraryItem] {
        scan(URL(filePath: folder, directoryHint: .isDirectory))
    }

    /// A project's new folder; `move` takes its recordings along (S56-G10). Files already in the new folder stay as they are.
    func setFolder(of id: UUID, to folder: URL, move: Bool) {
        let store = ProjectStore.shared
        guard let project = store.projects.list.first(where: { $0.id == id }) else { return }
        let current = id == store.current.id
        if current { guard canSwitchProject else { return }; close() }
        do {
            try store.change { try $0.setFolder(id, to: folder.path) }
        } catch {
            self.error = .projectProblem(error)
            return
        }
        if move {
            let items = Self.recordings(in: project.folder)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for item in items where !item.anonymized {
                    try Self.moveFiles(of: item, copy: item.copyID.flatMap { id in items.first { $0.id == id } }, to: folder)
                }
                // A copy whose original is gone.
                for item in items where item.anonymized && item.markdown.map({ FileManager.default.fileExists(atPath: $0.path) }) == true {
                    try Self.moveFiles(of: item, copy: nil, to: folder)
                }
            } catch {
                self.error = Failure("Could not move every recording of “\(project.name)”",
                                     fix: "\(error.localizedDescription) The rest are in \(Projects.shown(project.folder)). Move them in Finder.")
            }
        }
        if current { refreshLibrary() }
    }

    /// One recording's audio (when in its folder), transcript and anonymized copy, under a name free in `folder`.
    /// `notes` false: the notes copy stays in the old project's notes folder and the transcript stops naming it (S56-G5),
    /// so the new project's notes folder never renames or trashes a file of the same name there.
    private static func moveFiles(of item: LibraryItem, copy: LibraryItem?, to folder: URL, notes: Bool = true) throws {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let taken = Set(names.map { ($0 as NSString).deletingPathExtension.lowercased() })
        var base = item.id
        var number = 1
        while taken.contains(base.lowercased()) {
            number += 1
            base = "\(item.id) \(number)"
        }
        var moves: [(URL, URL)] = []
        if let audio = item.audio { moves.append((audio, folder.appending(path: base + "." + audio.pathExtension))) }
        if let markdown = item.markdown { moves.append((markdown, folder.appending(path: base + ".md"))) }
        if let copy = copy?.markdown {
            // The copy's name is made from its original's: a new number goes into it too.
            let id = copy.deletingPathExtension().lastPathComponent
            let name = base == item.id ? id : id.replacingOccurrences(of: Self.anonymizedSuffix, with: "") + " \(number)" + Self.anonymizedSuffix
            if !taken.contains(name.lowercased()) { moves.append((copy, folder.appending(path: name + ".md"))) }
        }
        // The transcript names its recording by path. Checked before the move: /var is /private/var only while the file is there.
        let named = item.markdown.flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap { Transcript.parse(markdown: $0).recording }
        let follows = named.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() } == item.audio?.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try move(moves)
        let audio = moves.first { $0.0 == item.audio }?.1
        for (from, markdown) in moves where markdown.pathExtension == "md" {
            guard let text = try? String(contentsOf: markdown, encoding: .utf8) else { continue }
            var saved = Transcript.parse(markdown: text)
            let recording = from == item.markdown && follows ? audio?.path : nil
            guard recording != nil || (!notes && saved.notesCopy != nil) else { continue }
            if let recording { saved.recording = recording }
            if !notes { saved.notesCopy = nil }
            let date = (try? markdown.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
            try Transcript.markdown(saved).write(to: markdown, atomically: true, encoding: .utf8)
            setCreationDate(date, of: markdown)
        }
    }

    /// All or nothing: a failed move puts back the ones before it. A name that differs only in case is renamed in place.
    private static func move(_ moves: [(URL, URL)]) throws {
        var done: [(URL, URL)] = []
        do {
            for (from, to) in moves {
                try moveOne(from, to)
                done.append((from, to))
            }
        } catch {
            for (from, to) in done.reversed() { try? moveOne(to, from) }
            throw error
        }
    }

    /// `moveItem` refuses a name that differs only in case on a disk that ignores case; `rename` would replace another file on one that does not.
    private static func moveOne(_ from: URL, _ to: URL) throws {
        let key: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        if from.path.lowercased() == to.path.lowercased(), from.path != to.path,
           let a = try? from.resourceValues(forKeys: key).fileResourceIdentifier as? NSObject,
           let b = try? to.resourceValues(forKeys: key).fileResourceIdentifier as? NSObject, a.isEqual(b) {
            guard Darwin.rename(from.path, to.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } else {
            try FileManager.default.moveItem(at: from, to: to)
        }
    }
}
