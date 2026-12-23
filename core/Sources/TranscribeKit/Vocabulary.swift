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

    /// Whisper's prompt (#167, probe #165): the context as one sentence, then the terms joined with ", ", each part ending with
    /// a full stop: "Möte med Anna om budgeten. Nordlykt, Granplattformen." Terms are cut from the end first; a context
    /// longer than `limit` is cut at its last word that fits.
    public static func prompt(_ terms: [String], context: String, limit: Int = 400) -> String {
        var sentence = ""
        for word in context.split(whereSeparator: \.isWhitespace) {
            let longer = sentence.isEmpty ? String(word) : sentence + " " + word
            guard ended(longer).count <= limit else { break }
            sentence = longer
        }
        sentence = sentence.isEmpty ? "" : ended(sentence)
        let room = limit - sentence.count - (sentence.isEmpty ? 0 : 1)
        let list = prompt(terms, limit: room - 1)
        return list.isEmpty ? sentence : (sentence.isEmpty ? "" : sentence + " ") + list + "."
    }

    private static func ended(_ text: String) -> String { ".!?".contains(text.last ?? ".") ? text : text + "." }

    /// The names in a context: runs of capitalized words ("Anna Lindqvist", "KB-Whisper"), and each word of four letters or
    /// more in a run of several. The word that opens a sentence is any word ("Möte med …", "Med Anna"), so it is never one:
    /// the pass would capitalize it everywhere.
    public static func names(inContext context: String) -> [String] {
        var names: [String] = [], run: [String] = [], opens = true
        func end() {
            if !run.isEmpty {
                names.append(run.joined(separator: " "))
                if run.count > 1 { names += run.filter { $0.filter(\.isLetter).count >= 4 } }
            }
            run = []
        }
        var last = context.startIndex
        for (word, range) in words(context) {
            let between = context[last..<range.lowerBound]
            if !between.allSatisfy({ $0 == " " }) || word.first?.isUppercase != true { end() }
            if between.contains(where: { ".!?".contains($0) }) { opens = true }
            if word.first?.isUppercase == true, !opens { run.append(word) }
            opens = false
            last = range.upperBound
        }
        end()
        return names.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// What the spelling pass writes: every term, then the context's names, each spelling once whatever its case. A name of one word
    /// that is a real word (`isWord`, the transcript language's dictionary) is left out: "Per" would write every "per" so (story 10).
    public static func spellings(_ terms: [String], context: String, isWord: (String) -> Bool) -> [String] {
        let names = names(inContext: context).filter { $0.contains(" ") || !isWord($0.lowercased()) }
        return (terms + names).reduce(into: []) { all, term in
            if !all.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame }) { all.append(term) }
        }
    }

    /// The Vocabulary tab's footer when not every term fits in the prompt; nil when all do.
    /// 399: the prompt ends the terms with a full stop.
    public static func fitNote(_ terms: [String], limit: Int = 399) -> String? {
        let prompt = prompt(terms, limit: limit)
        let fit = prompt.isEmpty ? 0 : prompt.components(separatedBy: ", ").count
        guard fit < terms.count else { return nil }
        if fit == 0 { return "No term fits in the prompt. Shorten the first term." }
        return "Only the first \(fit) \(fit == 1 ? "term fits" : "terms fit"), so put the most important first."
    }

    /// Writes each term in its own spelling where the text has it as whole words, in any case and with any
    /// spaces or hyphens inside ("gran-plattformen" → "Granplattformen"). Never a part of a longer word, never a near miss.
    public static func respell(_ text: String, terms: [String]) -> String {
        rewrite(text, terms.map { ($0, $0) }).text
    }

    /// What one turn edit teaches: the words the owner replaced, what they wrote instead, and how many other places in the
    /// transcript still have the replaced words.
    public struct Lesson: Equatable, Sendable {
        public let heard: String
        public let written: String
        public let more: Int

        public init(heard: String, written: String, more: Int) {
            (self.heard, self.written, self.more) = (heard, written, more)
        }
    }

    /// The lesson of a turn edit from `old` to `new`, where `texts` are every turn's text after it. Only one word or a short
    /// phrase replaced, and only when the replaced words are elsewhere as whole words or the new words look like a name.
    /// Nil for punctuation, a small word, added or removed words, a rewritten sentence.
    public static func lesson(from old: String, to new: String, in texts: [String]) -> Lesson? {
        var before = words(old)[...], after = words(new)[...]
        while let a = before.first, let b = after.first, a.word == b.word { before.removeFirst(); after.removeFirst() }
        while let a = before.last, let b = after.last, a.word == b.word { before.removeLast(); after.removeLast() }
        guard (1...3).contains(before.count), (1...3).contains(after.count), let first = after.first else { return nil }
        let heard = before.map(\.word).joined(separator: " "), written = after.map(\.word).joined(separator: " ")
        // A capital at the start of a sentence says nothing about a name.
        let lead = new[..<first.range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        // A small word only capitalized ("och" → "Och") is a slip, not a name (story 24).
        let long = heard.filter(\.isLetter).count >= 4, recased = heard.lowercased() == written.lowercased()
        let name = !(lead.isEmpty || ".!?".contains(lead.last!)) && after.allSatisfy { $0.word.first!.isUppercase } && (long || !recased)
        guard name || (!recased && long) else { return nil }
        let more = texts.reduce(0) { $0 + rewrite($1, [(heard, written)]).changes }
        return more > 0 || name ? Lesson(heard: heard, written: written, more: more) : nil
    }

    /// Writes the lesson's new words wherever `text` has the replaced ones, by the same whole-word rules as `respell`.
    public static func fix(_ text: String, _ lesson: Lesson) -> String {
        rewrite(text, [(lesson.heard, lesson.written)]).text
    }

    /// Words with their hyphens and apostrophes inside ("A-kassa"), without the punctuation around them.
    private static func words(_ text: String) -> [(word: String, range: Range<String.Index>)] {
        text.matches(of: /[\p{L}\p{N}]+(?:[-'’][\p{L}\p{N}]+)*/).map { (String($0.output), $0.range) }
    }

    /// Writes each pair's `written` where the text has its `heard` as whole words, in any case and with any spaces or hyphens
    /// inside; `changes` counts the places that were not written so already.
    private static func rewrite(_ text: String, _ pairs: [(heard: String, written: String)]) -> (text: String, changes: Int) {
        // A term of only spaces and hyphens would match between any two words.
        let terms = pairs.map { (spelling: $0.written, heard: $0.heard, letters: $0.heard.filter { $0 != " " && $0 != "-" }) }
            .filter { !$0.letters.isEmpty }.sorted { $0.letters.count > $1.letters.count }
        guard !terms.isEmpty else { return (text, 0) }
        // One regex, longest term first: "Anna Svensson" wins over "Anna", a written term is never matched again,
        // and it compiles once per call, not once per term (that was 12 times slower).
        // Whisper splits long compounds ("Gran plattformen", "Nord lykt"). A short term or a short part is often real
        // words ("jo han", "om sorg", "i ca", "in era"), so a split counts only in a term of 8 letters or more with
        // 3 on each side, or where the term itself has a space or hyphen ("a kassa" → "A-kassa").
        let alternatives = terms.map { term in
            var pattern = "", written = 0, split = false
            for character in term.heard {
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
        var changes = 0
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text),
                  let index = terms.indices.first(where: { match.range(at: $0 + 1).location != NSNotFound }) else { continue }
            if text[whole] != terms[index].spelling { changes += 1 }
            out += text[rest..<whole.lowerBound] + terms[index].spelling
            rest = whole.upperBound
        }
        return (out + text[rest...], changes)
    }
}
