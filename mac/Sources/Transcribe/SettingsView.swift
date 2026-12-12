// grid: boards
import SwiftUI
import TranscribeKit

/// The Settings window (Command-Comma), boards `S-9-*`: our own bar with the tab's title, the tabs in a cut-in track, and the tab under
/// them. The window is 600 wide and as high as its tab.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    /// The title bar's height, which SwiftUI adds to the window's: taken off, so the window is the board's height.
    @State private var titleBar: CGFloat = 0

    var body: some View {
        @Bindable var model = model
        let tab = model.settingsTab, height = tab.height
        VStack(spacing: 0) {
            Typeset(tab.title, .label, Instrument.ink)
                .frame(maxWidth: .infinity, minHeight: FrameSize.strip)
                .accessibilityHidden(true)
            Choice("Settings", selection: $model.settingsTab, options: SettingsTab.allCases.map { .init($0.title, $0, icon: $0.glyph) }, look: .tabs)
                .padding(.top, 2) // grid: ok the board's tabs
                .padding(.bottom, 20)
            page(tab)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 600, height: height)
        .background { ZStack { Instrument.plate; PlateGrip() } }
        .ignoresSafeArea()
        .frame(height: height - titleBar, alignment: .bottom)
        // Only ever up: the inset changes while the window resizes, and following it both ways never settles.
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { titleBar = max(titleBar, $0) }
        .background(WindowChrome())
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .navigationTitle(tab.title)
        .toolbar(removing: .title)
        .probeWindow("settings")
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        switch tab {
        case .general: GeneralSettings().padding(.horizontal, 32)
        case .vocabulary: VocabularySettings().padding(.horizontal, 32)
        }
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, vocabulary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .vocabulary: "Vocabulary"
        }
    }

    var glyph: Glyph {
        switch self {
        case .general: .settings
        case .vocabulary: .vocabulary
        }
    }

    /// The window's height on this tab, the boards' (`S-9-*`).
    var height: CGFloat {
        switch self {
        case .general: 830
        case .vocabulary: 400
        }
    }
}

struct GeneralSettings: View {
    @AppStorage("ollamaModel") private var ollamaModel = "gemma4:12b"
    @AppStorage("notesEnabled") private var notesEnabled = false
    @AppStorage("notesFolder") private var notesFolder = ""
    @AppStorage("notesAnonymizedOnly") private var notesAnonymizedOnly = false
    @AppStorage(CallAudio.key) private var computerAudio = true

    var body: some View {
        VStack(alignment: .leading, spacing: Instrument.settingsSectionGap) {
            SettingsSection("Recording", note: computerAudio ? "Also records what the Mac plays, such as the other people in a call."
                                                             : "Off: only your microphone is recorded. The other people in a call are lost.") {
                SettingsRow("Record call audio") { SettingsLatch(isOn: $computerAudio, name: "Record call audio") }
            }
            SettingsSection("Summary", note: "If it is missing, get it with ollama pull \(ollamaModel).") {
                SettingsRow("Summary model") { Field("Summary model", text: $ollamaModel).frame(width: 200) }
            }
            SettingsSection("Folders", note: "Recordings stay until you delete them.") {
                SettingsRow("Whisper models") { showInFinder(Engine.modelsDir, "Whisper models") }
                SettingsRow("Recordings") { showInFinder(Microphone.folder, "Recordings") }
            }
            SettingsSection("Notes folder", note: "Edits to the copies are not read back.") {
                SettingsRow("Also save transcripts to a folder") { SettingsLatch(isOn: $notesEnabled, name: "Also save transcripts to a folder") }
                SettingsRow("Folder") {
                    HStack(spacing: 10) {
                        Typeset(notesFolder.isEmpty ? "None chosen" : (notesFolder as NSString).lastPathComponent, .bodyDigits, Instrument.ink2)
                            .lineLimit(1)
                            .help(notesFolder)
                        Button {
                            let panel = NSOpenPanel()
                            panel.canChooseFiles = false
                            panel.canChooseDirectories = true
                            panel.canCreateDirectories = true
                            guard panel.runModal() == .OK, let url = panel.url else { return }
                            notesFolder = url.path
                            // Choosing a folder means the owner wants the copies.
                            notesEnabled = true
                        } label: { KeyLabel("Choose Folder…") }
                            .buttonStyle(.key(.small))
                            .accessibilityLabel("Choose Folder…, Notes folder")
                    }
                }
                SettingsRow("Copy only anonymized transcripts") {
                    SettingsLatch(isOn: $notesAnonymizedOnly, name: "Copy only anonymized transcripts").disabled(!notesEnabled)
                }
            }
        }
    }

