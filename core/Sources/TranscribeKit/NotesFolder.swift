import Foundation

/// The copy of a transcript in the owner's notes folder (S3). A note another transcript owns is never overwritten, moved or trashed (#44).
public enum NotesFolder {
    public struct Missing: LocalizedError {
        let folder: String
        public var errorDescription: String? { "The folder “\(folder)” is not there." }
    }

    /// A written note. `undo` moves it back to its old name when the library file, which names it, could not be saved.
    public struct Copy {
        public let name: String
        let moved: (from: URL, to: URL)?
        public func undo() {
            if let moved { try? FileManager.default.moveItem(at: moved.to, to: moved.from) }
        }
    }

    /// Writes the note for `saved`, whose `notesCopy` names the note it owns. It keeps that name while it fits the day and title,
    /// so it never moves into a name a deleted note left free. Otherwise it takes the first free name, and moves its old note there.
    public static func write(_ saved: Transcript.Saved, to folder: URL, date: Date, duration: TimeInterval?) throws -> Copy {
        let manager = FileManager.default
        // Never created here: a vault that is gone or not mounted must not grow a new empty folder.
        guard manager.fileExists(atPath: folder.path) else { throw Missing(folder: folder.lastPathComponent) }
        let own = saved.notesCopy.map { folder.appending(path: $0) }.flatMap { manager.fileExists(atPath: $0.path) ? $0 : nil }
        // By file identity, not path: on the Mac's case-insensitive disk "Möte.md" is the old "möte.md".
        func identity(_ url: URL) -> (any NSObjectProtocol)? {
            (try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier
        }
        let ownID = own.flatMap(identity)
        var target: URL
        if let own, Transcript.isNoteFileName(own.lastPathComponent, date: date, title: saved.title) {
            target = own
        } else {
            var number = 1
            repeat {
                target = folder.appending(path: Transcript.noteFileName(date: date, title: saved.title, number: number))
                number += 1
            } while manager.fileExists(atPath: target.path) && ownID?.isEqual(identity(target)) != true
        }
        var moved: (URL, URL)?
        if let own, own.path != target.path {
            try manager.moveItem(at: own, to: target)
            moved = (own, target)
        }
        do {
            try Transcript.note(saved, date: date, duration: duration).write(to: target, atomically: true, encoding: .utf8)
        } catch {
            Copy(name: target.lastPathComponent, moved: moved).undo()
            throw error
        }
        return Copy(name: target.lastPathComponent, moved: moved)
    }
}
