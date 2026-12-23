import Foundation
import Testing
import TranscribeKit

// #168: suggested fixes not reviewed yet, kept across a restart in a file of their own. Every name here is made up.

private let turns = [Turn(speaker: "Speaker 1", start: 0, text: "Vi möter nordlyckt i dag."),
                     Turn(speaker: "Speaker 2", start: 4, text: "Och gran plattformen sedan, nordlyckt igen.")]
private let found = [SuggestedFix(heard: "nordlyckt", term: "Nordlykt", turns: [0, 1]),
                     SuggestedFix(heard: "gran plattformen", term: "Granplattformen", turns: [1])]

@Test func pendingFixesComeBackFromTheirFile() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "pending-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    var store = PendingFixes()
    store.set(found, at: "/library/Planering.md", turns: turns)
    try store.write(to: file)
    #expect(PendingFixes.read(file).fixes(at: "/library/Planering.md", turns: turns) == found)
    #expect(PendingFixes.read(file).fixes(at: "/library/Budget.md", turns: turns) == [])
}

@Test func aFixWhoseHeardWordsAreGoneIsStale() {
    var store = PendingFixes()
    store.set(found, at: "/library/Planering.md", turns: turns)
    // The owner wrote "Nordlykt" in the first turn by hand, and changed "gran plattformen".
    var edited = turns
    edited[0].text = "Vi möter Nordlykt i dag."
    edited[1].text = "Och plattformen sedan, nordlyckt igen."
    #expect(store.fixes(at: "/library/Planering.md", turns: edited) == [SuggestedFix(heard: "nordlyckt", term: "Nordlykt", turns: [1])])
    edited[1].text = "Och plattformen sedan."
    #expect(store.fixes(at: "/library/Planering.md", turns: edited) == [])
}

@Test func anotherTranscriptAtTheSamePathGetsNoFixes() {
    var store = PendingFixes()
    store.set(found, at: "/library/Planering.md", turns: turns)
    // Renamed in Finder: another meeting now has the name, with the same words at other times.
    let other = [Turn(speaker: "Speaker 1", start: 0, text: "Vi möter nordlyckt i dag."),
                 Turn(speaker: "Speaker 1", start: 9, text: "Och gran plattformen sedan, nordlyckt igen.")]
    #expect(store.fixes(at: "/library/Planering.md", turns: other) == [])
}

@Test func pendingFixesFollowAMoveAndGoWhenForgotten() {
    var store = PendingFixes()
    store.set(found, at: "/library/Planering.md", turns: turns)
    store.move("/library/Planering.md", to: "/kund/Planering Q4.md")
    #expect(store.fixes(at: "/library/Planering.md", turns: turns) == [])
    #expect(store.fixes(at: "/kund/Planering Q4.md", turns: turns) == found)
    store.set([], at: "/kund/Planering Q4.md", turns: turns)
    #expect(store == PendingFixes())
}
