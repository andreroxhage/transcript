import Foundation
import Testing
@testable import TranscribeKit

@Test func termsSplitAtLinesAndCommasOnceEachInOrder() {
    let text = "Lärkberga\n Nordlykt , Granplattformen\r\n\n,nordlykt,  \nLärkberga"
    #expect(Vocabulary.terms(from: text) == ["Lärkberga", "Nordlykt", "Granplattformen"])
    #expect(Vocabulary.terms(from: "") == [])
}

@Test func promptKeepsTheFirstTermsThatFitIn400Characters() {
    let terms = (1...60).map { "Termen" + String(format: "%04d", $0) }  // 10 characters each
    let prompt = Vocabulary.prompt(terms)
    #expect(prompt == terms.prefix(33).joined(separator: ", "))  // 33 terms: 394 characters, 34: 406
    #expect(prompt.components(separatedBy: ", ").count == 33)
    #expect(Vocabulary.prompt(["ab", "cd"], limit: 6) == "ab, cd")
    // The first term that does not fit ends the prompt, so "the first N terms" are the ones Whisper sees.
    #expect(Vocabulary.prompt(["ab", "toolong", "c"], limit: 6) == "ab")
    #expect(Vocabulary.prompt(["toolong"], limit: 6) == "")
    #expect(Vocabulary.prompt([]) == "")
}

let probeTerms = ["Lärkberga", "Nordlykt", "Granplattformen"]

@Test func respellFixesTheProbeSentenceButNotASimilarWord() {
    // A sentence as KB-Whisper large writes it, without and with the prompt (made up, like every term here).
    #expect(Vocabulary.respell("Vi har ett möte med lärkberga och nordlyckt om Gran plattformen på torsdag.", terms: probeTerms)
            == "Vi har ett möte med Lärkberga och nordlyckt om Granplattformen på torsdag.")
    #expect(Vocabulary.respell("Vi har ett möte med Lärkberga och Nordlyt om Gran-plattformen på torsdag.", terms: probeTerms)
            == "Vi har ett möte med Lärkberga och Nordlyt om Granplattformen på torsdag.")
}

@Test func respellLeavesATermInsideALongerWord() {
    #expect(Vocabulary.respell("granplattformens och gran-plattformens, supergranplattformen", terms: probeTerms)
            == "granplattformens och gran-plattformens, supergranplattformen")
    // Å, Ä and Ö are letters: "ängen" in "sjöängen" is not a word of its own, and "Öland" matches "öland".
    #expect(Vocabulary.respell("öland, ängen och sjöängen", terms: ["Öland", "Ängen", "Sjö"]) == "Öland, Ängen och sjöängen")
}

@Test func respellWritesAMultiWordTermAndKeepsTheRestOfTheText() {
    #expect(Vocabulary.respell("anna svensson,\nAnna-svensson! Anna och Svensson", terms: ["Anna Svensson"])
            == "Anna Svensson,\nAnna Svensson! Anna och Svensson")
    // The longest term wins, in any order.
    #expect(Vocabulary.respell("anna svensson och anna", terms: ["Anna", "Anna Svensson"]) == "Anna Svensson och Anna")
    // A line break is not a space inside a term.
    #expect(Vocabulary.respell("gran\nplattformen", terms: probeTerms) == "gran\nplattformen")
}

@Test func respellJoinsOnlyALongSplitOrTheTermsOwn() {
    // Real Swedish words that happen to spell a short term together stay as they are.
    let words = "Det tar i ca en vecka, jo han kommer, skicka in era förslag om sorg och mat hem, sa ab, Ol a på ica."
    #expect(Vocabulary.respell(words, terms: ["ICA", "Johan", "Inera", "Omsorg", "Mathem", "Saab", "Ola"])
            == "Det tar i ca en vecka, jo han kommer, skicka in era förslag om sorg och mat hem, sa ab, Ol a på ICA.")
    #expect(Vocabulary.respell("nord lykt", terms: ["Nordlykt"]) == "Nordlykt")
    // Where the term itself has a space or hyphen, any case and either separator match.
    #expect(Vocabulary.respell("a-kassa, a kassa, kalle p, c more", terms: ["A-kassa", "Kalle P", "C More"])
            == "A-kassa, A-kassa, Kalle P, C More")
}

@Test func respellTakesTermsAsLiteralText() {
    #expect(Vocabulary.respell("Vi kör c++ och node.js i (beta), inte nodexjs eller $1.", terms: ["C++", "Node.js", "(Beta)", "$1", "\\1"])
            == "Vi kör C++ och Node.js i (Beta), inte nodexjs eller $1.")
}

@Test func respellWithNothingToDoReturnsTheText() {
    #expect(Vocabulary.respell("", terms: probeTerms) == "")
    #expect(Vocabulary.respell("Hej - på dig", terms: []) == "Hej - på dig")
    #expect(Vocabulary.respell("Hej - på  dig", terms: ["", " ", "-", " - "]) == "Hej - på  dig")
}

@Test func fitNoteSaysHowManyTermsFitInThePrompt() {
    #expect(Vocabulary.fitNote(["ab", "cd"], limit: 6) == nil)
    #expect(Vocabulary.fitNote([]) == nil)
    // A pasted paragraph on the first line.
    #expect(Vocabulary.fitNote(["toolong"], limit: 6) == "No term fits in the prompt. Shorten the first term.")
    #expect(Vocabulary.fitNote(["ab", "toolong"], limit: 6) == "Only the first 1 term fits, so put the most important first.")
    #expect(Vocabulary.fitNote(["ab", "cd", "toolong"], limit: 6) == "Only the first 2 terms fit, so put the most important first.")
}
