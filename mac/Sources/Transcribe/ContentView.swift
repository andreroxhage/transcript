import AVFoundation
import SwiftUI
import TranscribeKit
import UniformTypeIdentifiers

enum Format {
    /// "38 s", "4 min", "1 h 5 min".
    /// `exact`: the page's meta keeps the seconds under an hour ("1 min 36 s", `S-4-five-speakers`); the library's rows do not.
    static func length(_ seconds: TimeInterval, exact: Bool = false) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s) s" }
        if s < 3600 { return exact && s % 60 > 0 ? "\(s / 60) min \(s % 60) s" : "\(s / 60) min" }
        return s % 3600 / 60 == 0 ? "\(s / 3600) h" : "\(s / 3600) h \(s % 3600 / 60) min"
    }

    /// "09:40": the boards' two-digit hour, in the locale's hour cycle.
    static func time(_ date: Date) -> String { date.formatted(.dateTime.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)) }

    static func clock(_ seconds: Double) -> String { Transcript.clock(seconds) }

    /// Whisper model files by a readable name.
    static func model(_ name: String) -> String { WhisperModel.named(name)?.title ?? name }

    /// The vocabulary's count: "None", "1 term", "12 terms".
    static func terms(_ count: Int) -> String { count == 0 ? "None" : count == 1 ? "1 term" : "\(count) terms" }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager
    @AppStorage("sidebarHidden") private var sidebarHidden = false
    /// SPEC.md "Window sizes": the stage is under 1010.
    @State private var small = false
    @State private var shownBeforeSmall = true
    @State private var sharing = false
    /// Where the Share key is, for the system's share picker.
    @State private var shareKey = CGRect.zero

    var body: some View {
        @Bindable var model = model
        InstrumentFrame(showsSidebar: !sidebarHidden) {
            VStack(spacing: 0) {
                // The traffic lights' strip.
                Spacer().frame(height: FrameSize.strip)
                LibraryList()
            }
        } stage: {
            // The stage's own width, as the transcript's layout reads it: with the sidebar hidden too.
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: Bool.self) { StageSize(width: $0.size.width, height: $0.size.height).small } action: { small = $0 }
        } keys: {
            HStack(spacing: small ? 10 : 14) { keys } // grid: ok SPEC.md "Window sizes": the key row's gap
        }
        // Its inside keeps the old look until S31 (Anonymize); the frame is the Instrument's.
        .ownDialog("Anonymize Transcript", isOpen: $model.anonymizing, width: 600) {
            AnonymizeSheet(found: Snapshot.people, searchError: Snapshot.searchError, copy: Snapshot.anonymizedCopy,
                           progress: Snapshot.searchProgress, saved: Snapshot.savedCopy)
        }
        // Suggested fixes (#168).
        .ownDialog("Suggested Fixes", isOpen: $model.reviewingFixes, width: 600, keys: FixesSheet.keys(model, undoManager: undoManager)) {
            FixesSheet()
        }
        // Each failure has its own title (the problem) and message (the fix), S12-D2. Last, so it stands over a dialog.
        .ownAlert(model.error?.failureReason ?? model.error?.errorDescription ?? "",
                  isOpen: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } }), model.error?.recoverySuggestion ?? "")
        .folderChangeAlert(inSettings: false)
        .overlaysHere()
        // Snapshots draw the window in front as the boards do, also when macOS will not make it key (a locked screen).
        .transformEnvironment(\.appearsActive) { if ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil { $0 = true } }
        // SPEC.md "Window sizes": in Small the machine lies over the paper, hidden until Speakers is pressed; larger again, as it was.
        .onChange(of: small) { _, small in
            if small { (shownBeforeSmall, model.showingSpeakers) = (model.showingSpeakers, false) } else { model.showingSpeakers = shownBeforeSmall }
        }
        .noInitialFocus()
        .overlay { if model.showingPaper { PaperGallery() } }
        .overlay { if model.showingStates { StatesGallery() } }
        // No title shows; the window keeps it for the Window menu and Mission Control.
        .navigationTitle(showsTranscript || model.file != nil ? model.title : AppInfo.name)
        .onDrop(of: [.fileURL], delegate: FileDrop(model: model))
        .onAppear {
            model.refreshLibrary()
            model.watchRecordFacts()
            // Onboarding has handed over: the app may quit with its last window again.
            (MenuBar.mainOpen, OnboardingWindow.handingOver) = (true, false)
        }
        .onDisappear { MenuBar.mainOpen = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshLibrary()
        }
        // A drive with the project's folder is plugged in or ejected while the app is in front.
        .onChange(of: ProjectStore.shared.unavailable) { model.refreshLibrary() }
        // Quit can end the app before the name field's focus loss reaches its save.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.commitNames() }
        .task { Snapshot.runIfRequested(model: model, openSettings: openSettings) }
        // Get Model… and snapshot mode's `V5-*` states: onboarding's own window, beside this one (ADR 0004).
        .onChange(of: model.onboarding != nil) { _, shows in if shows { openWindow(id: "onboarding") } }
    }

    private var showsTranscript: Bool { model.showsTranscript }

    private var detail: some View {
        // Record and Stop: what leaves is nearly gone before what comes, so texts in the same place never mix
        // (DESIGN.md "Motion"). From the keyboard, the plain cross-fade.
        let plain = reduceMotion || model.fromKeyboard
        return ZStack {
            if let started = model.recordingStarted {
                Deck(started: started)
                    .transition(plain ? .opacity : .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.1)),
                                                               removal: .opacity.animation(.easeOut(duration: 0.15))))
            } else if model.waitingForPermission {
                Deck(started: nil, waiting: true)
            } else if showsTranscript {
                // Arriving, the paper comes over the file's page, which goes at once beneath it.
                // Each transcript its own page: the scroll and the follow's state of the one before must not carry over.
                TranscriptView(url: model.markdownURL)
                    .id(model.markdownURL)
                    .transition(model.arrived ? .identity : .opacity)
                    .zIndex(model.arrived ? 1 : 0)
            } else {
                StartView(file: model.file)
                    .transition(plain ? .opacity : .asymmetric(
                        insertion: model.justStopped ? .opacity.animation(.easeOut(duration: 0.165).delay(0.135)) : .opacity,
                        removal: .opacity.animation(.easeOut(duration: 0.14))))
            }
        }
        // S12-D3: the pages cross-fade (an if's default transition).
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2),
                   value: [model.recordingStarted != nil, model.waitingForPermission, showsTranscript])
        .overlay {
            // Over both pages, so it rises when Record swaps them; it comes back with New Recording.
            if model.recordingStarted != nil || onStart || model.waitingForPermission {
                MicrophoneStand()
                    .transition(.asymmetric(insertion: .opacity.animation(Move.drawingIn.animation(reduceMotion: reduceMotion)), removal: .identity))
            }
        }
        .overlay {
            // The microphone gives way to the file's disc.
            if onFile {
                FileStand()
                    .arriving(.drawingIn, fades: true, on: model.fileComesIn)
                    .transition(.identity)
            }
        }
        .background(Paper.desk)
    }

    /// The key row (board `S-4-transcript`): the player, Share and Speakers with a transcript, and New Recording away from the start page.
    /// Hidden, not disabled, where they can't act.
    @ViewBuilder
    private var keys: some View {
        if model.recordingStarted != nil {
            RecordingKeys(small: small)
        } else if onStart {
            StartKeys(small: small)
        } else if onFile {
            FileKeys(small: small)
        } else {
            readingKeys
        }
    }

    /// Nothing open, and nothing on its way: the start page, where the microphone stands.
    private var onStart: Bool { model.file == nil && !showsTranscript && !model.transcribing && !model.waitingForPermission }

    /// A file open without its transcript (`StartView`'s file), also while it is transcribed: its disc stands beside the display.
    private var onFile: Bool { model.file != nil && model.recordingStarted == nil && !showsTranscript && !model.waitingForPermission }

    @ViewBuilder
    private var readingKeys: some View {
        if showsTranscript, let length = model.duration, model.file != nil {
            PlayerKeys(small: small, length: length, meeting: true)
        } else {
            Spacer()
        }
        if showsTranscript {
            Button { sharing = true } label: { KeyLabel("Share", icon: .share) }
                .buttonStyle(.key(small ? Self.smallKey : .regular))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { shareKey = $0 }
                // The board's menu: its right edge where Speakers starts, 8 above the key row.
                .ownMenu("Share", isOpen: $sharing, shareLines,
                         at: MenuPlace(opener: .topTrailing, menu: .bottomTrailing, x: small ? 10 : 14, y: -28)) // grid: ok the board's place
                .help("Copy, save or share the transcript")
                .onReceive(Snapshot.opensMenu) { sharing = $0.object as? String == "Share" }
            Toggle(isOn: Bindable(model).showingSpeakers) { KeyLabel("Speakers") }
                .toggleStyle(.latch(small ? Self.smallKey : .regular))
                .environment(\.forcedState, Snapshot.togglesSpeakers ? .moving : nil)
                .help("Show or hide the speakers (Option-Command-I)")
        }
        if model.awayFromStart {
            // Away from the start page, the way back to Record.
            // Under the pointer where Stop Recording was: the second click of its double-click.
            Button { if !AppModel.secondClick { model.close() } } label: { KeyLabel("New Recording", icon: .record, iconSize: 14, tint: model.busy ? nil : Instrument.lamp) }
                .buttonStyle(.key(small ? Self.smallMainKey : .large, fill: .center))
                .frame(width: small ? 172 : 200) // grid: ok SPEC.md "Window sizes": the main key
                .disabled(model.busy)
                .help("Go to the start page to record (Command-N)")
        }
    }

    /// Small (`S-10-small-transcript`): the keys' words come closer to their edges, 13 beside a key's and 19 beside the main key's.
    /// Small, Record and Stop Recording: the board's `.key.l>.cap{padding:0 14px}`.
    fileprivate static let smallRecordKey = { var size = KeySize.large; size.inset = 14; return size }() // grid: ok the board's Small main key
    fileprivate static let smallKey = { var size = KeySize.regular; (size.inset, size.exact) = (13, true); return size }() // grid: ok the board's Small keys
    fileprivate static let smallMainKey = { var size = KeySize.large; size.inset = 19; return size }() // grid: ok the board's Small main key

    /// The Share menu (board `S-4-share-menu`). The menu bar has the same actions, each with its shortcut (App.swift).
    private var shareLines: [MenuLine] {
        [.init("Copy Transcript") { model.copy(model.markdown()) },
         .init("Copy Highlights", off: !model.turns.contains(where: \.starred)) { model.copy(model.highlightsText) },
         .init("Copy Summary", off: model.summary.isEmpty) { model.copy(model.summary) },
         .separator,
         .init("Share…", off: model.item?.markdown == nil) { share() },
         .init("Save a Copy…") { model.exportPanel() },
         .init("Anonymize…", off: !model.canAnonymize) { model.anonymizing = true },
         .init("Show in Finder", off: model.item == nil) { if let item = model.item { model.showInFinder(item) } }]
    }

    /// The system's share picker, over the Share key.
    private func share() {
        guard let url = model.item?.markdown, let view = NSApp.keyWindow?.contentView else { return }
        let key = view.isFlipped ? shareKey : CGRect(x: shareKey.minX, y: view.bounds.height - shareKey.maxY, width: shareKey.width, height: shareKey.height)
        NSSharingServicePicker(items: [url]).show(relativeTo: key, of: view, preferredEdge: view.isFlipped ? .minY : .maxY)
    }
}

// MARK: - Starting

/// Nothing open, or a recording that is not transcribed yet: the settings for the next transcription.
struct StartView: View {
    @Environment(AppModel.self) private var model
    let file: URL?

    var body: some View {
        if file == nil {
            Deck(started: nil)
        } else {
            FileDeck()
                // No Close button (DESIGN.md "File ready"): Escape closes the file and leaves it where it is. A shortcut needs a
                // button in the window, so an invisible one; with no field focused, nothing else hears Escape.
                .background {
                    // Running, Escape is Cancel's.
                    if !model.preparing, !model.transcribing {
                        Button("Close File") { model.close() }
                            .keyboardShortcut(.cancelAction)
                            .opacity(0)
                            .accessibilityHidden(true)
                    }
                }
        }
    }
}

/// The start page's keys (boards `S-1-start`, `S-1-settings`, `S-10-small-start`): the microphone, its test and the settings on the left,
/// Record alone on the right.
/// The microphone opens only while the Test Microphone dialog shows, never because the screen shows (DESIGN.md "The moments").
private struct StartKeys: View {
    @AppStorage("sidebarHidden") private var sidebarHidden = false
    @Environment(AppModel.self) private var model
    let small: Bool
    @AppStorage("microphone") private var microphone = ""
    @AppStorage(CallAudio.key) private var computerAudio = true
    @State private var microphones = Microphone.inputs
    private let check = MicrophoneCheck.shared
    /// Where Test Microphone's and Settings' dialogs open (the boards' place): over the page, 180 from its left edge and 16 above the
    /// key row.
    private var dialogPlace: DialogPlace {
        .over(.bottomLeading, EdgeInsets(top: 0, leading: (sidebarHidden ? 0 : FrameSize.sidebar) + 180, bottom: 96, trailing: 0)) // grid: ok the board's place
    }

