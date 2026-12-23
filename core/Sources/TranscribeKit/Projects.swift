import Foundation

/// A name and one folder that new recordings and their transcripts go to, with its own notes copy (S56) and vocabulary (#173).
public struct Project: Codable, Equatable, Sendable, Identifiable {
    public struct Notes: Codable, Equatable, Sendable {
        public var enabled = false
        public var folder = ""
        public var anonymizedOnly = false
        public init(enabled: Bool = false, folder: String = "", anonymizedOnly: Bool = false) {
            self.enabled = enabled
            self.folder = folder
            self.anonymizedOnly = anonymizedOnly
        }
    }

    /// Whether agents may read this project through `Transcript --mcp` (#177), and only its anonymized copies.
    public struct AgentAccess: Codable, Equatable, Sendable {
        public var enabled = false
        public var anonymizedOnly = true
        public init(enabled: Bool = false, anonymizedOnly: Bool = true) {
            self.enabled = enabled
            self.anonymizedOnly = anonymizedOnly
        }

        /// What agents may read, as the AI tab's one choice: nothing, the anonymized copies, or everything.
        public enum Reach: Hashable, Sendable { case off, anonymized, all }

        public var reach: Reach { !enabled ? .off : anonymizedOnly ? .anonymized : .all }

        public init(_ reach: Reach) { self.init(enabled: reach != .off, anonymizedOnly: reach != .all) }
    }

    public var id: UUID
    public var name: String
    public var folder: String
    public var notes: Notes
    /// As the owner typed it: one term per line, commas also split (`Vocabulary.terms`).
    public var vocabulary: String
    public var agents: AgentAccess

    public init(id: UUID = UUID(), name: String, folder: String, notes: Notes = Notes(), vocabulary: String = "",
                agents: AgentAccess = AgentAccess()) {
        self.id = id
        self.name = name
        self.folder = folder
        self.notes = notes
        self.vocabulary = vocabulary
        self.agents = agents
    }

    private enum CodingKeys: String, CodingKey { case id, name, folder, notes, vocabulary, agents }

    /// Where `load` puts the list from before projects had their own (#173).
    static let legacyVocabulary = CodingUserInfoKey(rawValue: "legacyVocabulary")!

    /// A project saved before #173 has no vocabulary: it gets the old global list. One saved since keeps its own, also empty.
    /// Projects saved before agent access have no key: they load with it off.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        folder = try values.decode(String.self, forKey: .folder)
        notes = try values.decode(Notes.self, forKey: .notes)
        vocabulary = try values.decodeIfPresent(String.self, forKey: .vocabulary)
            ?? decoder.userInfo[Self.legacyVocabulary] as? String ?? ""
        agents = try values.decodeIfPresent(AgentAccess.self, forKey: .agents) ?? AgentAccess()
    }
}

/// The owner's projects; exactly one is current. Never fewer than one.
public struct Projects: Codable, Equatable, Sendable {
    public static let key = "projects"
    public static let defaultName = "My Recordings"

    public enum Problem: Error, Equatable {
        case noName, nameTaken(String), folderTaken(String), lastProject
        /// The folder is the installed app's, and this is a test copy.
        case offLimits
    }

    /// `cantWrite`: the folder is there but takes no new file (a read-only share, no permission): "can't write here" (decision 17).
    public enum FolderState: Equatable, Sendable { case present, missing, notAFolder, cantWrite }

    public private(set) var list: [Project]
    public private(set) var currentID: UUID
    /// A test copy only: the installed app's folders, which no project and no notes copy may be in. Set at each launch, never saved.
    private var offLimits: [String] = []

    private enum CodingKeys: String, CodingKey { case list, currentID }

    public init(_ first: Project, offLimits: [String] = []) { (list, currentID, self.offLimits) = ([first], first.id, offLimits) }

    init(list: [Project], currentID: UUID) { (self.list, self.currentID) = (list, currentID) }

    public var current: Project { list.first { $0.id == currentID } ?? list[0] }

