// grid: boards
import SwiftUI
import TranscribeKit

/// The sidebar's project key (boards `S-12-*`): the current project. Opened, it shows the Instrument's own menu (`S-12-switcher`),
/// as the window's other menus do; File › Project has the same lines with their shortcuts.
struct ProjectKey: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var open = false

    var body: some View {
        let store = ProjectStore.shared
        Button { open = true } label: {
            KeyLabel(store.current.name, icon: store.unavailable ? .folderGone : .folder, tint: store.unavailable ? Instrument.warn : Instrument.ink2)
        }
        .buttonStyle(KeyStyle(face: KeyFace(size: .small, fill: .leading, popUp: true, leading: 11, washes: true)))
        // Under the key, as wide as it.
        .ownMenu("Project", isOpen: $open, lines, width: 214, at: MenuPlace(opener: .bottomLeading, menu: .topLeading, x: 0, y: 4)) // grid: ok the key's width and gap
        .onReceive(Snapshot.opensMenu) { open = $0.object as? String == "Project" }
        .help("Switch Project (Control-Command-1 to 9)")
        .accessibilityLabel("Project")
        .accessibilityValue(store.current.name + (store.unavailable ? ", folder not found" : ""))
        .padding(EdgeInsets(top: 0, leading: 8, bottom: 2, trailing: 8)) // grid: ok the board's `.pj-k`
        .accessibilityElement(children: .contain)
    }
}

extension ProjectKey {
    /// The same lines as `ProjectMenuItems`.
    private var lines: [MenuLine] {
        let store = ProjectStore.shared
        return store.projects.list.map { project in
            MenuLine(project.name, checked: project.id == store.current.id, off: !model.canSwitchProject) { model.switchProject(to: project.id) }
        } + [.separator, MenuLine("New Project…", checked: false) { model.addProject() }, MenuLine("Edit Projects…", checked: false) {
            model.settingsTab = .projects
            openSettings()
        }]
    }
}

/// Every project, the current one checked, then New Project… and Edit Projects…: File › Project.
struct ProjectMenuItems: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let store = ProjectStore.shared
        ForEach(Array(store.projects.list.enumerated()), id: \.element.id) { index, project in
            Toggle(project.name, isOn: Binding { project.id == store.current.id } set: { if $0 { model.switchProject(to: project.id) } })
                .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .control]) : nil)
                .disabled(!model.canSwitchProject)
        }
        Divider()
        Button("New Project…") { model.addProject() }
            .keyboardShortcut("n", modifiers: [.command, .control])
        Button("Edit Projects…") {
            model.settingsTab = .projects
            openSettings()
        }
        .keyboardShortcut(",", modifiers: [.command, .control])
    }
}

/// File › Move to Project and the row menu's: every project but the current one.
struct MoveToProjectItems: View {
    let model: AppModel

    var body: some View {
        let store = ProjectStore.shared
        // ⌃⌥⌘ and the project's number in the switcher, so a project keeps one number in both menus.
        ForEach(Array(store.projects.list.enumerated()).filter { $0.element.id != store.current.id }, id: \.element.id) { index, project in
            Button(project.name) { if let item = model.item { model.move(item, to: project.id) } }
                .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .control, .option]) : nil)
        }
    }
}

/// While a row is dragged, the projects as a menu under the key: a row dropped on one moves there (board `S-12-drag-to-project`).
struct ProjectDropList: View {
    @Environment(AppModel.self) private var model
    @State private var target: UUID?

    var body: some View {
        let store = ProjectStore.shared
        if let row = model.draggingRow ?? Snapshot.dragging {
            let lines = store.projects.list.map { project in
                MenuLine(project.name, checked: project.id == store.current.id)
            }
            let lit = { (project: Project) in (Snapshot.dropTarget ?? target) == project.id && project.id != store.current.id }
            MenuBody(lines: lines, lit: nil, width: 214, fill: { index in
                lit(store.projects.list[index]) ? Instrument.blue.opacity(0.12) : .clear
            })
                // The drop target's ring over its words (`.pm .item.drop`).
                .overlay(alignment: .topLeading) {
                    // Each line takes the drop where it is drawn.
                    VStack(spacing: 1) { // grid: ok the menu's gap
                        ForEach(store.projects.list) { project in
                            RoundedRectangle(cornerRadius: Instrument.litLine, style: .continuous) // grid: ok the lit line's corner
                                .strokeBorder(lit(project) ? Instrument.blue : .clear, lineWidth: 2)
                                .contentShape(.rect)
                                .frame(height: 30) // grid: ok the menu's line
                                .dropDestination(for: String.self) { ids, _ in
                                    guard project.id != store.current.id, ids.first == row.id else { return false }
                                    model.draggingRow = nil
                                    model.move(row, to: project.id)
                                    return true
                                } isTargeted: { if $0 { target = project.id } else if target == project.id { target = nil } }
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(EdgeInsets(top: 7, leading: 7, bottom: 11, trailing: 7))
                }
                // The drag has no end of its own to tell: the list goes once no button is down.
                .task {
                    while model.draggingRow != nil, Snapshot.dragging == nil {
                        try? await Task.sleep(for: .milliseconds(200))
                        if NSEvent.pressedMouseButtons == 0 { model.draggingRow = nil }
                    }
                }
        }
    }
}

/// In the list's place when the current project's folder is gone (board `S-12-folder-missing`, S56-G6).
struct FolderGone: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = ProjectStore.shared
        VStack(spacing: 6) {
            GlyphImage(.caution, size: 28).foregroundStyle(Instrument.warn).padding(.bottom, 4).accessibilityHidden(true) // grid: ok the board's `.pj-w`
                // The board's glyph sits in an inline span, over its line's descent.
                .offset(y: -4) // grid: ok the board's `.pj-w`
            Typeset("Folder not found", .emptyTitle, Instrument.ink).accessibilityAddTraits(.isHeader)
            Typeset(store.current.folder, .body, Instrument.ink2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button { model.chooseFolder(for: store.current.id, inSettings: false) } label: { KeyLabel("Locate Folder…") }
                .buttonStyle(.key(.small))
                .padding(.top, 10) // grid: ok the board's `.pj-gone .key`
        }
        .padding(EdgeInsets(top: 0, leading: 24, bottom: 44, trailing: 24)) // grid: ok the board's `.pj-gone` in the list's 8, over the key's room
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