    var body: some View {
        @Bindable var model = model
        let gate = model.recordGate
        let key = small ? ContentView.smallKey : .regular
        // Small: these keep their words and the microphone's pop-up shortens. Not in a large window: there a row wider than the window
        // would hold the window's content wide, and it would never become Small.
        // Small: the board's pop-up sets its words on a 36 pt line.
        let pop = small ? { var size = key; size.type = .keySmallWindow; return size }() : key
        // A chosen microphone that is unplugged: Record uses the Mac's default, and the pop-up says so (S58 case 8a).
        let chosen = Binding { microphones.contains { $0.id == microphone } ? microphone : "" } set: { microphone = $0 }
        KeyPicker("Microphone", selection: chosen, options: [.init("System Default", "")] + microphones.map { .init($0.name, $0.id) },
                  size: pop, icon: .microphone, shortens: small)
        // Closed here, not in the dialog's onDisappear: that runs late and could stop the session a new recording just opened.
        let testing = Binding(get: { model.testingMicrophone }, set: { model.testingMicrophone = $0; if !$0 { check.close() } })
        Button { model.testingMicrophone = true } label: { KeyLabel(small ? "Test" : "Test Microphone") }
            .buttonStyle(.key(key, held: model.testingMicrophone))
            .fixedSize(horizontal: small, vertical: false)
            .opens(testing)
            .accessibilityLabel("Test Microphone")
            .help("Open the microphone and watch its level")
            // Off where it could not hear anything (S58): no access, no device, the lid closed.
            .disabled(!(gate.reason?.testMicrophoneOn ?? true))
            .ownDialog("Test Microphone", isOpen: testing, width: 400, at: dialogPlace) {
                MicrophoneTestDialog(microphone: microphone, computerAudio: computerAudio)
            }
        Button { model.editingSettings = true } label: { KeyLabel("Settings", icon: .settings) }
            .buttonStyle(.key(key, held: model.editingSettings))
            .fixedSize(horizontal: small, vertical: false)
            .opens($model.editingSettings)
            .accessibilityLabel("Transcription Settings")
            .help("Choose the language, model, speakers, vocabulary and context")
            // Settings stands in the left group with the microphone and its test, so Record stands alone on the right (owner, 2026-12-19).
            .ownDialog("Settings", isOpen: $model.editingSettings, width: 380, at: dialogPlace) { TranscriptionSettingsSheet() }
        Spacer(minLength: 0)
        // The fix the app can open, left of Record (S58). Record off: it is the main action, ink, and Return presses it.
        if let fix = gate.reason?.fix {
            Button { model.open(fix) } label: { KeyLabel(fix.title) }
                .buttonStyle(.key(key, gate.recordOn ? .plain : .ink))
                // Its words whole: the board's row has room for them (`S-1-no-sound`).
                .fixedSize(horizontal: true, vertical: false)
                .keyboardShortcut(gate.recordOn ? nil : .defaultAction)
                // Its short words beside the line about the microphone; VoiceOver hears it alone.
                .accessibilityLabel(fix == .checkMicrophoneAccess ? "Check Microphone Access" : fix.title)
        }
        Button {
            // Record takes the microphone over: the test lets go first.
            check.close()
            Task { await model.toggleRecording() }
        } label: { KeyLabel("Record", icon: .record, iconSize: 14) }
            .buttonStyle(.key(small ? ContentView.smallRecordKey : .large, .coral, fill: .center))
            .frame(width: small ? 172 : 250) // grid: ok SPEC.md "Window sizes": the main key
            .keyboardShortcut(gate.recordOn ? .defaultAction : nil)
            .disabled(!gate.recordOn)
            .accessibilityHint(gate.recordOn ? "" : gate.reason?.status ?? "")
            .help(gate.recordOn ? "" : gate.reason?.status ?? "")
            // The lid and the disk change without a word to the app: read them every 2 s, only while their block shows.
            .task(id: gate.checksAgain) {
                while gate.checksAgain, (try? await Task.sleep(for: .seconds(2))) != nil { model.refreshRecordFacts() }
            }
            .onChange(of: gate.reason?.status) { _, status in
                // Off without words (busy, the test, the folder) is not Ready.
                if let status { AccessibilityNotification.Announcement(status).post() }
                else if model.recordGate == .ready { AccessibilityNotification.Announcement("Ready").post() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in microphones = Microphone.inputs }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in microphones = Microphone.inputs }
            .task(id: model.testingMicrophone ? microphone : nil) {
                if model.testingMicrophone { await check.open(microphone) }
            }
            .onAppear { microphones = Microphone.inputs }
            .onDisappear {
                model.testingMicrophone = false
                model.editingSettings = false
                check.close()
            }
    }
}

/// The transcription settings over the start page (board `S-1-settings`): a pop-up key for each, and the vocabulary's count.
private struct TranscriptionSettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @AppStorage("language") private var language = "sv"
    @AppStorage("whisperModel") private var whisperModel = "kb-whisper-large"
    private var vocabulary: String { ProjectStore.shared.vocabulary }

    var body: some View {
        @Bindable var model = model
        let terms = Vocabulary.terms(from: vocabulary).count
        line("Language") {
            KeyPicker("Language", selection: $language, options: Language.codes.map { .init(Language.title($0), $0) }, size: .small)
                // So what runs is what the settings say: KB-Whisper for Swedish, the general model for the rest (S40-D3).
                .onChange(of: language) { whisperModel = TranscriptionSettings.usualModel(language: language) }
        }
        line("Model") {
            // Only a pick downloads, never a language's usual model.
            KeyPicker("Model", selection: Binding { whisperModel } set: { whisperModel = $0; model.fetchModel($0) },
                      options: model.modelOptions(chosen: whisperModel), size: .small)
        }
        line("Speakers") {
            KeyPicker("Speakers", selection: $model.speakerCount, options: [.init("Detect", 0)] + (1...8).map { .init("\($0)", $0) }, size: .small)
        }
        line("Vocabulary") {
            HStack(spacing: 10) { // grid: ok the board's `.opt`
                Typeset(Format.terms(terms), .body, Instrument.ink)
                Button {
                    model.editingSettings = false
                    model.settingsTab = .vocabulary
                    model.vocabularyProject = nil
                    openSettings()
                } label: { KeyLabel("Edit…") }
                    .buttonStyle(.key(.small))
                    .accessibilityLabel("Edit Vocabulary")
            }
        }
        line("Context") {
            ContextField().frame(width: 220) // grid: ok the pop-up keys' column
        }
    }

    private func line(_ name: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 12) { // grid: ok the board's `.line`
            // The control carries the same name for VoiceOver.
            Typeset(name, .body, Instrument.ink2).accessibilityHidden(true)
            Spacer(minLength: 0)
            control()
        }
    }
}

/// The key row of a file before its transcript (board `S-3-file-ready`): the player, New Recording and Transcribe. Transcribing it again, Cancel
/// instead of New Recording.
private struct FileKeys: View {
    @Environment(AppModel.self) private var model
    @AppStorage("whisperModel") private var whisperModel = "kb-whisper-large"
    let small: Bool

    var body: some View {
        if model.transcribing {
            Spacer()
            // Under the pointer where Transcribe was: the second click of its double-click presses nothing (the board's `f4Cancel`).
            Button { if !AppModel.secondClick { model.cancelTranscription() } } label: { KeyLabel("Cancel") }
                .buttonStyle(.key(small ? ContentView.smallKey : .regular))
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Cancel Transcription")
                .help("Stop transcribing and keep the file as it was (Command-Period)")
        } else {
            ready
        }
    }

    @ViewBuilder
    private var ready: some View {
        if let length = model.duration {
            PlayerKeys(small: small, length: length, gap: 6) // grid: ok the board's `.num` before the file's ruler
        } else {
            Spacer()
        }
        if model.preparing {
            Button { model.preparing = false } label: { KeyLabel("Cancel") }
                .buttonStyle(.key(small ? ContentView.smallKey : .regular))
                .keyboardShortcut(.cancelAction)
        } else {
            Button { model.close() } label: { KeyLabel("New Recording", icon: .record, iconSize: 14, tint: model.busy ? nil : Instrument.lamp) }
                .buttonStyle(.key(small ? ContentView.smallKey : .regular))
                .disabled(model.busy)
                .help("Go to the start page to record (Command-N)")
        }
        // Under the pointer where Stop Recording was: the second click of its double-click presses nothing (also `justStopped`).
        Button { if !AppModel.secondClick { Task { await model.transcribe() } } } label: {
            KeyLabel(model.preparing || model.noSpeech ? "Transcribe Again" : "Transcribe")
        }
            .buttonStyle(.key(small ? ContentView.smallMainKey : .large, .ink, fill: .center))
            .frame(width: small ? 172 : 250) // grid: ok SPEC.md "Window sizes": the main key
            .keyboardShortcut(.defaultAction)
            // The display says why: the model is missing, downloading, or does not fit this Mac.
            .disabled(model.note(whisperModel) != nil)
    }
}

/// A file dragged over the window (boards `S-3-drop-*`): one audio or video file opens; several, or another type, do not, and the display says why.
/// While recording or transcribing, nothing takes a drop.
private struct FileDrop: DropDelegate {
    let model: AppModel

    func validateDrop(info: DropInfo) -> Bool {
        model.canOpenFile && info.hasItemsConforming(to: [.fileURL])
    }

    func dropEntered(info: DropInfo) {
        let files = info.itemProviders(for: [.fileURL])
        model.dropping = files.count == 1 ? .file : .several
        // The file's type is known once its URL is read; until then it counts as one that opens.
        guard files.count == 1 else { return }
        url(files[0]) { url in
            if model.dropping == .file, !AppModel.opens(url) { model.dropping = .wrongType }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: model.dropping == .file ? .copy : .forbidden)
    }

    func dropExited(info: DropInfo) { model.dropping = nil }

    func performDrop(info: DropInfo) -> Bool {
        defer { model.dropping = nil }
        guard model.dropping == .file, let file = info.itemProviders(for: [.fileURL]).first else { return false }
        url(file) { url in
            if AppModel.opens(url), model.canOpenFile { model.open(url) }
        }
        return true
    }

    private func url(_ provider: NSItemProvider, then use: @escaping @MainActor (URL) -> Void) {
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in use(url) }
        }
    }
}

/// Play, the time played, the ruler and the length (boards `S-4-transcript`, `S-3-playing-the-file`). Small hides the length.
/// `meeting`: a transcript's, whose ruler has minutes, stars and the page's band from an hour (`S-4-long-meeting`).
private struct PlayerKeys: View {
    @Environment(AppModel.self) private var model
    let small: Bool
    let length: Double
    var gap: CGFloat = 0
    var meeting = false

    private var marks: SeekRuler.Marks? {
        guard meeting, length >= SpeakerDisc.long else { return nil }
        let playing = model.currentTurn ?? 0
        // The band shows where the page is while the playing turn is off it; Starred shows no page (the board's `!only`).
        return SeekRuler.Marks(stars: model.turns.filter(\.starred).map(\.start),
                               band: model.starredOnly || model.follow.back(playing: playing) == nil ? nil : model.follow.band(playing: playing, starts: model.turns.map(\.start), length: length))
    }

    var body: some View {
        Button { model.togglePlay() } label: { KeyLabel(model.playing ? "Pause" : "Play", icon: model.playing ? .pause : .play) }
            .buttonStyle(.key(square: true))
            .help("Play or pause (Option-Command-P)")
        Played()
            .frame(minWidth: 34, alignment: .trailing) // grid: ok the board's `.num`
            .padding(.trailing, gap)
            .accessibilityHidden(true)
        SeekRuler("Position", value: Binding(get: { model.currentTime }, set: { model.seek(to: $0) }), length: length, marks: marks) {
            "\(Format.clock($0)) of \(Format.clock(length))"
        }
        if !small {
            Typeset(Format.clock(length), .bodyDigits, Instrument.ink2)
                .frame(minWidth: 34, alignment: .leading) // grid: ok the board's `.num`
                .accessibilityHidden(true)
        }
    }
}

/// The time played: its own view, so only it reads the time, not the key row.
private struct Played: View {
    @Environment(AppModel.self) private var model

    var body: some View { Typeset(Format.clock(model.currentTime), .bodyDigits, Instrument.ink2) }
}

