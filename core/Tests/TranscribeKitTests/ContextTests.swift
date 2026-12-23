import Foundation
import Testing
@testable import TranscribeKit

// #167. Every name here is made up.

@Test func thePromptIsTheContextThenTheTermsEachEndingWithAFullStop() {
    #expect(Vocabulary.prompt(["Nordlykt", "Granplattformen"], context: "  Möte med Anna Lindqvist om budgeten\n")
            == "Möte med Anna Lindqvist om budgeten. Nordlykt, Granplattformen.")
    #expect(Vocabulary.prompt(["Nordlykt"], context: "Vad gör Lärkberga?") == "Vad gör Lärkberga? Nordlykt.")
    #expect(Vocabulary.prompt(["Nordlykt", "Granplattformen"], context: "") == "Nordlykt, Granplattformen.")
    #expect(Vocabulary.prompt([], context: "Kvartalsmöte") == "Kvartalsmöte.")
    #expect(Vocabulary.prompt([], context: " \n ") == "")
    // Lines of the field become one sentence.
    #expect(Vocabulary.prompt([], context: "Anna Lindqvist\nNordlykt") == "Anna Lindqvist Nordlykt.")
}

@Test func thePromptCutsTermsFromTheEndBeforeTheContext() {
    // "Kontext." is 8 characters, then a space: 9 + 7 for "aaaa, b" leaves "aaaa." in 15.
    #expect(Vocabulary.prompt(["aaaa", "bbbb"], context: "Kontext", limit: 15) == "Kontext. aaaa.")
    #expect(Vocabulary.prompt(["aaaa", "bbbb"], context: "Kontext", limit: 20) == "Kontext. aaaa, bbbb.")
    #expect(Vocabulary.prompt(["aaaa"], context: "Kontext", limit: 10) == "Kontext.")
    let terms = (1...60).map { "Termen" + String(format: "%04d", $0) }
    #expect(Vocabulary.prompt(terms, context: "").count <= 400)
}

@Test func aContextOverTheLimitIsCutAtAWord() {
    #expect(Vocabulary.prompt(["Nordlykt"], context: "Anna och Bo om Granplattformen", limit: 20) == "Anna och Bo om.")
    let long = Array(repeating: "Lärkberga", count: 60).joined(separator: " ")
    let prompt = Vocabulary.prompt(["Nordlykt"], context: long)
    #expect(prompt.count <= 400 && prompt.hasSuffix("Lärkberga.") && !prompt.contains("Nordlykt"))
}

@Test func theNamesInTheContextAreItsCapitalizedWordsNotASentencesFirst() {
    #expect(Vocabulary.names(inContext: "Möte med Anna Lindqvist från Nordlykt om Granplattformen. Budget och KB-Whisper.")
            == ["Anna Lindqvist", "Anna", "Lindqvist", "Nordlykt", "Granplattformen", "KB-Whisper"])
    // The word that opens a sentence is any word ("Med Anna"), so it is never a name: a pass that wrote "Möte" for every "möte" would be worse.
    #expect(Vocabulary.names(inContext: "Erik Holm och jag. Med Anna Lindqvist. Kvartalsmöte om lön") == ["Holm", "Anna Lindqvist", "Anna", "Lindqvist"])
    #expect(Vocabulary.names(inContext: "") == [])
}

@Test func theSpellingsAreEveryTermThenTheContextsNamesOnceEach() {
    let spellings = Vocabulary.spellings(["Nordlykt", "Granplattformen"], context: "Med Anna och nordlykt, även NORDLYKT och Lärkberga.",
                                         isWord: { _ in false })
    #expect(spellings == ["Nordlykt", "Granplattformen", "Anna", "Lärkberga"])
    #expect(Vocabulary.respell("anna sa att lärkberga och nordlykt", terms: spellings) == "Anna sa att Lärkberga och Nordlykt")
}

