import AppKit
import SwiftUI
import TranscribeKit

// Transcript
//   Transcript                        the app
//   Transcript --transcribe <file> [--language sv] [--model kb-whisper-large] [--speakers 2] [--summarize] [--out file.md]
//                                     headless run of the same pipeline (CLI.swift)
//   Transcript --mcp                  the local, read-only MCP server for agents (CLI.swift)
//   APP_SNAPSHOT=<dir> Transcript     save a PNG of each state and Settings tab in light and dark mode, then quit
//   APP_GRID=1 Transcript             draw the 8 pt grid and the layout probes over the window

@main
enum Main {
    static func main() {
        // Before anything reads the settings or the library: the move from the old name's folder (S50).
        _ = DataMove.atLaunch
        // Before anything writes the settings: the agent server only reads.
        if CLI.servesAgents { CLI.serveAgents() }
        // Registered, so a saved choice wins; a new user starts in the Mac's own language (S47-D5).
        let usual = TranscriptionSettings.defaults(preferredLanguages: Locale.preferredLanguages)
        UserDefaults.standard.register(defaults: [
            "language": usual.language, "whisperModel": usual.model, "ollamaModel": "gemma4:12b",
            // As on the boards, which turn font smoothing off (SPEC.md "From CSS to SwiftUI").
            "AppleFontSmoothing": 0,
            CallAudio.key: true,
        ])
        // Not in snapshot mode: it sets the switch in the argument domain and must not write the store.
        if ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil {
            // First: whether anything is stored tells a returning user from a new one, and switchOnOnce writes the store.
            Onboarding.markReturning(.standard, domain: Bundle.main.bundleIdentifier ?? "")
            CallAudio.switchOnOnce(.standard)
        }
        if CLI.requested { CLI.run() }
        if Snapshot.offscreen { Snapshot.drawOffscreen() }
        TranscribeApp.main()
    }
}