/// The key row while recording (board `S-2-recording`): Stop Recording alone. The silence warning is on the display (`S-2-silent`).
private struct RecordingKeys: View {
    @AppStorage("sidebarHidden") private var sidebarHidden = false
    @Environment(AppModel.self) private var model
    let small: Bool
    /// Stop comes in after the rest (DESIGN.md "Motion"); not when the recording started from the keyboard.
    @State private var stopShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var model = model
        // Names learned after the meeting started (#167); the other settings stay as they were.
        Button { model.editingContext = true } label: { KeyLabel("Context") }
            .buttonStyle(.key(small ? ContentView.smallKey : .regular, held: model.editingContext))
            .fixedSize(horizontal: small, vertical: false)
            .opens($model.editingContext)
            .help("Say who takes part and what the recording is about (Option-Command-K)")
            .ownDialog("Context", isOpen: $model.editingContext, width: 380,
                       at: .over(.bottomLeading, EdgeInsets(top: 0, leading: (sidebarHidden ? 0 : FrameSize.sidebar) + 20, bottom: 96, trailing: 0))) { // grid: ok as Test Microphone's
                ContextField()
            }
            .onDisappear { model.editingContext = false }
        Spacer()
        // Under the pointer where Record was: the second click of Record's double-click.
        Button { if !AppModel.secondClick { Task { await model.toggleRecording() } } } label: { KeyLabel("Stop Recording", icon: .stop, iconSize: 14) }
            .buttonStyle(.key(small ? ContentView.smallRecordKey : .large, .coral, fill: .center))
            .frame(width: small ? 172 : 250) // grid: ok SPEC.md "Window sizes": the main key
            .keyboardShortcut(.defaultAction)
            .opacity(stopShown ? 1 : 0)
            .onAppear {
                withAnimation(reduceMotion || model.fromKeyboard ? nil : .easeOut(duration: 0.175).delay(0.175)) { stopShown = true }
            }
    }
}

// MARK: - Library

