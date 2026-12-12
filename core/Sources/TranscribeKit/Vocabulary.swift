import Foundation

/// The owner's names and terms: a prompt so Whisper hears them, and a pass that fixes their spelling afterwards.
public enum Vocabulary {
    /// One term per line or between commas, trimmed, in the owner's order. A term typed twice in other case
    /// keeps its first spelling, so the spelling pass never has two.
    public static func terms(from text: String) -> [String] {
        text.split { $0.isNewline || $0 == "," }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .reduce(into: []) { terms, term in
                if !term.isEmpty, !terms.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame }) { terms.append(term) }
            }
    }

    /// The terms joined with ", ", up to the first one that does not fit in `limit` characters. Terms have no commas,
    /// so the fitting count is cheap to read back.
    /// whisper-cli keeps only the last 223 prompt tokens, which would drop the first terms. Swedish names measured
    /// 2.4 characters a token (598 characters were 245 tokens), so 400 leaves room for names full of å, ä and ö.
    public static func prompt(_ terms: [String], limit: Int = 400) -> String {
        var prompt = ""
        for term in terms {
            let longer = prompt.isEmpty ? term : prompt + ", " + term
            guard longer.count <= limit else { break }
            prompt = longer
        }
        return prompt
    }

    /// The Vocabulary tab's footer when not every term fits in the prompt; nil when all do.
    public static func fitNote(_ terms: [String], limit: Int = 400) -> String? {
        let prompt = prompt(terms, limit: limit)
        let fit = prompt.isEmpty ? 0 : prompt.components(separatedBy: ", ").count
        guard fit < terms.count else { return nil }
        if fit == 0 { return "No term fits in the prompt. Shorten the first term." }
        return "Only the first \(fit) \(fit == 1 ? "term fits" : "terms fit"), so put the most important first."
    }

    /// Writes each term in its own spelling where the text has it as whole words, in any case and with any
    /// spaces or hyphens inside ("gran-plattformen" → "Granplattformen"). Never a part of a longer word, never a near miss.
    public static func respell(_ text: String, terms: [String]) -> String {
        // A term of only spaces and hyphens would match between any two words.
        let terms = terms.map { (spelling: $0, letters: $0.filter { $0 != " " && $0 != "-" }) }
            .filter { !$0.letters.isEmpty }.sorted { $0.letters.count > $1.letters.count }
        guard !terms.isEmpty else { return text }
        // One regex, longest term first: "Anna Svensson" wins over "Anna", a written term is never matched again,
        // and it compiles once per call, not once per term (that was 12 times slower).
        // Whisper splits long compounds ("Gran plattformen", "Nord lykt"). A short term or a short part is often real
        // words ("jo han", "om sorg", "i ca", "in era"), so a split counts only in a term of 8 letters or more with
        // 3 on each side, or where the term itself has a space or hyphen ("a kassa" → "A-kassa").
        let alternatives = terms.map { term in
            var pattern = "", written = 0, split = false
            for character in term.spelling {
                if character == " " || character == "-" { split = written > 0; continue }
                let count = term.letters.count
                if split || (count >= 8 && written >= 3 && written <= count - 3) { pattern += "[ -]*" }
                pattern += NSRegularExpression.escapedPattern(for: String(character))
                written += 1
                split = false
            }
            return "(" + pattern + ")"
        }
        // Escaped characters make a valid pattern.
        let regex = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])(?:"# + alternatives.joined(separator: "|") + #")(?![\p{L}\p{N}])"#,
                                             options: .caseInsensitive)
        var out = ""
        var rest = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text),
                  let index = terms.indices.first(where: { match.range(at: $0 + 1).location != NSNotFound }) else { continue }
            out += text[rest..<whole.lowerBound] + terms[index].spelling
            rest = whole.upperBound
        }
        return out + text[rest...]
    }
}