@Test func theContextsNamesThatAreRealWordsAreNotSpelledEverywhere() {
    // Story 10: "per", "bo" and "svenska" are words; a name of several words stays whole.
    let dictionary: Set = ["möte", "med", "per", "och", "bo", "från", "svenska"]
    let spellings = Vocabulary.spellings([], context: "Möte med Per och Bo från Svenska Kvarnlyse.", isWord: { dictionary.contains($0) })
    #expect(spellings == ["Svenska Kvarnlyse", "Kvarnlyse"])
    #expect(Vocabulary.respell("per och bo från svenska kvarnlyse, på svenska", terms: spellings)
            == "per och bo från Svenska Kvarnlyse, på svenska")
}

@Test func theContextReadsBackFromTheTranscript() {
    let turns = [Turn(speaker: "Anna", start: 0, text: "Hej.")]
    let context = "Anna Lindqvist från Nordlykt.\nOm Granplattformen: budget & #1"
    let md = Transcript.markdown(title: "Möte", language: "Swedish", context: context, turns: turns, summary: "")
    #expect(md.contains("- Context: Anna Lindqvist från Nordlykt.&#10;Om Granplattformen: budget & #1\n"))
    #expect(Transcript.parse(markdown: md) == Transcript.Saved(title: "Möte", language: "Swedish", context: context, turns: turns))
    #expect(Transcript.markdown(Transcript.parse(markdown: md)) == md)
}

@Test func withoutContextTheTranscriptHasNoContextLine() {
    let turns = [Turn(speaker: "Anna", start: 0, text: "Hej.")]
    let md = Transcript.markdown(title: "Möte", language: "Swedish", turns: turns, summary: "")
    #expect(md == "# Möte\n\n- Language: Swedish\n- Speakers: Anna\n\n## Transcript\n\n**Anna** [00:00:00]\nHej.\n")
    #expect(Transcript.parse(markdown: md).context == "")
    #expect(Transcript.markdown(title: "Möte", language: "Swedish", context: " \n", turns: turns, summary: "") == md)
}

@Test func theNoteCarriesTheContext() {
    let saved = Transcript.Saved(title: "Möte", language: "Swedish", context: "Anna \"A\" från\nNordlykt")
    #expect(Transcript.note(saved, date: noteDate, duration: nil).contains("language: \"Swedish\"\ncontext: \"Anna \\\"A\\\" från Nordlykt\"\nspeakers: []\n"))
}

@Test func theAnonymizedCopyHasNoContext() {
    let people = [Person(label: "Person A", forms: ["Anna Lindqvist", "Anna"])]
    let original = Transcript.Saved(title: "Möte", language: "Swedish", context: "Anna Lindqvist från Nordlykt",
                                    turns: [Turn(speaker: "Anna", start: 0, text: "Hej.")])
    let copy = Anonymizer.anonymize(original, people: people)
    #expect(copy.context == "")
    for text in [Transcript.markdown(copy), Transcript.note(copy, date: noteDate, duration: nil)] {
        #expect(!text.contains("Nordlykt") && !text.contains("Context") && !text.contains("context"))
    }
}

@Test func theSummaryPromptGainsTermsAndContextOnlyWhenSet() {
    let plain = Transcript.summaryPrompt(transcript: "Anna: Hej.", language: "Swedish")
    #expect(Transcript.summaryPrompt(transcript: "Anna: Hej.", language: "Swedish", terms: [], context: " ") == plain)
    let both = Transcript.summaryPrompt(transcript: "Anna: Hej.", language: "Swedish", terms: ["Nordlykt", "Kvistra"], context: " Budget med Lindqvist \n")
    #expect(both == plain.replacingOccurrences(of: "\n\nTranscript:\n", with: """


        Names and terms that may appear in the transcript, spelled right: Nordlykt, Kvistra. \
        Write them this way, even where the transcript spells them differently.

        What the meeting is about, in the owner's words: Budget med Lindqvist

        Transcript:

        """))
    let context = Transcript.summaryPrompt(transcript: "Anna: Hej.", language: "Swedish", terms: [], context: "Budget")
    #expect(context.contains("\n\nWhat the meeting is about, in the owner's words: Budget\n\nTranscript:\n") && !context.contains("Names and terms"))
}

