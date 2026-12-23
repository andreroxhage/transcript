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

// MARK: A vocabulary per project (#174)

@Test func eachProjectKeepsItsOwnVocabularyThroughSaveAndLoad() throws {
    let defaults = store()
    var projects = Projects.load(defaults, library: library)
    let added = try projects.add(name: "Nordlykt", folder: "/n")
    projects.setVocabulary(projects.current.id, to: "Granplattformen")
    projects.setVocabulary(added.id, to: "Nordlykt\nAlva Lindqvist")
    projects.save(defaults)
    let read = Projects.load(defaults, library: library)
    #expect(read.list.map(\.vocabulary) == ["Granplattformen", "Nordlykt\nAlva Lindqvist"])
}

@Test func aListSavedBeforeVocabulariesGetsTodaysListInEveryProject() {
    let defaults = store()
    defaults.set("Nordlykt, Granplattformen", forKey: "vocabulary")
    let saved = """
    {"currentID":"6F1C8E0A-0000-4000-8000-000000000002","list":[
    {"id":"6F1C8E0A-0000-4000-8000-000000000001","name":"My Recordings","folder":"/r","notes":{"enabled":false,"folder":"","anonymizedOnly":false}},
    {"id":"6F1C8E0A-0000-4000-8000-000000000002","name":"Nordlykt","folder":"/n","notes":{"enabled":true,"folder":"/notes","anonymizedOnly":false}}]}
    """
    defaults.set(Data(saved.utf8), forKey: Projects.key)
    let read = Projects.load(defaults, library: library)
    #expect(read.list.map(\.name) == ["My Recordings", "Nordlykt"])
    #expect(read.current.name == "Nordlykt")
    #expect(read.list.map(\.vocabulary) == ["Nordlykt, Granplattformen", "Nordlykt, Granplattformen"])
}

@Test func anExistingUserWithNoSavedListGetsTodaysListInMyRecordings() {
    let defaults = store()
    defaults.set("Nordlykt\nGranplattformen", forKey: "vocabulary")
    #expect(Projects.load(defaults, library: library).current.vocabulary == "Nordlykt\nGranplattformen")
}

@Test func aNewUsersVocabularyIsEmpty() {
    #expect(Projects.load(store(), library: library).current.vocabulary == "")
}

@Test func anEmptiedVocabularyStaysEmptyAndTheOldSettingIsKept() {
    let defaults = store()
    defaults.set("Nordlykt", forKey: "vocabulary")
    var projects = Projects.load(defaults, library: library)
    projects.setVocabulary(projects.current.id, to: "")
    projects.save(defaults)
    #expect(Projects.load(defaults, library: library).current.vocabulary == "")
    #expect(defaults.string(forKey: "vocabulary") == "Nordlykt")
}

@Test func aNewProjectStartsEmptyAndKeepsItsListWhenRenamedOrMoved() throws {
    let defaults = store()
    defaults.set("Nordlykt", forKey: "vocabulary")
    var projects = Projects.load(defaults, library: library)
    let added = try projects.add(name: "Ekverken", folder: "/e")
    #expect(added.vocabulary == "")
    projects.setVocabulary(added.id, to: "Ekverken AB")
    try projects.rename(added.id, to: "Ekverken 2027")
    try projects.setFolder(added.id, to: "/e2")
    #expect(projects.list[1].vocabulary == "Ekverken AB")
}

