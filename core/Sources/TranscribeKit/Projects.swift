import Foundation

/// A name and one folder that new recordings and their transcripts go to, with its own notes copy (S56).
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

    public var id: UUID
    public var name: String
    public var folder: String
    public var notes: Notes

    public init(id: UUID = UUID(), name: String, folder: String, notes: Notes = Notes()) {
        self.id = id
        self.name = name
        self.folder = folder
        self.notes = notes
    }
}

/// The owner's projects; exactly one is current. Never fewer than one.
public struct Projects: Codable, Equatable, Sendable {
    public static let key = "projects"
    public static let defaultName = "My Recordings"

    public enum Problem: Error, Equatable {
        case noName, nameTaken(String), folderTaken(String), lastProject
    }

    public enum FolderState: Equatable, Sendable { case present, missing, notAFolder }

    public private(set) var list: [Project]
    public private(set) var currentID: UUID

    public init(_ first: Project) { (list, currentID) = ([first], first.id) }

    init(list: [Project], currentID: UUID) { (self.list, self.currentID) = (list, currentID) }

    public var current: Project { list.first { $0.id == currentID } ?? list[0] }

    /// The saved list, or one "My Recordings" at `library` with the notes settings from before projects (S56-G2).
    public static func load(_ defaults: UserDefaults, library: String) -> Projects {
        if let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode(Projects.self, from: data),
           !saved.list.isEmpty {
            return saved
        }
        let notes = Project.Notes(enabled: defaults.bool(forKey: "notesEnabled"),
                                  folder: defaults.string(forKey: "notesFolder") ?? "",
                                  anonymizedOnly: defaults.bool(forKey: "notesAnonymizedOnly"))
        let first = Project(name: defaultName, folder: library, notes: notes)
        return Projects(first)
    }

    public func save(_ defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    public mutating func add(name: String, folder: String, notes: Project.Notes = .init()) throws -> Project {
        let project = Project(name: try checked(name, for: nil), folder: try checked(folder: folder, for: nil), notes: notes)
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

    public mutating func setNotes(_ id: UUID, to notes: Project.Notes) { update(id) { $0.notes = notes } }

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
        let folder = Self.normalized(folder)
        let inside = { (a: String, b: String) in a == b || a.hasPrefix(b == "/" ? b : b + "/") }
        if let other = list.first(where: {
            $0.id != id && (inside(folder, Self.normalized($0.folder)) || inside(Self.normalized($0.folder), folder))
        }) {
            throw Problem.folderTaken(other.name)
        }
        return folder
    }

    static func normalized(_ path: String) -> String {
        URL(filePath: path, directoryHint: .isDirectory).standardizedFileURL.path(percentEncoded: false)
            .replacing(/(.)\/+$/) { $0.1 + "" }
    }

    public static func state(of folder: String) -> FolderState {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder) else { return .missing }
        return isFolder.boolValue ? .present : .notAFolder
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