/// Every recording and transcript in the library folder, by day, newest first, with how far each one got. Our own rows
/// (boards `S-7-*`): a click or the arrow keys choose one, the chosen row stands up, the keyboard's choice has the blue ring.
struct LibraryList: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    /// The last choice came from the arrow keys, so the chosen row shows the ring (the board's `:focus-visible`).
    @State private var byKeyboard = false
    /// The row whose title is a field (`S-7-rename`).
    @State private var renaming: String?
    /// The row whose menu is open (`S-7-row-menu`), and where in the window the pointer opened it. One menu for the list: one on
    /// each row cost the lazy stack its frames while scrolling.
    @State private var menu: (item: LibraryItem, at: CGPoint)?
    /// Move to Project's own menu, beside the row menu's line (`S-12-move-to-project`).
    @State private var moving: (item: LibraryItem, at: CGPoint)?
    /// The list's place in the window, for the menu's.
    @State private var origin = CGPoint.zero
    @State private var pointer = Pointer()

    /// What the keys and the pointer leave for the next event. Not observed: a move of the pointer draws nothing.
    private final class Pointer {
        var row: LibraryItem?
        var at = CGPoint.zero
        var typed = "", typedAt: TimeInterval = 0
        var watch: Any?
    }

    /// What the list shows the results of: the field's words once typing pauses (`SearchField`). The list never reads the field's
    /// own text, so a key redraws only the field.
    private var query: String { model.shownSearch }

    /// Search results are by day (`S-7-search`). The title and the whole file are searched, as before S26, now on every core.
    private var groups: [LibraryGroups.Group<LibraryItem>] {
        let needle = LibrarySearch.folded(query)
        if needle.isEmpty, let groups = Snapshot.library?.groups { return groups }
        if !needle.isEmpty { return model.found(needle) }
        // shortcut: "Today" moves on at midnight only when the list draws again (a change in the library or a search); a timer if the owner minds.
        return LibraryGroups.group(model.library, date: \.date, now: .now, calendar: .current)
    }

    private var locked: Bool { !model.canOpenFile }

    var body: some View {
        @Bindable var model = model
        let groups = groups
        ScrollViewReader { scroller in
            ScrollView {
                // Each group's name stays at the top until the next one pushes it away (the boards' sticky label in its section).
                LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(groups.indices, id: \.self) { index in
                        // The next group's name stands 4 below, outside both sections (CSS's margin). Always there: a lazy stack with
                        // a constant number of views a group scrolls without dropped frames.
                        Color.clear.frame(height: index == 0 ? 0 : Instrument.groupGap)
                        Section {
                            // VoiceOver meets the name here, before its rows: the pinned names lie in a layer of their own, after every row.
                            Color.clear.frame(height: 0)
                                .accessibilityElement()
                                .accessibilityLabel(groups[index].title)
                                .accessibilityAddTraits(.isHeader)
                            // No `.id` on a row: ForEach's ids already serve `scrollTo`, and an explicit one made the lazy stack drop frames (S26 task 4).
                            ForEach(groups[index].items) { item in row(item, byDay: groups[index].byDay) }
                        } header: {
                            ListLabel(groups[index].title).padding(.horizontal, -8) // grid: ok the label spans the sidebar
                                .accessibilityHidden(true)
                        }
                    }
                }
                .padding(EdgeInsets(top: 0, leading: 8, bottom: 18, trailing: 8)) // grid: ok the board's list
            }
            .defaultScrollAnchor(Snapshot.library?.atEnd == true ? .bottom : .top)
            // A new list in snapshot mode starts at its anchor, not where the last state's was scrolled.
            .id(Snapshot.library?.atEnd)
            .scrollIndicators(.hidden)
            .fadesOut()
            .focusable(interactions: .edit)
            .accessibilityLabel("Library")
            .focused($focused)
            .focusEffectDisabled()
            .onMoveCommand { direction in
                let items = groups.flatMap(\.items)
                guard !locked, renaming == nil, direction == .up || direction == .down, !items.isEmpty else { return }
                let at = items.firstIndex { $0.id == model.selection }
                choose(direction == .down ? at.map { min($0 + 1, items.count - 1) } ?? 0 : at.map { max($0 - 1, 0) } ?? items.count - 1, of: items, scroller)
            }
            .onKeyPress(phases: .down) { press in key(press, groups.flatMap(\.items), scroller) }
            // A search result opens the find bar without its focus: Escape closes it from the list too.
            .onExitCommand { model.finding = false }
            // Focus that came with Tab shows the ring at once.
            .onChange(of: focused) { byKeyboard = focused && NSApp.currentEvent?.type == .keyDown }
            // A project switch or move takes the row being renamed away, and with it the field that would end the rename.
            .onChange(of: model.library.map(\.id)) { if let renaming, !model.library.contains(where: { $0.id == renaming }) { self.renaming = nil } }
            // A row chosen from elsewhere (Show Original, a saved anonymized copy) comes into view.
            .onChange(of: model.selection) { if let id = model.selection { scroller.scrollTo(id) } }
            .onChange(of: model.renameRequests) {
                // Not a row the search hides: its field would never show, nor end.
                guard let item = model.item, model.canRename(item), groups.contains(where: { $0.items.contains { $0.id == item.id } }) else { return }
                scroller.scrollTo(item.id)
                renaming = item.id
            }
        }
        .onAppear {
            // A right-click or Control-click on a row opens its menu where the pointer is; SwiftUI has only the system's context menu.
            pointer.watch = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [pointer] event in
                guard event.type == .rightMouseDown || event.modifierFlags.contains(.control), let row = pointer.row, !locked else { return event }
                menu = (row, pointer.at)
                return nil
            }
        }
        .onDisappear { pointer.watch.map(NSEvent.removeMonitor) }
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
        .ownMenu(shownMenu?.item.displayTitle ?? "", isOpen: Binding { shownMenu != nil } set: { if !$0 { menu = nil } },
                 shownMenu.map { shown in
                     [MenuLine("Show in Finder") { model.showInFinder(shown.item) },
                      MenuLine("Move to Project", off: ProjectStore.shared.projects.list.count < 2, more: true) {
                          moving = (shown.item, CGPoint(x: shown.at.x + 180, y: shown.at.y + 30)) // grid: ok the board's place beside the line
                      },
                      .separator, MenuLine("Move to Trash") { model.moveToTrash(shown.item) }]
                 } ?? [],
                 at: MenuPlace(opener: .topLeading, menu: .topLeading, x: (shownMenu?.at.x ?? 0) - origin.x, y: (shownMenu?.at.y ?? 0) - origin.y), keys: false)
        .ownMenu("Move to Project", isOpen: Binding { shownMoving != nil } set: { if !$0 { moving = nil } },
                 shownMoving.map { shown in
                     ProjectStore.shared.projects.list.filter { $0.id != ProjectStore.shared.current.id }.map { project in
                         MenuLine(project.name) { model.move(shown.item, to: project.id) }
                     }
                 } ?? [], width: 180,
                 at: MenuPlace(opener: .topLeading, menu: .topLeading, x: (shownMoving?.at.x ?? 0) - origin.x, y: (shownMoving?.at.y ?? 0) - origin.y),
                 keys: false)
        .overlay {
            if ProjectStore.shared.unavailable {
                // The folder's own words are over the list (`FolderGone`).
            } else if model.library.isEmpty {
                // No board draws an empty library: the tray of `S-7-no-results` with the library's words.
                EmptyTray(icon: .waveform, title: "No recordings yet", line: "Record a meeting or drop an audio file on the window.", width: 190) // grid: ok three balanced lines in the tray
            } else if groups.isEmpty {
                EmptyTray(icon: .search, title: "No results for “\(query)”", line: "Check the spelling or try a new search.", width: 122) // grid: ok the board's balanced lines
            }
        }
        .overlay {
            // The current project's folder is gone (board `S-12-folder-missing`): no list, and the way to find it.
            if ProjectStore.shared.unavailable { FolderGone() }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                ProjectKey()
                SearchField(count: query.isEmpty ? 0 : groups.reduce(0) { $0 + $1.items.count }, locked: locked)
            }
            .overlay(alignment: .topLeading) { ProjectDropList().padding(.leading, 8).padding(.top, 38) } // grid: ok the board's menu under the key
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarFoot {
                Button { model.openPanel() } label: { FootLabel(title: "Transcribe File…", icon: .addFile) }
                    .disabled(locked || ProjectStore.shared.unavailable)
                    .help("Choose an audio or video file to transcribe (Command-O)")
                Button { model.showLibrary() } label: { FootLabel(title: "Show Library in Finder", icon: .folder) }
                    .help("Show Library in Finder (Shift-Command-L)")
            }
        }
    }

    /// Home, End, Return renames, letters choose the next title that starts with them.
    private func key(_ press: KeyPress, _ items: [LibraryItem], _ scroller: ScrollViewProxy) -> KeyPress.Result {
        // The rename field is in the list: its keys are its own.
        // Locked, only the file being transcribed takes a new title.
        guard !locked || press.key == .return, renaming == nil, !items.isEmpty, press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        let at = items.firstIndex { $0.id == model.selection }
        switch press.key {
        case .home: choose(0, of: items, scroller)
        case .end: choose(items.count - 1, of: items, scroller)
        case .return:
            guard let at, model.canRename(items[at]) else { return .ignored }
            renaming = items[at].id
        default:
            guard press.characters.count == 1, let letter = press.characters.first, !letter.isNewline,
                  letter.isLetter || letter.isNumber || letter.isPunctuation || letter.isSymbol || letter == " " else { return .ignored }
            let now = ProcessInfo.processInfo.systemUptime
            let typed = (now - pointer.typedAt < 1 ? pointer.typed : "") + press.characters
            guard typed != " " else { return .ignored }
            (pointer.typed, pointer.typedAt) = (typed, now)
            if let found = MenuKeys.find(typed, from: at, in: items.map(\.displayTitle)) { choose(found, of: items, scroller) }
        }
        return .handled
    }

    private func choose(_ index: Int, of items: [LibraryItem], _ scroller: ScrollViewProxy) {
        byKeyboard = true
        model.select(items[index].id)
        model.find(query)
        scroller.scrollTo(items[index].id)
    }

    /// The open row menu, or the board's (`S-7-row-menu`).
    private var shownMenu: (item: LibraryItem, at: CGPoint)? {
        if let menu { return menu }
        guard let made = Snapshot.library, let at = made.menuAt,
              let item = made.groups.flatMap(\.items).first(where: { made.looks[$0.id] == .menuOpen }) else { return nil }
        return (item, at)
    }

    private var shownMoving: (item: LibraryItem, at: CGPoint)? {
        if let moving { return moving }
        guard let at = Snapshot.movingAt, let shown = shownMenu else { return nil }
        return (shown.item, at)
    }

    private func row(_ item: LibraryItem, byDay: Bool) -> some View {
        let stage = model.stage(of: item)
        let look = Snapshot.library?.looks[item.id]
        let time = byDay ? Format.time(item.date) : LibraryGroups.day(item.date, calendar: .current)
        // Still recording: its length is not known yet. Transcribing (or waiting, a row only the boards draw), the row says how far instead.
        let running: Bool = switch stage {
        case .recording, .transcribing: true
        case .waiting: model.busy && item.id == model.selection
        default: false
        }
        let detail = [time, running ? nil : item.duration.map { Format.length($0) }].compactMap(\.self).joined(separator: " · ")
        let chosen = look.map { $0 != .hover && $0 != .menuOpen && $0 != .rename } ?? (model.selection == item.id)
        return LibraryCard(icon: Self.icon(of: stage, item), title: item.displayTitle,
                           detail: stage == .anonymized ? " · " + detail : detail,
                           status: stage == .anonymized ? stage.word : " · " + stage.word, statusFirst: stage == .anonymized,
                           chosen: chosen, live: stage == .recording, menuOpen: look == .menuOpen || menu?.item.id == item.id, ring: Self.ring(of: stage),
                           found: query, excerpt: query.isEmpty ? nil : LibrarySearch.excerpt(of: query, in: item.spoken, folded: item.spokenFolded),
                           renaming: renaming == item.id || look == .rename ? { renamed(item, $0) } : nil) {
            byKeyboard = false
            focused = true
            model.select(item.id)
            model.find(query)
        }
        // Its field can be written in while its file is transcribed.
        .disabled(locked && renaming != item.id)
        .help(item.displayTitle)
        // Onto a project under the key (S56-G5). Not a file: the window's own drop opens files.
        .onDrag {
            model.draggingRow = item
            return NSItemProvider(object: item.id as NSString)
        }
        // The ring follows the list's focus, not the row's: the rows are no stops of their own.
        .environment(\.forcedState, look == .hover ? .hover : look == .keyboard || focused && byKeyboard && chosen ? .focus : nil)
        .transformEnvironment(\.appearsActive) { if look == .background { $0 = false } }
        .onContinuousHover(coordinateSpace: .global) { phase in
            switch phase {
            case .active(let at): (pointer.row, pointer.at) = (item, at)
            case .ended: if pointer.row?.id == item.id { pointer.row = nil }
            }
        }
        // VoiceOver's Show Menu: the row's place is not known here, so near the top of the list.
        // shortcut: not under the row itself; a frame on each row cost the scroll its frames, measure first if it matters.
        .accessibilityAction(.showMenu) { if !locked { menu = (item, CGPoint(x: origin.x + 38, y: origin.y + 48)) } } // grid: ok near the list's top
    }

    /// The field's words are the new title (the page's title edit); nil was Escape. Focus goes back to the list.
    private func renamed(_ item: LibraryItem, _ words: String?) {
        renaming = nil
        focused = true
        if let words { model.rename(item, to: words) }
    }

    private static func icon(of stage: LibraryStage, _ item: LibraryItem) -> Glyph {
        switch stage {
        case .recording: .recording
        case .waiting: .waiting
        case .recorded: .waveform
        case .anonymized: .anonymized
        case .summarized: .summarized
        case .notTranscribed: .failed
        default: item.summarized ? .summarized : .transcript
        }
    }

    private static func ring(of stage: LibraryStage) -> LibraryCard.Progress? {
        switch stage {
        case .transcribing(let percent): .done(Double(percent ?? 0) / 100)
        case .summarizing: .spinning
        default: nil
        }
    }

    /// The search field, its clear key and the count of results. It takes the field's words to the list (`query`) after a pause in
    /// typing, at once when the field is emptied.
    private struct SearchField: View {
        let count: Int
        let locked: Bool
        @Environment(AppModel.self) private var model
        /// Longer than the gap between keys at 10 a second: the list is not rebuilt while someone types.
        static let pause = Duration.milliseconds(120)

        var body: some View {
            @Bindable var model = model
            VStack(alignment: .leading, spacing: 0) {
                Field("Search transcripts", text: $model.search, prompt: "Search transcripts", icon: .search, focusRequest: model.searchRequests)
                    // The board's search has focus; a snapshot's window has none to give.
                    .environment(\.forcedState, Snapshot.library?.query == nil ? nil : .focus)
                    .overlay(alignment: .trailing) {
                        if !model.search.isEmpty {
                            Button { model.search = "" } label: { GlyphImage(.clear, size: 12) }
                                .buttonStyle(KeyStyle(face: ClearFace()))
                                .padding(.trailing, 4) // grid: ok the board's place
                                .accessibilityLabel("Clear search")
                                // After the field it clears, not before.
                                .accessibilitySortPriority(-1)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .padding(EdgeInsets(top: 6, leading: 8, bottom: 8, trailing: 8)) // grid: ok the board's field
                    // As the board's: while the list is locked its results could not be opened.
                    .disabled(locked)
                if !model.shownSearch.isEmpty, count > 0 {
                    let words = count == 1 ? "1 result" : "\(count) results"
                    Typeset(words, .caption, Instrument.ink2)
                        .padding(EdgeInsets(top: 0, leading: 18, bottom: 2, trailing: 14)) // grid: ok the board's count
                        .onChange(of: words) { AccessibilityNotification.Announcement(words).post() }
                }
            }
            .task(id: model.search) {
                let words = model.search.trimmingCharacters(in: .whitespaces)
                // An emptied field shows the whole library at once; the next key cancels the wait.
                if !words.isEmpty { guard (try? await Task.sleep(for: Self.pause)) != nil else { return } }
                model.shownSearch = words
                Snapshot.listDrawn()
            }
        }
    }

    /// The board's empty tray (`S-7-no-results`), in the middle of the list.
    /// The tray with no cards in it (`.lb-none`).
    private struct EmptyTray: View {
        let icon: Glyph
        let title: String
        let line: String
        /// The board balances the line under the title.
        let width: CGFloat

        var body: some View {
            VStack(spacing: 6) { // grid: ok the board's gap
                GlyphImage(icon, size: 26)
                    .foregroundStyle(Instrument.ink2)
                    .frame(height: 30, alignment: .top) // grid: ok the board's line around the icon
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)
                Typeset(title, .emptyTitle, Instrument.ink)
                    .multilineTextAlignment(.center)
                Typeset(line, .body, Instrument.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: width)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 48) // grid: ok the list's 18 and the tray's 30
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Transcript

/// A speaker's lamp, lit while they speak. Its own view: the playing turn changes as the meeting plays, and the machine's
/// strips and fields would be made again each time.
private struct SpeakerLamp: View {
    @Environment(AppModel.self) private var model
    let speaker: String
    let width: CGFloat
    let color: Color

    var body: some View {
        // Nobody speaks before Play at 0:00 (the board's `now`).
        let on = model.currentTurn.flatMap { model.turns.indices.contains($0) ? model.turns[$0].speaker : nil } == speaker
        Lamp(on: on, width: width, color: color, speaker: true, name: on ? "Speaking now" : "Not speaking")
    }
}

/// The speakers found in the recording: a name field, their share of the talking, and a way to hear them.
/// The machine (`S-4-transcript`, `-five-speakers`, `-eight-speakers`): per speaker the lamp (lit while they speak), the name as a field
/// (a name another speaker has merges them, as the Markdown reads back), when they speak with the playhead, how much, their first words
/// and Play. One to three speakers two lines each; from four one line each. At most `height` high: then its list scrolls.
struct Machine: View {
    @Environment(AppModel.self) private var model
    let height: CGFloat

    var body: some View {
        let speakers = model.speakers, turns = model.turns
        let few = speakers.count <= 3
        let lanes = turns.map { (start: $0.start, speaker: speakers.firstIndex(of: $0.speaker) ?? 0) }
        let length = model.duration ?? turns.last.map { $0.start + 1 } ?? 1
        let share = Transcript.talkShare(turns, length: model.duration)
        let (row, gap): (CGFloat, CGFloat) = few ? (81, 15) : (32, 6) // grid: ok the board's `.ch` and `.chs`
        let list = CGFloat(speakers.count) * row + CGFloat(max(0, speakers.count - 1)) * gap
        VStack(alignment: .leading, spacing: 13) { // grid: ok the board's `.body`
            HStack(spacing: 0) {
                Typeset("Speakers ", .bodyTitle, Instrument.ink)
                Typeset("\(speakers.count)", .bodyTitleCount, Instrument.ink2)
                Spacer(minLength: 0)
                Grille()
            }
            .frame(height: 22) // grid: ok the board's title
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Speakers \(speakers.count)")
            .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: gap) {
                    ForEach(Array(speakers.enumerated()), id: \.element) { n, speaker in
                        let name = model.displayName(speaker)
                        let lamp = SpeakerLamp(speaker: speaker, width: few ? 20 : 18, color: Instrument.c[n % Instrument.c.count]) // grid: ok the board's lamp
                        let field = Field("Name of speaker \(n + 1)", text: Binding(
                            get: { model.names[speaker] ?? speaker },
                            set: {
                                model.names[speaker] = $0
                                model.namesChanged = true
                            }), onCommit: model.commitNames)
                            .help("Give two speakers the same name to merge them")
                        let strip = Strip(turns: lanes, length: length, speaker: n, label: "When \(name) speaks")
                        let first = turns.first { $0.speaker == speaker }
                        let play = Button {
                            model.follow = Follow()
                            let next = length >= SpeakerDisc.long ? Follow.next(turns: lanes, speaker: n, after: model.currentTime) : nil
                            model.play(from: next ?? first?.start ?? 0)
                        } label: { KeyLabel("Play \(name)", icon: .play, iconSize: 11) }
                            .buttonStyle(.key(.small, square: true))
                            .disabled(model.file == nil)
                            .help(first?.text ?? "")
                        let part = Int(((share[speaker] ?? 0) * 100).rounded())
                        if few {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(spacing: 7) { lamp; field; play } // grid: ok the board's `.ln`
                                HStack(spacing: 7) { // grid: ok the board's `.ln`
                                    strip
                                    Typeset("Talks \(part) %", .share, Instrument.ink2).frame(width: 64, alignment: .trailing) // grid: ok the board's `.pc`
                                }
                                .padding(.top, 8) // grid: ok the board's `.in2`
                                .padding(.leading, 27) // grid: ok the board's `.in2`
                                Typeset(first?.text ?? "", .bodyDigits, Instrument.ink2)
                                    .lineLimit(1)
                                    .padding(.top, 5) // grid: ok the board's `.wds`
                                    .padding(.leading, 27) // grid: ok the board's `.wds`
                            }
                        } else {
                            HStack(spacing: 7) { // grid: ok the board's `.ln`
                                lamp
                                field.frame(width: 104) // grid: ok the board's `.many .field`
                                strip
                                Typeset("\(part) %", .share, Instrument.ink2).frame(width: 32, alignment: .trailing) // grid: ok the board's `.many .pc`
                                play
                            }
                        }
                    }
                }
                .padding(EdgeInsets(top: 4, leading: 18, bottom: 6, trailing: 18)) // grid: ok room for the keys' walls, as the board's `.chs`
            }
            .scrollDisabled(list <= height - 140)
            // As high as the list, at most what the rest of the body leaves of `height`.
            .frame(height: max(0, min(list, height - 140)) + 10) // grid: ok the body's other parts and the list's room
            .padding(.vertical, -4) // grid: ok the board's `.chs`
            .padding(.horizontal, -18) // grid: ok the board's `.chs`
            Groove().padding(.horizontal, -18) // grid: ok the board's `.groove`
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                // Today's card until S34 builds the machine's other faces.
                Button { model.preparing = true } label: { KeyLabel("Transcribe Again…") }
                    .buttonStyle(.key(.small))
                    .disabled(model.file == nil || model.busy || model.recordingStarted != nil)
            }
            .frame(minHeight: 31, alignment: .top) // grid: ok the board's `.foot`
        }
        .padding([.horizontal, .top], 18) // grid: ok the board's `.body`
        .padding(.bottom, 26) // grid: ok the board's `.body`, its wall in it
        .slab(.machine)
    }

    /// The perforation at the title's right: holes with a light lip under each.
    private struct Grille: View {
        var body: some View {
            Canvas { context, _ in
                for row in 0..<3 {
                    for column in 0..<11 {
                        for (dy, color) in [(1.0, Instrument.holeLip), (0, Instrument.hole)] {
                            let center = CGPoint(x: 3.5 + 7 * Double(column), y: 3.5 + 7 * Double(row) + dy)
                            context.fill(Path(ellipseIn: CGRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4)),
                                         with: .radialGradient(Gradient(stops: [.init(color: color, location: 0.75), .init(color: color.opacity(0), location: 1)]),
                                                               center: center, startRadius: 0, endRadius: 2))
                        }
                    }
                }
            }
            .frame(width: 77, height: 21) // grid: ok the board's `.perf`
            .accessibilityHidden(true)
        }
    }

    /// A speaker's strip in its glass slot, with the playhead.
    private struct Strip: View {
        let turns: [(start: Double, speaker: Int)]
        let length: Double
        let speaker: Int
        let label: String

        var body: some View {
            // A long meeting's bars stand in a taller slot (the board's `.slot:has(.lmt)`).
            let long = length >= SpeakerDisc.long, high: CGFloat = long ? 28 : 18 // grid: ok the board's `.slot`
            LaneView(turns: turns, length: length, speaker: speaker, label: label)
                .padding(.vertical, long ? 5 : 4) // grid: ok the board's `.slot`
                .padding(.horizontal, 5) // grid: ok the board's `.slot`
                .frame(maxWidth: .infinity)
                .frame(height: high)
                .overlay(alignment: .topLeading) {
                    GeometryReader { Playhead(length: length, width: $0.size.width, height: high - 6) }
                        .accessibilityHidden(true)
                }
                .background {
                    Canvas { context, size in
                        let box = CGRect(origin: .zero, size: size), corners = Corners(all: 7)
                        context.fill(corners.path(in: box.offsetBy(dx: 0, dy: 1)), with: .color(Instrument.lip))
                        context.fill(corners.path(in: box), with: .style(Instrument.glass))
                    }
                    .accessibilityHidden(true)
                }
        }
    }

    /// The only part of a strip that reads the time, so the rest is not drawn again each step.
    private struct Playhead: View {
        let length: Double
        let width: CGFloat
        let height: CGFloat
        @Environment(AppModel.self) private var model
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.displayScale) private var pixels

        var body: some View {
            let played = min(1, max(0, model.currentTime / length))
            // On the pixel, as the board's mark: between two, the bars beside it show through.
            SlidingMark(x: ((4 + played * (width - 10)) * pixels).rounded() / pixels, size: CGSize(width: 2, height: height), corner: 1, color: Instrument.gc, // grid: ok the board's playhead
                        animated: Move.follow.animation(reduceMotion: reduceMotion) != nil)
                .frame(height: height)
                .offset(y: 3) // grid: ok the board's playhead
        }
    }
}

