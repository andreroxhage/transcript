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
        let tab = model.settingsTab, height = tab.fitted
        VStack(spacing: 0) {
            Typeset(tab.title, .label, Instrument.ink)
                .frame(maxWidth: .infinity, minHeight: FrameSize.strip)
                .accessibilityHidden(true)
            Choice("Settings", selection: $model.settingsTab, options: SettingsTab.allCases.map { .init($0.title, $0, icon: $0.glyph) }, look: .tabs)
                .padding(.top, 2) // grid: ok the board's tabs
                .padding(.bottom, 20)
            // Scrolls only on a screen shorter than the board's window, or past the AI tab's projects.
            ScrollView { page(tab) }
                .scrollBounceBehavior(.basedOnSize)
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
        .folderChangeAlert(inSettings: true)
        .overlaysHere()
        .probeWindow("settings")
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        switch tab {
        case .general: GeneralSettings().padding(.horizontal, 32)
        case .projects: ProjectsSettings().padding(.horizontal, 32)
        case .vocabulary: VocabularySettings().padding(.horizontal, 32)
        case .ai: AISettings().padding(.horizontal, 32)
        }
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, projects, vocabulary, ai

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .projects: "Projects"
        case .vocabulary: "Vocabulary"
        case .ai: "AI"
        }
    }

    var glyph: Glyph {
        switch self {
        case .general: .settings
        case .projects: .folder
        case .vocabulary: .vocabulary
        case .ai: .ai
        }
    }

    /// Without the notes folder, which moved to each project (S56), and the summary model, which moved to AI.
    static let generalHeight: CGFloat = 438
    /// The tab's height on this screen: the board's, or the screen's where that is less. Snapshots keep the board's, past the screen.
    var fitted: CGFloat {
        guard ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil, let screen = NSScreen.main?.visibleFrame.height else { return height }
        return min(height, screen)
    }

    /// The window's height on this tab, the boards' (`S-9-*`, `S-12-settings-*`, `S-13-settings-ai*`); Vocabulary with several projects
    /// has no board.
    var height: CGFloat {
        switch self {
        case .general: Self.generalHeight
        case .projects: 900
        // The project key is higher than the one project's name.
        case .vocabulary: ProjectStore.shared.hasSeveral ? 424 : 400
        case .ai: 648
        }
    }
}

struct GeneralSettings: View {
    @AppStorage(CallAudio.key) private var computerAudio = true

    var body: some View {
        VStack(alignment: .leading, spacing: Instrument.settingsSectionGap) {
            SettingsSection("Recording", note: computerAudio ? "Also records what the Mac plays, such as the other people in a call."
                                                             : "Off: only your microphone is recorded. The other people in a call are lost.") {
                SettingsRow("Record call audio") { SettingsLatch(isOn: $computerAudio, name: "Record call audio") }
            }
            SettingsSection("Folders", note: "Recordings stay until you delete them.") {
                SettingsRow("Whisper models") { showInFinder(Engine.modelsDir, "Whisper models") }
                SettingsRow("Recordings") { showInFinder(Microphone.folder, "Recordings") }
            }
        }
    }

    private func showInFinder(_ folder: URL, _ name: String) -> some View {
        Button {
            // A missing project folder is never made (S56-G6).
            if folder != Microphone.folder || !ProjectStore.shared.unavailable {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            NSWorkspace.shared.open(folder)
        } label: { KeyLabel("Show in Finder") }
            .buttonStyle(.key(.small))
            .accessibilityLabel("Show in Finder, \(name)")
            .disabled(folder == Microphone.folder && ProjectStore.shared.unavailable)
    }
}

/// Settings › Projects (boards `S-12-settings-*`): the list, and the chosen project's name, folder and notes copy.
struct ProjectsSettings: View {
    @Environment(AppModel.self) private var model
    /// The project whose settings show under the list; the current one until another row is clicked.
    @State private var chosen: UUID?
    @State private var name = ""