    /// The saved list, or one "My Recordings" at `library` with the notes settings from before projects (S56-G2). The old global
    /// vocabulary goes into every project that has none yet (#173); that setting is read, never changed. `offLimits`: in a test
    /// copy, the installed app's folders.
    public static func load(_ defaults: UserDefaults, library: String, offLimits: [String] = []) -> Projects {
        let legacy = defaults.string(forKey: "vocabulary") ?? ""
        let decoder = JSONDecoder()
        decoder.userInfo[Project.legacyVocabulary] = legacy
        if let data = defaults.data(forKey: key), var saved = try? decoder.decode(Projects.self, from: data),
           !saved.list.isEmpty {
            saved.offLimits = offLimits
            return saved.keptOut(library: library)
        }
        let notes = Project.Notes(enabled: defaults.bool(forKey: "notesEnabled"),
                                  folder: defaults.string(forKey: "notesFolder") ?? "",
                                  anonymizedOnly: defaults.bool(forKey: "notesAnonymizedOnly"))
        let first = Project(name: defaultName, folder: library, notes: notes, vocabulary: legacy)
        return Projects(first, offLimits: offLimits).keptOut(library: library)
    }

    /// What is saved in an `offLimits` folder moves out: a project to `library`, a notes copy to none. Several such projects, or one
    /// when `library` is in use, would share a folder: only the current one or the first is kept. Dropping the others is safe: no
    /// file is touched, and only the test copy's own list loses their names and settings, never the installed app's.
    private func keptOut(library: String) -> Projects {
        var kept = self
        for project in list where isOffLimits(project.notes.folder) { kept.update(project.id) { $0.notes = .init() } }
        let theirs = list.filter { isOffLimits($0.folder) }
        guard let one = theirs.first(where: { $0.id == currentID }) ?? theirs.first else { return kept }
        for project in theirs where project.id != one.id { try? kept.remove(project.id) }
        do { try kept.setFolder(one.id, to: library) } catch { try? kept.remove(one.id) }
        return kept
    }

    /// The folder is one of `offLimits` or inside it. One around it is not: a project lists and writes only its folder's own files.
    private func isOffLimits(_ folder: String) -> Bool {
        guard !folder.isEmpty, !offLimits.isEmpty else { return false }
        let file = Self.file(folder).lowercased()
        return offLimits.contains { Self.inside(file, Self.file($0).lowercased()) }
    }

