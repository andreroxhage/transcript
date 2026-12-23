import Foundation
import Testing
@testable import TranscribeKit

// Made-up names and terms, as in VocabularyTests.

@Test func aReplacedWordOffersToFixTheSameWholeWordElsewhere() {
    let texts = ["Vi möter Nordlykt i dag.", "nordlyckt kommer, sa Nordlyckt.", "Nordlycktens folk och nordlyckt."]
    let lesson = Vocabulary.lesson(from: "Vi möter nordlyckt i dag.", to: texts[0], in: texts)
    #expect(lesson == Vocabulary.Lesson(heard: "nordlyckt", written: "Nordlykt", more: 3))
    #expect(texts.map { Vocabulary.fix($0, lesson!) }
            == ["Vi möter Nordlykt i dag.", "Nordlykt kommer, sa Nordlykt.", "Nordlycktens folk och Nordlykt."])
}

@Test func aReplacedPhraseOffersToFixItInAnySpelling() {
    let texts = ["Vi åker till Lärkberga.", "Lärk berga ligger nära lärk-berga."]
    let lesson = Vocabulary.lesson(from: "Vi åker till lärk berga.", to: texts[0], in: texts)
    #expect(lesson == Vocabulary.Lesson(heard: "lärk berga", written: "Lärkberga", more: 2))
    #expect(Vocabulary.fix(texts[1], lesson!) == "Lärkberga ligger nära Lärkberga.")
}

@Test func aNewNameIsOfferedForTheVocabularyEvenWhenNoOtherPlaceHasIt() {
    let texts = ["Det sa Anna Svensson i går."]
    #expect(Vocabulary.lesson(from: "Det sa anna svenson i går.", to: texts[0], in: texts)
            == Vocabulary.Lesson(heard: "anna svenson", written: "Anna Svensson", more: 0))
}

@Test func punctuationAndSmallWordsOfferNothing() {
    #expect(Vocabulary.lesson(from: "Hej, du. Kom nu", to: "Hej du! Kom nu.", in: ["Hej du! Kom nu."]) == nil)
    // "och" is everywhere, but a small word is an ordinary edit.
    #expect(Vocabulary.lesson(from: "Vi och dom", to: "Vi att dom", in: ["Vi att dom", "och och och"]) == nil)
    // A capital at the start of a sentence is not a name.
    #expect(Vocabulary.lesson(from: "kommer du?", to: "Kommer du?", in: ["Kommer du?", "Jag kommer."]) == nil)
    #expect(Vocabulary.lesson(from: "Ja. kommer du?", to: "Ja. Kommer du?", in: ["Ja. Kommer du?", "Jag kommer."]) == nil)
    // Only added or removed words.
    #expect(Vocabulary.lesson(from: "Vi ses", to: "Vi ses i Lärkberga", in: ["Vi ses i Lärkberga"]) == nil)
    #expect(Vocabulary.lesson(from: "Vi ses i Lärkberga", to: "Vi ses", in: ["Vi ses", "Lärkberga"]) == nil)
}

@Test func aRewrittenSentenceOffersNothing() {
    let new = "Mötet flyttas till fredag på kontoret."
    #expect(Vocabulary.lesson(from: "Vi ses i morgon bitti på kontoret.", to: new, in: [new, "Vi ses i morgon bitti."]) == nil)
}

@Test func aWordFoundOnlyInsideLongerWordsOffersNothing() {
    let texts = ["Ett nytt kontrakt.", "Kontrackten och omkontrackt."]
    #expect(Vocabulary.lesson(from: "Ett nytt kontrackt.", to: texts[0], in: texts) == nil)
    let lesson = Vocabulary.Lesson(heard: "kontrackt", written: "kontrakt", more: 0)
    #expect(Vocabulary.fix(texts[1], lesson) == texts[1])
}

@Test func anOrdinaryWordFixedElsewhereIsOffered() {
    let texts = ["Ett nytt kontrakt.", "Kontrackt i dag."]
    #expect(Vocabulary.lesson(from: "Ett nytt kontrackt.", to: texts[0], in: texts)
            == Vocabulary.Lesson(heard: "kontrackt", written: "kontrakt", more: 1))
}

@Test func aSmallWordCapitalizedIsNotAName() {
    // Story 24: "och" → "Och" mid-sentence would teach the vocabulary a word that is everywhere.
    #expect(Vocabulary.lesson(from: "Vi och dom", to: "Vi Och dom", in: ["Vi Och dom", "och så"]) == nil)
    // A name of four letters or more still is one.
    #expect(Vocabulary.lesson(from: "Det sa anna i går.", to: "Det sa Anna i går.", in: ["Det sa Anna i går."])
            == Vocabulary.Lesson(heard: "anna", written: "Anna", more: 0))
}