    var body: some View {
        let store = ProjectStore.shared
        let project = store.project(chosen) ?? store.current
        VStack(alignment: .leading, spacing: Instrument.settingsSectionGap) {
            SettingsSection("Projects", note: "Remove takes a project off this list. Its files stay.") {
                // One part of the section: no groove between the list and its keys.
                VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    ForEach(store.projects.list) { each in
                        ProjectRow(project: each, chosen: each.id == project.id, current: each.id == store.current.id,
                                   gone: store.gone(each)) {
                            // The click takes no focus from the Name field, so its commit would come after the name was reset.
                            renameIfChanged(project)
                            chosen = each.id
                        }
                    }
                }
                HStack(spacing: 10) {
                    Button { model.addProject() } label: { KeyLabel("Add Project", icon: .plus, iconSize: 16) }
                        .buttonStyle(.key(.small))
                    Button { model.removeProject(project.id); chosen = nil } label: { KeyLabel("Remove") }
                        .buttonStyle(.key(.small))
                        .accessibilityLabel("Remove \(project.name)")
                        .disabled(store.projects.list.count < 2 || (project.id == store.current.id && !model.canSwitchProject))
                }
                .padding(.top, 12)
                }
            }
            SettingsSection(project.name, note: "Edits to the copies are not read back.") {
                SettingsRow("Name") {
                    Field("Name", text: $name) { renameIfChanged(project); name = current?.name ?? name }
                        .frame(width: 240)
                }
                SettingsRow("Folder") {
                    HStack(spacing: 10) {
                        Typeset(URL(filePath: project.folder).lastPathComponent, .body, Instrument.ink2).lineLimit(1).help(project.folder)
                        Button {
                            NSWorkspace.shared.open(URL(filePath: project.folder, directoryHint: .isDirectory))
                        } label: { KeyLabel("Show in Finder") }
                            .buttonStyle(.key(.small))
                            .accessibilityLabel("Show in Finder, \(project.name)")
                            .disabled(store.gone(project))
                        Button { model.chooseFolder(for: project.id, inSettings: true) } label: { KeyLabel("Choose Folder…") }
                            .buttonStyle(.key(.small))
                            .accessibilityLabel("Choose Folder…, \(project.name)")
                            // As Remove: the open project's folder changes only when it may switch.
                            .disabled(project.id == store.current.id && !model.canSwitchProject)
                    }
                }
                SettingsRow("Also save transcripts to a folder") {
                    SettingsLatch(isOn: notes(project, \.enabled), name: "Also save transcripts to a folder")
                }
                SettingsRow("Notes folder") {
                    HStack(spacing: 10) {
                        Typeset(project.notes.folder.isEmpty ? "None chosen" : URL(filePath: project.notes.folder).lastPathComponent, .bodyDigits, Instrument.ink2)
                            .lineLimit(1)
                            .help(project.notes.folder)
                        Button {
                            let panel = NSOpenPanel()
                            (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
                            guard panel.runModal() == .OK, let url = panel.url else { return }
                            // Choosing a folder means the owner wants the copies.
                            model.setNotes(of: project.id) { $0.folder = url.path; $0.enabled = true }
                        } label: { KeyLabel("Choose Folder…") }
                            .buttonStyle(.key(.small))
                            .accessibilityLabel("Choose Folder…, Notes folder")
                    }
                }
                SettingsRow("Copy only anonymized transcripts") {
                    SettingsLatch(isOn: notes(project, \.anonymizedOnly), name: "Copy only anonymized transcripts")
                }
            }
        }
        .onAppear { name = project.name }
        .onChange(of: project.id) { name = project.name }
        .onChange(of: project.name) { name = project.name }
    }

    private var current: Project? { ProjectStore.shared.project(chosen) ?? ProjectStore.shared.current }

    private func renameIfChanged(_ project: Project) {
        if name != project.name { model.renameProject(project.id, to: name) }
    }

    private func notes(_ project: Project, _ key: WritableKeyPath<Project.Notes, Bool>) -> Binding<Bool> {
        Binding(get: { project.notes[keyPath: key] }, set: { value in model.setNotes(of: project.id) { $0[keyPath: key] = value } })
    }
}

