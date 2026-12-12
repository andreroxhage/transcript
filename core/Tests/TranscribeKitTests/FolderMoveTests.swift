import Testing
@testable import TranscribeKit

@Test func aFreshInstallUsesTheNewFolder() {
    #expect(FolderMove.step(oldExists: false, newHasContent: false, mayMove: true) == .useNew)
}

@Test func theOldFolderAloneIsMoved() {
    #expect(FolderMove.step(oldExists: true, newHasContent: false, mayMove: true) == .move)
}

@Test func theTestCopyNeverMovesAndUsesTheOldFolderUntilTheOwnerHas() {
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