/// The transcript's disc beside the paper (`.side1 .well` on `S-4-transcript`): who speaks when, from the turns and the file's loudness,
/// turned to the playhead, and its arm. Made off the main thread when the turns, the speakers or the file change; it turns as a layer.
private struct TranscriptDisc: View {
    @Environment(AppModel.self) private var model
    @State private var disc = SpeakerDisc(turns: [], length: 0)
    @State private var loudness: (file: URL, values: FileLoudness)?

    private struct Source: Hashable {
        let starts: [Double], speakers: [Int], length: Double, file: URL?
    }

    var body: some View {
        let speakers = model.speakers
        let length = model.duration ?? model.turns.last.map { $0.start + 1 } ?? 1
        let source = Source(starts: model.turns.map(\.start), speakers: model.turns.map { speakers.firstIndex(of: $0.speaker) ?? 0 },
                            length: length, file: model.file)
        ZStack {
            Turned(disc: disc, length: length)
            SpeakerArm()
        }
        .task(id: source) { await make(source) }
    }

    /// The only part that reads the time, so the turns are not read again each step.
    private struct Turned: View {
        let disc: SpeakerDisc
        let length: Double
        @Environment(AppModel.self) private var model

        var body: some View {
            SpeakerDiscView(disc: disc, turn: .degrees(360 * model.currentTime / max(1, length)),
                            label: "Recording, \(Transcript.clock(model.currentTime)) of \(Transcript.clock(length))")
        }
    }

    private func make(_ source: Source) async {
        // Snapshots show the boards' made-up voice; so does a transcript whose recording cannot be read.
        if Snapshot.voice == nil, let file = source.file, loudness?.file != file, let values = try? await FileLoudness.read(file) {
            loudness = (file, values)
        }
        let values = Snapshot.voice == nil ? loudness.flatMap { $0.file == source.file ? $0.values : nil } : nil
        let made = await Task.detached(priority: .userInitiated) {
            SpeakerDisc(turns: zip(source.starts, source.speakers).map { (start: $0, speaker: $1) }, length: source.length,
                        loudness: values.map { values in { t in max(values.outer(at: t / source.length), values.inner(at: t / source.length)) } })
        }.value
        guard !Task.isCancelled else { return }
        disc = made
    }
}

/// The open transcript on the paper (boards `S-4-transcript`, `S-4-starred-only`, `S-4-no-starred-turns`): title, meta, summary, the rule,
/// and the turns in a 600 pt column, 48 from the paper's left. The paper is as high as the stage and as wide as SPEC.md "Window sizes" says.
struct TranscriptView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.frozenAt) private var frozenAt
    /// The turn at the top of the page (nil above the turns): a long meeting follows the playback.
    @State private var top: Int?
    @State private var scrolled = false
    /// With Starred on, the page's "Transcript" row has scrolled under the running head.
    @State private var transcriptUnder = false
    /// From the page's own scroll until it has landed; any other move is the owner's (wheel, keys, scroller, VoiceOver).
    /// `aims` counts them, so an old one's end does not end a newer one.
    @State private var aiming = false
    @State private var aims = 0
    /// The transcript this page shows. A page that is leaving no longer moves the next one's follow.
    let url: URL?
    /// The running head cuts the turn at the top of the page: it starts 32 under the paper's top (`.lm-cut`).
    nonisolated static let cut: CGFloat = 32

    var body: some View {
        GeometryReader { proxy in
            let stage = StageSize(width: proxy.size.width, height: proxy.size.height)
            let speakers = model.showingSpeakers
            // 1 beside the machine, 0 as wide as the stage allows. A snapshot of the Speakers latch's press stops on its way (`togglePanel`).
            let beside = stage.small ? 0 : Snapshot.togglesSpeakers ? frozenAt.map { 1 - MotionCurve.out.progress(at: $0, duration: Move.speakers.ms) } ?? 0 : speakers ? 1 : 0
            let paper = stage.width - 74 - (stage.width - 74 - stage.paper) * beside
            // SPEC.md "Window sizes": the transcript disc, under the paper's right edge; a sliver while the machine is hidden or over the paper.
            let disc = stage.small ? 286 : 286 * min((stage.width - stage.paper) / 314, stage.height / 680)
            ZStack(alignment: .topLeading) {
                TranscriptDisc()
                    .frame(width: disc, height: disc)
                    .offset(x: paper - disc * (226 - 108 * beside) / 286, y: 26) // grid: ok SPEC.md "Window sizes" places the disc; the board scales it from its top left, 26 down
                    .animation(model.arrived ? nil : Move.speakers.animation(reduceMotion: reduceMotion), value: speakers)
                // The board hides the paper's scroll bar; its arrows had no names. Keys, trackpad and VoiceOver still scroll.
                // A reader scrolls once; a `scrollPosition` binding is applied again on later updates and pulled the owner's page back.
                ScrollViewReader { reader in
                    ScrollView { page(height: proxy.size.height, width: paper) }
                        .scrollIndicators(.never)
                        .contentMargins(.top, Self.cut, for: .scrollContent)
                        .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.99) { shown in
                            top = shown.min()
                            if model.follow.away != nil { owner() }
                        }
                        // Offset (width) and height in one: the lazy stack measuring rows changes the height, a scroll the offset.
                        .onScrollGeometryChange(for: CGSize.self) { CGSize(width: $0.contentOffset.y + $0.contentInsets.top, height: $0.contentSize.height) } action: { old, new in
                            scrolled = new.width > 1
                            if abs(new.width - old.width) > 0.5, !aiming {
                                owner()
                            } else if new.height != old.height {
                                // It guessed the height of rows it had not laid out; now it knows them, the page aims again.
                                follow(reader, again: true)
                            }
                        }
                        .background { PlayingTurn { follow(reader) } }
                        .onChange(of: model.follow) { follow(reader) }
                        .onChange(of: model.starredOnly) { follow(reader, toggled: true) }
                        .onAppear { follow(reader, toggled: true) }
                        // Also when the page appears: a library search's result opens at its match.
                        .task(id: model.findJumps) { jump(reader) }
                        // A closing page empties at once: a scrolled page that animated back to its top while it faded out stayed in the window, unseen.
                        .transaction(value: model.markdownURL) { $0.animation = nil }
                }
                    .frame(width: paper)
                    .frame(maxHeight: .infinity)
                    .paper()
                    .overlay(alignment: .topTrailing) {
                        // Under the running head while it shows.
                        if model.finding { FindBar().padding(.top, long && scrolled ? 60 : 12).padding(.trailing, 16) } // grid: ok over the paper's corner
                    }
                    // Tab reads the whole paper, then the machine: not by height across both while the page scrolls.
                    .focusSection()
                    .overlay(alignment: .trailing) { PaperCast().offset(x: 16) } // grid: ok the cast lies right of the paper
                    // A click on empty paper ends editing, which saves the turn.
                    .onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) }
                    .arriving(.paperIn, x: -70, on: model.arrived)
                    // A transcript that arrives moves its parts, not the layout.
                    .animation(model.arrived ? nil : Move.speakers.animation(reduceMotion: reduceMotion), value: speakers)
                if speakers {
                    Machine(height: stage.height - 40)
                        .focusSection()
                        // One layer that fades, as CSS's opacity: SwiftUI fades each layer, and a key's cap showed through its wall.
                        .compositingGroup()
                        .arriving(.machineIn, y: 18, fades: true, on: model.arrived)
                        .frame(width: stage.small ? 342 : min(380, stage.width - stage.paper + 28)) // grid: ok SPEC.md "Window sizes": the machine
                        .padding([.trailing, .bottom], 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
        }
        .background(Instrument.plate)
    }

    private var long: Bool { (model.duration ?? 0) >= SpeakerDisc.long }

    /// Scroll targets besides the turns: the page's top, and 34 above the starred turns (under the head, as the board's `.lm-head` margin).
    private static let pageTop = -1, starredTop = -2

    /// Following, the page shows the playing turn fourth, at once (SPEC.md "Motion"); away, it stays where the owner put it.
    /// The title pressed, it shows its top; Starred pressed, the first starred turn under the head.
    private func follow(_ reader: ScrollViewProxy, again: Bool = false, toggled: Bool = false) {
        guard long, url == model.markdownURL else { return }
        if model.follow.top || model.starredOnly {
            guard again ? aiming : model.follow.top ? scrolled : toggled else { return }
            aim(reader, at: model.follow.top ? Self.pageTop : Self.starredTop)
            return
        }
        guard let playing = model.currentTurn, !again || model.follow.away == nil && aiming else { return }
        let first = model.follow.first(playing: playing)
        guard again || first != top else { return }
        aim(reader, at: first) { model.follow.away == nil && top != first }
    }

    /// The lazy stack corrects itself within 250 ms. A page not where it aimed by then (`moved`) was moved by the owner meanwhile.
    /// The top and the starred turns are aimed once more then: after a long jump the first aim used rows' guessed heights.
    private func aim(_ reader: ScrollViewProxy, at target: Int, anchor: UnitPoint = .top, settle: Bool = false, moved: @escaping () -> Bool = { false }) {
        aiming = true
        aims += 1
        // A turn is below the title: the page is scrolled, also when it was there already and reports no move.
        scrolled = target != Self.pageTop
        reader.scrollTo(target, anchor: anchor)
        Task { [aims] in
            try? await Task.sleep(for: .milliseconds(250))
            guard aims == self.aims else { return }
            if target < 0 || settle { reader.scrollTo(target, anchor: anchor) }
            aiming = false
            if moved() { owner() }
        }
    }

    /// Find in Transcript: the current match a third down the page; in a long meeting fourth, as the playing turn, where the
    /// model's follow keeps it.
    private func jump(_ reader: ScrollViewProxy) {
        guard let match = model.currentMatch else { return }
        if long { aim(reader, at: Follow.fourth(match.turn), settle: true) } else { aim(reader, at: match.turn, anchor: UnitPoint(x: 0, y: 0.3), settle: true) }
    }

    /// Only the owner's scroll (wheel, keys, scroller, VoiceOver) stops following; the page's own never does.
    private func owner() {
        guard long, url == model.markdownURL, !model.starredOnly, let top, model.follow.away != top || model.follow.top else { return }
        model.follow = Follow(away: top)
    }

    /// `height`: the paper's. A long meeting's last turns can come up under the head, with blank paper below them, as on the board.
    private func page(height: CGFloat, width: CGFloat) -> some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0).id(Self.pageTop)
            // Wraps: a one-line field kept the width of a long title ("Recording 2026-11-08 09.40.18"), cut it off,
            // and pushed the sidebar and the speakers out of a small window when switching to this transcript.
            PageTitle(style: .title)
                .help("Click to rename")
                .padding(.top, 40 - Self.cut) // grid: ok the board's 40 with the content margin
            Typeset(metadata, .bodyDigits, Instrument.ink2)
                .padding(.top, 4)
            if model.isAnonymized {
                // Not on the boards yet (S31): today's line.
                HStack {
                    Label("Anonymized", systemImage: "text.redaction")
                        .foregroundStyle(Paper.ink2)
                    Spacer()
                    if let original = model.original {
                        Button("Show Original") { model.select(original.id) }
                            .disabled(model.busy)
                            .buttonStyle(.textLink)
                            .fontWeight(.medium)
                    }
                }
                .font(.system(size: 13, design: .rounded))
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Paper.rule))
                .padding(.top, Space.lg)
            }
            summary
                .padding(.top, 16)
            FixesNote()
            Instrument.separator.frame(height: 1)
                .padding(.top, 18) // grid: ok the board's rule
                .accessibilityHidden(true)
            ZStack {
                // Under the running head, the head's Starred stands for it (the board has no such row there).
                if !(long && transcriptUnder) {
                    head("Transcript") {
                        // The running head has its own while it shows: one control of the name.
                        if long && scrolled { StarredOnly().accessibilityHidden(true).focusable(false) } else { StarredOnly() }
                    }
                }
                // 10 down the row, 34 above the turns: where the starred turns are aimed, 66 under the paper's top as under the head.
                Color.clear.frame(width: 0, height: 8).id(Self.starredTop) // grid: ok the board's head
            }
            .frame(maxWidth: .infinity, minHeight: 28) // grid: ok the board's head
            // The running head lies in the page after its title, so VoiceOver and Tab meet title, head, turns; it is drawn at the
            // paper's top and over the turns, moved there as the page scrolls, as the board's sticky `.lm-head`.
            .overlay(alignment: .topLeading) {
                if long, scrolled {
                    RunningHead { model.showTop() }
                        .frame(width: width)
                        // From the paper's left edge (the page's 48 inset) and top.
                        .visualEffect { content, proxy in content.offset(x: -48, y: -proxy.frame(in: .scrollView).minY - TranscriptView.cut) } // grid: ok sticky, as CSS
                }
            }
            // Only with Starred on: a change of state while the page follows made the lazy stack move the page under its own aim.
            .onGeometryChange(for: Bool.self) { [starred = long && model.starredOnly] in starred && $0.frame(in: .scrollView).minY + Self.cut < 48 } action: { transcriptUnder = $0 } // grid: ok the head's foot
            .padding(.top, 12)
            .zIndex(1)
            TurnList(long: long)
                .padding(.top, 16)
        }
        // 600, narrower in a Small window's paper (`S-10-small-transcript`: the board's `.txt{width:auto}`).
        .frame(maxWidth: 600, alignment: .leading) // grid: ok the board's column
        .arriving(.textIn, fades: true, on: model.arrived)
        .padding(.horizontal, 48)
        .padding(.bottom, long ? max(40, height - 66) : 40) // grid: ok the board's 40, and the head's 66
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A label and the printed control at its right, as `.spread` on the boards.
    private func head(_ title: String, height: CGFloat = 28, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 0) {
            Typeset(title, .label, Instrument.ink2)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing()
        }
        .frame(height: height)
    }

    private var metadata: String {
        let speakers = model.speakers.count
        return [model.duration.map { Format.length($0, exact: true) },
                Language.english(model.language),
                speakers == 1 ? "1 speaker" : "\(speakers) speakers"].compactMap(\.self).joined(separator: " · ")
    }

    private var summary: some View {
        let empty = !model.summarizing && model.summaryError == nil && model.summary.isEmpty
        let copies = !model.busy && !model.summarizing && model.summaryError == nil && !model.summary.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            // As high as its label when no Copy stands beside it (`S-5-*`). None over Summarize: there is no summary yet.
            if !empty {
                head("Summary", height: copies ? 28 : 18) { // grid: ok the board's label and printed control
                    if copies {
                        CopyKey(name: "Copy Summary") { model.copy(model.summary) }
                            .help("Copy the summary")
                    }
                }
            }
            if model.summarizing {
                // Summarize turns into its own progress, in the same place (`S-5-summarizing`).
                HStack(spacing: 8) { // grid: ok the board's spin
                    Lamp(on: false)
                    Typeset("Summarizing…", .key, Instrument.ink2)
                }
                .frame(minHeight: 28) // grid: ok the board's spin
                .padding(.top, 4)
                .accessibilityElement(children: .combine)
            } else if let failure = model.summaryError {
                // In the summary's place, not an alert (S10-D2; `S-5-summary-failed`).
                VStack(alignment: .leading, spacing: 0) {
                    Typeset(failure.failureReason ?? failure.errorDescription ?? "", .body, Instrument.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let fix = failure.recoverySuggestion {
                        CodeWords(text: fix).padding(.top, 3) // grid: ok the board's fix
                    }
                    Button { Task { await model.summarize() } } label: { KeyLabel("Try Again") }
                        .buttonStyle(.key(.small))
                        .disabled(model.busy || model.summarizingURL != nil)
                        .padding(.top, 10) // grid: ok the board's fix
                }
                .padding(.top, 4)
                .textSelection(.enabled)
            } else if model.summary.isEmpty {
                // The key is the empty state: nothing to read yet, one thing to do (`S-5-no-summary`).
                Button { Task { await model.summarize() } } label: { KeyLabel("Summarize") }
                    .buttonStyle(.key(.small))
                    // One summary at a time: another transcript's may be on its way.
                    .disabled(model.busy || model.summarizingURL != nil)
                    .help("Write a short summary with the local model (Shift-Command-R)")
            } else {
                SummaryText(markdown: model.summary)
                    .padding(.top, 6) // grid: ok the board's list
            }
        }
    }
}

