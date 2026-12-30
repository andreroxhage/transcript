import AppKit
import TranscribeKit

/// The projects (S56): which folder is the library, and where its notes copies go.
@Observable
final class ProjectStore {
    static let shared = ProjectStore()

    private(set) var projects: Projects
    /// The current project's folder, checked at launch, when the app comes forward and when a disk mounts (S56-G6).
    var state: Projects.FolderState = .present
    /// Snapshot mode and the self-tests: made-up projects, never saved, and the notes settings from the arguments.
    let isolated = CLI.selfTestFolder != nil || !ProcessInfo.processInfo.environment["APP_SNAPSHOT", default: ""].isEmpty
    @ObservationIgnored private var mounts: [NSObjectProtocol] = []

    init() {
        let library = Engine.support.appending(path: "Recordings").path
        // Not saved until the owner changes something: the app's own folder is found again at each launch (DataMove).
        // The made-up project's vocabulary is the arguments' (snap.sh's sample), never the owner's.
        projects = isolated ? Projects(Project(name: Projects.defaultName, folder: library, vocabulary: Self.arguedVocabulary))
                            : Projects.load(.standard, library: library, offLimits: DataMove.atLaunch.offLimits)
        check()
        let center = NSWorkspace.shared.notificationCenter
        mounts = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification].map {
            center.addObserver(forName: $0, object: nil, queue: .main) { _ in MainActor.assumeIsolated { ProjectStore.shared.check() } }
        } + [NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ProjectStore.shared.check() }
        }]
    }

    var current: Project { projects.current }
    var hasSeveral: Bool { projects.list.count > 1 }
    func project(_ id: UUID?) -> Project? { projects.list.first { $0.id == id } }
    var folder: URL { URL(filePath: current.folder, directoryHint: .isDirectory) }
    /// A missing folder is created when the first file goes in: only one that was there and is gone stops recording.
    var unavailable: Bool { state != .present }

    var notes: Project.Notes {
        guard isolated else { return current.notes }
        let defaults = UserDefaults.standard
        return .init(enabled: defaults.bool(forKey: "notesEnabled"), folder: defaults.string(forKey: "notesFolder") ?? "",
                     anonymizedOnly: defaults.bool(forKey: "notesAnonymizedOnly"))
    }

    /// `-vocabulary` from the arguments only (snap.sh's sample): never the owner's saved list, which `UserDefaults.standard` would find.
    static var arguedVocabulary: String {
        UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["vocabulary"] as? String ?? ""
    }

    /// The current project's vocabulary (#173): what the panels count and every run uses.
    var vocabulary: String {
        get { current.vocabulary }
        set { setVocabulary(of: current.id, to: newValue) }
    }
    var vocabularyTerms: [String] { Vocabulary.terms(from: vocabulary) }

    /// Any project's list, as Settings edits it. Saved without `check()`: Settings sets it at each keystroke, and a list cannot change
    /// the folder's state.
    func setVocabulary(of id: UUID, to vocabulary: String) {
        projects.setVocabulary(id, to: vocabulary)
        if !isolated { projects.save(.standard) }
    }

    func check() {
        // The app's own folder is made when the first recording goes in, as before projects.
        let own = current.folder == Engine.support.appending(path: "Recordings").path
        state = isolated ? (madeUpGone.contains(current.id) ? .missing : .present) : own ? .present : Projects.state(of: current.folder)
    }

    /// Whether a project's folder is gone: the boards' made-up projects say so themselves.
    func gone(_ project: Project) -> Bool {
        if isolated { return madeUpGone.contains(project.id) }
        return project.id == current.id ? unavailable : Projects.state(of: project.folder) != .present
    }

    func change(_ change: (inout Projects) throws -> Void) rethrows {
        var changed = projects
        try change(&changed)
        projects = changed
        if !isolated { projects.save(.standard) }
        check()
    }

    /// Snapshot mode only: the boards' made-up projects, and those whose folder is gone.
    @ObservationIgnored private var madeUpGone: Set<UUID> = []

    func show(_ made: Projects, gone: Set<UUID> = []) {
        guard isolated else { return }
        projects = made
        madeUpGone = gone
        check()
    }
}
