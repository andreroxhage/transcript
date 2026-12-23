import Foundation
import Testing
@testable import TranscribeKit

// #168. Every name and term here is made up. The dictionary is a small set: the guard never sees the system's.

private let dictionary: Set = ["granplanteringen", "tallmyren", "brännvin", "lärk", "berga", "och", "vi", "möter", "i", "dag"]
private func isWord(_ word: String) -> Bool { dictionary.contains(word.lowercased()) }
private func fix(_ heard: String, _ term: String, _ turns: [Int] = []) -> SuggestedFix { SuggestedFix(heard: heard, term: term, turns: turns) }

@Test func theGuardKeepsANearMissOfAnAllowedTerm() {
    let chunk = "Vi möter nordlyckt i dag."
    #expect(SuggestedFixes.kept([fix("nordlyckt", "Nordlykt")], allowed: ["Nordlykt"], turns: [chunk][...], isWord: isWord)
            == [fix("nordlyckt", "Nordlykt", [0])])
}

@Test func theGuardDropsATermNotInTheList() {
    #expect(SuggestedFixes.kept([fix("nordlyckt", "Nordlicht")], allowed: ["Nordlykt"], turns: ["Vi möter nordlyckt."][...], isWord: isWord) == [])
}

@Test func theGuardDropsASpanNotInTheText() {
    // Not there at all, and only inside a longer word.
    #expect(SuggestedFixes.kept([fix("nordlyckt", "Nordlykt")], allowed: ["Nordlykt"], turns: ["Vi möter Kvistra."][...], isWord: isWord) == [])
    #expect(SuggestedFixes.kept([fix("nordlyckt", "Nordlykt")], allowed: ["Nordlykt"], turns: ["Vi möter nordlycktens folk."][...], isWord: isWord) == [])
}

@Test func theGuardDropsASpanTooFarFromTheTerm() {
    // An invention: "Norgon" is 5 edits from "nordlykt" in 8 letters.
    #expect(SuggestedFixes.kept([fix("Norgon", "Nordlykt")], allowed: ["Nordlykt"], turns: ["Vi möter Norgon."][...], isWord: isWord) == [])
}

@Test func theGuardDropsARealWord() {
    let chunk = "Granplanteringen vid Tallmyren, och lärk berga."
    let allowed = ["Granplattformen", "Tallmyra", "Lärkberga"]
    #expect(SuggestedFixes.kept([fix("Granplanteringen", "Granplattformen"), fix("Tallmyren", "Tallmyra")],
                                allowed: allowed, turns: [chunk][...], isWord: isWord) == [])
    // Every word of a span of several is a real word.
    #expect(SuggestedFixes.kept([fix("lärk berga", "Lärkberga")], allowed: allowed, turns: [chunk][...], isWord: isWord) == [])
}

@Test func theGuardDropsASpanAlreadyWrittenLikeTheTerm() {
    #expect(SuggestedFixes.kept([fix("nordlykt", "Nordlykt"), fix("Nord-lykt", "Nordlykt")], allowed: ["Nordlykt"],
                                turns: ["nordlykt och Nord-lykt"][...], isWord: isWord) == [])
}

@Test func aShorterSpanIsMappedToTheTermsClosestRun() {
    let chunk = "Vi ringer Brändik i dag."
    #expect(SuggestedFixes.kept([fix("Brändik", "Brännvik Logistik")], allowed: ["Brännvik Logistik"], turns: [chunk][...], isWord: isWord)
            == [fix("Brändik", "Brännvik", [0])])
}

@Test func theGuardKeepsEachSpanOnce() {
    #expect(SuggestedFixes.kept([fix("nordlyckt", "Nordlykt"), fix("Nordlyckt", "Nordlykt")], allowed: ["Nordlykt"],
                                turns: ["nordlyckt och Nordlyckt"][...], isWord: isWord) == [fix("nordlyckt", "Nordlykt", [0])])
}

@Test func theReplyIsTheFirstObjectInTheAnswer() {
    let answer = """
    Here you are:
    ```json
    {"fixes": [{"heard": "nordlyckt", "term": "Nordlykt"}, {"heard": "Brändik {sic}", "term": "Brännvik"}]}
    ```
    {"fixes": [{"heard": "kvistarna", "term": "Kvistra"}]}
    """
    #expect(SuggestedFixes.proposals(answer: answer) == [fix("nordlyckt", "Nordlykt"), fix("Brändik {sic}", "Brännvik")])
    #expect(SuggestedFixes.proposals(answer: #"{"fixes": []}"#) == [])
}

