import Foundation
import Testing
@testable import TranscribeKit

// #44: no note another transcript owns is overwritten, moved or trashed.
struct NotesFolderTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "notes-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    func saved(_ title: String, note: String? = nil, text: String = "Hej.") -> Transcript.Saved {
        Transcript.Saved(title: title, language: "Swedish", notesCopy: note, turns: [Turn(speaker: "Anna", start: 0, text: text)])
    }
    func read(_ name: String) -> String? { try? String(contentsOf: folder.appending(path: name), encoding: .utf8) }
    func files() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) }

    @Test func twoTranscriptsWithTheSameDayAndTitleKeepTheirOwnNotesWhenOneIsDeleted() throws {
        let first = try NotesFolder.write(saved("Möte", text: "Första."), to: folder, date: noteDate, duration: nil).name
        let second = try NotesFolder.write(saved("Möte", text: "Andra."), to: folder, date: noteDate, duration: nil).name
        #expect([first, second] == ["2026-11-07 Möte.md", "2026-11-07 Möte 2.md"])
        try FileManager.default.removeItem(at: folder.appending(path: first))
        // The second keeps its name: it does not move into the free one, where the first would take it as its own.
        #expect(try NotesFolder.write(saved("Möte", note: second, text: "Andra igen."), to: folder, date: noteDate, duration: nil).name == second)
        #expect(try NotesFolder.write(saved("Möte", note: first, text: "Första igen."), to: folder, date: noteDate, duration: nil).name == first)
        #expect(read(first)?.contains("Första igen.") == true && read(second)?.contains("Andra igen.") == true)
    }

    @Test func aNewTitleMovesTheNoteAndUndoPutsItBack() throws {
        let old = try NotesFolder.write(saved("Möte"), to: folder, date: noteDate, duration: nil).name
        let copy = try NotesFolder.write(saved("Kundmöte", note: old), to: folder, date: noteDate, duration: nil)
        #expect(copy.name == "2026-11-07 Kundmöte.md" && files() == [copy.name])
        // The library file failed to save: it still names the old note, so the note goes back there.
        copy.undo()
        #expect(files() == [old])
        #expect(try NotesFolder.write(saved("Kundmöte", note: old), to: folder, date: noteDate, duration: nil).name == copy.name)
        #expect(files() == [copy.name])
    }

    @Test func aChangeOfCaseOnlyMovesTheNoteItself() throws {
        let old = try NotesFolder.write(saved("möte"), to: folder, date: noteDate, duration: nil).name
        let new = try NotesFolder.write(saved("Möte", note: old), to: folder, date: noteDate, duration: nil).name
        #expect(new == "2026-11-07 Möte.md" && files() == [new])
    }

    @Test func aNoteOfTheSameNameThatIsNotOursIsLeftAlone() throws {
        try "Någon annans.".write(to: folder.appending(path: "2026-11-07 Möte.md"), atomically: true, encoding: .utf8)
        let name = try NotesFolder.write(saved("Möte"), to: folder, date: noteDate, duration: nil).name
        #expect(name == "2026-11-07 Möte 2.md" && read("2026-11-07 Möte.md") == "Någon annans.")
    }

    @Test func aVeryLongTitleGivesANameTheDiskTakes() throws {
        let title = String(repeating: "Långt möte om allt ", count: 30)
        let name = try NotesFolder.write(saved(title), to: folder, date: noteDate, duration: nil).name
        #expect(name.utf8.count <= 255 && name.hasPrefix("2026-11-07 Långt möte") && read(name) != nil)
        #expect(Transcript.isNoteFileName(name, date: noteDate, title: title))
        #expect(try NotesFolder.write(saved(title), to: folder, date: noteDate, duration: nil).name == Transcript.noteFileName(date: noteDate, title: title, number: 2))
    }

    @Test func aMissingFolderIsNotCreated() throws {
        let gone = folder.appending(path: "gone")
        #expect(throws: NotesFolder.Missing.self) { try NotesFolder.write(saved("Möte"), to: gone, date: noteDate, duration: nil) }
        #expect(!FileManager.default.fileExists(atPath: gone.path))
    }
}
