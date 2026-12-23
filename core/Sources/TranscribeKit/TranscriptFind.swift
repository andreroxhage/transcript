import Foundation

/// Find in Transcript (Command-F): every place the words stand in the turns, in reading order. Letters as in the library's search:
/// case does not count, diacritics do.
public enum TranscriptFind {
    public struct Match: Equatable, Sendable {
        /// The turn's position in the texts searched.
        public let turn: Int
        public let range: Range<String.Index>
    }

    public static func matches(of needle: String, in texts: [String]) -> [Match] {
        let needle = needle.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return [] }
        return texts.indices.flatMap { turn in
            let text = texts[turn]
            var found: [Match] = [], from = text.startIndex
            while let range = text.range(of: needle, options: .caseInsensitive, range: from ..< text.endIndex) {
                found.append(Match(turn: turn, range: range))
                from = range.upperBound
            }
            return found
        }
    }

    /// The match `by` steps on from `at`, around the ends.
    public static func step(_ at: Int, by: Int, count: Int) -> Int {
        count == 0 ? 0 : ((at + by) % count + count) % count
    }
}