/// A long meeting's running head (`.lm-head`) over the paper, once it is scrolled: the title (to the top), the key back to the
/// playing turn, and Starred, in the page's column.
private struct RunningHead: View {
    @Environment(AppModel.self) private var model
    let up: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) { // grid: ok the board's head
                Button(action: up) { Typeset(model.title, .label, Instrument.ink).lineLimit(1) }
                    .buttonStyle(.printed(height: 26)) // grid: ok the board's `.lm-ttl`
                    .padding(.leading, -8) // grid: ok the board's place: the words on the column's edge
                    .accessibilityLabel("\(model.title), to the top")
                    .help("Go to the top (Option-Command-Up Arrow)")
                Spacer(minLength: 0)
                if let key = backKey { BackKey(playing: key.playing, back: key.back) }
                StarredOnly()
            }
            .frame(maxWidth: 600) // grid: ok the board's column
            .padding(.horizontal, 48) // grid: ok the board's column
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 47) // grid: ok the board's head
            Instrument.separator.frame(height: 1).padding(.leading, 8) // grid: ok the board's head starts past the paper's shade
        }
        .background(Instrument.sheet.padding(.leading, 8)) // grid: ok the board's head starts past the paper's shade
        // One group: VoiceOver kept Starred's own toggle (its representation) after the turns.
        .accessibilityElement(children: .contain)
    }

    /// The key back to the playing turn: off the page the owner scrolled to (`lmGone`, with its arrow), or hidden by Starred (`lmHid`, none).
    private var backKey: (playing: Int, back: Follow.Back?)? {
        guard let playing = model.currentTurn else { return nil }
        if model.starredOnly { return model.turns.indices.contains(playing) && !model.turns[playing].starred ? (playing, nil) : nil }
        return model.follow.back(playing: playing).map { (playing, $0) }
    }
}

/// Starred: only the starred turns (`.pr[aria-pressed]`), on the paper and in the running head.
private struct StarredOnly: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let stars = model.turns.count(where: \.starred)
        Toggle(isOn: $model.starredOnly) { KeyLabel(stars == 0 ? "Starred" : "Starred \(stars)") }
            .toggleStyle(.printedStar)
            .accessibilityLabel("Starred Only")
            .accessibilityValue(stars == 0 ? "" : "\(stars) starred")
            .help("Show only the starred turns (Option-Command-S)")
    }
}

/// Find in Transcript (Command-F), over the paper's top right: the words, which match of how many, back and on, and Done.
/// Return goes on, Escape closes it.
private struct FindBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let count = model.matches.count
        let words = model.findText.trimmingCharacters(in: .whitespaces).isEmpty ? "" : count == 0 ? "No results" : "\(min(model.findAt, count - 1) + 1) of \(count)"
        HStack(spacing: 8) { // grid: ok a key's gap
            Field("Find in transcript", text: $model.findText, prompt: "Find in transcript", icon: .search, focusRequest: model.findRequests)
                .onSubmit { model.findStep(1) }
                .frame(minWidth: 120, maxWidth: 200) // grid: ok the field gives way in a small window
            Typeset(words, .bodyDigits, Instrument.ink2)
                .lineLimit(1)
                .frame(minWidth: 72, alignment: .leading) // grid: ok room for "No results"
                .fixedSize(horizontal: true, vertical: false)
                .onChange(of: words) { if !words.isEmpty { AccessibilityNotification.Announcement(words).post() } }
            Button { model.findStep(-1) } label: { KeyLabel("Previous Match", icon: .up, iconSize: 12) }
                .buttonStyle(.key(.small, square: true))
                .disabled(count == 0)
                .help("Previous match (Shift-Command-G)")
            Button { model.findStep(1) } label: { KeyLabel("Next Match", icon: .down, iconSize: 12) }
                .buttonStyle(.key(.small, square: true))
                .disabled(count == 0)
                .help("Next match (Command-G)")
            Button { model.finding = false } label: { KeyLabel("Done") }
                .buttonStyle(.key(.small))
                .help("Close the find bar (Escape)")
        }
        .padding(8) // grid: ok the slab's edge
        .slab(.menu)
        .onExitCommand { model.finding = false }
    }
}

/// "↑ 31:49 Alva": the playing turn is off the page the owner scrolled to; pressed, the page follows again.
private struct BackKey: View {
    @Environment(AppModel.self) private var model
    let playing: Int
    let back: Follow.Back?

    var body: some View {
        let now = "\(Format.clock(model.currentTime)) \(model.turns.indices.contains(playing) ? model.displayName(model.turns[playing].speaker) : "")"
        Button { model.showPlayingTurn() } label: {
            HStack(spacing: 7) { // grid: ok the board's gap
                Circle().fill(Instrument.lamp).frame(width: 8, height: 8) // grid: ok the board's dot
                if let back { GlyphImage(back == .up ? .up : .down, size: 12).foregroundStyle(Instrument.ink) }
                Typeset(now, .keyDigits, Instrument.ink)
            }
        }
        .buttonStyle(.key(.small))
        .accessibilityLabel("Show the playing turn, \(now)")
        .help("Go to the playing turn and follow it (Option-Command-L)")
    }
}

/// One turn: name and time in the 108 pt margin, the star at its right, the editable text beside it in 490, lit while it plays.
/// Tells when the playing turn changes. Its own view, so that a new turn redraws this, not the whole page.
private struct PlayingTurn: View {
    @Environment(AppModel.self) private var model
    let changed: () -> Void

    var body: some View { Color.clear.onChange(of: model.currentTurn) { changed() } }
}

/// The page's turns. Its own view: the page redraws as it scrolls and aims, and the list of 600 turns must not redraw with it.
private struct TurnList: View {
    @Environment(AppModel.self) private var model
    let long: Bool

    @ViewBuilder
    var body: some View {
        let speakers = model.speakers
        // Filtered turns keep their position in `model.turns`, which TurnRow edits by.
        let shown = Array(model.turns.enumerated()).filter { !model.starredOnly || $0.element.starred }
        if shown.isEmpty {
            // In the text column, and the way back: the filter's own state, not a lesson.
            HStack(spacing: 0) {
                Typeset("No starred turns", .bodyDigits, Instrument.ink2)
                    .padding(.trailing, 3.57) // grid: ok a space at 13 pt
                Button { model.starredOnly = false } label: { Typeset("Show All", .body, Instrument.blue) }
                    .buttonStyle(.printedLink)
            }
            .padding(.leading, 113) // grid: ok the board's place: the text's own inset past the margin
        } else {
            let last = shown.last?.offset
            // A long meeting: a turn by the same speaker as the one before shows no name, 6 under it (`lm-same`).
            // Of the turns this list was made from: the rows are made later, when the model may hold another transcript's.
            let turns = model.turns, starredOnly = model.starredOnly
            let same = { (index: Int) in long && !starredOnly && index > 0 && index < turns.count && turns[index - 1].speaker == turns[index].speaker }
            // Read here and passed in: a row that read it would redraw, with every other row on the page, at each new playing turn.
            let playing = model.currentTurn
            // Find in Transcript's matches, by turn.
            let matches = model.matches, now = model.currentMatch, flash = model.findFlash
            let marks = Dictionary(grouping: matches, by: \.turn)
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(shown, id: \.offset) { index, turn in
                    TurnRow(index: index, turn: turn, color: Instrument.c[(speakers.firstIndex(of: turn.speaker) ?? 0) % Instrument.c.count],
                            long: long, same: same(index), current: playing == index,
                            marks: marks[index]?.map(\.range) ?? [], now: now?.turn == index ? now?.range : nil, flash: flash && now?.turn == index)
                        // Under the turn, so that the page aims at the turn's own top.
                        .padding(.bottom, index == last ? 0 : same(index + 1) ? 6 : 14) // grid: ok the board's turns
                }
            }
            // Its own rows for Starred: the heights it knew from all turns (another gap under a row) moved the page after it landed.
            .id(model.starredOnly ? "starred" : "all") // not a Bool: the reader took `false` for turn 0
            .scrollTargetLayout()
        }
    }
}

