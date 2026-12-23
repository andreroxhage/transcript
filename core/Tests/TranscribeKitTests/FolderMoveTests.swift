import Foundation
import Testing
@testable import TranscribeKit

@Test func aTestCopysFolderIsItsOwnAndTheOwnersAppKeepsItsName() {
    #expect(FolderMove.name("Transcript", bundleID: "com.andreroxhage.transcript") == "Transcript")
    #expect(FolderMove.name("Transcript", bundleID: "com.andreroxhage.transcript.run") == "Transcript-run")
    // A binary run outside an app has no bundle id.
    #expect(FolderMove.name("Transcript", bundleID: nil) == "Transcript-run")
    #expect(FolderMove.name("Transcript", bundleID: "") == "Transcript-run")
}

@Test func aFreshInstallUsesTheNewFolder() {
    #expect(FolderMove.step(oldExists: false, newHasContent: false, mayMove: true) == .useNew)
}

@Test func theOldFolderAloneIsMoved() {
    #expect(FolderMove.step(oldExists: true, newHasContent: false, mayMove: true) == .move)
}

@Test func aHeadlessRunNeverMovesAndUsesTheOldFolderUntilTheAppHasMovedIt() {
    #expect(FolderMove.step(oldExists: true, newHasContent: false, mayMove: false) == .useOld)
    #expect(FolderMove.step(oldExists: true, newHasContent: true, mayMove: false) == .useNew)
}

@Test func bothFoldersOrAlreadyMovedUsesTheNewOneAndMovesNothing() {
    #expect(FolderMove.step(oldExists: true, newHasContent: true, mayMove: true) == .useNew)
    #expect(FolderMove.step(oldExists: false, newHasContent: true, mayMove: true) == .useNew)
}

@Test func aCopyWithEveryFileAtItsSizeChecks() {
    let files: [String: Int64] = ["Recordings/a.caf": 10, "Recordings/a.md": 2, "Models/x.bin": 99]
    #expect(FolderMove.mismatch(original: files, copy: files) == nil)
}

@Test func aMissingOrShorterFileFailsTheCheck() {
    let files: [String: Int64] = ["Recordings/a.caf": 10, "Recordings/a.md": 2]
    #expect(FolderMove.mismatch(original: files, copy: ["Recordings/a.caf": 10]) == "Recordings/a.md was not copied")
    #expect(FolderMove.mismatch(original: files, copy: ["Recordings/a.caf": 9, "Recordings/a.md": 2]) == "Recordings/a.caf was not copied whole")
}

@Test func settingsAreCopiedOnlyIntoAnEmptyStore() {
    #expect(FolderMove.copiesSettings(old: ["language": "sv"], new: nil))
    #expect(FolderMove.copiesSettings(old: ["language": "sv"], new: [:]))
    #expect(!FolderMove.copiesSettings(old: ["language": "sv"], new: ["language": "en"]))
    #expect(!FolderMove.copiesSettings(old: nil, new: nil))
    #expect(!FolderMove.copiesSettings(old: [:], new: nil))
}

/// An empty folder of the test's own; the model files put in it are one byte.
private func made(_ files: String...) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "FolderMoveTests-\(UUID().uuidString)")
    for file in files {
        let url = folder.appending(path: file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([7]).write(to: url)
    }
    return folder
}

@Test func aTestCopyFindsAModelInItsOwnFolderFirstThenInTheOwners() throws {
    let own = try made("Models/both.bin"), owners = try made("Models/both.bin", "Models/theirs.bin", "silero-vad.bin")
    defer { for folder in [own, owners] { try? FileManager.default.removeItem(at: folder) } }
    let folders = ModelFolders(own: own, shared: owners)
    #expect(folders.model("both").path == own.path + "/Models/both.bin")
    #expect(folders.model("theirs").path == owners.path + "/Models/theirs.bin")
    #expect(folders.voice.path == owners.path + "/silero-vad.bin")
    // Not on this Mac: where a download puts it, never the owner's folder.
    #expect(folders.model("none").path == own.path + "/Models/none.bin")
    #expect(ModelFolders.model("theirs", in: own).path == own.path + "/Models/theirs.bin")
}

@Test func theInstalledModelsAreThoseOfBothFoldersEachOnce() throws {
    let own = try made("Models/both.bin", "Models/.half.bin.partial"), owners = try made("Models/both.bin", "Models/theirs.bin", "Models/notes.txt")
    defer { for folder in [own, owners] { try? FileManager.default.removeItem(at: folder) } }
    #expect(ModelFolders(own: own, shared: owners).installed == ["both", "theirs"])
    #expect(ModelFolders(own: own, shared: nil).installed == ["both"])
    #expect(ModelFolders(own: own.appending(path: "none"), shared: nil).installed == [])
}

@Test func theOwnersModelsAreUnderTheOldNameUntilTheAppHasMovedThem() throws {
    let old = try made("Models/a.bin"), new = try made("Models/a.bin"), voiceOnly = try made("silero-vad.bin"), none = try made()
    defer { for folder in [old, new, voiceOnly] { try? FileManager.default.removeItem(at: folder) } }
    #expect(ModelFolders.sharedFolder(new: new, old: old) == new)
    #expect(ModelFolders.sharedFolder(new: voiceOnly, old: old) == voiceOnly)
    #expect(ModelFolders.sharedFolder(new: none, old: old) == old)
    #expect(ModelFolders.sharedFolder(new: none, old: none) == none)
}
