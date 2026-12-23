// grid: boards
import AppKit
import SwiftUI
import TranscribeKit

/// Step 4, Projects (`V5-files`, `V5-4-*`): the projects, each with its folder and Choose Folder… (Locate Folder… where it is gone),
/// the first problem under them, and the folders' picture on the right. Add Project adds one as Settings does; Continue is always on.
/// A folder that is not there or can't be written (decisions 16, 17) says so in its row, under the list and in the picture.
struct ProjectsStep: OnboardingStepView {
    @Environment(AppModel.self) private var model
    /// Read at decision 17's three moments only: the step opens, its window becomes key (`folderCheck`), a folder is chosen.
    @State private var facts: [UUID: Facts] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let snapshotStates = ["V5-files", "V5-4-none", "V5-4-one", "V5-4-three", "V5-4-many", "V5-4-long-name", "V5-4-folder-missing",
                                 "V5-4-cant-write", "V5-4-folder-taken"]

    /// A project's folder: its meetings and whether it is there and takes new files.
    struct Facts: Equatable {
        var count = 0
        var state = Projects.FolderState.present
    }

    var body: some View {
        let projects = ProjectStore.shared.projects.list
        let shown = Snapshot.voice == nil ? facts : Self.fixture
        let states = projects.map { shown[$0.id]?.state ?? .present }
        let trouble = zip(projects, states).first { $0.1 != .present }
        let problem = trouble.map { Self.problem($0.0, $0.1) }
        let scrolls = ProjectsLayout.listScrolls(projects.count, problem: problem != nil)
        ZStack(alignment: .topLeading) {
            StepHead(title: "Sort meetings into projects", line: "Each has its own folder and vocabulary.")
            VStack(alignment: .leading, spacing: 16) {
                Group {
                    if scrolls {
                        ScrollView(.vertical) { rows(projects, states) }.frame(height: ProjectsLayout.listHeight(problem: problem != nil))
                    } else {
                        rows(projects, states).overlay(alignment: .bottom) { Instrument.barLine.frame(height: 1).offset(y: 1) }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Projects")
                if let problem, let trouble {
                    VStack(alignment: .leading, spacing: 0) {
                        // Can't write: the row keeps its folder and the picture says the problem, so here only the fix, in ink as an
                        // error's words.
                        if trouble.1 == .cantWrite {
                            Typeset(Failure.cantWriteFix, .body, Instrument.ink).fixedSize(horizontal: false, vertical: true)
                        } else {
                            Typeset(problem.failureReason ?? "", .label, Instrument.ink)
                            Typeset(problem.recoverySuggestion ?? "", .body, Instrument.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, scrolls ? 0 : 1)
                    .accessibilityElement(children: .combine)
                    .transition(.note(reduceMotion))
                }
            }
            .frame(width: 340, alignment: .leading)
            .offset(x: 56, y: 160)
            FolderPicture(folders: zip(projects, states).map { project, state in
                FolderPicture.Folder(name: project.name, count: shown[project.id]?.count ?? 0, state: state)
            })
            .offset(x: 440, y: 48)
        }
        .frame(width: 960, height: 600, alignment: .topLeading)
        .task(id: projects.map(\.folder) + [String(model.folderCheck)]) {
            guard Snapshot.voice == nil else { return }
            facts = Self.facts(projects)
        }
        // Said once, as it shows: a folder that is gone or can't be written, and the fix.
        .onChange(of: problem?.errorDescription, initial: true) { _, now in
            if let now, Snapshot.voice == nil { AccessibilityNotification.Announcement(now).post() }
        }
    }

    private func rows(_ projects: [Project], _ states: [Projects.FolderState]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(zip(projects, states)), id: \.0.id) { project, state in
                ProjectLine(project: project, state: state) {
                    model.chooseFolder(for: project.id, inSettings: false)
                    model.folderCheck += 1
                }
            }
        }
    }

    static func press(_ key: Onboarding.Key, in model: AppModel) -> Bool {
        guard key == .addProject else { return false }
        model.addProject()
        return true
    }

    /// A board's made-up project; never the owner's.
    private struct Made {
        let name, folder: String
        var count = 0
        var state = Projects.FolderState.present
    }

    /// Snapshot mode's counts and folder states: the boards' projects have no folders on this Mac.
    private static var fixture: [UUID: Facts] = [:]

    static func snapshot(_ state: String, in model: AppModel) {
        let documents = NSHomeDirectory() + "/Documents/"
        let mine = { (name: String, count: Int) in Made(name: name, folder: documents + name, count: count) }
        let made: [Made] = switch state {
        case "V5-4-none": []
        case "V5-4-one": [mine("Client interviews", 5)]
        case "V5-4-three": [mine("Weekly check-ins", 12), mine("Client interviews", 5), mine("Team retros", 3)]
        case "V5-4-many":
            [mine("Weekly check-ins", 12), mine("Client interviews", 5), mine("Team retros", 3), mine("Board meetings", 9), mine("Hiring", 4),
             mine("User research", 7), mine("Sales calls", 21), mine("One-to-ones", 16)]
        case "V5-4-long-name": [mine("Weekly check-ins", 12),
                                Made(name: "Steering group, Regional healthcare research programme",
                                     folder: documents + "…/Steering group 2026", count: 5)] // The board draws the middle cut done.
        case "V5-4-folder-missing": [mine("Weekly check-ins", 12), Made(name: "Client interviews", folder: "/Volumes/Projects/Client interviews",
                                                                        state: .missing)]
        case "V5-4-cant-write": [mine("Weekly check-ins", 12), Made(name: "Shared interviews", folder: "/Volumes/Team/Interviews", count: 5,
                                                                    state: .cantWrite)]
        default: [mine("Weekly check-ins", 12), mine("Client interviews", 5)]
        }
        guard let first = made.first else {
            fixture = [ProjectStore.shared.current.id: Facts()]
            return
        }
        var projects = Projects(Project(name: first.name, folder: first.folder))
        for project in made.dropFirst() { _ = try? projects.add(name: project.name, folder: project.folder) }
        ProjectStore.shared.show(projects)
        fixture = Dictionary(uniqueKeysWithValues: zip(projects.list, made).map { ($0.id, Facts(count: $1.count, state: $1.state)) })
        if state == "V5-4-folder-taken" { model.error = .projectProblem(Projects.Problem.folderTaken("Weekly check-ins")) }
    }

    /// Each project's meetings (anonymized copies left out) and folder state.
    private static func facts(_ projects: [Project]) -> [UUID: Facts] {
        let own = Engine.support.appending(path: "Recordings").path
        return Dictionary(uniqueKeysWithValues: projects.map { project in
            (project.id, Facts(count: AppModel.recordings(in: project.folder).filter { !$0.anonymized }.count,
                               state: Projects.stepState(of: project.folder, own: own)))
        })
    }

    private static func problem(_ project: Project, _ state: Projects.FolderState) -> Failure {
        state == .cantWrite ? .cantWrite(project.name, at: Projects.shown(project.folder)) : .projectGone(project.name)
    }
}

extension Failure {
    /// Decision 17: the folder is there but takes no new file.
    static func cantWrite(_ name: String, at path: String) -> Failure {
        Failure("Can’t save to \(name)", fix: "\(AppInfo.name) can’t write to \(path). \(cantWriteFix)")
    }
    /// Under step 4's list, alone: its row and the picture say the problem.
    static let cantWriteFix = "Choose another folder, or ask its owner for access."
}

/// What a folder's state looks like and says, in the row, the picture and its label (`V5-4-folder-missing`, `V5-4-cant-write`).
extension Projects.FolderState {
    var gone: Bool { self == .missing || self == .notAFolder }
    var look: FolderPicture.Look { gone ? .gone : self == .cantWrite ? .locked : .open }
    /// The row's second line in place of the folder. A folder that can't be written keeps its path: the picture and the fix say it.
    var rowNote: String? { gone ? "Folder not found" : nil }
    /// The picture's line in place of the count.
    var pictureNote: String? { gone ? "Folder not found" : self == .cantWrite ? "Can’t write here" : nil }
}

/// A project's row: its folder glyph, name and folder (or what is wrong with it), and the key that chooses another folder.
private struct ProjectLine: View {
    let project: Project
    let state: Projects.FolderState
    let choose: () -> Void

    var body: some View {
        let gone = state.gone
        HStack(spacing: 12) {
            GlyphImage(gone ? .folderGone : .folder, size: 16).foregroundStyle(Instrument.ink2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Typeset(project.name, .label, Instrument.ink).lineLimit(1).truncationMode(.tail).help(project.name)
                if let note = state.rowNote {
                    Typeset(note, .body, Instrument.ink).lineLimit(1)
                } else {
                    Typeset(Projects.shown(project.folder), .body, Instrument.ink2).lineLimit(1).truncationMode(.middle).help(project.folder)
                        .accessibilityValue(state == .cantWrite ? "Can’t write to this folder" : "")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let key = gone ? "Locate Folder…" : "Choose Folder…"
            Button(action: choose) { KeyLabel(key) }
                .buttonStyle(.key(.small))
                // The cap in the row's middle, its wall under it.
                .padding(.top, KeySize.small.travel)
                .accessibilityLabel("\(key) \(project.name)")
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Instrument.barLine.frame(height: 1).offset(y: -1) }
        .padding(.top, 1)
        .accessibilityElement(children: .contain)
    }
}