struct TurnRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var editing = false
    /// Nil when not editing. `from` is the text when typing started: rows are reused across transcripts.
    @State private var draft: (from: String, text: String)?
    @State private var hovering = false
    @State private var choosingSpeaker = false
    @FocusState private var nameFocused: Bool
    let index: Int
    let turn: Turn
    let color: Color
    /// A long meeting: the margin stays under the running head while its turn scrolls under it (`.lm-doc .turn .in`, sticky).
    var long = false
    /// By the same speaker as the turn before: no name, the time 4 down (`lm-same`), until the turn is the one under the head (`lm-cut`).
    var same = false
    /// The playing turn, lit.
    var current = false
    /// Find in Transcript: where its words stand in the text, the current match, and whether that one flashes.
    var marks: [Range<String.Index>] = []
    var now: Range<String.Index>?
    var flash = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            margin
            VStack(alignment: .leading, spacing: 8) { // grid: ok a key's gap
                text
                // The index first: every other row then reads only `offer`, not every turn's text.
                if !editing, model.offer?.index == index, let offer = model.currentOffer { EditOfferRow(offer: offer) }
            }
        }
        // Each layer of the margin is as high as the turn, to know how far it may stay.
        .fixedSize(horizontal: false, vertical: long)
        .onHover { hovering = $0 && Snapshot.followsPointer }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var margin: some View {
        let same = same, sticky = long, shown = hovering || nameFocused
        return ZStack(alignment: .topLeading) {
            Button { choosingSpeaker = true } label: { Typeset(model.displayName(turn.speaker), .label, color).lineLimit(1) }
                .buttonStyle(.printedLink)
                .focused($nameFocused)
                .ownMenu("Speaker", isOpen: $choosingSpeaker,
                         model.speakers.map { speaker in .init(model.displayName(speaker)) { model.reassign(at: index, to: speaker) } }
                            + [.separator, .init("New Speaker") { model.reassign(at: index, to: model.newSpeaker) }],
                         // The board's place: over the name's foot, its words under the name's.
                         at: MenuPlace(opener: .topLeading, menu: .topLeading, x: -4, y: 15)) // grid: ok the board's place
                .onReceive(Snapshot.opensMenu) { choosingSpeaker = $0.object as? String == "Speaker \(index)" }
                .help("Change who said this")
                // One name per control: each turn has its own speaker key and star.
                .accessibilityLabel("\(model.displayName(turn.speaker)), speaker at \(Format.clock(turn.start))")
                .layer(sticky) { place in place.cut || !same ? (place.pin, 1) : (-18, shown ? 1 : 0) } // grid: ok the board's `lm-nm`
            // Without audio the time is still worth reading, so it stays text at full contrast, not a dimmed button.
            Group {
                if model.file == nil {
                    Typeset(Format.clock(turn.start), .time, Instrument.ink2)
                } else {
                    Button { model.play(from: turn.start) } label: { Typeset(Format.clock(turn.start), .time, Instrument.blue) }
                        .buttonStyle(.printedLink)
                        .accessibilityLabel("Play from \(Format.clock(turn.start))")
                        .help("Play from here")
                }
            }
            // The board's time sits on the line of the name's 13/18 text; by the same speaker, 4 under the turn's top.
            .padding(.top, 1.8) // grid: ok the board's place
            .frame(height: 18, alignment: .top) // grid: ok the board's line
            .padding(.top, same ? 2.2 : 18) // grid: ok the board's place
            .layer(sticky) { place in (same ? place.cut ? place.pin + 15.8 : 0 : place.pin, 1) } // grid: ok the board's place
            Color.clear.frame(width: 108, height: 0) // grid: ok the board's margin
                .overlay(alignment: .topTrailing) {
                    Toggle(Turn.starAction(starred: turn.starred), isOn: Binding(get: { turn.starred },
                                                                                  set: { _ in model.toggleStar(at: index, undoManager: undoManager) }))
                        .toggleStyle(.star(shown: hovering))
                        .accessibilityLabel("\(Turn.starAction(starred: turn.starred)), \(Format.clock(turn.start))")
                        .help(turn.starred ? "Remove the star" : "Star this turn")
                        .padding(.trailing, 8).offset(y: same ? -2 : -5) // grid: ok the board's place
                }
                .layer(sticky) { place in (same ? place.cut ? place.pin - 3 : 0 : place.pin, 1) } // grid: ok the board's place
        }
        .frame(width: 108, alignment: .leading) // grid: ok the board's margin
    }

    private var text: some View {
        // The field sends its text again when it resigns; only a real change starts a draft.
        InPlaceField(name: "Empty turn",
                     text: Binding(get: { draft?.text ?? turn.text },
                                   set: { if $0 != (draft?.text ?? turn.text) { draft = (draft?.from ?? turn.text, $0) } }),
                     style: .said, editing: $editing, lines: true, cancel: { draft = nil }, ended: commit, marked: marked)
            // The current match flashes as the page lands on it, then stays lit.
            .animation(reduceMotion ? nil : .easeOut(duration: 0.6), value: flash)
            // Editing: in its own sheet with the blue ring (`.edit` on `S-4-editing-a-turn`), five lines at least, its words 10 in.
            .frame(minHeight: editing ? 120 : nil, alignment: .top) // grid: ok the board's field
            // For the layout file only: a board measures a field's words as one line in its middle.
            .overlay { if editing, GridProbes.enabled { Color.clear.frame(height: TypeStyle.said.line).typeset(draft?.text ?? turn.text, .said, Instrument.ink) } }
            .padding(.horizontal, editing ? 10 : 5) // grid: ok the board's inset
            .background {
                if editing {
                    EditWell().padding(.vertical, -6) // grid: ok the board's field
                } else if current {
                    // The playing turn, lit.
                    RoundedRectangle(cornerRadius: 2).fill(Instrument.hi) // grid: ok the board's corner
                }
            }
            .frame(maxWidth: 490, alignment: .leading) // grid: ok the board's text column, narrower in Small
            .help("Click to correct the text")
            .accessibilityLabel("\(model.displayName(turn.speaker)), \(Format.clock(turn.start))\(turn.starred ? ", Starred" : "")\(current ? ", Playing" : "")\(now.map(marks.contains) == true ? ", Current match" : "")")
            // The star is hidden until hover, so VoiceOver gets the action here too.
            .accessibilityAction(named: Turn.starAction(starred: turn.starred)) {
                model.toggleStar(at: index, undoManager: undoManager)
            }
            // LazyVStack drops rows scrolled far away; an unsaved edit must not go with them.
            // Also when Starred Only hides the turn being edited: Star Turn must not act on a hidden turn.
            .onDisappear {
                commit()
                if model.editingTurn == index { model.editingTurn = nil }
            }
            .onChange(of: editing) {
                if editing { model.editingTurn = index } else if model.editingTurn == index { model.editingTurn = nil }
            }
    }

    /// The text with its matches lit; nil without matches.
    private var marked: AttributedString? {
        guard !marks.isEmpty, draft == nil else { return nil }
        var text = AttributedString(turn.text)
        for mark in marks {
            guard let range = Range(mark, in: text) else { continue }
            text[range].backgroundColor = mark == now ? flash ? Instrument.foundFlash : Instrument.foundNow : Instrument.found
            // The current one in dark ink in both modes: light on amber was lost on the playing turn's light in dark mode.
            // Underlined too, so the current one is not told by color alone.
            if mark == now { (text[range].foregroundColor, text[range].underlineStyle) = (Instrument.foundInk, .single) }
        }
        return text
    }

    private func commit() {
        guard let draft else { return }
        self.draft = nil
        model.edit(at: index, from: draft.from, to: draft.text, undoManager: undoManager)
    }
}

/// What the local model found to fix after the run (#168), under the summary: nothing when it found nothing or was not asked.
struct FixesNote: View {
    @Environment(AppModel.self) private var model
    /// The note and the sheet say the same while the model reads.
    static let looking = "Looking for suggested fixes…"

    var body: some View {
        switch model.currentFixes {
        case .finding:
            HStack(spacing: 8) { // grid: ok the summary's spin
                Lamp(on: false)
                Typeset(Self.looking, .note, Instrument.ink2)
            }
            .accessibilityElement(children: .combine)
            .padding(.top, 12) // grid: ok the summary's foot
        case .found(let fixes) where !fixes.isEmpty:
            HStack(spacing: 8) { // grid: ok a key's gap
                Typeset(fixes.count == 1 ? "1 suggested fix" : "\(fixes.count) suggested fixes", .note, Instrument.ink2)
                Button { model.reviewingFixes = true } label: { KeyLabel("Review") }
                    .buttonStyle(.key(.small))
                    .accessibilityLabel("Review Suggested Fixes")
                    .help("Accept or reject each fix (Shift-Command-F)")
            }
            .padding(.top, 12) // grid: ok the summary's foot
        case .skipped(let failure):
            VStack(alignment: .leading, spacing: 0) {
                Typeset("No suggested fixes: \(failure.failureReason ?? failure.errorDescription ?? "")", .note, Instrument.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                if let fix = failure.recoverySuggestion { CodeWords(text: fix, style: .note).padding(.top, 3) } // grid: ok the summary's fix
            }
            .textSelection(.enabled)
            .padding(.top, 12) // grid: ok the summary's foot
        default:
            EmptyView()
        }
    }
}

/// Under a turn just edited (#166): the same fix in the other places, and the new words for the vocabulary. Nothing changes without a press.
struct EditOfferRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    private var vocabulary: String { ProjectStore.shared.vocabulary }
    let offer: AppModel.EditOffer

    var body: some View {
        let more = offer.lesson.more, add = model.canAddToVocabulary(vocabulary)
        if more > 0 || add {
            HStack(spacing: 8) { // grid: ok a key's gap
                Typeset("\(offer.lesson.heard) → \(offer.lesson.written)", .note, Instrument.ink2).lineLimit(1)
                if more > 0 {
                    Button { model.fixMore(undoManager: undoManager) } label: { KeyLabel("Fix \(more) More") }
                        .buttonStyle(.key(.small))
                        .help("Write “\(offer.lesson.written)” in the \(more) other \(more == 1 ? "place" : "places") that say “\(offer.lesson.heard)”")
                }
                if add {
                    Button { model.addToVocabulary(undoManager: undoManager) } label: { KeyLabel("Add to Vocabulary") }
                        .buttonStyle(.key(.small))
                        .help("Add “\(offer.lesson.written)” to the vocabulary, so the next transcript spells it so")
                }
            }
            .padding(.leading, 5) // grid: ok the text's inset
        }
    }
}

/// Where a part of a long meeting's margin stands while its turn scrolls (CSS `position: sticky; top: 20px` in a paper padded 40).
struct MarginPlace {
    /// How far down the name and time stay: 60 under the paper's top, no lower than the turn's foot (their 36 above it).
    /// None once the foot is under the head: hidden either way, and the layout file then has no text under the head.
    let pin: CGFloat
    /// The turn's top is under the running head: it is the page's first, cut (`lm-cut`), and shows its name.
    let cut: Bool
}

private extension View {
    /// As high as the turn, and moved, not laid out again, as the page scrolls: (down, opacity) for where the turn is.
    func layer(_ sticky: Bool, _ place: @escaping @Sendable (MarginPlace) -> (CGFloat, Double)) -> some View {
        frame(maxHeight: sticky ? .infinity : nil, alignment: .topLeading)
            .visualEffect { content, proxy in
                // The scroll view's space starts at its content margin.
                let frame = proxy.frame(in: .scrollView).offsetBy(dx: 0, dy: TranscriptView.cut), head: CGFloat = 48
                let pin = frame.maxY > head ? max(0, min(60 - frame.minY, frame.height - 36)) : 0
                let (down, opacity) = sticky ? place(MarginPlace(pin: pin, cut: frame.minY < head)) : (0, 1)
                return content.offset(y: down).opacity(opacity) // grid: ok sticky, as CSS
            }
    }
}

