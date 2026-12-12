import Foundation

/// The library's search (`S-7-search`): which transcripts hold the words, and a line around the first place they stand.
public enum LibrarySearch {
    /// The form both sides are compared in: lowercase, letters precomposed. Diacritics count: å, ä and ö are letters of their own.
    public static func folded(_ text: String) -> String { text.precomposedStringWithCanonicalMapping.lowercased() }

    /// Which of the folded texts hold the folded needle, on every core at once: a thousand meetings are about 40 MB.
    public static func found(_ needle: String, in texts: [String]) -> [Bool] {
        guard !needle.isEmpty else { return texts.map { _ in true } }
        let bytes = Array(needle.utf8)
        var hits = [Bool](repeating: false, count: texts.count)
        hits.withUnsafeMutableBufferPointer { out in
            // Each index writes its own slot only.
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: texts.count) { index in
                var text = texts[index]
                out[index] = text.withUTF8 { hay in
                    bytes.withUnsafeBytes { memmem(hay.baseAddress, hay.count, $0.baseAddress, $0.count) != nil }
                }
            }
        }
        return hits
    }

    /// Found as `found` finds, then only near there without case: that alone takes 3 ms in a 45-minute meeting, too long for a row.
    static func firstHit(of needle: String, in text: String, folded: String) -> Range<String.Index>? {
        var hay = folded
        let key = Self.folded(needle)
        let offset = hay.withUTF8 { hay in
            key.utf8.withContiguousStorageIfAvailable { key in
                memmem(hay.baseAddress, hay.count, key.baseAddress, key.count).map { hay.baseAddress!.distance(to: $0.assumingMemoryBound(to: UInt8.self)) }
            } ?? nil
        }
        guard let offset else { return nil }
        // Folding keeps the number of characters, but for a few letters (İ); then the window misses and the whole text is searched.
        let at = hay.distance(from: hay.startIndex, to: hay.utf8.index(hay.startIndex, offsetBy: offset))
        let from = text.index(text.startIndex, offsetBy: max(0, at - 32), limitedBy: text.endIndex) ?? text.endIndex
        let to = text.index(from, offsetBy: key.count + 64, limitedBy: text.endIndex) ?? text.endIndex
        return text.range(of: needle, options: .caseInsensitive, range: from ..< to) ?? text.range(of: needle, options: .caseInsensitive)
    }

    /// Words before the hit, at most, and the excerpt's length at most, in characters (the board's three lines).
    static let lead = 24, length = 44

    /// The sentence of the first hit, or the clause or words before it when the sentence starts too far back; cut after a word with
    /// " …" when it is long. Nil when the text does not hold the needle. `folded`: the text `folded`, when it is kept.
    public static func excerpt(of needle: String, in text: String, folded: String? = nil) -> String? {
        guard !needle.isEmpty, let hit = firstHit(of: needle, in: text, folded: folded ?? Self.folded(text)) else { return nil }
        let ends: Set<Character> = [".", "!", "?"]
        var sentence = hit.lowerBound
        while sentence > text.startIndex {
            let before = text.index(before: sentence)
            if text[before] == "\n" || text[before].isWhitespace && before > text.startIndex && ends.contains(text[text.index(before: before)]) { break }
            sentence = before
        }
        var start = sentence, cut = false
        if text.distance(from: sentence, to: hit.lowerBound) > lead {
            cut = true
            // A clause's start near enough, else the first word that is.
            let near = text.index(hit.lowerBound, offsetBy: -lead)
            let clause = text[sentence..<hit.lowerBound].ranges(of: #/[,;:] /#).last.map(\.upperBound)
            if let clause, clause >= near { start = clause } else if text[text.index(before: near)].isWhitespace { start = near } else {
                start = text[near..<hit.lowerBound].firstIndex { $0.isWhitespace }.map { text.index(after: $0) } ?? hit.lowerBound
            }
        }
        var end = hit.upperBound
        while end < text.endIndex, text[end] != "\n" {
            end = text.index(after: end)
            if ends.contains(text[text.index(before: end)]) && (end == text.endIndex || text[end].isWhitespace) { break }
        }
        var tail = ""
        if text.distance(from: start, to: end) > length {
            tail = " …"
            let limit = text.index(start, offsetBy: length)
            // The last word that ends within the length, or the hit's own end.
            end = text[hit.upperBound..<end].indices.last { $0 <= limit && text[$0].isWhitespace } ?? hit.upperBound
            while end > hit.upperBound, ",;:".contains(text[text.index(before: end)]) { end = text.index(before: end) }
        }
        return (cut ? "… " : "") + text[start..<end] + tail
    }
}