    public func save(_ defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    public mutating func add(name: String, folder: String, notes: Project.Notes = .init()) throws -> Project {
        let project = Project(name: try checked(name, for: nil), folder: try checked(folder: folder, for: nil), notes: try checked(notes))
        list.append(project)
        return project
    }

    public mutating func rename(_ id: UUID, to name: String) throws {
        let name = try checked(name, for: id)
        update(id) { $0.name = name }
    }

    public mutating func setFolder(_ id: UUID, to folder: String) throws {
        let folder = try checked(folder: folder, for: id)
        update(id) { $0.folder = folder }
    }

    public mutating func setNotes(_ id: UUID, to notes: Project.Notes) throws {
        let notes = try checked(notes)
        update(id) { $0.notes = notes }
    }

    /// Access that goes from off to on starts at anonymized copies only, whatever it was before (#177).
    public mutating func setAgents(_ id: UUID, to agents: Project.AgentAccess) {
        update(id) { project in
            let opened = agents.enabled && !project.agents.enabled
            project.agents = agents
            if opened { project.agents.anonymizedOnly = true }
        }
    }

    /// A choice made outright: All is All (only the on switch starts at anonymized copies).
    public mutating func setReach(_ id: UUID, to reach: Project.AgentAccess.Reach) { update(id) { $0.agents = .init(reach) } }

    public mutating func setVocabulary(_ id: UUID, to vocabulary: String) { update(id) { $0.vocabulary = vocabulary } }

    /// Takes the project off the list; its files stay where they are.
    public mutating func remove(_ id: UUID) throws {
        guard list.count > 1 else { throw Problem.lastProject }
        list.removeAll { $0.id == id }
        if !list.contains(where: { $0.id == currentID }) { currentID = list[0].id }
    }

    public mutating func select(_ id: UUID) {
        if list.contains(where: { $0.id == id }) { currentID = id }
    }

    private mutating func update(_ id: UUID, _ change: (inout Project) -> Void) {
        if let index = list.firstIndex(where: { $0.id == id }) { change(&list[index]) }
    }

    private func checked(_ name: String, for id: UUID?) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Problem.noName }
        if let other = list.first(where: { $0.id != id && $0.name.compare(name, options: .caseInsensitive) == .orderedSame }) {
            throw Problem.nameTaken(other.name)
        }
        return name
    }

    /// Two projects in one folder, or one inside another's, would show each other's files.
    private func checked(folder: String, for id: UUID?) throws -> String {
        guard !isOffLimits(folder) else { throw Problem.offLimits }
        let folder = Self.normalized(folder)
        if let other = list.first(where: {
            $0.id != id && (Self.inside(folder, Self.normalized($0.folder)) || Self.inside(Self.normalized($0.folder), folder))
        }) {
            throw Problem.folderTaken(other.name)
        }
        return folder
    }

    private func checked(_ notes: Project.Notes) throws -> Project.Notes {
        guard !isOffLimits(notes.folder) else { throw Problem.offLimits }
        return notes
    }

    private static func inside(_ a: String, _ b: String) -> Bool { a == b || a.hasPrefix(b == "/" ? b : b + "/") }

    static func normalized(_ path: String) -> String {
        URL(filePath: path, directoryHint: .isDirectory).standardizedFileURL.path(percentEncoded: false)
            .replacing(/(.)\/+$/) { $0.1 + "" }
    }

    /// `checksWriting`: onboarding's projects step asks; the record guard and Settings do not yet (decision 17, parked).
    public static func state(of folder: String, checksWriting: Bool = false) -> FolderState {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder) else { return .missing }
        guard isFolder.boolValue else { return .notAFolder }
        return checksWriting && !FileManager.default.isWritableFile(atPath: folder) ? .cantWrite : .present
    }

    /// Onboarding's projects step (decision 17), with the write check. `own`: the app's own Recordings folder, made with the first
    /// recording, so not there yet is fine. Paths are compared as files: a trailing slash, "~", ".." or a link make no difference.
    public static func stepState(of folder: String, own: String, home: String = NSHomeDirectory()) -> FolderState {
        let state = state(of: folder, checksWriting: true)
        return state == .missing && same(folder, own, home: home) ? .present : state
    }

    static func same(_ a: String, _ b: String, home: String) -> Bool { file(a, home: home) == file(b, home: home) }

    /// The path as the disk has it, whether or not the folder is there: "~", "..", links and a trailing slash resolved.
    private static func file(_ path: String, home: String = NSHomeDirectory()) -> String {
        let expanded = path == "~" ? home : path.hasPrefix("~/") ? home + path.dropFirst(1) : path
        var url = URL(filePath: expanded, directoryHint: .isDirectory).standardizedFileURL, rest: [String] = []
        // Links resolve only in folders that are there: resolve the deepest one, then add the rest back.
        while !FileManager.default.fileExists(atPath: url.path), url.pathComponents.count > 1 {
            rest.insert(url.lastPathComponent, at: 0)
            url.deleteLastPathComponent()
        }
        return rest.reduce(url.resolvingSymlinksInPath()) { $0.appending(path: $1) }.path(percentEncoded: false)
            .replacing(/(.)\/+$/) { $0.1 + "" }
    }

    /// "~/Projekt/Nordlykt" for a folder in the home folder.
    public static func shown(_ path: String, home: String = NSHomeDirectory()) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}

/// A transcript's files are named by its day and title (S56-G9).
public enum FileNames {
    /// "yyyy-MM-dd title", with " 2", " 3"… when `taken` (base names, case ignored as on the Mac's disk) holds it.
    public static func base(date: Date, title: String, taken: Set<String>) -> String {
        let taken = Set(taken.map { $0.lowercased() })
        var number = 1
        while true {
            let base = String(Transcript.noteFileName(date: date, title: title, number: number).dropLast(3))
            if !taken.contains(base.lowercased()) { return base }
            number += 1
        }
    }
}
