import Foundation
import Testing
@testable import TranscribeKit

private let library = "/Users/x/Library/Application Support/Transcript/Recordings"

private func store() -> UserDefaults {
    let name = "ProjectsTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@Test func anExistingUserGetsMyRecordingsAtTodaysLibraryWithTodaysNotes() {
    let defaults = store()
    defaults.set("/Users/x/Notes", forKey: "notesFolder")
    defaults.set(true, forKey: "notesEnabled")
    defaults.set(true, forKey: "notesAnonymizedOnly")
    let projects = Projects.load(defaults, library: library)
    #expect(projects.list.count == 1)
    #expect(projects.current.name == "My Recordings")
    #expect(projects.current.folder == library)
    #expect(projects.current.notes == Project.Notes(enabled: true, folder: "/Users/x/Notes", anonymizedOnly: true))
}

@Test func aNewUserGetsMyRecordingsWithNoNotes() {
    let projects = Projects.load(store(), library: library)
    #expect(projects.current.name == "My Recordings")
    #expect(projects.current.notes == Project.Notes())
}

@Test func projectsAreSavedAndReadBack() throws {
    let defaults = store()
    var projects = Projects.load(defaults, library: library)
    let added = try projects.add(name: "Nordlykt", folder: "/Users/x/Projekt/Nordlykt")
    projects.select(added.id)
    projects.save(defaults)
    let read = Projects.load(defaults, library: library)
    #expect(read == projects)
    #expect(read.current.name == "Nordlykt")
}

@Test func aNameMustBeThereAndFree() {
    var projects = Projects.load(store(), library: library)
    #expect(throws: Projects.Problem.noName) { try projects.add(name: "  ", folder: "/a") }
    #expect(throws: Projects.Problem.nameTaken("My Recordings")) { try projects.add(name: "my recordings", folder: "/a") }
}

@Test func aFolderMayNotBeAnotherProjectsOrInsideIt() throws {
    var projects = Projects.load(store(), library: library)
    _ = try projects.add(name: "Nordlykt", folder: "/Users/x/Projekt/Nordlykt")
    #expect(throws: Projects.Problem.folderTaken("Nordlykt")) { try projects.add(name: "A", folder: "/Users/x/Projekt/Nordlykt/") }
    #expect(throws: Projects.Problem.folderTaken("Nordlykt")) { try projects.add(name: "B", folder: "/Users/x/Projekt/Nordlykt/Ljud") }
    #expect(throws: Projects.Problem.folderTaken("Nordlykt")) { try projects.add(name: "C", folder: "/Users/x/Projekt") }
    // A folder whose name only starts the same is another folder.
    _ = try projects.add(name: "D", folder: "/Users/x/Projekt/Nordlykt 2027")
}

@Test func renamingKeepsTheRulesButMayKeepItsOwnName() throws {
    var projects = Projects.load(store(), library: library)
    let added = try projects.add(name: "Nordlykt", folder: "/n")
    try projects.rename(added.id, to: "Nordlykt")
    try projects.rename(added.id, to: " Nordlykt 2027 ")
    #expect(projects.list[1].name == "Nordlykt 2027")
    #expect(throws: Projects.Problem.nameTaken("My Recordings")) { try projects.rename(added.id, to: "My Recordings") }
}

@Test func theLastProjectCannotBeRemovedAndRemovingTheCurrentPicksTheFirst() throws {
    var projects = Projects.load(store(), library: library)
    #expect(throws: Projects.Problem.lastProject) { try projects.remove(projects.current.id) }
    let added = try projects.add(name: "Nordlykt", folder: "/n")
    projects.select(added.id)
    try projects.remove(added.id)
    #expect(projects.list.count == 1)
    #expect(projects.current.name == "My Recordings")
}

@Test func changingAFolderChecksTheOthers() throws {
    var projects = Projects.load(store(), library: library)
    let added = try projects.add(name: "Nordlykt", folder: "/n")
    try projects.setFolder(added.id, to: "/n2")
    #expect(projects.list[1].folder == "/n2")
    #expect(throws: Projects.Problem.folderTaken("My Recordings")) { try projects.setFolder(added.id, to: library + "/Sub") }
}

@Test func selectingAnUnknownProjectChangesNothing() {
    var projects = Projects.load(store(), library: library)
    let before = projects
    projects.select(UUID())
    #expect(projects == before)
}

@Test func aBrokenStoreFallsBackToTheDefault() {
    let defaults = store()
    defaults.set(Data("not json".utf8), forKey: Projects.key)
    #expect(Projects.load(defaults, library: library).current.folder == library)
}

@Test func aFolderIsPresentMissingOrNotAFolder() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "ProjectsTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "a.txt")
    try Data().write(to: file)
    #expect(Projects.state(of: dir.path) == .present)
    #expect(Projects.state(of: dir.appending(path: "gone").path) == .missing)
    #expect(Projects.state(of: file.path) == .notAFolder)
}

@Test func aPathInHomeIsShownWithATilde() {
    #expect(Projects.shown("/Users/x/Projekt/Nordlykt", home: "/Users/x") == "~/Projekt/Nordlykt")
    #expect(Projects.shown("/Volumes/Projekt SSD/Ekverken", home: "/Users/x") == "/Volumes/Projekt SSD/Ekverken")
    #expect(Projects.shown("/Users/xy/a", home: "/Users/x") == "/Users/xy/a")
}

// MARK: File names (G9)

private let day = DateComponents(calendar: .current, year: 2026, month: 12, day: 12, hour: 10, minute: 12).date!

@Test func aRenamedTranscriptIsNamedByDayAndTitle() {
    #expect(FileNames.base(date: day, title: "Kickoff med Nordlykt", taken: []) == "2026-12-12 Kickoff med Nordlykt")
}

@Test func aTakenNameGetsANumber() {
    let taken: Set = ["2026-12-12 Kickoff", "2026-12-12 kickoff 2"]
    #expect(FileNames.base(date: day, title: "Kickoff", taken: taken) == "2026-12-12 Kickoff 3")
}

@Test func charactersAFileNameMayNotHoldBecomeHyphens() {
    #expect(FileNames.base(date: day, title: "Q1/Q2: plan", taken: []) == "2026-12-12 Q1-Q2- plan")
}

@Test func aNameThatStartsWithADotIsNotHidden() {
    #expect(FileNames.base(date: day, title: ".env", taken: []) == "2026-12-12 .env")
}

@Test func whereFilesGoIsStepFourOfSix() {
    let steps = Onboarding.steps(summariesReady: false)
    #expect(Onboarding.header(.files, in: steps) == "4 of 6")
    #expect(Onboarding.next(after: .recording, in: steps) == .files)
}