/// The open file's title, edited in place: on a transcript's page and, before there is one, on the file's display.
struct PageTitle: View {
    @Environment(AppModel.self) private var model
    let style: TypeStyle
    var ink = Instrument.ink
    var oneLine = false
    @State private var editing = false
    /// The title when its edit began: a title of no words is not kept.
    @State private var before = ""

    var body: some View {
        InPlaceField(name: "Title", text: Bindable(model).title, style: style, ink: ink, oneLine: oneLine, editing: $editing, heading: true, ended: save)
            .onChange(of: editing) { if editing { before = model.title } }
            // A file dragged over the window takes the display, and the field with it.
            .onDisappear { if editing { save() } }
            .accessibilityLabel("Title")
    }

    /// As a library row's rename: one line, and an empty title keeps the old one.
    private func save() {
        if let title = Transcript.renamed(model.title, from: before) {
            model.title = title
            model.saveTitle()
        } else {
            model.title = before
        }
    }
}

/// A text edited where it is read (the title, a turn): the board's text at rest, and over it, its words clear, AppKit's text view, which
/// takes the click, so the caret lands where you click. Its words show while it has focus. A `TextField` ignores the line height.
struct InPlaceField: View {
    let name: String
    @Binding var text: String
    let style: TypeStyle
    var ink = Instrument.ink
    /// Never wraps: at rest its end is cut, while editing the words move so the caret shows.
    var oneLine = false
    @Binding var editing: Bool
    /// At rest VoiceOver finds it as a heading (the title).
    var heading = false
    /// Option-Return starts a new line.
    var lines = false
    /// Escape: the text as it was. Nil: Escape only ends editing.
    var cancel: (() -> Void)?
    /// Focus has left: Return, Escape, Tab, a click elsewhere, Quit. At once, before what took the focus acts.
    var ended: () -> Void = {}
    /// At rest: the text with parts lit (Find in Transcript).
    var marked: AttributedString?

    /// The window with a title or turn being edited, also while the app is in the background (a drop from Finder).
    private static var editingWindow: NSWindow? { NSApp?.windows.first { $0.firstResponder is WordsView.Words.View } }
    static var isEditing: Bool { editingWindow != nil }

    /// The text view of the field showing `text` (snapshot mode: a turn to type in).
    static func field(showing text: String, in view: NSView) -> NSTextView? {
        (view as? WordsView.Words.View).flatMap { $0.words?.text == text ? $0 : nil } ?? view.subviews.lazy.compactMap { field(showing: text, in: $0) }.first
    }

    /// Ends the edit, so it saves into the transcript it belongs to before another one opens.
    static func endEditing() {
        editingWindow?.makeFirstResponder(nil)
    }

    /// VoiceOver's press on the words at rest: the text view takes the focus.
    @State private var focusing = false

    var body: some View {
        Over {
            // A space keeps an empty text one line high.
            let shown = editing ? "" : text.isEmpty ? " " : text
            Group { if let marked, !editing { Text(marked) } else { Text(shown) } }
                .typeset(shown, style, ink)
                .lineLimit(oneLine ? 1 : nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                // At rest VoiceOver reads these words; the text view is one element only while editing.
                .accessibilityValue(text)
                .accessibilityAction { focusing = true }
                .accessibilityHidden(editing)
                .accessibilityAddTraits(heading ? .isHeader : [])
            WordsView(name: name, text: $text, style: style, ink: ink, oneLine: oneLine, editing: $editing, focusing: $focusing, lines: lines, cancel: cancel, ended: ended)
        }
    }

    /// As high as the words; the text view lies over all of them, so a click lands in it where it falls.
    private struct Over: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
            return CGSize(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
        }
    }
}

private struct WordsView: NSViewRepresentable {
    let name: String
    @Binding var text: String
    let style: TypeStyle
    let ink: Color
    let oneLine: Bool
    @Binding var editing: Bool
    @Binding var focusing: Bool
    let lines: Bool
    let cancel: (() -> Void)?
    let ended: () -> Void

    func makeCoordinator() -> Words { Words() }

    func makeNSView(context: Context) -> Words.View {
        let view = Words.View(usingTextLayoutManager: false)
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.focusRingType = .none
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.delegate = context.coordinator
        if oneLine {
            view.clipsToBounds = true
            view.textContainer?.widthTracksTextView = false
            view.textContainer?.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: style.line)
        }
        return view
    }

    func updateNSView(_ view: Words.View, context: Context) {
        context.coordinator.field = self
        view.words = self
        view.setAccessibilityLabel(name)
        view.setAccessibilityElement(editing)
        view.show(text, editing: editing, scheme: context.environment.colorScheme)
        if focusing {
            DispatchQueue.main.async {
                view.window?.makeFirstResponder(view)
                focusing = false
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: Words.View, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, let manager = view.layoutManager, let container = view.textContainer else { return nil }
        // At rest it holds no text, and covers the words it lies over.
        guard editing else { return CGSize(width: width, height: proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? 0) }
        if oneLine { return CGSize(width: width, height: style.line) }
        container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        return CGSize(width: width, height: max(style.line, manager.usedRect(for: container).height.rounded(.up)))
    }

    final class Words: NSObject, NSTextViewDelegate {
        var field: WordsView?
        /// Typing's own undo, gone when editing ends: then the model's Edit Text is the undo.
        let typing = UndoManager()

        func undoManager(for view: NSTextView) -> UndoManager? { typing }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            field?.text = view.string
        }

        func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)):
                view.window?.makeFirstResponder(nil)
            case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                if field?.lines == true { view.insertText("\n", replacementRange: view.selectedRange()) }
            case #selector(NSResponder.cancelOperation(_:)):
                field?.cancel?()
                view.window?.makeFirstResponder(nil)
            case #selector(NSResponder.insertTab(_:)):
                view.window?.selectKeyView(following: view)
            case #selector(NSResponder.insertBacktab(_:)):
                view.window?.selectKeyView(preceding: view)
            default:
                return false
            }
            return true
        }

        struct Shown: Equatable {
            let text: String, style: TypeStyle, editing: Bool, scheme: ColorScheme
        }

        final class View: NSTextView {
            var words: WordsView?
            var shown: Shown?
            /// One line: how far its words are moved left, so that the caret shows.
            private var slide: CGFloat = 0

            override var textContainerOrigin: NSPoint { NSPoint(x: super.textContainerOrigin.x - slide, y: super.textContainerOrigin.y) }

            override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
                super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
                showCaret()
            }

            override func didChangeText() {
                super.didChangeText()
                showCaret()
            }

            private func showCaret() {
                guard words?.oneLine == true, let manager = layoutManager, let container = textContainer else { return }
                func width(_ length: Int) -> CGFloat {
                    length == 0 ? 0 : manager.boundingRect(forGlyphRange: manager.glyphRange(forCharacterRange: NSRange(location: 0, length: length),
                                                                                              actualCharacterRange: nil), in: container).maxX
                }
                let caret = width(selectedRange().upperBound), room = bounds.width - 2
                let next = max(0, min(max(min(slide, caret), caret - room), width((string as NSString).length) - room))
                guard next != slide else { return }
                slide = next
                invalidateTextContainerOrigin()
                needsDisplay = true
            }

            /// Its text only while editing: at rest the words are the Typeset's, and 600 turns laid out twice dropped frames (S30's speed run).
            /// Setting the attributes lays the text out again, so only when they change.
            func show(_ text: String, editing: Bool, scheme: ColorScheme) {
                guard let style = words?.style else { return }
                let next = Shown(text: editing ? text : "", style: style, editing: editing, scheme: scheme)
                guard next != shown || hasMarkedText() else { return }
                shown = hasMarkedText() ? nil : next
                let font = style.nsFont, paragraph = NSMutableParagraphStyle()
                (paragraph.minimumLineHeight, paragraph.maximumLineHeight) = (style.line, style.line)
                // AppKit sets the baseline a rounded descent above the line's foot; CSS in the middle of what the line leaves (TypeStyle.drop).
                let baseline = (style.line - 1.1777 * style.size) / 2 + 0.9668 * style.size
                let look: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph, .tracking: style.tracking,
                                                            .baselineOffset: (style.line + font.descender).rounded() - baseline,
                                                            .foregroundColor: editing ? NSColor(words?.ink ?? Instrument.ink) : .clear]
                typingAttributes = look
                // The boards draw a field being edited without its caret, which blinks: a snapshot shows none.
                insertionPointColor = Snapshot.voice == nil ? NSColor(words?.ink ?? Instrument.ink) : .clear
                if string != next.text { string = next.text }
                // Not while an input method composes a letter.
                if !hasMarkedText() { textStorage?.setAttributes(look, range: NSRange(location: 0, length: textStorage?.length ?? 0)) }
            }

            override func becomeFirstResponder() -> Bool {
                guard super.becomeFirstResponder() else { return false }
                // Before the click that focused it places the caret.
                if let words { show(words.text, editing: true, scheme: shown?.scheme ?? .light) }
                setAccessibilityElement(true)
                words?.editing = true
                return true
            }

            override func resignFirstResponder() -> Bool {
                guard super.resignFirstResponder() else { return false }
                (delegate as? Words)?.typing.removeAllActions()
                words?.editing = false
                words?.ended()
                return true
            }

            /// Command-Return ends editing too.
            override func keyDown(with event: NSEvent) {
                guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.keyCode == 36 else { return super.keyDown(with: event) }
                window?.makeFirstResponder(nil)
            }
        }
    }
}

/// The sheet a turn is edited in, sunk, with the blue ring of focus (`.edit` on `S-4-editing-a-turn`).
private struct EditWell: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size)
            context.clip(to: Path(roundedRect: box, cornerRadius: 10)) // grid: ok the board's corner
            context.fill(Path(box), with: .color(Instrument.sheet))
            // The boards' round corners are 0.7 of a squircle's.
            context.insets(Instrument.editInset[scheme], in: box, corners: Corners(all: 10 / 0.7)) // grid: ok the board's corner
        }
        .overlay { FocusRing(corner: 14, out: 2) } // grid: ok the board's ring
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension Turn {
    /// The one wording for starring: the row's button, Transcript > Star Turn, VoiceOver and Undo.
    static func starAction(starred: Bool) -> String { starred ? "Remove Star" : "Star Turn" }
}

/// The problem, and under it its fix, where it happened instead of in an alert.
struct FailureText: View {
    let failure: Failure

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(failure.failureReason ?? failure.errorDescription ?? "")
            if let fix = failure.recoverySuggestion {
                Text(SummaryText.inline(fix)).foregroundStyle(Paper.ink2)
            }
        }
    }
}

/// The model's Markdown summary as real bullets and headings, 15/25 on the paper (`.sum` on `S-4-transcript`).
struct SummaryText: View {
    let markdown: String

    var body: some View {
        let lines = markdown.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        VStack(alignment: .leading, spacing: 0) {
            // Not Int ids: the page's reader aims at turns by their Int position, and took line 1 for turn 1.
            ForEach(lines.indices, id: \.description) { index in
                let line = lines[index]
                if line.isEmpty {
                    // A heading brings its own space.
                    if index + 1 < lines.count, !Self.isHeading(lines[index + 1]) { Spacer().frame(height: 4) } // grid: ok between parts
                } else if let item = line.firstMatch(of: /^[-*•]\s+(.*)/) {
                    Text(Self.inline(String(item.1)))
                        .typeset(String(item.1), .summary, Instrument.ink)
                        // CSS's disc marker of a 15 pt list item, outside the 16 pt inset.
                        .overlay(alignment: .topLeading) {
                            Circle().fill(Instrument.ink).frame(width: 5.5, height: 5.5) // grid: ok the board's marker
                                .offset(x: -17, y: 11).accessibilityHidden(true) // grid: ok the board's marker
                        }
                        .padding(.leading, 16) // grid: ok the board's inset
                } else if Self.isHeading(line) {
                    // A label like "Summary", so the summary reads as parts: 14 above (the list's 6 and 8 above the first), 6 under.
                    let words = line.trimmingCharacters(in: CharacterSet(charactersIn: "#*: "))
                    Typeset(words, .label, Instrument.ink2)
                        .padding(.top, lines[..<index].allSatisfy(\.isEmpty) ? 8 : 14) // grid: ok the board's `.label` margin
                        .padding(.bottom, 6) // grid: ok the board's `.sum` margin
                } else {
                    Text(Self.inline(line)).typeset(line, .summary, Instrument.ink)
                }
            }
        }
        .textSelection(.enabled)
    }

    private static func isHeading(_ line: String) -> Bool {
        line.hasPrefix("#") || (line.hasPrefix("**") && line.hasSuffix("**"))
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }
}


/// What the owner says about one recording (#167): who takes part and what it is about. Names in it reach Whisper and the spelling pass.
struct ContextField: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Field("Context", text: $model.context, prompt: "Who takes part, what it is about")
            .help("Names here are spelled as you write them")
    }
}