@Test func removingAProjectRemovesItsVocabulary() throws {
    let defaults = store()
    var projects = Projects.load(defaults, library: library)
    let added = try projects.add(name: "Ekverken", folder: "/e")
    projects.setVocabulary(added.id, to: "Ekverken AB")
    try projects.remove(added.id)
    projects.save(defaults)
    #expect(Projects.load(defaults, library: library).list.map(\.vocabulary) == [""])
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

@Test func projectsIsStepFourOfSeven() {
    let steps = Onboarding.steps(summariesReady: false)
    #expect(Onboarding.dots(.projects, in: steps)! == (4, 7))
    #expect(Onboarding.next(after: .recording, in: steps) == .projects)
}

// #178: projects saved before agent access load with it off; both values are kept.
@Test func projectsSavedBeforeAgentAccessLoadWithItOff() throws {
    let old = #"{"list":[{"id":"6F1B1C1E-0000-4000-8000-000000000001","name":"Nordlykt","folder":"/a","notes":{"enabled":true,"folder":"/n","anonymizedOnly":false}}],"currentID":"6F1B1C1E-0000-4000-8000-000000000001"}"#
    let defaults = store()
    defaults.set(Data(old.utf8), forKey: Projects.key)
    let project = Projects.load(defaults, library: library).current
    #expect(project.name == "Nordlykt")
    #expect(project.agents == Project.AgentAccess(enabled: false, anonymizedOnly: true))
}

@Test func agentAccessIsSavedAndReadBack() throws {
    let defaults = store()
    var projects = Projects.load(defaults, library: library)
    let id = projects.current.id
    projects.setAgents(id, to: .init(enabled: true))
    projects.setAgents(id, to: .init(enabled: true, anonymizedOnly: false))
    projects.save(defaults)
    #expect(Projects.load(defaults, library: library).current.agents == Project.AgentAccess(enabled: true, anonymizedOnly: false))
    #expect(Project.AgentAccess() == Project.AgentAccess(enabled: false, anonymizedOnly: true))
}

// #177: each time agent access goes from off to on, Anonymized copies only is on again: the safe default every time.
@Test func turningAgentAccessOnTurnsAnonymizedCopiesOnlyOnAgain() throws {
    var projects = Projects.load(store(), library: library)
    let id = projects.current.id
    projects.setAgents(id, to: .init(enabled: true, anonymizedOnly: false))
    #expect(projects.current.agents == Project.AgentAccess(enabled: true, anonymizedOnly: true))
    projects.setAgents(id, to: .init(enabled: true, anonymizedOnly: false))
    #expect(projects.current.agents == Project.AgentAccess(enabled: true, anonymizedOnly: false))
    projects.setAgents(id, to: .init(enabled: false, anonymizedOnly: false))
    projects.setAgents(id, to: .init(enabled: true, anonymizedOnly: false))
    #expect(projects.current.agents == Project.AgentAccess(enabled: true, anonymizedOnly: true))
}

@Test func anonymizedOnlyIsKeptAcrossASaveAndLoad() throws {
    let defaults = store()
    var projects = Projects.load(defaults, library: library)
    let id = projects.current.id
    try projects.setNotes(id, to: Project.Notes(enabled: true, folder: "/Users/x/Notes", anonymizedOnly: true))
    projects.save(defaults)
    #expect(Projects.load(defaults, library: library).current.notes.anonymizedOnly)
}

@Test func whatAgentsCanReadIsOneChoiceSetDirectly() throws {
    var projects = Projects(Project(name: "A", folder: "/a"))
    let id = projects.current.id
    #expect(projects.current.agents.reach == .off)
    // Chosen outright, All is All: the anonymized start is only for the on switch.
    projects.setReach(id, to: .all)
    #expect(projects.current.agents == .init(enabled: true, anonymizedOnly: false) && projects.current.agents.reach == .all)
    projects.setReach(id, to: .anonymized)
    #expect(projects.current.agents == .init(enabled: true, anonymizedOnly: true))
    projects.setReach(id, to: .off)
    #expect(projects.current.agents.reach == .off && !projects.current.agents.enabled)
}

// A test copy (`….run`) keeps its data in a folder of its own, never in the owner's.

private let own = "/Users/x/Library/Application Support/Transcript-run/Recordings"
private let offLimits = ["/Users/x/Library/Application Support/Transcript", "/Users/x/Library/Application Support/Transcribe"]

private func saved(_ folders: [String], current: Int = 0) -> UserDefaults {
    let defaults = store()
    let list = folders.enumerated().map { Project(name: "Project \($0.offset)", folder: $0.element, vocabulary: "Ord \($0.offset)") }
    Projects(list: list, currentID: list[current].id).save(defaults)
    return defaults
}

@Test func aTestCopysProjectInTheOwnersFolderIsLoadedInItsOwn() {
    for folder in [library, library + "/", library + "/Nordlykt", offLimits[0], offLimits[1] + "/Recordings",
                   "/Users/x/Library/Application Support/Transcript-run/../Transcript/Recordings", library.lowercased()] {
        let projects = Projects.load(saved([folder, "/Users/x/Projekt/Nordlykt"]), library: own, offLimits: offLimits)
        #expect(projects.list.map(\.folder) == [own, "/Users/x/Projekt/Nordlykt"], "\(folder)")
        #expect(projects.current.name == "Project 0" && projects.current.vocabulary == "Ord 0")
    }
}

@Test func aTestCopysOtherProjectsAndTheOwnersAppsProjectsAreLoadedAsSaved() {
    let others = saved([own, "/Users/x/Library/Application Support/Transcript 2", "/Users/x/Projekt/Transcript/Recordings"], current: 1)
    #expect(Projects.load(others, library: own, offLimits: offLimits).list == Projects.load(others, library: library).list)
    // The owner's app has no owner to keep away from.
    #expect(Projects.load(saved([library]), library: library).current.folder == library)
}

@Test func twoProjectsInTheOwnersFoldersBecomeOneSoThatNoTwoShareAFolder() throws {
    // The current one is kept.
    let two = Projects.load(saved([library, "/Users/x/Projekt/Nordlykt", offLimits[1] + "/Recordings"], current: 2), library: own, offLimits: offLimits)
    #expect(two.list.map(\.name) == ["Project 1", "Project 2"])
    #expect(two.list.map(\.folder) == ["/Users/x/Projekt/Nordlykt", own])
    #expect(two.current.name == "Project 2")
    // The test copy's own folder is in use already: the project there stays, the owner's goes.
    let taken = Projects.load(saved([library, own]), library: own, offLimits: offLimits)
    #expect(taken.list.map(\.name) == ["Project 1"] && taken.current.folder == own)
    // What is left takes a new project as any list does.
    var after = two
    #expect(throws: Projects.Problem.folderTaken("Project 2")) { try after.add(name: "A", folder: own) }
}

@Test func aTestCopyWritesNoNotesInTheOwnersFolder() throws {
    let defaults = store()
    var projects = Projects(Project(name: "A", folder: "/Users/x/A", notes: .init(enabled: true, folder: library + "/Notes")))
    _ = try projects.add(name: "B", folder: "/Users/x/B", notes: .init(enabled: true, folder: "/Users/x/Notes"))
    projects.save(defaults)
    let loaded = Projects.load(defaults, library: own, offLimits: offLimits)
    #expect(loaded.list.map(\.notes) == [Project.Notes(), Project.Notes(enabled: true, folder: "/Users/x/Notes")])
}

@Test func aRunningTestCopyRefusesTheOwnersFolders() throws {
    let defaults = store()
    var projects = Projects.load(defaults, library: own, offLimits: offLimits)
    let before = projects, id = projects.currentID
    for folder in [library, offLimits[0], offLimits[1] + "/Recordings/Nordlykt", library.uppercased()] {
        #expect(throws: Projects.Problem.offLimits, "\(folder)") { try projects.add(name: "A", folder: folder) }
        #expect(throws: Projects.Problem.offLimits, "\(folder)") { try projects.setFolder(id, to: folder) }
        #expect(throws: Projects.Problem.offLimits, "\(folder)") { try projects.setNotes(id, to: .init(enabled: true, folder: folder)) }
        #expect(throws: Projects.Problem.offLimits, "\(folder)") { try projects.add(name: "A", folder: "/Users/x/A", notes: .init(folder: folder)) }
    }
    #expect(projects == before)
    // The folder around it is allowed: a project lists and writes only its folder's own files.
    try projects.setFolder(id, to: "/Users/x/Library/Application Support")
    try projects.setNotes(id, to: .init(enabled: true, folder: "/Users/x/Notes"))
}

@Test func aLinkToTheOwnersFolderIsRefusedToo() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "ProjectsTests-\(UUID().uuidString)")
    let theirs = dir.appending(path: "Transcript"), link = dir.appending(path: "Link")
    try FileManager.default.createDirectory(at: theirs.appending(path: "Recordings"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: theirs)
    var projects = Projects.load(store(), library: own, offLimits: [theirs.path])
    #expect(throws: Projects.Problem.offLimits) { try projects.add(name: "A", folder: link.path + "/Recordings") }
}

@Test func theInstalledAppRefusesNoneOfItsFoldersAndNothingOfThisIsSaved() throws {
    let defaults = store()
    Projects.load(defaults, library: own, offLimits: offLimits).save(defaults)
    let saved = try #require(defaults.data(forKey: Projects.key))
    let keys = try #require(try JSONSerialization.jsonObject(with: saved) as? [String: Any]).keys
    #expect(Set(keys) == ["list", "currentID"])
    var projects = Projects.load(defaults, library: library)
    try projects.setNotes(projects.currentID, to: .init(enabled: true, folder: library + "/Notes"))
    _ = try projects.add(name: "A", folder: library)
}
