import Foundation

/// A change the app proposes: write `term`, from the vocabulary or the context, where the transcript has `heard`. Never applied by itself.
public struct SuggestedFix: Hashable, Sendable, Codable {
    public let heard: String
    public let term: String
    /// The turns, by position, where the guard found `heard`: only there does accepting write `term` (stories 27, 35).
    public var turns: [Int]

    public init(heard: String, term: String, turns: [Int] = []) {
        (self.heard, self.term, self.turns) = (heard, term, turns)
    }
}

/// Suggested fixes (#168, probe #165): the local model proposes (heard → term) pairs for a part of the transcript, and the guard
/// keeps only those that cannot invent a word. Measured with gemma4:12b: 29 good and 20 bad pairs without the guard, 15 and 0 with it.
public enum SuggestedFixes {
    /// How far a span may be from its term: edits over the longer one's letters.
    public static let farthest = 0.4

    /// The words the model reads at a time, cut at turn ends: 80 found the same good fixes with more bad ones, in twice the time.
    public static let chunkWords = 250

    /// The turns in parts of about `words` words, by position, cut only between turns.
    public static func chunks(_ texts: [String], words: Int = chunkWords) -> [Range<Int>] {
        var chunks: [Range<Int>] = [], start = 0, count = 0
        for (index, text) in texts.enumerated() {
            let length = text.split(whereSeparator: \.isWhitespace).count
            if index > start, count + length > words {
                chunks.append(start..<index)
                (start, count) = (index, 0)
            }
            count += length
        }
        return start < texts.count ? chunks + [start..<texts.count] : chunks
    }

    /// What a fix may write: the vocabulary, the context's names, and each word of four letters or more of a longer term that is
    /// not a real word ("Brännvik" of "Brännvik Logistik", not "Logistik").
    public static func allowedTerms(_ terms: [String], context: String, isWord: (String) -> Bool) -> [String] {
        var allowed = Vocabulary.spellings(terms, context: context, isWord: isWord)
        let parts = allowed.filter { $0.contains(" ") }.flatMap { $0.split(separator: " ").map(String.init) }
            .filter { $0.filter(\.isLetter).count >= 4 }
        for part in parts where !allowed.contains(part) && !isWord(part.lowercased()) { allowed.append(part) }
        return allowed
    }