extension AgentSetup {
    /// The binary an agent's client starts with `--mcp`: this app's. Snapshots show the boards' installed app, never this Mac's home.
    static var binary: String {
        ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil ? "/Applications/Transcript.app/Contents/MacOS/Transcript"
            : Bundle.main.executablePath ?? ""
    }

    /// The privacy fact beside agent access, in Settings and onboarding.
    static let leavesThisMac = "An online AI app sends what it reads to its model. A local one, such as LM Studio, keeps it on this Mac."
}

/// The AI tab (boards `S-13-settings-ai*`): which AI apps are connected and the key to connect one, what they may read of each project,
/// and the local summary model.
struct AISettings: View {
    @AppStorage("ollamaModel") private var ollamaModel = "gemma4:12b"
    @Environment(AppModel.self) private var model

    /// Onboarding's pull goes on after it: the model it brings becomes the one above when it is in.
    private var summaryNote: String {
        if let coming = model.summaryModelComing { return StartDisplay.downloading(coming.name, coming.done) }
        return "If it is missing, get it with `ollama pull \(ollamaModel)`."
    }

    var body: some View {
        @Bindable var apps = ConnectApps.shared
        VStack(alignment: .leading, spacing: Instrument.settingsSectionGap) {
            SettingsSection("AI apps") {
                SettingsRow(apps.summary ?? "No app is connected") { ConnectAppKey(isOpen: $apps.openInSettings) }
            }
            .task { await apps.refresh() }
            SettingsSection("What AI apps can read", note: AgentSetup.leavesThisMac) {
                ForEach(ProjectStore.shared.projects.list) { project in
                    SettingsRow {
                        Typeset(project.name, .body, Instrument.ink).lineLimit(1).truncationMode(.tail).help(project.name)
                    } control: {
                        AgentReachChoice(project: project)
                    }
                }
            }
            SettingsSection("Summary", note: summaryNote) {
                SettingsRow("Summary model") { Field("Summary model", text: $ollamaModel).frame(width: 200) }
            }
        }
        .padding(.bottom, 32)
        .connectAppSheet(isOpen: $apps.openInSettings)
    }
}

/// Off, Anonymized or All for one project: the AI tab's rows and onboarding's.
struct AgentReachChoice: View {
    let project: Project
    @Environment(AppModel.self) private var model

    var body: some View {
        Choice("What AI apps can read in \(project.name)", selection: model.reach(of: project.id),
               options: [.init("Off", Project.AgentAccess.Reach.off), .init("Anonymized", .anonymized), .init("All", .all)], look: .joined)
            .fixedSize()
    }
}

extension AppModel {
    /// Saved at once, and read from the store on each get: `Transcript --mcp` reads the settings again on each call.
    func reach(of id: UUID) -> Binding<Project.AgentAccess.Reach> {
        Binding { ProjectStore.shared.project(id)?.agents.reach ?? .off } set: { reach in ProjectStore.shared.change { $0.setReach(id, to: reach) } }
    }
}

/// Connect App… in the app menu: the AI tab, with the Connect App sheet open.
struct ConnectAppItem: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Connect App…") {
            model.settingsTab = .ai
            ConnectApps.shared.openInSettings = true
            openSettings()
        }
        .keyboardShortcut("k", modifiers: [.command, .control])
    }
}