struct TranscribeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @AppStorage("sidebarHidden") private var sidebarHidden = false
    @AppStorage("whisperModel") private var whisperModel = "kb-whisper-large"

    /// Edit > Search Transcripts: a hidden sidebar shows first, so that its field is there to take focus.
    private func searchTranscripts() {
        sidebarHidden = false
        DispatchQueue.main.async { model.searchRequests += 1 }
    }

    /// File > Rename: the chosen row's field, in a sidebar that shows. A title being typed on the page is saved first.
    private func renameChosen() {
        InPlaceField.endEditing()
        sidebarHidden = false
        DispatchQueue.main.async { model.renameRequests += 1 }
    }

    var body: some Scene {
        Window(AppInfo.name, id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .modifier(WindowMinimum())
        }
        .defaultSize(width: 1280, height: 760)
        // Our own frame (SPEC.md "Frame"): no title bar, no toolbar.
        .windowStyle(.hiddenTitleBar)
        // At launch onboarding's window or this one, never both (ADR 0004).
        .defaultLaunchBehavior(model.onboarding == nil ? .presented : .suppressed)
        .commands {
            CommandGroup(after: .appSettings) { ConnectAppItem(model: model) }
            // Onboarding keeps the app menu, Edit and Window (MenuBar): its steps' links are in Window.
            CommandGroup(before: .windowList) {
                OnboardingFullScreen()
                OnboardingLinks(model: model)
            }
            CommandGroup(replacing: .singleWindowList) { MainWindowItem(model: model) }
            // Our own sidebar, so our own command, with the system's title and shortcut.
            CommandGroup(replacing: .sidebar) {
                Button(sidebarHidden ? "Show Sidebar" : "Hide Sidebar") { sidebarHidden.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
            }
            CommandGroup(replacing: .newItem) {
                // Like the toolbar's: back to the start page, where Record is. It does not record.
                Button("New Recording") { model.close() }
                    .keyboardShortcut("n")
                    .disabled(!model.awayFromStart || model.busy)
                // The gate (S58): off with a reason, the item is the fix the start page offers, so the shortcut leads to it.
                let record = model.recordGate.menuItem(recording: model.recordingStarted != nil)
                Button(record.title) {
                    if let fix = record.fix { model.open(fix) } else { Task { await model.toggleRecording() } }
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!record.enabled)
                // A warning's fix (Record still on): the start page's plain key, here too.
                if record.fix == nil, model.recordingStarted == nil, let fix = model.recordGate.reason?.fix {
                    Button(fix == .checkMicrophoneAccess ? "Check Microphone Access…" : fix.title) { model.open(fix) }
                        .keyboardShortcut("n", modifiers: [.command, .option, .shift])
                }
                Button("Transcribe File…") { model.openPanel() }
                    .keyboardShortcut("o")
                    .disabled(!model.canOpenFile || ProjectStore.shared.unavailable)
                Button("Try a Sample") { Task { await model.trySample() } }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(!model.canOpenFile || ProjectStore.shared.unavailable)
                Divider()
                // Where new recordings go (S56): the sidebar's key, with shortcuts.
                Menu("Project") { ProjectMenuItems(model: model) }
                Menu("Move to Project") { MoveToProjectItems(model: model) }
                    .disabled(model.item == nil || model.busy || model.recordingStarted != nil || ProjectStore.shared.projects.list.count < 2)
                // Both dialogs open from the start page's keys, so only while it shows.
                Button("Test Microphone…") { model.testingMicrophone = true }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .disabled(!model.showsStart || model.file != nil)
                // A file shows its settings on its display.
                Button("Transcription Settings…") { model.editingSettings = true }
                    .keyboardShortcut(",", modifiers: [.command, .option])
                    .disabled(!model.showsStart || model.file != nil)
                // Onboarding's model step alone, as the file page's Get Model… opens it (owner, 2026-12-15).
                Button("Get Model…") { model.getModel() }
                    .keyboardShortcut("g", modifiers: [.command, .option])
                    // Its window open already comes to the front.
                    .disabled(model.onboarding == nil && (model.busy || model.recordingStarted != nil))
                // The start page's settings and a file's panel have the field; a recording has its own dialog.
                Button("Context…") { model.editingContext = true }
                    .keyboardShortcut("k", modifiers: [.command, .option])
                    .disabled(model.recordingStarted == nil)
            }
            CommandGroup(replacing: .saveItem) {
                // The app's own group replaces the system's Close (#103). Settings closes in AppDelegate's monitor.
                Button("Close") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut("w")
                Divider()
                Button("Save a Copy…") { model.exportPanel() }
                    .keyboardShortcut("e")
                    .disabled(model.turns.isEmpty)
                if let url = model.item?.markdown {
                    ShareLink("Share", item: url)
                } else {
                    Button("Share") {}.disabled(true)
                }
                Divider()
                // Return on the row does the same.
                Button("Rename") { renameChosen() }
                    .keyboardShortcut("e", modifiers: [.command, .option])
                    .disabled(model.item.map { !model.canRename($0) } ?? true)
                Button("Show in Finder") { if let item = model.item { model.showInFinder(item) } }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                    .disabled(model.item == nil)
                Button("Show Library in Finder") { model.showLibrary() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                Divider()
                Button("Move to Trash") {
                    // In a text field, Command-Delete deletes to the line's start, as everywhere on the Mac; it must not trash the open item.
                    if NSApp.currentEvent?.type == .keyDown, let field = NSApp.keyWindow?.firstResponder as? NSTextView {
                        field.deleteToBeginningOfLine(nil)
                    } else if let item = model.item {
                        model.moveToTrash(item)
                    }
                }
                .keyboardShortcut(.delete)
                .disabled(model.item == nil || model.busy || model.recordingStarted != nil)
            }
            CommandGroup(after: .textEditing) {
                // With no transcript open, Command-F searches the library, as before Find in Transcript.
                Button("Find in Transcript") { if model.showsTranscript { model.startFind() } else { searchTranscripts() } }
                    .keyboardShortcut("f")
                    .disabled(!model.showsTranscript && (model.busy || model.recordingStarted != nil))
                Button("Find Next") { model.findStep(1) }
                    .keyboardShortcut("g")
                    .disabled(!model.showsTranscript)
                Button("Find Previous") { model.findStep(-1) }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                    .disabled(!model.showsTranscript)
                Button("Search Transcripts") { searchTranscripts() }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                    // As the field: while the list is locked its results could not be opened.
                    .disabled(model.busy || model.recordingStarted != nil)
            }
            CommandMenu("Transcript") {
                // Where the file card shows, its Transcribe button; on a transcript, the card that asks first.
                let onCard = model.turns.isEmpty || model.preparing
                Button(onCard ? (model.preparing || model.noSpeech ? "Transcribe Again" : "Transcribe") : "Transcribe Again…") {
                    if onCard { Task { await model.transcribe() } } else { model.preparing = true }
                }
                .keyboardShortcut("r")
                // As the Transcribe key: the display says why the model cannot run.
                .disabled(model.file == nil || model.busy || model.recordingStarted != nil || model.note(whisperModel) != nil)
                Button("Cancel Transcription") { model.cancelTranscription() }
                    .keyboardShortcut(".")
                    .disabled(!model.transcribing)
                Button("Summarize") { Task { await model.summarize() } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(model.turns.isEmpty || model.busy || model.summarizingURL != nil || model.recordingStarted != nil)
                Button("Anonymize…") { model.anonymizing = true }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                    .disabled(!model.canAnonymize)
                Button("Review Suggested Fixes…") { model.reviewingFixes = true }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                    .disabled(model.currentFixes == nil || model.busy || model.recordingStarted != nil)
                Button("Show Original") { if let original = model.original { model.select(original.id) } }
                    .keyboardShortcut("o", modifiers: [.command, .option])
                    .disabled(model.original == nil || model.busy)
                Divider()
                Button(model.playing ? "Pause" : "Play") { model.togglePlay() }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                    .disabled(model.file == nil || model.recordingStarted != nil)
                ShowPlayingTurn(model: model)
                Button("Go to Top") { model.showTop() }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .disabled(!model.showsTranscript || (model.duration ?? 0) < SpeakerDisc.long)
                Button("Copy Transcript") { model.copy(model.markdown()) }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .disabled(model.turns.isEmpty)
                Button("Copy Highlights") { model.copy(model.highlightsText) }
                    .keyboardShortcut("c", modifiers: [.command, .option, .shift])
                    .disabled(!model.turns.contains(where: \.starred))
                Button("Copy Summary") { model.copy(model.summary) }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                    .disabled(model.summary.isEmpty)
                Divider()
                EditOfferCommands(model: model)
                Divider()
                StarTurn(model: model)
                Toggle("Starred Only", isOn: $model.starredOnly)
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .disabled(model.turns.isEmpty)
                Divider()
                Button(model.showingSpeakers ? "Hide Speakers" : "Show Speakers") { model.showingSpeakers.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .disabled(!model.showsTranscript)
            }
        }

        // Onboarding (ADR 0004): before the app for a new user, the model step alone for anyone with no model and from Get Model….
        Window("Welcome to \(AppInfo.name)", id: "onboarding") {
            OnboardingWindow()
                .environment(model)
                .themed()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 960, height: 600)
        .windowResizability(.contentMinSize)
        .defaultPosition(.center)
        .defaultLaunchBehavior(model.onboarding?.atLaunch == true ? .presented : .suppressed)
        // A quit in the middle starts it again at the next launch, from the start.
        .restorationBehavior(.disabled)
        // No Window menu item of its own: after onboarding it would open an empty window.
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

/// Window > Transcript, SwiftUI's own item for the main window, but not under a launch's onboarding: one window or the other (ADR 0004).
private struct MainWindowItem: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if model.onboarding?.atLaunch != true { Button(AppInfo.name) { openWindow(id: "main") } }
    }
}

/// Window > Enter Full Screen, while onboarding's window is key: View, which has the system's, is hidden then (MenuBar).
private struct OnboardingFullScreen: View {
    var body: some View {
        if MenuBar.focus.onboardingKey {
            Button(MenuBar.focus.fullScreen ? "Exit Full Screen" : "Enter Full Screen") { OnboardingWindow.window?.toggleFullScreen(nil) }
                .keyboardShortcut("f", modifiers: [.command, .control])
            Divider()
        }
    }
}

/// Window > More Speech Models on Hugging Face, Browse Models on ollama.com: the links of onboarding's model and summaries steps, while
/// the step shows and its window is key (not in the main window's menu beside it), as a link is never the only way to an action. No
/// shortcut: none is natural for a web page.
private struct OnboardingLinks: View {
    let model: AppModel

    var body: some View {
        switch MenuBar.focus.onboardingKey ? model.onboarding?.step : nil {
        case .model:
            Button("More Speech Models on Hugging Face") { NSWorkspace.shared.open(ModelStep.moreModels) }
            Divider()
        case .summaries:
            Button("Browse Models on ollama.com") { NSWorkspace.shared.open(SummariesStep.moreModels) }
            Divider()
        default: EmptyView()
        }
    }
}

/// Transcript > Star Turn, for the turn being edited or played. Its own view: the playing turn changes as the meeting plays, and the
/// app's whole scene, the window's content too, would be made again each time.
private struct StarTurn: View {
    let model: AppModel

    var body: some View {
        let target = (model.editingTurn ?? model.currentTurn).flatMap { model.turns.indices.contains($0) ? $0 : nil }
        Button(Turn.starAction(starred: target.map { model.turns[$0].starred } == true)) {
            if let target { model.toggleStar(at: target, undoManager: NSApp.keyWindow?.undoManager) }
        }
        .keyboardShortcut("d")
        .disabled(target == nil)
    }
}

/// Transcript > Fix N More and Add to Vocabulary: the keys under a turn just edited. Its own view, as Star Turn.
private struct EditOfferCommands: View {
    let model: AppModel
    private var vocabulary: String { ProjectStore.shared.vocabulary }

    var body: some View {
        let more = model.currentOffer?.lesson.more ?? 0
        Button(more > 0 ? "Fix \(more) More" : "Fix More") { model.fixMore(undoManager: NSApp.keyWindow?.undoManager) }
            .keyboardShortcut("f", modifiers: [.command, .option, .shift])
            .disabled(more == 0)
        Button("Add to Vocabulary") { model.addToVocabulary(undoManager: NSApp.keyWindow?.undoManager) }
            .keyboardShortcut("v", modifiers: [.command, .option])
            .disabled(!model.canAddToVocabulary(vocabulary))
    }
}

/// Transcript > Show Playing Turn. Its own view, as Star Turn: the page the owner scrolls to changes with each turn scrolled past.
private struct ShowPlayingTurn: View {
    let model: AppModel

    var body: some View {
        Button("Show Playing Turn") { model.showPlayingTurn() }
            .keyboardShortcut("l", modifiers: [.command, .option])
            .disabled(model.follow.away == nil && !model.follow.top)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        MenuBar.watch()
        // The speed run (Snapshot.speed) and a run for its shots (Snapshot.offscreen) never take the owner's focus.
        if ProcessInfo.processInfo.environment["APP_SNAPSHOT_SPEED"] == nil, !Snapshot.offscreen { NSApp.activate() }
        // Settings in front counts as a dialog for shortcuts (MenuKeys.passes), and Close closes it.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // shortcut: Settings is found by SwiftUI's private window identifier, so `walk.swift shortcuts` fails if a macOS update renames it; then find it by its title or our own NSWindow.
            guard let settings = event.window, settings.identifier?.rawValue == "com_apple_SwiftUI_Settings_window",
                  event.modifierFlags.contains(.command) else { return event }
            // Close it here, before the menu bar: everything else but Edit and the system's keys stops below.
            // Caps Lock and the Fn and keypad flags don't count, and Caps Lock may make it a "W".
            if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
                settings.performClose(nil)
                return nil
            }
            return event.stopsShortcut(under: .settings) ? nil : event
        }
    }

    /// The app is its one window: closing it quits. Not while onboarding's window gives way to the main window.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !OnboardingWindow.handingOver }

    /// Quitting while recording first closes the file, so the recording is kept.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        OnboardingWindow.quitting = true
        // A turn being edited saves when its field lets go. Quit from the Dock leaves no key window.
        for window in sender.windows { window.makeFirstResponder(nil) }
        guard Microphone.shared.isRecording else { return .terminateNow }
        Task {
            await Microphone.shared.stopRecording()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) { Engine.stopWhisper() }
}
