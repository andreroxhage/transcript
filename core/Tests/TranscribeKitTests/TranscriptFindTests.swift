import Foundation
import Testing
@testable import TranscribeKit

@Suite struct TranscriptFindTests {
    static func found(_ needle: String, _ texts: [String]) -> [String] {
        TranscriptFind.matches(of: needle, in: texts).map { "\($0.turn):\(texts[$0.turn][$0.range])" }
    }

    @Test func everyPlaceInReadingOrder() {
        #expect(Self.found("offert", ["Offerten och offerten.", "Budget", "Ny OFFERT."]) == ["0:Offert", "0:offert", "2:OFFERT"])
        #expect(Self.found("x", []).isEmpty)
        #expect(Self.found("", ["a"]).isEmpty)
        // Spaces typed around the words do not count, as in the library's search.
        #expect(Self.found(" budget ", ["Budget 2027"]) == ["0:Budget"])
    }

    /// As the library's search: case does not count, diacritics do, and either form of a letter is the same letter.
    @Test func lettersAsTheLibrarySearch() {
        #expect(Self.found("möte", ["Kundmo\u{308}te"]).count == 1)
        #expect(Self.found("mote", ["Kundmöte"]).isEmpty)
        #expect(Self.found("Å", ["åsikt"]) == ["0:å"])
    }

    @Test func matchesDoNotOverlap() {
        #expect(Self.found("aa", ["aaaa"]).count == 2)
    }

    /// Return and ⌘G go on, Shift-Return and ⇧⌘G back, around the ends.
    @Test func stepsAroundTheEnds() {
        #expect(TranscriptFind.step(0, by: 1, count: 3) == 1)
        #expect(TranscriptFind.step(2, by: 1, count: 3) == 0)
        #expect(TranscriptFind.step(0, by: -1, count: 3) == 2)
        #expect(TranscriptFind.step(5, by: 0, count: 3) == 2)
        #expect(TranscriptFind.step(0, by: 1, count: 0) == 0)
    }
}
