import Foundation
import Testing
@testable import TranscribeKit

@Suite struct LibrarySearchTests {
    static func found(_ needle: String, _ texts: [String]) -> [Bool] {
        LibrarySearch.found(LibrarySearch.folded(needle), in: texts.map(LibrarySearch.folded))
    }

    @Test func findsWithoutCaseAndInAnyForm() {
        #expect(Self.found("Offert", ["Vi skickar OFFERTEN.", "Budget", "offert"]) == [true, false, true])
        // Typed precomposed, saved decomposed: the same letters.
        #expect(Self.found("möte", ["Kundmo\u{308}te"]) == [true])
        // å, ä and ö are letters of their own in Swedish, not a, a and o.
        #expect(Self.found("mote", ["Kundmöte"]) == [false])
        #expect(Self.found("", ["a", ""]) == [true, true])
        #expect(Self.found("x", []).isEmpty)
    }

    /// `S-7-search`'s three excerpts.
    @Test func theBoardsExcerpts() {
        #expect(LibrarySearch.excerpt(of: "Offert", in: "Hej. Vi skickar offerten på fredag, sedan återkommer kunden med synpunkter.")
                == "Vi skickar offerten på fredag, sedan …")
        #expect(LibrarySearch.excerpt(of: "Offert", in: "Vi tar beslutet på fredag, om offerten är klar före lanseringen.")
                == "… om offerten är klar före lanseringen.")
        #expect(LibrarySearch.excerpt(of: "Offert", in: "Bra.\nKunden vill ha en ny offert i december. Sedan semester.")
                == "Kunden vill ha en ny offert i december.")
    }

    @Test func excerptEdges() {
        #expect(LibrarySearch.excerpt(of: "budget", in: "Inget om pengar.") == nil)
        #expect(LibrarySearch.excerpt(of: "", in: "Text") == nil)
        // No clause to start at: the words just before the hit.
        #expect(LibrarySearch.excerpt(of: "budget", in: "Vi pratade länge och väl om den stora budgeten.")
                == "… och väl om den stora budgeten.")
        // A cut after a comma loses the comma.
        #expect(LibrarySearch.excerpt(of: "budget", in: "Budgeten är klar och skickad till styrelsen, sedan väntar vi på svar.")
                == "Budgeten är klar och skickad till styrelsen …")
        // A hit longer than the excerpt shows whole.
        let long = String(repeating: "a", count: 60)
        #expect(LibrarySearch.excerpt(of: long, in: "x \(long) y") == "x \(long) …")
        // Letters that fold to more letters: the hit is still found, and shown as written.
        #expect(LibrarySearch.excerpt(of: "offert", in: "İİİ Om OFFERTEN.") == "İİİ Om OFFERTEN.")
        // A turn ends a sentence; the next turn is not in the excerpt.
        #expect(LibrarySearch.excerpt(of: "offert", in: "Om offerten\nNästa talare") == "Om offerten")
    }

    /// A key in a library of a thousand 45-minute meetings (about 40 kB each): the filter and the excerpts of a screen of rows.
    /// Printed, and held to one frame (16 ms) in a release build: `swift test -c release --filter LibrarySearch`.
    @Test func aThousandMeetings() {
        let words = ["och", "vi", "har", "budgeten", "lanseringen", "marknadsavdelningen", "styrelsen.", "fredag,", "siffrorna", "kunden", "möte", "är"]
        var generator = SystemRandomNumberGenerator()
        // The hit at the very end, where finding it costs most.
        let texts = (0..<1000).map { _ in (0..<5500).map { _ in words.randomElement(using: &generator)! }.joined(separator: " ") + " Vi skickar offerten." }
        let folded = texts.map(LibrarySearch.folded)
        for needle in ["o", "off", "offert", "budgeten styrelsen"] {
            var times: [Double] = []
            for _ in 0..<5 {
                let start = Date()
                let hits = LibrarySearch.found(LibrarySearch.folded(needle), in: folded)
                for index in hits.indices.filter({ hits[$0] }).prefix(12) { _ = LibrarySearch.excerpt(of: needle, in: texts[index], folded: folded[index]) }
                times.append(-start.timeIntervalSinceNow * 1000)
            }
            let median = times.sorted()[2]
            print("LibrarySearch \(needle): \(String(format: "%.2f", median)) ms a key, \(folded.reduce(0) { $0 + $1.utf8.count } / 1_000_000) MB")
            #if !DEBUG
            #expect(median < 16)
            #endif
        }
    }
}