    private func showInFinder(_ folder: URL, _ name: String) -> some View {
        Button {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        } label: { KeyLabel("Show in Finder") }
            .buttonStyle(.key(.small))
            .accessibilityLabel("Show in Finder, \(name)")
    }
}

/// A setting's latch: says On or Off, as the board does; the row's words name it.
struct SettingsLatch: View {
    @Binding var isOn: Bool
    let name: String

    var body: some View {
        Toggle(isOn: $isOn) { KeyLabel(isOn ? "On" : "Off") }
            .toggleStyle(.latch(.small))
            .accessibilityLabel(name)
    }
}

/// A group of settings (`.sect`): its name, its rows with grooves between them, and a note under them.
struct SettingsSection<Rows: View>: View {
    private let title: String?
    private let note: String?
    private let rows: Rows

    init(_ title: String? = nil, note: String? = nil, @ViewBuilder rows: () -> Rows) { (self.title, self.note, self.rows) = (title, note, rows()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Typeset(title, .label, Instrument.ink2)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 10)
            }
            Group(subviews: rows) { rows in
                ForEach(rows.indices, id: \.self) { index in
                    rows[index].overlay(alignment: .top) {
                        if index > 0 { Groove(paint: Instrument.settingsGroove).padding(.top, -1) }
                    }
                }
            }
            if let note { Typeset(note, .note, Instrument.ink2).padding(.top, 8) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One setting (`.l`): its name, and its control at the right.
struct SettingsRow<Name: View, Control: View>: View {
    private let name: Name
    private let control: Control

    init(@ViewBuilder name: () -> Name, @ViewBuilder control: () -> Control) { (self.name, self.control) = (name(), control()) }

    init(_ name: String, @ViewBuilder control: () -> Control) where Name == Typeset {
        self.init(name: { Typeset(name, .body, Instrument.ink) }, control: control)
    }

    var body: some View {
        HStack(spacing: 16) {
            name
            Spacer(minLength: 0)
            control
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .contain)
    }
}

/// Names and terms every transcription should spell right, app and CLI.
struct VocabularySettings: View {
    @AppStorage("vocabulary") private var vocabulary = ""
    @FocusState private var focused: Bool

    var body: some View {
        let note = Vocabulary.fitNote(Vocabulary.terms(from: vocabulary))
        VStack(alignment: .leading, spacing: 0) {
            // A TextEditor, not a vertical TextField: there Return would submit instead of starting a new line.
            TextEditor(text: $vocabulary)
                .padding(.horizontal, -5) // the text view's own inset: the words start where the board's do
                .typeset(vocabulary, .said, Instrument.ink)
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .focused($focused)
                .focusEffectDisabled()
                .accessibilityLabel("Vocabulary terms")
                .padding(EdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20))
                .frame(height: 190)
                .opening(.paper)
                .overlay { if focused { FocusRing(corner: 30, out: Instrument.ringField) } }
            Typeset("One name or term per line, spelled right.", .note, Instrument.ink2).padding(.top, 8)
            if let note { Typeset(note, .note, Instrument.ink2) }
        }
    }
}
