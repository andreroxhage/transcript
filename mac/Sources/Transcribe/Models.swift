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
    /// The transcript's heading, or the title given to a recording before its transcript. Empty until one is given.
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
        leftovers = Anonymizer.wordsToCheck(in: text, people: people)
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
    /// The transcripts whose new titles wait for their run or summary to end before they rename the files (S56-G9).
    private var renameWaiting: Set<URL> = []
    /// The open file was given a title before it had a transcript: its run's transcript gets it, and the files are named by it.
    private var titled = false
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
    /// Suggested fixes (#168) by transcript: looked for after each run with a vocabulary or context, kept until the owner accepts or
    /// rejects them. The found ones are kept in `pendingFixesFile` too, so they are there after a restart.
    var fixes: [URL: Fixes] = [:] { didSet { keepFixes(oldValue) } }
    enum Fixes {
        /// The local model is reading the transcript; the number tells a later run's search from this one.
        case finding(Int)
        case found([SuggestedFix])
        /// The local model is missing or failed: the transcript is as Whisper wrote it.
        case skipped(Failure)
    }
    @ObservationIgnored private var fixRuns = 0
    /// The search under way: it never runs beside Whisper and the diarizer, and stops when another transcript opens (story 36).
    @ObservationIgnored private var fixSearch: Task<Void, Never>?
    /// The language of a run that just saved, whose search starts once the run is over.
    @ObservationIgnored private var fixesDue: String?
    /// Where the fixes not reviewed yet wait across a restart: beside the library's data, never in a transcript (opening one must not
    /// rewrite it). Self-tests keep theirs in their temporary folder; snapshots (each state sets its own fixes) and other headless
    /// runs keep none.
    static var pendingFixesFile: URL? {
        if let test = CLI.selfTestFolder { return test.appending(path: "Suggested Fixes.json") }
        let snapshot = ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil
        return snapshot || CLI.requested ? nil : Engine.support.appending(path: "Suggested Fixes.json")
    }

    /// Writes the found fixes that changed to `pendingFixesFile`. Only the open transcript's: its turns tell it from another at its path.
    private func keepFixes(_ old: [URL: Fixes]) {
        guard let file = Self.pendingFixesFile else { return }
        func found(_ fixes: Fixes?) -> [SuggestedFix] { if case .found(let found)? = fixes { found } else { [] } }
        let changed = Set(old.keys).union(fixes.keys).filter { found(old[$0]) != found(fixes[$0]) }
        guard !changed.isEmpty else { return }
        let before = PendingFixes.read(file)
        var store = before
        for url in changed where url == markdownURL || found(fixes[url]).isEmpty {
            store.set(found(fixes[url]), at: Self.fixesKey(url), turns: turns)
        }
        if store != before { try? store.write(to: file) }
    }

    /// The open transcript's fixes from before a restart, those that still hold; the stale ones are dropped.
    private func readPendingFixes() {
        guard let file = Self.pendingFixesFile, let url = markdownURL, fixes[url] == nil else { return }
        var store = PendingFixes.read(file)
        let key = Self.fixesKey(url), kept = store.fixes(at: key, turns: turns), before = store
        store.set(kept, at: key, turns: turns)
        if store != before { try? store.write(to: file) }
        if !kept.isEmpty { fixes[url] = .found(kept) }
    }

    /// A transcript's place in the store: its folder as the disk has it (/var is /private/var), whether or not the file is there.
    private static func fixesKey(_ url: URL) -> String {
        url.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: url.lastPathComponent).path
    }

    /// A trashed transcript's fixes go with it.
    private static func forgetFixes(at url: URL) {
        guard let file = pendingFixesFile else { return }
        var store = PendingFixes.read(file)
        let before = store
        store.set([], at: fixesKey(url), turns: [])
        if store != before { try? store.write(to: file) }
    }

    /// The open transcript's suggested fixes.
    var currentFixes: Fixes? { markdownURL.flatMap { fixes[$0] } }
    var suggested: [SuggestedFix] { if case .found(let found) = currentFixes { found } else { [] } }
    /// The Suggested Fixes sheet. Each time it opens every fix is checked.
    var reviewingFixes = false { didSet { if reviewingFixes && !oldValue { rejectedFixes = [] } } }
    /// The heard words of the fixes the owner unchecked in the sheet.
    var rejectedFixes: Set<String> = []

    func setFix(_ fix: SuggestedFix, accepted: Bool) {
        if accepted { rejectedFixes.remove(fix.heard) } else { rejectedFixes.insert(fix.heard) }
    }
    /// The alert: its problem is the title, its fix the message. At launch: why the library could not move (S50-D2).
    var error: Failure? = DataMove.atLaunch.failure
    /// Why Summarize failed, shown in the summary's place instead of an alert. Only for the open transcript.
    var summaryError: Failure?
    /// Shows the transcription settings for an open recording, also when it has a transcript. Transcribe Again starts from the
    /// context the transcript was made with.
    var preparing = false { didSet { if preparing && !oldValue { context = savedContext } } }
    /// What the owner says about the recording for its next run (#167): typed before or while recording, on a file ready to transcribe,
    /// or in Transcribe Again. Empty for each new recording; read-only while it runs.
    var context = ""
    /// The context the open transcript was made with, saved with it.
    private var savedContext = ""
    /// The open transcript was made by Anonymize: kept on every save, so agents still tell it from an original.
    private var madeByAnonymize = false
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
    /// The project whose list Settings › Vocabulary shows; nil is the current one, as Edit… and each opening show it.
    var vocabularyProject: UUID?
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
    /// File › Rename asks the list for the chosen row's field.
    var renameRequests = 0

    // MARK: Find in Transcript

    /// Edit > Find in Transcript (Command-F): the find bar is open over the paper.
    var finding = false
    /// Its words. A change goes to the first match.
    var findText = "" {
        didSet {
            // The field writes its text back when it appears.
            guard findText != oldValue else { return }
            findAt = 0
            jumpToMatch()
        }
    }
    /// The current match's place in `matches`.
    private(set) var findAt = 0
    /// Each press of Command-F gives the find field focus.
    var findRequests = 0
    /// Each move to a match: the page goes there.
    private(set) var findJumps = 0
    /// Just moved to a match: it flashes, then stays lit.
    private(set) var findFlash = false

    /// Where the find bar's words stand in the turns shown.
    var matches: [TranscriptFind.Match] {
        guard finding else { return [] }
        return TranscriptFind.matches(of: findText, in: turns.map(\.text)).filter { !starredOnly || turns[$0.turn].starred }
    }

    var currentMatch: TranscriptFind.Match? {
        let matches = matches
        return matches.isEmpty ? nil : matches[min(findAt, matches.count - 1)]
    }

    func startFind() {
        finding = true
        // After the bar is there, so that its field takes the focus.
        DispatchQueue.main.async { self.findRequests += 1 }
        jumpToMatch()
    }

    /// Find Next (Command-G) and Find Previous (Shift-Command-G), around the ends.
    func findStep(_ by: Int) {
        guard finding else { return startFind() }
        findAt = TranscriptFind.step(findAt, by: by, count: matches.count)
        jumpToMatch()
    }

    /// A library search's result opened: the page at the words' first place in the turns, if they stand there.
    func find(_ words: String) {
        guard !words.isEmpty else { return }
        finding = true
        // A new text goes to its first match by itself.
        if findText == words { findAt = 0; jumpToMatch() } else { findText = words }
        if matches.isEmpty { finding = false }
    }

    private func jumpToMatch() {
        guard finding, let match = currentMatch else { return }
        // A long meeting's page stays there, also while it plays.
        follow = Follow(away: Follow.fourth(match.turn))
        findJumps += 1
        // A snapshot shows the match as it stays.
        findFlash = !Snapshot.still
        Task { [findJumps] in
            try? await Task.sleep(for: .milliseconds(350))
            if findJumps == self.findJumps { findFlash = false }
        }
    }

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
    static let anonymizedSuffix = Anonymizer.copySuffix
    /// The anonymized copy's original, when it is in the library.
    var original: LibraryItem? { isAnonymized ? library.first { $0.copyID == selection } : nil }
    /// The copy's file name without the suffix. The file name is shared too, and a "/" in a label would make it a folder.
    static func anonymizedBase(_ name: String, people: [Person]) -> String {
        Anonymizer.apply(people, to: name).replacingOccurrences(of: "/", with: "-")
    }
    // Not while its summary is written: the summary's save changes the text the names were found in.
    var canAnonymize: Bool { !turns.isEmpty && !busy && !isAnonymized && recordingStarted == nil && !summarizing }
    /// Where the running transcription is; nil when none runs.
    var phase: RunPhase?
    /// The running transcription, so Cancel can stop it. True if it ran to its end, false if cancelled.
    @ObservationIgnored private var run: Task<Bool, Never>?
    /// Counts the runs, so a late progress report of a cancelled one does not land on the next.
    @ObservationIgnored private var runs = 0
    /// The Whisper models in the models folder: read when a file opens and when the app comes to the front, not at every drawing.
    var installedModels = Engine.installedModels()
    /// Memory, chip and disk for the models' fit, read with `installedModels`, and the downloads running now. Snapshots set a made-up Mac.
    var thisMac: ThisMac {
        get {
            var mac = macRead
            if let download, download.failure == nil { mac.fetching.insert(download.model) }
            if case .running = summaryDownload, let name = SummaryPull.shared.name { mac.fetching.insert(name) }
            return mac
        }
        set { macRead = newValue }
    }
    private var macRead = Engine.thisMac()
    /// The model downloading now, how far (0…1), or why it stopped (S43-D5). One at a time.
    var download: (model: String, done: Double, failure: String?)?
    @ObservationIgnored private var downloading: Task<Void, Never>?
    /// Counts the downloads, so a stopped one that ends late does not land on the next.
    @ObservationIgnored private var downloads = 0
    /// When the running download started and how far it was then, for its time left.
    @ObservationIgnored private var downloadStart: (date: Date, done: Double)?
    /// Seconds until the running download ends, from its pace so far; nil until it has one. Snapshots set it.
    var downloadLeft: Double?
    /// The display's status while a model downloads: "Downloading KB-Whisper Large (Swedish)… 42 %" (S48 G3).
    var downloadWord: String? {
        guard let download, download.failure == nil else { return nil }
        return StartDisplay.downloading(Format.model(download.model), download.done)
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
        // Only the owner's own edit teaches; an undo or redo takes the offer away.
        let teaches = undoManager?.isUndoing != true && undoManager?.isRedoing != true
        offer = teaches ? Vocabulary.lesson(from: old, to: text, in: turns.map(\.text)).map { EditOffer(index: index, text: text, lesson: $0) } : nil
    }

    /// What the last turn edit offers: Fix N More and Add to Vocabulary, under that turn. Nothing happens without a click.
    var offer: EditOffer?
    struct EditOffer {
        let index: Int
        /// The turn's text after the edit: the offer shows only while the turn still says it (another transcript may be open).
        var text: String
        var lesson: Vocabulary.Lesson
    }
    /// The offer for the open transcript, if its turn still says what was written.
    var currentOffer: EditOffer? {
        offer.flatMap { turns.indices.contains($0.index) && turns[$0.index].text == $0.text ? $0 : nil }
    }
    /// There is an offer and `vocabulary` (the current project's, as the views read it) does not have its new words yet.
    func canAddToVocabulary(_ vocabulary: String) -> Bool {
        guard let offer = currentOffer else { return false }
        return !Vocabulary.terms(from: vocabulary).contains { $0.caseInsensitiveCompare(offer.lesson.written) == .orderedSame }
    }

    /// Writes the offer's new words in every other place that still has the replaced ones; Edit > Undo takes all back in one step.
    func fixMore(undoManager: UndoManager?) {
        guard var offer = currentOffer, offer.lesson.more > 0 else { return }
        let before = turns.map(\.text), texts = before.map { Vocabulary.fix($0, offer.lesson) }
        let title = "Fix \(offer.lesson.more) More"
        offer.text = texts[offer.index]
        offer.lesson = Vocabulary.Lesson(heard: offer.lesson.heard, written: offer.lesson.written, more: 0)
        setTexts(texts, from: before, action: title, offer: offer, undoManager: undoManager)
    }

    /// Undo goes by position and another transcript may be open by now, so every turn must still say `old`. `offer` is the one
    /// after the change: Undo brings back the one before it, Redo this one again (#166).
    private func setTexts(_ texts: [String], from old: [String], action: String, offer: EditOffer?, undoManager: UndoManager?) {
        guard turns.map(\.text) == old, texts.count == old.count else { return }
        let before = self.offer
        for index in turns.indices { turns[index].text = texts[index] }
        self.offer = offer
        save()
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] in
            $0.setTexts(old, from: texts, action: action, offer: before, undoManager: undoManager)
        }
        undoManager?.setActionName(action)
    }

    /// Adds the offer's new words to the current project's vocabulary, on a line of their own; Edit > Undo takes them out.
    func addToVocabulary(undoManager: UndoManager?) {
        let project = ProjectStore.shared.current, old = project.vocabulary
        guard canAddToVocabulary(old), let offer = currentOffer else { return }
        let new = old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? offer.lesson.written
            : old.hasSuffix("\n") ? old + offer.lesson.written : old + "\n" + offer.lesson.written
        setVocabulary(new, from: old, of: project.id, offer: offer, undoManager: undoManager)
    }

    /// By project id: the owner may have switched project before Undo. `offer` as for `setTexts`: Undo brings back the offer as
    /// it was before the words went in.
    private func setVocabulary(_ new: String, from old: String, of id: UUID, offer: EditOffer? = nil, undoManager: UndoManager?) {
        let store = ProjectStore.shared
        guard store.projects.list.first(where: { $0.id == id })?.vocabulary == old else { return }
        let before = self.offer
        store.change { $0.setVocabulary(id, to: new) }
        if let offer { self.offer = offer }
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] in
            $0.setVocabulary(old, from: new, of: id, offer: before, undoManager: undoManager)
        }
        undoManager?.setActionName("Add to Vocabulary")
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
                if item.title.isEmpty { item.title = RecordingTitle.read(url) ?? "" }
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
        // Already open: opening it again would stop and rewind playback and close the find bar.
        guard id != selection else { return }
        open(url)
    }

    /// Opens a recording or a saved transcript. A recording that was transcribed before opens with its transcript.
    func open(_ url: URL) {
        commitNames()
        InPlaceField.endEditing()
        stop()
        endArrival()
        refreshModels()
        endFixSearch()
        offer = nil
        turns = []
        names = [:]
        summary = ""
        summaryError = nil
        people = []
        notesCopy = nil
        preparing = false
        (context, savedContext) = ("", "")
        madeByAnonymize = false
        noSpeech = false
        titled = false
        starredOnly = false
        editingTurn = nil
        finding = false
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
            (context, savedContext) = (saved.context, saved.context)
            madeByAnonymize = saved.anonymized
            if !saved.title.isEmpty { title = saved.title }
            language = Language.code(english: saved.language)
            if file == nil, let path = saved.recording, FileManager.default.fileExists(atPath: path) {
                file = URL(fileURLWithPath: path)
            }
            readPendingFixes()
        } else if let given = file.flatMap(RecordingTitle.read) {
            (title, titled) = (given, true)
        }
        makePlayer()
        selection = markdownURL?.deletingPathExtension().lastPathComponent
    }

    func close() {
        commitNames()
        InPlaceField.endEditing()
        stop()
        endArrival()
        endFixSearch()
        file = nil
        markdownURL = nil
        turns = []
        names = [:]
        summary = ""
        summaryError = nil
        people = []
        notesCopy = nil
        preparing = false
        (context, savedContext) = ("", "")
        madeByAnonymize = false
        noSpeech = false
        titled = false
        starredOnly = false
        editingTurn = nil
        finding = false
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
        guard Snapshot.voice == nil else { return }
        var mac = Engine.thisMac()
        mac.fetched.merge(SummaryPull.shared.fetched) { speech, _ in speech }
        thisMac = mac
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

    /// In the catalog, not on this Mac, and fits: a Download key for it does something.
    func canFetch(_ name: String) -> Bool {
        guard let entry = WhisperModel.named(name), isMissing(name) else { return false }
        if case .doesNotFit = entry.fit(on: thisMac, installed: false) { return false }
        return true
    }

    /// Starts a picked model's download when it is in the catalog, not on this Mac, and fits; a new pick stops the one running.
    func fetchModel(_ name: String) {
        guard Snapshot.voice == nil, download?.model != name || download?.failure != nil else { return }
        downloading?.cancel()
        download = nil
        guard canFetch(name), let entry = WhisperModel.named(name) else { return }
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
                    try await ModelDownload.file(from: VoiceModel.silero.url, to: Engine.vadFile, sha256: VoiceModel.silero.sha256) { _ in }
                }
                try await ModelDownload.file(from: entry.url, to: ModelFolders.model(name, in: Engine.support), sha256: entry.sha256) { done in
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
                let reason = (error as? ModelDownload.Failure)?.words ?? error.localizedDescription
                download?.failure = reason
                sayDownloadStopped()
            }
        }
    }

    /// VoiceOver: once, as it stops, whatever shows then.
    private func sayDownloadStopped() {
        if let reason = download?.failure { sayOverHeadline(Onboarding.downloadStopped(.speech, reason)) }
    }

    /// VoiceOver: over the headline it reads as a step opens.
    func sayOverHeadline(_ text: String) {
        guard Snapshot.voice == nil else { return }
        var words = AttributedString(text)
        words.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(words).post()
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
        if Self.inLibrary(audio) {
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
        // An edit can take away the words a fix would change.
        if case .found(let found)? = fixes[markdownURL] {
            let fresh = SuggestedFixes.fresh(found, in: turns.map(\.text))
            if fresh != found { fixes[markdownURL] = .found(fresh) }
        }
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

    /// What has a title of its own to rename: a transcript or a recording. While a run or a recording locks the library, only the
    /// file being transcribed.
    func canRename(_ item: LibraryItem) -> Bool {
        switch stage(of: item) {
        case .recorded, .waiting, .transcribed, .summarized, .anonymized: canOpenFile
        case .transcribing: true
        case .recording, .summarizing, .notTranscribed: false
        }
    }

    /// A new title from the library's row: the page's title edit, so the notes copy moves with it.
    /// A rename finished by a click on another row renames its own row and leaves the choice on the row clicked.
    func rename(_ item: LibraryItem, to typed: String) {
        // Also when a run or a summary of it began while the field was open: what was typed is kept.
        guard stage(of: item) != .recording, let new = Transcript.renamed(typed, from: item.displayTitle) else { return }
        // A recording that is not open is named where it lies: opening it would close what is open, also a file from elsewhere.
        if item.markdown == nil, item.id != selection || !Self.same(item.audio, file) {
            if let audio = item.audio, Snapshot.voice == nil { _ = nameRecording(audio, new) }
            return
        }
        let chosen = selection
        if item.id != chosen {
            // Opening it would take the page from the run or the recording, which saves into what is open.
            guard canOpenFile else {
                error = Failure("Could not rename “\(item.displayTitle)”", fix: "Another file is being recorded or transcribed. Rename it when that is done.")
                return
            }
            select(item.id)
        }
        // Not opened (its file is gone, or a made-up row): the title must not land on the transcript that is open.
        if item.markdown == nil || markdownURL == item.markdown {
            title = new
            saveTitle()
        }
        if let chosen, chosen != item.id { select(chosen) }
    }

    /// The file lies in the open project's folder; one from elsewhere is never renamed.
    private static func inLibrary(_ url: URL) -> Bool { url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL }

    /// One file, also when one path has /private before it.
    private static func same(_ a: URL?, _ b: URL?) -> Bool { a?.resolvingSymlinksInPath() == b?.resolvingSymlinksInPath() }

    /// The item once a title being typed is saved: saving can name its files anew.
    private func settled(_ item: LibraryItem) -> LibraryItem {
        let open = item.id == selection
        InPlaceField.endEditing()
        return open ? self.item ?? item : item
    }

    /// Moves a recording, its transcript and its notes copy to the Trash. A file from elsewhere stays where it is.
    func moveToTrash(_ item: LibraryItem) {
        // Before the files go: closing after them would save a pending edit back into the library.
        let item = settled(item)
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
        if let markdown = item.markdown, !FileManager.default.fileExists(atPath: markdown.path) {
            fixes[markdown] = nil
            Self.forgetFixes(at: markdown)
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
    /// The file being recorded; nil once Stop has saved it. Set by snapshot mode too, for the library's live recording row.
    var recordingURL: URL?
    private(set) var startingRecording = false
    /// What Record's gate is made of on this Mac (S58, `RecordGuard.swift`), read again when it may have changed.
    var recordFacts = RecordGate.fine
    /// The last recording heard digital silence and stopped itself; the start page warns until the next try, the app's return, or another microphone.
    var heardNoSound = false
    @ObservationIgnored var recordWatchers: [NSObjectProtocol] = []
    /// The microphone and Record call audio as last read, so other defaults' changes read nothing again.
    @ObservationIgnored var recordDefaults = ""
    /// The window's model, for the notification observers of `watchRecordFacts`.
    static weak var shared: AppModel?
    /// A file may open: nothing runs, nothing records, and Record does not wait for the call-audio prompt (opening would wipe the context).
    var canOpenFile: Bool { !busy && recordingStarted == nil && !startingRecording }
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
    // MARK: Onboarding (V5, its own window: ADR 0004, `Onboarding/OnboardingWindow.swift`)

    /// The onboarding that shows: its steps, fixed when it opens so the dots do not change under the user, and the step on screen.
    struct OnboardingRun: Equatable {
        var steps: [Onboarding.Step]
        var step: Onboarding.Step
        /// Opened at launch, in place of the main window, which shows when it ends.
        var atLaunch = false
        /// Get Model…, or a launch with no speech model: the model step alone, no dots.
        var modelOnly: Bool { steps == [.model] }
        /// Get Model…: the start and file pages show beside it, with their own language and model.
        var beside: Bool { modelOnly && !atLaunch }
    }

    /// Nil while the onboarding window is closed. Setting it opens the window (ContentView, or the launch), nil closes it and shows
    /// the main window. Snapshot mode and the CLI start none: snapshot mode sets it for the `V5-*` states.
    var onboarding: OnboardingRun? = Snapshot.voice == nil && !CLI.requested
        ? Onboarding.start(.standard, hasModel: !Engine.installedModels().isEmpty).map {
            OnboardingRun(steps: Onboarding.steps(summariesReady: false, modelOnly: $0 == .model), step: $0, atLaunch: true)
        } : nil
    var summaries = SummariesState.ready
    /// The summary model's pull through Ollama (decision 23): it keeps going after the step and after onboarding. Step 5's
    /// `SummaryPull` runs it, the one way a pull starts.
    var summaryDownload: SummaryDownload?
    /// A summary model chosen on step 5, a row or a name typed: what Download pulls. Nil: the setting's, or a smaller one.
    var summaryModelChoice: String?
    /// The model `summaries` is `.ready` with, as Ollama last answered, and the setting (`ollamaModel`) at that time.
    private var summaryModelFound: (name: String, setting: String)?
    /// `ollama serve`, started by Open Ollama on a Mac with the tool alone.
    @ObservationIgnored private var ollamaServer: Process?
    /// Step 2's spoken languages, saved as they change (`setSpokenLanguages`).
    var spokenLanguages = SpokenLanguages.load(.standard)
    /// The speech model row the owner picked, now or before (the saved one); nil while the row follows the recommendation (decision 3).
    var speechModelByHand: String? = Snapshot.voice == nil
        ? SpeechModelChoice.held(saved: UserDefaults.standard.string(forKey: "whisperModel") ?? "", languages: .load(.standard), mac: Engine.thisMac())
        : nil
    /// Step 3: Allow was pressed and macOS's prompts show; Not Now was pressed.
    var askingPermissions = false
    var recordingNotNow = false
    /// Counts the onboarding window's becoming key, so the folder's write check reads the disk again.
    var folderCheck = 0

    /// Before this, Escape does nothing and the close light does not end a launch's onboarding (`OnboardingWindow.closed`).
    var onboardingMayClose: Bool {
        Onboarding.mayClose(modelOnDisk: !installedModels.isEmpty, downloading: download.map { $0.failure == nil } == true, anyModelFits: anyModelFits)
    }

    /// Some model of the catalog is on this Mac and runs, or can download and run.
    var anyModelFits: Bool {
        WhisperModel.catalog.contains { entry in
            if case .doesNotFit = entry.fit(on: thisMac, installed: !isMissing(entry.name)) { false } else { true }
        }
    }

    /// Step 2's model rows: the recommendation from the spoken languages and this Mac, and the chosen row. From the models folder, not
    /// `isMissing`: snapshot mode's answers the same for every model, and a board has one on this Mac (`V5-model-on-this-mac`).
    var speechModelChoice: SpeechModelChoice {
        SpeechModelChoice(languages: spokenLanguages, mac: thisMac, installed: Set(installedModels), chosenByHand: speechModelByHand)
    }

    /// Step 3's state, from macOS's answers and the record guard's facts.
    var recordingStep: RecordingStepState { RecordingStepState(recordFacts, asking: askingPermissions, notNow: recordingNotNow) }

    /// The summary model the summaries step shows and would pull: the one chosen there, else the one that is ready, else a smaller one
    /// when this Mac has too little memory, else the setting's.
    var summaryModelName: String {
        if let summaryModelChoice { return summaryModelChoice }
        if summaries == .ready, let summaryModelFound { return summaryModelFound.name }
        if case .lowMemory(let recommended) = summaries { return recommended.name }
        return UserDefaults.standard.string(forKey: "ollamaModel") ?? ""
    }

    /// Step 7: the lamps, the speech model's state and the one note.
    var readyState: ReadyState {
        let chosen = UserDefaults.standard.string(forKey: "whisperModel") ?? ""
        let running = download?.model == chosen ? download : nil
        return ReadyState(microphone: Grant(recordFacts.microphone), callAudio: Grant(callAudio: recordFacts.callAudio),
                          model: .init(onDisk: !isMissing(chosen), downloading: running != nil, failed: running?.failure != nil),
                          summaries: .init(there: summaryModelThere, coming: summaryModelComing != nil))
    }

    /// The model summaries use once onboarding has ended (`endOnboarding`) is on this Mac.
    private var summaryModelThere: Bool {
        var used = UserDefaults.standard.string(forKey: "ollamaModel") ?? ""
        if summaryModelChoice == nil, let summaryModelFound {
            used = SummaryModel.setting(to: summaryModelFound.name, from: summaryModelFound.setting, now: used)
        }
        return SummaryModel.isThere(used, found: summaryModelFound?.name, pulled: summaryDownload == .done ? SummaryPull.shared.name : nil)
    }

    /// Step 7 opens, or Settings names another summary model beside it: Ollama is asked, unless the model is known to be there.
    func checkSummaryModel() {
        guard Snapshot.voice == nil, !summaryModelThere else { return }
        Task { await checkSummaries() }
    }

    /// What the bar's keys are made of.
    var onboardingState: Onboarding.State {
        let choice = speechModelChoice
        return Onboarding.State(languages: spokenLanguages, modelOnDisk: !isMissing(choice.chosen.name),
                                modelDownloading: download?.model == choice.chosen.name, chosenModel: choice.chosen,
                                chosenModelFits: choice.chosenFits, recording: recordingStep, summaries: summaries,
                                summaryModel: summaryModelName,
                                summaryModelFits: !summaryModelName.isEmpty && SummaryModel.named(summaryModelName).map { model in
                                    if case .doesNotFit = model.fit(on: thisMac) { false } else { true }
                                } ?? true)
    }

    /// The step's keys, as the bar draws them.
    var onboardingKeys: [Onboarding.BarKey] { onboarding.map { Onboarding.keys($0.step, onboardingState) } ?? [] }

    /// A bar key's act, where the step's own file does not do it (`OnboardingWindow.press`, which then calls `follow`).
    func act(_ key: Onboarding.Key) {
        guard let run = onboarding else { return }
        switch key {
        case .getStarted: break
        // What the step shows chosen is what the app uses.
        case .continue:
            if run.step == .model { saveSpeechModel() }
            if run.step == .summaries, summaries == .ready { saveSummaryModel() }
        case .notNow:
            if run.step == .recording { recordingNotNow = true }
            // A model chosen or typed there is not taken: summaries go on with the setting's, or the one this Mac should have.
            if run.step == .summaries, summaryModelChoice != nil {
                (summaryModelChoice, summaryModelFound) = (nil, nil)
                Task { await checkSummaries() }
            }
        case .allow: Task { await askPermissions() }
        // Step 5's own keys: `SummariesStep.press` pulls.
        case .tryAgain, .downloadSummaryModel: break
        case .getOllama: NSWorkspace.shared.open(URL(string: "https://ollama.com/download")!)
        case .openOllama: openOllama()
        case .addProject: addProject()
        case .downloadModel:
            saveSpeechModel()
            fetchModel(speechModelChoice.chosen.name)
        }
    }

    /// The step's poll then sees Ollama answer (`pollOllama`).
    private func openOllama() {
        switch OllamaStart(app: Engine.ollamaApp, tool: Engine.ollamaTool) {
        case .app(let app): if !NSWorkspace.shared.open(app) { error = .ollamaStopped(app: true) }
        case .serve(let tool):
            guard ollamaServer?.isRunning != true else { return }
            do {
                ollamaServer = try OllamaStart.serve(tool) {
                    // It ends at once when it cannot start, or when Ollama already runs, which the check tells apart.
                    Task { @MainActor in
                        await self.checkSummaries()
                        if self.onboarding?.step == .summaries, self.summaries.waitsForOllama { self.error = .ollamaStopped(app: false) }
                    }
                }
            } catch { self.error = .ollamaStopped(app: false) }
        case .missing: error = .ollamaMissing
        }
    }

    /// Where a key leads once its act is done (`Onboarding.Key.lead`).
    func follow(_ key: Onboarding.Key) {
        switch key.lead {
        case .next: nextOnboardingStep()
        case .end: endOnboarding()
        case .stays: break
        }
    }

    /// Step 2's language keys: saved at once; the language setting is the first, and the model follows unless picked by hand. From Get
    /// Model… only the list: the start and file pages beside it choose the language and the model they use.
    func setSpokenLanguages(_ languages: SpokenLanguages) {
        spokenLanguages = languages
        guard Snapshot.voice == nil else { return }
        let beside = onboarding?.beside == true
        languages.save(.standard, languageToo: !beside)
        if !beside { saveSpeechModel() }
    }

    private func saveSpeechModel() {
        guard Snapshot.voice == nil else { return }
        let saved = UserDefaults.standard.string(forKey: "whisperModel") ?? ""
        UserDefaults.standard.set(speechModelChoice.setting(saved: saved, installed: Set(installedModels)), forKey: "whisperModel")
    }

    /// The model step 5 found ready is what summaries use from now on, unless Settings chose another meanwhile; one chosen on the step
    /// always is.
    private func saveSummaryModel() {
        guard Snapshot.voice == nil, let summaryModelFound else { return }
        let now = UserDefaults.standard.string(forKey: "ollamaModel") ?? ""
        UserDefaults.standard.set(summaryModelChoice != nil ? summaryModelFound.name
                                      : SummaryModel.setting(to: summaryModelFound.name, from: summaryModelFound.setting, now: now), forKey: "ollamaModel")
    }

    /// A model row picked by hand: it stays chosen whatever the languages say.
    func chooseSpeechModel(_ name: String) {
        speechModelByHand = name
        if Snapshot.voice == nil { UserDefaults.standard.set(name, forKey: "whisperModel") }
    }

    /// Asks the local Ollama for its models: what the summaries step shows, if it shows (decision 5).
    func checkSummaries() async {
        let tags = await Engine.ollamaTags()
        // Ollama deletes unfinished downloads as it starts, so what it had of one counts no more.
        if tags == nil, SummaryPull.shared.forget(in: self) { refreshModels() }
        let setting = UserDefaults.standard.string(forKey: "ollamaModel") ?? ""
        // On step 7 the setting counts: step 5's Continue has saved the choice, or its pull will.
        let chosen = onboarding?.step == .ready ? nil : summaryModelChoice
        summaryModelFound = tags.flatMap { SummaryModel.found(chosen: chosen, saved: setting, on: thisMac, tags: $0) }.map { ($0, setting) }
        let pulled = summaryDownload == .done && SummaryPull.shared.name == chosen ?? setting
        summaries = SummariesState(ollamaInstalled: Engine.ollamaApp != nil || Engine.ollamaTool != nil, ollamaAnswers: tags != nil,
                                   hasModel: summaryModelFound != nil || pulled, download: summaryDownload, on: thisMac)
        // Summaries go or come back only before the user reaches them; the dots recount.
        if let run = onboarding {
            let steps = Onboarding.steps(run.steps, on: run.step, summariesReady: summaries == .ready)
            if steps != run.steps { onboarding?.steps = steps }
        }
    }

    /// Step 5 asks Ollama every 2 s while it shows no Ollama or Ollama not running, and stops once Ollama answers (decision 5). The
    /// window runs it as a task of the step and of the waiting, so it starts again when `recheckOllama` or a pull that failed finds
    /// Ollama gone.
    func pollOllama() async {
        guard Snapshot.voice == nil else { return }
        while onboarding?.step == .summaries, summaries.waitsForOllama, (try? await Task.sleep(for: .seconds(2))) != nil { await checkSummaries() }
    }

    /// Asks Ollama again where its answer may have changed: step 5 opens, its window becomes key, or Ollama's app starts or quits.
    /// Not during a pull, which hears by itself that Ollama is gone.
    func recheckOllama() async {
        guard Snapshot.voice == nil, onboarding?.step == .summaries else { return }
        if case .running = summaryDownload { return }
        await checkSummaries()
    }

    /// The onboarding window became key: back from Finder, System Settings or an AI app, what the steps show is read again. The
    /// grants also on the app becoming active (`watchRecordFacts`).
    func onboardingWindowBecameKey() {
        guard Snapshot.voice == nil else { return }
        folderCheck += 1
        // The free disk too: steps 2 and 5 say how much to free.
        refreshModels()
        refreshRecordFacts()
        Task { await recheckOllama() }
        Task { await ConnectApps.shared.refresh() }
    }

    /// Allow (decision 15): the microphone, then call audio, each prompt once macOS has answered the one before; a blocked
    /// microphone asks call audio only. Each answer is read as it comes, so its card shows it (and VoiceOver says it) while the next
    /// prompt is up. Not Now, or the end, while a prompt is up: that one is macOS's to close, and none follows it.
    func askPermissions() async {
        guard !askingPermissions else { return }
        askingPermissions = true
        defer { askingPermissions = false }
        for source in [RecordingStepState.Source.microphone, .callAudio] {
            guard onboarding?.step == .recording else { return }
            guard RecordingStepState(recordFacts, notNow: recordingNotNow).asks(source) else { continue }
            switch source {
            case .microphone: _ = await AVCaptureDevice.requestAccess(for: .audio)
            case .callAudio: await ComputerAudio.ask()
            }
            refreshRecordFacts()
        }
    }

    /// The next step, or the end after the last.
    func nextOnboardingStep() {
        guard let run = onboarding else { return }
        if let next = Onboarding.next(after: run.step, in: run.steps) { onboarding?.step = next } else { endOnboarding() }
    }

    /// Get Started, Escape and the close light where they may, the model step alone's Download: the rest is done later from
    /// Settings (S44-D6). The window closes and the main window shows; a download that keeps going is not touched.
    func endOnboarding() {
        guard let run = onboarding else { return }
        // Summaries' step left out, or left with Not Now, because this Mac's usual model is in Ollama and the setting's is not.
        if !run.modelOnly, summaries == .ready, summaryModelChoice == nil { saveSummaryModel() }
        onboarding = nil
        (recordingNotNow, summaryModelChoice) = (false, nil)
        if Snapshot.voice == nil { Onboarding.finish(.standard) }
    }

    /// File › Get Model… and the file page's (owner, 2026-12-15): the model step alone, beside the main window. It opens on the model
    /// the settings name, or the one the open file needs, with the language set there among the spoken ones. Open already, it comes to
    /// the front.
    func getModel() {
        guard onboarding == nil || onboarding?.beside == true else { return OnboardingWindow.bringForward() }
        let defaults = UserDefaults.standard, language = defaults.string(forKey: "language") ?? "auto"
        spokenLanguages = .load(defaults).adding(language)
        speechModelByHand = SpeechModelChoice.needed(saved: defaults.string(forKey: "whisperModel") ?? "", languages: spokenLanguages,
                                                     fileLanguage: file == nil ? nil : language, mac: thisMac, installed: Set(installedModels))
        if onboarding == nil { onboarding = OnboardingRun(steps: [.model], step: .model) } else { OnboardingWindow.bringForward() }
    }

    /// The start page's settings dialog shows; on the model so snapshot mode and the menu can open it.
    var editingSettings = false
    /// The context dialog over a recording shows.
    var editingContext = false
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
            // The gate (S58) turned Record off with a reason on the start page; a way in that is not drawn off yet stops here too.
            refreshRecordFacts()
            // A gone project folder goes on to `projectGone()`, which says so and offers to find it.
            guard recordGate.recordOn || ProjectStore.shared.unavailable else { return }
            // The first computer-audio start waits for the permission prompt; a second click must not start another recording.
            guard !startingRecording, !projectGone() else { return }
            // The microphone test records too, and would stop this recording when its 5 seconds end (File › Record over its dialog).
            guard MicrophoneCheck.shared.status.isEmpty else { return }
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
                let started = Date.now
                recordingStarted = started
                probeSilence(from: started)
                refreshLibrary()
                // The big changes of state are said: the screen changes where VoiceOver may not be.
                AccessibilityNotification.Announcement("Recording").post()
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
            let recorded = recordingURL
            (recordingStarted, recordingURL) = (nil, nil)
            refreshRecordFacts()
            AccessibilityNotification.Announcement("Recording stopped").post()
            if let problem { error = problem }
            // The file-ready screen follows, so the settings can still change before Transcribe.
            if let recorded {
                // The context typed before and while recording goes with it to the file-ready screen.
                let typed = context
                open(recorded)
                context = typed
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
        // First: a title being typed names the file when it is saved.
        InPlaceField.endEditing()
        guard let file, !busy, !justStopped, !projectGone() else { return }
        commitNames()
        // The board's `transcribe`: playback stops and goes back to 0:00, so Cancel lifts the arm.
        stop()
        seek(to: 0)
        let defaults = UserDefaults.standard
        let language = defaults.string(forKey: "language") ?? "sv"
        let model = defaults.string(forKey: "whisperModel") ?? ""
        let context = context.trimmingCharacters(in: .whitespacesAndNewlines)
        let heard = noSpeech
        endFixSearch()
        runs += 1
        let id = runs
        fileComesIn = false
        // The files follow the title given before when the run ends, also one given to a file from elsewhere or in a run the app quit in.
        if titled, let markdownURL { renameWaiting.insert(markdownURL) }
        busy = true
        // The summary being written is of the turns this run replaces. Once busy: a title that waited for it now waits for the run.
        if summarizingURL == markdownURL { (summaryRun, summarizingURL) = (summaryRun + 1, nil) }
        transcribing = true
        preparing = false
        noSpeech = false
        phase = .starting
        defer {
            busy = false; transcribing = false; phase = nil; run = nil; refreshLibrary()
            if let language = fixesDue { fixesDue = nil; suggestFixes(language: language) }
        }
        let run = Task { await transcribe(file, language: language, model: model, context: context, defaults: defaults, run: id) }
        self.run = run
        // Cancelled before it saved: the file as it was, ready to transcribe.
        let finished = await run.value
        if !finished {
            (noSpeech, fileComesIn) = (heard, turns.isEmpty)
            AccessibilityNotification.Announcement("Transcription stopped").post()
        }
    }

    /// Stops whisper and the diarizer. Nothing is saved.
    func cancelTranscription() {
        run?.cancel()
    }

    private func transcribe(_ file: URL, language: String, model: String, context: String, defaults: UserDefaults, run id: Int) async -> Bool {
        do {
            let (found, heard) = try await Self.hear(
                file, language, model, speakerCount == 0 ? nil : speakerCount, ProjectStore.shared.vocabularyTerms, context,
                { phase in Task { @MainActor in if self.transcribing, self.runs == id { self.phase = phase } } })
            guard !Task.isCancelled else { return false }
            // Transcribe Again that hears nothing keeps the transcript it would have replaced.
            if found.isEmpty && !turns.isEmpty {
                self.error = Failure("No speech found", fix: "The transcript is unchanged.")
                return true
            }
            // A first transcript arrives; Transcribe Again replaces one in place (SPEC.md "Motion").
            let first = turns.isEmpty
            // Its field goes with the file's page: what was typed so far is the title.
            InPlaceField.endEditing()
            turns = found
            self.language = heard
            noSpeech = turns.isEmpty
            names = [:]
            summary = ""
            summaryError = nil
            (self.context, savedContext) = (context, context)
            save()
            fixesDue = heard
            AccessibilityNotification.Announcement("Transcript ready").post()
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

    /// A run's words and speakers: file, language, model, speakers, vocabulary, context, progress. Self-tests put their own here.
    static var hear: (URL, String, String, Int?, [String], String, @escaping @Sendable (RunPhase) -> Void) async throws
        -> (turns: [Turn], language: String) = Engine.transcribe(file:language:model:speakers:vocabulary:context:progress:)

    /// Asks the local model for suggested fixes to the open transcript's vocabulary and context terms, after its run, while the
    /// owner reads. Nothing without a vocabulary or context, nor while a run is busy; a missing or failing model leaves a note.
    private func suggestFixes(language: String) {
        guard let url = markdownURL, !busy else { return }
        let terms = ProjectStore.shared.vocabularyTerms, context = savedContext
        guard !turns.isEmpty, !terms.isEmpty || !context.isEmpty else { return fixes[url] = nil }
        fixRuns += 1
        let id = fixRuns, texts = turns.map(\.text)
        fixes[url] = .finding(id)
        fixSearch = Task {
            let result: Fixes
            do {
                result = .found(try await Self.suggest(texts, terms, context, language))
            } catch {
                result = .skipped(Failure.of(error, problem: "The local model did not answer"))
            }
            guard !Task.isCancelled else { return }
            // By its search, not its URL: a new title may have moved it.
            guard let url = fixes.first(where: { if case .finding(id) = $0.value { true } else { false } })?.key else { return }
            fixes[url] = result
        }
    }

    /// Stops the search under way; its transcript gets no suggested fixes.
    private func endFixSearch() {
        fixSearch?.cancel()
        fixSearch = nil
        fixesDue = nil
        fixes = fixes.filter { if case .finding = $0.value { false } else { true } }
    }

    /// The suggested fixes' search. Snapshots and self-tests put their own here.
    static var suggest: ([String], [String], String, String) async throws -> [SuggestedFix] = {
        try await Engine.suggestFixes($0, terms: $1, context: $2, language: $3, model: UserDefaults.standard.string(forKey: "ollamaModel") ?? "")
    }

    /// Writes the accepted fixes into the open transcript, as edits: Edit > Undo takes them all back in one step. The others are
    /// rejected; the sheet closes.
    func acceptFixes(_ accepted: [SuggestedFix], undoManager: UndoManager?) {
        reviewingFixes = false
        guard let url = markdownURL else { return }
        fixes[url] = nil
        guard !accepted.isEmpty else { return }
        let before = turns.map(\.text)
        setTexts(SuggestedFixes.apply(accepted, to: before), from: before,
                 action: accepted.count == 1 ? "Accept Suggested Fix" : "Accept Suggested Fixes", offer: offer, undoManager: undoManager)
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
                transcript: Transcript.plain(namedTurns), language: Language.english(language),
                terms: ProjectStore.shared.vocabularyTerms, context: savedContext)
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
            let failure = Failure.of(sayingDownload(error), problem: "Could not write the summary")
            // In the summary's place when it is open; otherwise an alert, or nobody would know.
            if markdownURL == url { summaryError = failure } else { self.error = failure }
            // The alert this replaces was announced; the inline state must be too.
            AccessibilityNotification.Announcement(failure.errorDescription ?? "").post()
        }
    }

    /// The local model. The summary self-test puts its own here, so it runs with no model and answers when told.
    static var chat: (String, String) async throws -> String = { try await Engine.chat(prompt: $0, model: $1) }

    /// The model step 5's pull still brings, when it is the one summaries will use: not once the setting names another meanwhile.
    var summaryModelComing: (name: String, done: Double)? {
        guard case .running(let done) = summaryDownload, let name = SummaryPull.shared.name, SummaryPull.shared.setting == name else { return nil }
        return (name, done)
    }

    /// The summary model is missing because step 5's pull still brings it: that is what to say, not how to get it by hand.
    private func sayingDownload(_ error: Error) -> Error {
        guard let name = summaryModelComing?.name, let failure = error as? Failure,
              failure.failureReason == Failure.summaryModelMissing(UserDefaults.standard.string(forKey: "ollamaModel") ?? "").failureReason
        else { return error }
        return Failure.summaryModelDownloading(name)
    }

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
            recording: file?.path, notesCopy: notesCopy, context: savedContext, turns: namedTurns, summary: summary, people: people,
            anonymized: madeByAnonymize)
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
    func findPeople(known: [Person], progress: @escaping @MainActor (Anonymizer.Progress) -> Void) async throws -> [Person] {
        do {
            return try await Engine.detectPeople(in: detectionText, known: known,
                                                 model: UserDefaults.standard.string(forKey: "ollamaModel") ?? "", progress: progress)
        } catch { throw sayingDownload(error) }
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
        savedCopy = nil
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
        let written = copyToNotes(noted, anonymized: true, date: date, duration: nil)
        let note = checked(written?.name ?? oldNote)
        if let oldNote, note == nil {
            let lost = "The copy no longer names its old note “\(oldNote)”, whose name was not checked. Find that file and move it to the Trash."
            error = Failure(error?.failureReason ?? "The old note was not moved", fix: [error?.recoverySuggestion, lost].compactMap(\.self).joined(separator: " "))
        }
        // Only a note this save wrote: an old one left in a folder now off, or after a failed write, is not where the copy went.
        defer { savedCopy = SavedCopy(id: id, note: Self.notesCopyURL(checked(written?.name)).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }) }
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

    /// Where the last `write` put the copy: its library item, and the note it wrote (the sheet's saved state).
    struct SavedCopy { let id: String; let note: URL? }
    var savedCopy: SavedCopy?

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
    /// Counts the files opened: a renamed file is still the same one, so its disc stays as it is.
    private(set) var opened = 0
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    private func makePlayer() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        (timeObserver, endObserver) = (nil, nil)
        currentTime = 0
        opened += 1
        follow = Follow()
        duration = file.flatMap(Self.duration(of:))
        let item = file.map { AVPlayerItem(url: $0) }
        player = item.map { AVPlayer(playerItem: $0) }
        if let item {
            // A local file's tracks load in milliseconds, so the mix is in place before a first Play.
            Task { [weak self] in
                let mix = await PlaybackMix.audioMix(for: item.asset)
                if self?.player?.currentItem === item { item.audioMix = mix }
            }
        }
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
        guard var notes = ProjectStore.shared.project(id)?.notes else { return }
        change(&notes)
        do { try ProjectStore.shared.change { try $0.setNotes(id, to: notes) } } catch { self.error = .projectProblem(error) }
    }

    /// A recording or a transcription goes on into the folder it started in: the switch waits for it.
    var canSwitchProject: Bool { recordingStarted == nil && !startingRecording && !busy && !waitingForPermission }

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
    /// follow; a recording from elsewhere stays where it is. Without a transcript yet, the title is kept with the recording.
    func saveTitle() {
        save()
        guard let old = markdownURL, !isAnonymized, Self.inLibrary(old),
              recordingURL == nil || recordingURL != file,
              // The boards' made-up library keeps its names from one shot to the next.
              ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil else { return }
        let own = file.flatMap { file in
            Self.inLibrary(file) && file.deletingPathExtension().lastPathComponent == baseName ? file : nil
        }
        if turns.isEmpty {
            titled = true
            guard !busy else {
                if let own { RecordingTitle.write(title, to: own) }
                renameWaiting.insert(old)
                return refreshLibrary()
            }
            // A file from elsewhere is never touched: its transcript gets the title.
            guard let own, let named = nameRecording(own, title) else { return }
            (file, markdownURL) = (named, transcriptURL(for: named))
            selection = baseName
            return
        }
        // A summary or a run saves into the file it started with: the files keep their names until it ends.
        guard summarizingURL != old, !busy else { renameWaiting.insert(old); return }
        // The transcript has the title now, once it is on disk.
        defer { if own != nil, let file, let markdownURL, FileManager.default.fileExists(atPath: markdownURL.path) { RecordingTitle.remove(from: file) } }
        renameWaiting.remove(old)
        let base = baseName
        let copyID = library.first { $0.id == base }?.copyID
        let taken = Set(library.map(\.id)).subtracting([base, copyID].compactMap(\.self))
        let new = FileNames.base(date: itemDate, title: title, taken: taken)
        guard new != base else { return }
        var moves = [(old, Self.folder.appending(path: new + ".md"))]
        if let own { moves.append((own, Self.folder.appending(path: new + "." + own.pathExtension))) }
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
        if let found = fixes.removeValue(forKey: moves[0].0) { fixes[moves[0].1] = found }
        // The new names' item, or the save would date the transcript and its note today.
        refreshLibrary()
        // The transcript names its recording by path.
        save()
    }

    /// Names a recording in the library that has no transcript, and keeps the title with it. Its new place; nil when it is gone.
    private func nameRecording(_ audio: URL, _ title: String) -> URL? {
        let base = audio.deletingPathExtension().lastPathComponent
        defer { refreshLibrary() }
        guard FileManager.default.fileExists(atPath: audio.path) else {
            self.error = Failure("Could not rename “\(title)”", fix: "Its audio file is no longer in the library folder. Look for it in Finder.")
            return nil
        }
        RecordingTitle.write(title, to: audio)
        let date = (try? audio.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
        let new = FileNames.base(date: date, title: title, taken: Set(library.map(\.id)).subtracting([base]))
        guard new != base else { return audio }
        let to = audio.deletingLastPathComponent().appending(path: new + "." + audio.pathExtension)
        let waits = Self.same(waitingSample, audio)
        do {
            try Self.move([(audio, to)])
        } catch {
            self.error = Failure("Could not rename the file of “\(title)”", fix: "\(error.localizedDescription) The title is saved; the file keeps its name.")
            return audio
        }
        RecordingTitle.write(title, to: to)
        if waits { waitingSample = to }
        return to
    }

    private func renameIfWaiting() {
        guard let open = markdownURL, renameWaiting.contains(open), !busy, summarizingURL != open else { return }
        renameWaiting.remove(open)
        // A title half typed when the run ends or is cancelled: its field decides, as an empty one keeps the old.
        InPlaceField.endEditing()
        saveTitle()
    }

    /// Moves a recording's files to another project's folder, under names that are free there (S56-G5).
    func move(_ item: LibraryItem, to id: UUID) {
        let item = settled(item)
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
        let given = item.audio.flatMap(RecordingTitle.read)
        try move(moves)
        let audio = moves.first { $0.0 == item.audio }?.1
        // Kept for the file's name, which may have a number now.
        if let given, let audio { RecordingTitle.write(given, to: audio) }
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
        // A transcript's fixes not reviewed yet follow it to its new name or project.
        guard let file = pendingFixesFile else { return }
        var store = PendingFixes.read(file)
        let before = store
        for (from, to) in moves where to.pathExtension == "md" { store.move(fixesKey(from), to: fixesKey(to)) }
        if store != before { try? store.write(to: file) }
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