/// A project in Settings' list (`.pj-row`): its folder, name and path, and Current on the current one.
private struct ProjectRow: View {
    let project: Project
    let chosen: Bool
    let current: Bool
    let gone: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 12) {
                GlyphImage(gone ? .folderGone : .folder).foregroundStyle(Instrument.ink2)
                VStack(alignment: .leading, spacing: 0) {
                    Typeset(project.name, .label, Instrument.ink)
                    Typeset(gone ? "Folder not found · \(project.folder)" : Projects.shown(project.folder), .note, Instrument.ink2)
                        .lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if current { Typeset("Current", .tapeKept, Instrument.ink2) }
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(chosen ? Instrument.ink.opacity(0.07) : .clear, in: .rect(cornerRadius: 12))
            .padding(.horizontal, -14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(project.name)
        .accessibilityValue((current ? "Current, " : "") + (gone ? "Folder not found" : Projects.shown(project.folder)))
        .accessibilityAddTraits(chosen ? .isSelected : [])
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
            if let note { CodeWords(text: note, style: .note).padding(.top, 8) }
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

/// Names and terms every transcription in a project should spell right, app and CLI. It opens on the current project; any other's list
/// is edited here too, without switching to it.
struct VocabularySettings: View {
    private let store = ProjectStore.shared
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @FocusState private var focused: Bool

    var body: some View {
        // A picked project may be removed meanwhile.
        let project = store.project(model.vocabularyProject) ?? store.current
        let note = Vocabulary.fitNote(Vocabulary.terms(from: project.vocabulary))
        VStack(alignment: .leading, spacing: 0) {
            // Each project has its own list (#173): the title says whose this is.
            if store.hasSeveral {
                KeyPicker("Project", selection: Binding { project.id } set: { model.vocabularyProject = $0 },
                          options: store.projects.list.map { .init($0.name, $0.id, detail: $0.id == store.current.id ? "Current project" : nil) },
                          size: .small, icon: .folder, fill: .leading)
                    // As wide as the sidebar's project key, so a long name ends in an ellipsis.
                    .frame(width: 214, alignment: .leading)
                    .padding(.bottom, 14)
            } else {
                Typeset(project.name, .label, Instrument.ink2)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 10)
            }
            // A TextEditor, not a vertical TextField: there Return would submit instead of starting a new line.
            TextEditor(text: Binding { store.project(project.id)?.vocabulary ?? "" } set: { store.setVocabulary(of: project.id, to: $0) })
                .padding(.horizontal, -5) // the text view's own inset: the words start where the board's do
                .typeset(project.vocabulary, .said, Instrument.ink)
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .focused($focused)
                .focusEffectDisabled()
                .accessibilityLabel("Vocabulary for \(project.name)")
                // An editor of its own for each project: one project's names never reach another's list.
                .id(project.id)
                .padding(EdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20))
                .frame(height: 190)
                .opening(.paper)
                .overlay { if focused { FocusRing(corner: 30, out: Instrument.ringField) } }
            Typeset("One name or term per line, spelled right.", .note, Instrument.ink2).padding(.top, 8)
            Typeset("Used only for recordings in this project.", .note, Instrument.ink2)
            if let note { Typeset(note, .note, Instrument.ink2) }
        }
        // The window's Undo is shared: without this it would change the list no longer shown.
        .onChange(of: project.id) { undoManager?.removeAllActions() }
        // Another tab, a closed window (which may keep its views) or another current project: the current project again.
        .onDisappear { model.vocabularyProject = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
            if ($0.object as? NSWindow)?.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" { model.vocabularyProject = nil }
        }
        .onChange(of: store.current.id) { model.vocabularyProject = nil }
    }
}

extension View {
    /// Choose Folder… on a project with recordings (board `S-12-folder-change`): move them, or leave them where they are.
    func folderChangeAlert(inSettings: Bool) -> some View { modifier(FolderChangeAlert(inSettings: inSettings)) }
}

private struct FolderChangeAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    let inSettings: Bool

    func body(content: Content) -> some View {
        let change = model.folderChange
        let open = Binding(get: { model.folderChange?.inSettings == inSettings }, set: { if !$0 { model.folderChange = nil } })
        let count = change?.count ?? 0
        content.ownAlert("Move \(count) recording\(count == 1 ? "" : "s") to “\(change?.folder.lastPathComponent ?? "")”?", isOpen: open,
                         "\(count == 1 ? "It is" : "They are") now in \(Projects.shown(change?.from ?? "")). Use Folder as Is leaves \(count == 1 ? "it" : "them") there.",
                         keys: [.cancel(), .init("Use Folder as Is") { apply(change, move: false) }, .init("Move Files", .ink) { apply(change, move: true) }],
                         width: 440)
    }

    private func apply(_ change: FolderChange?, move: Bool) {
        guard let change else { return }
        model.folderChange = nil
        model.setFolder(of: change.project, to: change.folder, move: move)
    }
}