    /// What the local model gets for one chunk (probe #165, word for word): it may only name pairs of (heard words → listed term).
    public static func prompt(chunk: String, terms: [String], context: String, language: String) -> String {
        let context = context.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        Below is part of an automatic speech recognition transcript in \(language), and a list of names and terms that may be said in it.
        Find the places where the transcript has misheard one of these terms: one or a few words that sound like a term but are written differently.
        Rules:
        - Use only terms from the list, written exactly as in the list.
        - "heard" must be copied exactly from the transcript, as few words as possible.
        - Skip words that are already written like the term.
        - Skip ordinary words that are right where they are. When unsure, skip.
        - If nothing is misheard, return an empty list.
        Reply with JSON only, in this shape: {"fixes": [{"heard": "words from the transcript", "term": "a term from the list"}]}
        \(context.isEmpty ? "" : "\nThe meeting: \(context)\n")
        Terms:
        \(terms.map { "- " + $0 }.joined(separator: "\n"))

        Transcript:
        \(chunk)
        """
    }

    /// The pairs in the model's answer: the first `{…}` in it, as `{"fixes": [{"heard": …, "term": …}]}`. Ollama refuses a JSON
    /// schema for gemma4, so the answer can have words or a code fence around it. Unreadable proposes nothing.
    public static func proposals(answer: String) -> [SuggestedFix] {
        struct Reply: Decodable {
            struct Pair: Decodable { let heard: String; let term: String }
            let fixes: [Pair]
        }
        guard let start = answer.firstIndex(of: "{") else { return [] }
        var depth = 0, quoted = false, escaped = false, end: String.Index?
        for index in answer[start...].indices {
            let character = answer[index]
            if escaped { escaped = false; continue }
            if quoted { (escaped, quoted) = (character == "\\", character != "\""); continue }
            if character == "\"" { quoted = true } else if character == "{" { depth += 1 } else if character == "}" {
                depth -= 1
                if depth == 0 { end = index; break }
            }
        }
        guard let end, let reply = try? JSONDecoder().decode(Reply.self, from: Data(answer[start...end].utf8)) else { return [] }
        return reply.fixes.map { SuggestedFix(heard: $0.heard, term: $0.term) }
    }

    /// The fix's turns that still have its heard words.
    public static func places(_ fix: SuggestedFix, in texts: [String]) -> [Int] {
        fix.turns.filter { texts.indices.contains($0) && contains(texts[$0], fix.heard) }
    }

    /// The fixes that still hold for `texts`, each with only its turns that still have its heard words.
    public static func fresh(_ fixes: [SuggestedFix], in texts: [String]) -> [SuggestedFix] {
        fixes.compactMap { fix in
            let turns = places(fix, in: texts)
            return turns.isEmpty ? nil : SuggestedFix(heard: fix.heard, term: fix.term, turns: turns)
        }
    }

    /// The texts with each fix's term written where the guard found its heard words: in its turns, as whole words in any case.
    public static func apply(_ fixes: [SuggestedFix], to texts: [String]) -> [String] {
        var texts = texts
        for fix in fixes {
            for index in places(fix, in: texts) {
                let text = texts[index]
                texts[index] = span(fix.heard).stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                                        withTemplate: NSRegularExpression.escapedTemplate(for: fix.term))
            }
        }
        return texts
    }

    /// `found` and the `proposals` for the part `turns` that are safe to offer, in order, each span once: a span found again adds
    /// its turns to the first fix. A pair is kept when its term is `allowed`, the span is in `turns` as whole words and is not
    /// written like the term already, the span is close in spelling to the term, and it is not a
    /// real word (`isWord`, the transcript language's dictionary). A span with fewer words than its term proposes the term's
    /// closest run of words ("Brändik" → "Brännvik", not "Brännvik Logistik").
    public static func kept(_ proposals: [SuggestedFix], allowed: [String], turns: ArraySlice<String>, isWord: (String) -> Bool,
                            after found: [SuggestedFix] = []) -> [SuggestedFix] {
        var kept = found
        for proposal in proposals {
            let heard = proposal.heard.trimmingCharacters(in: .whitespacesAndNewlines)
            guard var term = allowed.first(where: { $0 == proposal.term.trimmingCharacters(in: .whitespaces) }) else { continue }
            let spanWords = words(heard), termWords = words(term)
            guard !spanWords.isEmpty else { continue }
            if spanWords.count < termWords.count {
                term = (0...(termWords.count - spanWords.count))
                    .map { termWords[$0..<($0 + spanWords.count)].joined(separator: " ") }
                    .min { distance(heard, $0) < distance(heard, $1) }!
            }
            let places = turns.indices.filter { contains(turns[$0], heard) }
            guard letters(heard) != letters(term), !places.isEmpty, distance(heard, term) <= farthest,
                  !isWord(letters(heard)), !(spanWords.count > 1 && spanWords.allSatisfy { isWord($0.lowercased()) })
            else { continue }
            if let same = kept.firstIndex(where: { $0.heard.caseInsensitiveCompare(heard) == .orderedSame }) {
                if kept[same].term == term { kept[same].turns += places.filter { !kept[same].turns.contains($0) } }
            } else {
                kept.append(SuggestedFix(heard: heard, term: term, turns: places))
            }
        }
        return kept
    }

    /// Levenshtein distance on lowercase letters, spaces and hyphens left out, over the longer one's length: 0 the same, 1 nothing alike.
    static func distance(_ a: String, _ b: String) -> Double {
        let a = Array(letters(a)), b = Array(letters(b)), longer = max(a.count, b.count)
        guard longer > 0 else { return 0 }
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, diagonal + (x == y ? 0 : 1))
                diagonal = above
            }
        }
        return Double(row[b.count]) / Double(longer)
    }

    private static func letters(_ text: String) -> String {
        text.lowercased().filter { $0 != " " && $0 != "-" }
    }

    private static func words(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// `span` as whole words in `text`, in any case.
    private static func contains(_ text: String, _ span: String) -> Bool {
        Self.span(span).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// `words` as whole words, in any case.
    private static func span(_ words: String) -> NSRegularExpression {
        // Escaped characters make a valid pattern.
        try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: words) + #"(?![\p{L}\p{N}])"#,
                                 options: .caseInsensitive)
    }
}
