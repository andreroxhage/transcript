import Testing
@testable import TranscribeKit

@Suite struct MenuKeysTests {
    /// The Share menu: Copy Highlights is off, then a separator.
    private let share: [String?] = ["Copy Transcript", nil, "Copy Summary", nil, "Share…", "Save a Copy…", "Anonymize…", "Show in Finder"]

    @Test func arrowsSkipWhatCannotBeChosenAndGoRound() {
        #expect(MenuKeys.move(.down, from: 0, in: share) == 2)
        #expect(MenuKeys.move(.down, from: 2, in: share) == 4)
        #expect(MenuKeys.move(.up, from: 4, in: share) == 2)
        #expect(MenuKeys.move(.down, from: 7, in: share) == 0)
        #expect(MenuKeys.move(.up, from: 0, in: share) == 7)
    }

    @Test func withNothingLitDownIsTheFirstAndUpTheLast() {
        #expect(MenuKeys.move(.down, from: nil, in: share) == 0)
        #expect(MenuKeys.move(.up, from: nil, in: share) == 7)
    }

    @Test func homeAndEndAreTheFirstAndTheLastThatCanBeChosen() {
        #expect(MenuKeys.move(.first, from: 5, in: [nil, "A", "B", nil]) == 1)
        #expect(MenuKeys.move(.last, from: 1, in: [nil, "A", "B", nil]) == 2)
    }

    @Test func aMenuWithNothingToChooseLightsNothing() {
        for step in [MenuKeys.Step.down, .up, .first, .last] {
            #expect(MenuKeys.move(step, from: nil, in: [nil, nil]) == nil)
            #expect(MenuKeys.move(step, from: nil, in: []) == nil)
        }
        #expect(MenuKeys.move(.down, from: 0, in: ["Only"]) == 0)
    }

    @Test func typingFindsTheNextLineThatStartsSo() {
        #expect(MenuKeys.find("s", from: nil, in: share) == 4)
        #expect(MenuKeys.find("s", from: 4, in: share) == 5)
        #expect(MenuKeys.find("s", from: 7, in: share) == 4)
        #expect(MenuKeys.find("z", from: 2, in: share) == nil)
    }

    /// More letters first ask the lit line, then the rest.
    @Test func moreLettersKeepTheLineThatStillFits() {
        #expect(MenuKeys.find("sh", from: 4, in: share) == 4)
        #expect(MenuKeys.find("sho", from: 4, in: share) == 7)
        #expect(MenuKeys.find("copy s", from: 0, in: share) == 2)
        #expect(MenuKeys.find("copy h", from: 0, in: share) == nil)
    }

    /// As Finder does: case and accents do not matter.
    @Test func caseAndAccentsDoNotMatter() {
        #expect(MenuKeys.find("A", from: nil, in: ["Maria", "Åsa"]) == 1)
        #expect(MenuKeys.find("å", from: nil, in: ["Maria", "asa"]) == 1)
    }

    @Test func nothingTypedFindsNothing() {
        #expect(MenuKeys.find("", from: 0, in: share) == nil)
    }

    @Test func underAMenuNoShortcutWorks() {
        for shortcut in ["⌘N", "⌘C", "⌘A", "⇧⌘Z", "⌘W", "⌥⌘P"] { #expect(!MenuKeys.passes(shortcut, under: .menu)) }
    }

    @Test func underADialogOnlyEditsWork() {
        for shortcut in ["⌘Z", "⇧⌘Z", "⌘X", "⌘C", "⌘V", "⌘A"] { #expect(MenuKeys.passes(shortcut, under: .dialog)) }
        for shortcut in ["⌘N", "⇧⌘C", "⌥⌘C", "⌘W", "⌘,"] { #expect(!MenuKeys.passes(shortcut, under: .dialog)) }
    }

    /// Settings counts as a dialog that its own Close also closes.
    @Test func inSettingsOnlyEditsAndCloseWork() {
        for shortcut in ["⌘Z", "⇧⌘Z", "⌘X", "⌘C", "⌘V", "⌘A", "⌘W"] { #expect(MenuKeys.passes(shortcut, under: .settings)) }
        for shortcut in ["⌘N", "⌘,", "⌘O", "⇧⌘C", "⌥⌘P", "⌥⌘W"] { #expect(!MenuKeys.passes(shortcut, under: .settings)) }
    }

    /// Quitting, hiding and minimizing the app stay possible.
    @Test func theSystemsQuitHideAndMinimizeAlwaysWork() {
        for shortcut in ["⌘Q", "⌘H", "⌥⌘H", "⌘M"] {
            #expect(MenuKeys.passes(shortcut, under: .menu))
            #expect(MenuKeys.passes(shortcut, under: .dialog))
            #expect(MenuKeys.passes(shortcut, under: .settings))
        }
    }

    @Test func withNothingOpenEveryShortcutWorks() {
        for shortcut in ["⌘N", "⌘C", "⌥⌘P", "⌘W"] { #expect(MenuKeys.passes(shortcut, under: nil)) }
    }
}
