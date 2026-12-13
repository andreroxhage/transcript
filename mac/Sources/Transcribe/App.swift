import AppKit
import SwiftUI
import TranscribeKit

// Transcript
//   Transcript                        the app
//   Transcript --transcribe <file> [--language sv] [--model kb-whisper-large] [--speakers 2] [--summarize] [--out file.md]
//                                     headless run of the same pipeline (CLI.swift)
//   APP_SNAPSHOT=<dir> Transcript     save a PNG of each state and Settings tab in light and dark mode, then quit
//   APP_GRID=1 Transcript             draw the 8 pt grid and the layout probes over the window

@main
enum Main {
    static func main() {
        // Before anything reads the settings or the library: the move from the old name's folder (S50).
        _ = DataMove.atLaunch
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
        .commands {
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
                Button(model.recordingStarted == nil ? "Record" : "Stop Recording") {
                    Task { await model.toggleRecording() }
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model.busy || (model.recordingStarted == nil && ProjectStore.shared.unavailable))
                Button("Transcribe File…") { model.openPanel() }
                    .keyboardShortcut("o")
                    .disabled(model.busy || model.recordingStarted != nil || ProjectStore.shared.unavailable)
                Button("Try a Sample") { Task { await model.trySample() } }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(model.busy || model.recordingStarted != nil || ProjectStore.shared.unavailable)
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
                Button("Search Transcripts") {
                    // A hidden sidebar shows first, so that its field is there to take focus.
                    sidebarHidden = false
                    DispatchQueue.main.async { model.searchRequests += 1 }
                }
                .keyboardShortcut("f")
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
                    .disabled(model.turns.isEmpty || model.busy || model.summarizingURL != nil)
                Button("Anonymize…") { model.anonymizing = true }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                    .disabled(!model.canAnonymize)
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

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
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

    /// The app is its one window: closing it quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Quitting while recording first closes the file, so the recording is kept.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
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