@Test func anUnreadableReplyProposesNothing() {
    #expect(SuggestedFixes.proposals(answer: "Inga fel hittades.") == [])
    #expect(SuggestedFixes.proposals(answer: #"{"fixes": [{"heard": 1}]}"#) == [])
    #expect(SuggestedFixes.proposals(answer: #"{"fixes": [{"heard": "nordlyckt""#) == [])
}

@Test func theTranscriptIsSentInPartsCutAtTurnEnds() {
    #expect(SuggestedFixes.chunks(["a b c", "d e", "f g h i j k", "l"], words: 5) == [0..<2, 2..<3, 3..<4])
    #expect(SuggestedFixes.chunks([], words: 5) == [])
}

@Test func theAllowedTermsAreTheVocabularyTheContextsNamesAndTheWordsOfLongerTerms() {
    // "Logistik" and "Berg" are real words: alone they would allow "logistik" → "Logistik" kinds of pairs.
    let dictionary: Set = ["logistik", "berg"]
    #expect(SuggestedFixes.allowedTerms(["Nordlykt", "Brännvik Logistik"], context: "Möte med Anna Berg om Granplattformen.",
                                        isWord: { dictionary.contains($0) })
            == ["Nordlykt", "Brännvik Logistik", "Anna Berg", "Anna", "Granplattformen", "Brännvik"])
    #expect(SuggestedFixes.allowedTerms([], context: "", isWord: { _ in false }) == [])
}

@Test func thePromptAsksForPairsFromTheListOnly() {
    let prompt = SuggestedFixes.prompt(chunk: "Vi möter nordlyckt.", terms: ["Nordlykt", "Kvistra"], context: "Möte om Nordlykt", language: "Swedish")
    #expect(prompt == """
    Below is part of an automatic speech recognition transcript in Swedish, and a list of names and terms that may be said in it.
    Find the places where the transcript has misheard one of these terms: one or a few words that sound like a term but are written differently.
    Rules:
    - Use only terms from the list, written exactly as in the list.
    - "heard" must be copied exactly from the transcript, as few words as possible.
    - Skip words that are already written like the term.
    - Skip ordinary words that are right where they are. When unsure, skip.
    - If nothing is misheard, return an empty list.
    Reply with JSON only, in this shape: {"fixes": [{"heard": "words from the transcript", "term": "a term from the list"}]}

    The meeting: Möte om Nordlykt

    Terms:
    - Nordlykt
    - Kvistra

    Transcript:
    Vi möter nordlyckt.
    """)
    #expect(SuggestedFixes.prompt(chunk: "x", terms: ["Nordlykt"], context: " ", language: "Swedish")
        .contains("{\"fixes\": [{\"heard\": \"words from the transcript\", \"term\": \"a term from the list\"}]}\n\nTerms:\n- Nordlykt\n"))
}

@Test func aSpanKeptInTwoPartsIsOneFixForTheTurnsOfBoth() {
    let texts = ["Vi möter nordlyckt.", "Nordlykt i dag.", "Nordlyckt igen."]
    let first = SuggestedFixes.kept([fix("nordlyckt", "Nordlykt")], allowed: ["Nordlykt"], turns: texts[0..<2], isWord: isWord)
    #expect(SuggestedFixes.kept([fix("Nordlyckt", "Nordlykt")], allowed: ["Nordlykt"], turns: texts[2..<3], isWord: isWord, after: first)
            == [fix("nordlyckt", "Nordlykt", [0, 2])])
}

@Test func anAcceptedFixChangesOnlyTheSpansTheGuardChecked() {
    // Stories 27, 35: turn 2 was in no part where the fix was kept, and "Nord lyckt" is not the span the guard saw.
    let texts = ["Vi möter nordlyckt.", "Nordlyckt och Nord lyckt och Brändik.", "Nordlyckt igen.", "Nordlycktens folk."]
    let fixes = [fix("nordlyckt", "Nordlykt", [0, 1]), fix("Brändik", "Brännvik", [1])]
    #expect(SuggestedFixes.places(fixes[0], in: texts) == [0, 1])
    #expect(SuggestedFixes.apply(fixes, to: texts)
            == ["Vi möter Nordlykt.", "Nordlykt och Nord lyckt och Brännvik.", "Nordlyckt igen.", "Nordlycktens folk."])
    // A turn edited since no longer has it.
    #expect(SuggestedFixes.places(fixes[0], in: ["Vi möter Nordlykt.", "Nordlyckt."]) == [1])
}
