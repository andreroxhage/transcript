import Foundation
import NaturalLanguage

/// What a name is. Every kind is replaced unless the owner keeps one (S54: a client's company is often the most identifying word).
public enum Kind: String, Sendable, CaseIterable {
    case person, company, place
    /// The heading in the sheet.
    public var title: String { stored }
    /// The heading in a saved file and the prompt, and in lowercase the key in the model's answer. Never changes.
    var stored: String {
        switch self {
        case .person: "People"
        case .company: "Companies"
        case .place: "Places"
        }
    }
}

/// One person, company or place, or a name or term the owner added, and the label that replaces every form of it.
public struct Person: Sendable, Equatable {
    public var label: String          // "Person A", or the owner's own ("Rådgivaren"); "" until labeled
    public var forms: [String]        // "Sara Holm", "Sara", "Holm", as written
    public var included: Bool         // false: the owner keeps this name
    public var kind: Kind
    public init(label: String = "", forms: [String], included: Bool = true, kind: Kind = .person) {
        (self.label, self.forms, self.included, self.kind) = (label, forms, included, kind)
    }
}

/// A word that may still be a name in anonymized text, in one spelling, with how often it stands there.
public struct Leftover: Sendable, Equatable {
    public var word: String
    public var count: Int
    public var first: Int             // UTF-16 offset in the text, as NSRegularExpression counts
}

/// The local model only lists people and their forms; this code replaces them, so one person always gets one label.
public enum Anonymizer {
    /// An anonymized copy's file name ends with this, before ".md": the app and the agent server both tell copies by it.
    public static let copySuffix = " (anonymized)"

    /// The detection prompt for one chunk. Keep the sentence on "one person's name" as it is: in the S24 probe,
    /// "one name" left a first name and a surname as two people.
    public static func prompt(text: String, known: [Person]) -> String {
        let prompt = """
        List every person, company and place mentioned by name in this transcript. Put all forms of one person's name in one list \
        (full name, first name, surname, genitive such as "Peters"), and all forms of one company or place in one list, each form exactly as written in the text. \
        Organizations and authorities count as companies; towns, streets and areas count as places. \
        Do not list roles or the "Speaker 1" labels. Answer with only a JSON object of arrays of arrays of strings, \
        for example {"people": [["Sara Holm", "Sara", "Holm"], ["Peter", "Peters"]], "companies": [["Ekverken", "Ekverkens"]], "places": [["Lund"]]}. \
        Give a kind [] if none is named.

        """
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        var found = ""
        for kind in Kind.allCases {
            let groups = known.filter { $0.kind == kind }.map(\.forms)
            if groups.isEmpty { continue }
            let forms = (try? encoder.encode(groups)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
            found += "\(kind.stored) found so far, keep their grouping: \(forms)\n"
        }
        return prompt + (found.isEmpty ? "" : "\n" + found) + "\nTranscript:\n\(text)"
    }

    /// What the local model reads, and the review counts in: the title, the summary and every turn with its speaker.
    /// With `fileName`, that first: a copy's name is made from its original's.
    public static func text(of saved: Transcript.Saved, fileName: String? = nil) -> String {
        [fileName, saved.title, saved.summary, Transcript.plain(saved.turns)].compactMap(\.self).joined(separator: "\n")
            .precomposedStringWithCanonicalMapping
    }

    /// The saved mapping and the named speakers, so Anonymize Again keeps the labels and a speaker is always found.
    public static func known(in saved: Transcript.Saved) -> [Person] {
        merge(saved.people, saved.turns.map(\.speaker).filter { $0.wholeMatch(of: /Speaker \d+/) == nil }.map { [$0] })
    }

    /// Without these characters and on one line, a replacement cannot make a heading or a turn header (`**Name** [00:00:01]`).
    public static func clean(_ label: String) -> String {
        label.filter { !"*#[]".contains($0) }.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// The model's answer as groups of forms per kind. It answers in plain text, usually in a ```json fence
    /// (structured output is unavailable), so this reads the outer JSON object loosely. Empty groups are nobody; nil is not readable.
    public static func groups(answer: String) -> [Kind: [[String]]]? {
        // A bracket outside the object is a second or cut-off answer, or an array the object is only a part of.
        guard let open = answer.firstIndex(of: "{"), let close = answer.lastIndex(of: "}"), open < close,
              !answer[..<open].contains(where: "[]{}".contains), !answer[answer.index(after: close)...].contains(where: "[]{}".contains),
              let object = try? JSONSerialization.jsonObject(with: Data(answer[open...close].utf8)) as? [String: Any] else { return nil }
        // JSONSerialization keeps one of two equal keys; the other could hold a name. In JSON only a key has a colon after it.
        let written = answer[open...close].matches(of: /"(?:[^"\\]|\\.)*"\s*(:?)/.matchingSemantics(.unicodeScalar)).count { !$0.1.isEmpty }
        let entries = object.values.flatMap { $0 as? [Any] ?? [] }
        guard written == object.count + entries.reduce(0, { $0 + (($1 as? [String: Any])?.count ?? 0) }) else { return nil }
        var groups: [Kind: [[String]]] = [:]
        var rest = object
        for kind in Kind.allCases {
            guard let entries = rest.removeValue(forKey: kind.stored.lowercased()) as? [Any], let read = readGroups(entries) else { return nil }
            groups[kind] = read
        }
        // A key this code does not know may hold names.
        return rest.values.allSatisfy { ($0 as? [Any])?.isEmpty == true } ? groups : nil
    }

    /// One kind's array of entries. Nil when an entry is not readable: skipping it could skip a name.
    static func readGroups(_ entries: [Any]) -> [[String]]? {
        var groups: [[String]] = []
        for entry in entries {
            let listed: Any = switch entry {
            case let form as String: [form]
            case let object as [String: Any] where !object.isEmpty && object.keys.allSatisfy { ["name", "forms"].contains($0) }:
                [object["name"] ?? ""] + (object["forms"] as? [Any] ?? [object["forms"] ?? ""])
            default: entry
            }
            guard let forms = listed as? [String] else { return nil }
            var group: [String] = []
            for form in forms {
                let form = form.trimmingCharacters(in: .whitespacesAndNewlines)
                if !form.isEmpty, !group.contains(form) { group.append(form) }
            }
            if group.isEmpty, !forms.isEmpty { return nil }
            if !group.isEmpty, !groups.contains(group) { groups.append(group) }
        }
        return groups
    }

    /// Adds groups of one kind to the people. A group that shares a form with one of that kind joins it; a group that
    /// links two merges them into the first. Other groups become new people with an empty label, replaced by default.
    /// Then a person with only single-word forms joins the one person whose full name has that word.
    public static func merge(_ people: [Person], _ groups: [[String]], kind: Kind = .person) -> [Person] {
        var people = people
        // The model keeps the genitive of a company or place in a group of its own ("Nordpils").
        func same(_ a: String, _ b: String) -> Bool { a == b || kind != .person && (a == b + "s" || b == a + "s") }
        for group in groups {
            let hits = people.indices.filter { index in
                people[index].kind == kind && people[index].forms.contains { form in group.contains { same(form, $0) } }
            }
            guard let first = hits.first else {
                people.append(Person(forms: group, kind: kind))
                continue
            }
            for other in hits.dropFirst().reversed() {
                let merged = people.remove(at: other)
                people[first].label = label(people[first].label, or: merged.label)
                people[first].forms += merged.forms
                // One the owner turned on stays on.
                if kind != .person, merged.included { people[first].included = true }
            }
            people[first].forms += group
        }
        // The model keeps a surname or a genitive in a group of its own ("Svensson", "Öbergs").
        // With two full names that have the word, nobody can tell which person it is.
        var index = 0
        while index < people.count {
            let words = people[index].forms
            let owners = people.indices.filter { other in
                other != index && people[other].kind == .person && people[other].forms.contains { form in
                    let parts = Set(form.split(separator: " ").map(String.init))
                    return form.contains(" ") && words.contains { isNameOrGenitive($0, of: parts) }
                }
            }
            // One the owner keeps (not replaced) stays its own row, or folding it in would replace it again.
            if people[index].kind == .person, people[index].included, let owner = owners.first, owners.count == 1,
               !words.contains(where: { $0.contains(" ") }) {
                people[owner].label = label(people[owner].label, or: people[index].label)
                people[owner].forms += words
                people.remove(at: index)
            } else {
                index += 1
            }
        }
        return people.map { Person(label: $0.label, forms: tidy($0.forms), included: $0.included, kind: $0.kind) }
    }

    /// Gives each one with an empty label the next free "Person A", "Company A" or "Place A" of its kind (after Z: "Person AA")
    /// in order of first appearance in `text`, after adding the words of a full name said alone as forms.
    /// Labels already set stay. Returns people, then companies, then places, each by first appearance, never-occurring ones last.
    public static func labeled(_ people: [Person], in text: String) -> [Person] {
        let found = personWins(withParts(people, in: text))
        let range = NSRange(text.startIndex..., in: text)
        let firsts = found.map { names($0.forms)?.firstMatch(in: text, range: range)?.range.location ?? Int.max }
        var people = Kind.allCases.flatMap { kind in
            found.indices.filter { found[$0].kind == kind }.sorted { (firsts[$0], $0) < (firsts[$1], $1) }.map { found[$0] }
        }
        var used = Set(people.map(\.label))
        for index in people.indices where people[index].label.isEmpty {
            var next = 0
            while used.contains(label(next, people[index].kind)) { next += 1 }
            people[index].label = label(next, people[index].kind)
            used.insert(people[index].label)
        }
        return people
    }

    /// How often a form occurs by the replacement rules (whole word, case-sensitive, genitive s included).
    public static func count(_ form: String, in text: String) -> Int {
        names([form])?.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) ?? 0
    }

    /// How many replacements each of one person's forms makes: longest first, so "Sara" in "Sara Holm" is not counted twice.
    public static func counts(_ forms: [String], in text: String) -> [String: Int] {
        guard let regex = names(forms) else { return [:] }
        let written = forms.reduce(into: [String: String]()) { map, form in
            for variant in variants(form) where map[variant] == nil { map[variant] = form }
        }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reduce(into: [:]) { counts, match in
            if let form = Range(match.range(at: 1), in: text) { counts[written[String(text[form])] ?? String(text[form]), default: 0] += 1 }
        }
    }

    /// How many identity numbers, phone numbers and e-mail addresses `text` has, by token. No zero counts.
    public static func numbers(in text: String) -> [String: Int] {
        replacingNumbers(in: text).counts
    }

    /// Numbers and e-mail first (an address can contain a name), then the included people's forms.
    public static func apply(_ people: [Person], to text: String) -> String {
        // A file name and a title made from one are decomposed ("o" and dots); a regex compares the code units.
        let text = replacingNumbers(in: text.precomposedStringWithCanonicalMapping).text
        var labels: [String: String] = [:]
        for person in people where person.included {
            for form in person.forms.flatMap(variants) where labels[form] == nil { labels[form] = clean(person.label) }
        }
        // Swedish closes compounds ("Ekverkenkunder"). Not people's: a short first name is the start of many words.
        let compounds = people.filter { $0.included && $0.kind != .person }.flatMap(\.forms).flatMap(variants)
            .filter { $0.count >= 4 && $0.first?.isUppercase == true }
        guard let regex = names(Array(labels.keys), compounds: compounds) else { return text }
        // One pass, so a label is never matched again.
        var out = ""
        var rest = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text) else { continue }
            out += text[rest..<whole.lowerBound]
            if let form = Range(match.range(at: 1), in: text) {
                out += labels[String(text[form]), default: ""]
                if match.range(at: 2).length > 0 { out += ":s" }
            } else if let form = Range(match.range(at: 3), in: text), let tail = Range(match.range(at: 4), in: text) {
                out += labels[String(text[form]), default: ""] + "-" + text[tail]
            }
            rest = whole.upperBound
        }
        return out + text[rest...]
    }

    /// Words the app writes itself, as it writes them.
    static let appWords = ["Speaker", "Recording", "Summary", "Highlights", "Transcript"]

    /// Openers that are no name ("My" and "Will" are), and the headings a summary gets. An hour has most other openers in lowercase too.
    static let openers = Set("""
        ja jo nej nja jaha mm hm ah och men eller det den de där här då nu så jag du han hon vi ni man en ett vad va vem hur när var \
        varför om för att är har kan ska i på med hej tack okej ok precis exakt absolut bra visst just kanske alltså beslut åtgärder \
        yes yeah no and but or the a this that there here then now so i you he she we they it what who how when where why if is are \
        do can in on for well okay right sure great exactly thanks hello hi because decisions action
        """.split(separator: " ").map(String.init))

    /// Capitalized only as a day, a month that is no first name, or an acronym of a role or a file.
    static let ordinaryCapitals: Set<String> = [
        "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday",
        "January", "February", "March", "July", "September", "October", "November", "December",
        "CEO", "CFO", "CTO", "COO", "HR", "IT", "AI", "API", "PDF", "KPI", "OK", "FAQ",
    ]

    /// The words to leave out of these guesses: the fixed list, and those the tagger calls an ordinary word of the text's language, not a
    /// name. Only where it also tags names: Swedish has lemmas but no name tags, so a Swedish name would look ordinary. A noun the text
    /// capitalizes in mid-sentence and never writes in lowercase stays: a name can be a word too ("Summer").
    static func notNames(_ words: [Leftover], in text: String, named: (String) -> Bool) -> Set<String> {
        let candidates = words.filter { !ordinaryCapitals.contains($0.word) }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(4_000)))
        guard !candidates.isEmpty, let language = recognizer.dominantLanguage,
              case let schemes = NLTagger.availableTagSchemes(for: .word, language: language),
              schemes.contains(.lemma), schemes.contains(.nameType) else { return ordinaryCapitals }
        let tagger = NLTagger(tagSchemes: [.lemma, .nameTypeOrLexicalClass])
        tagger.string = text
        tagger.setLanguage(language, range: text.startIndex..<text.endIndex)
        let closed: Set<NLTag> = [.pronoun, .determiner, .conjunction, .preposition, .particle, .interjection, .classifier]
        let names: Set<NLTag> = [.personalName, .placeName, .organizationName]
        return ordinaryCapitals.union(candidates.filter { word in
            let at = String.Index(utf16Offset: word.first, in: text)
            let tag = tagger.tag(at: at, unit: .word, scheme: .nameTypeOrLexicalClass).0
            if let tag, names.contains(tag) { return false }
            if let tag, closed.contains(tag) { return true }
            if tag == .noun, word.word != word.word.uppercased(), named(word.word) { return false }
            let lemma = tagger.tag(at: at, unit: .word, scheme: .lemma).0?.rawValue
            return lemma.map { $0.first?.isLetter == true && $0 == $0.lowercased() } ?? false
        }.map(\.word))
    }

    /// Words in already anonymized text that may still be a name, each spelling apart ("björn" may be a bear, "BJÖRN" not), likely
    /// names first: a word of an included person's form in any case, a capitalized word in mid-sentence, or one that opens a sentence,
    /// is no common opener and is never lowercase in the text. Never an automatic label; and no word of an owner's label or of a person
    /// the owner keeps, as written there, unless it is a replaced name's. A company or place that is off always shows: it was never replaced.
    /// Check These Words: the leftovers without what the tagger calls ordinary words. Only the owner's list: the second look and the
    /// lookalikes take every leftover, so a name the tagger misses still reaches the local model (#190).
    public static func wordsToCheck(in text: String, people: [Person]) -> [Leftover] {
        leftovers(in: text, people: people, skippingOrdinary: true)
    }

    public static func leftovers(in text: String, people: [Person]) -> [Leftover] { leftovers(in: text, people: people, skippingOrdinary: false) }

    private static func leftovers(in text: String, people: [Person], skippingOrdinary: Bool) -> [Leftover] {
        func words(_ phrase: String) -> [String] { phrase.split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let staying = people.filter { $0.kind != .person && !$0.included }
        let known = Set(people.filter { $0.included || $0.kind == .person }
            .flatMap { $0.included ? words($0.label) : $0.forms.flatMap(words) } + appWords)
        func lowercase(_ forms: [String]) -> Set<String> {
            Set(forms.flatMap { form in
                // Not "von" in "Eva von Essen" or the letter in "Eva I. Norrby", unless the form has nothing else.
                let parts = words(form).filter { $0.count > 1 && ($0.first?.isUppercase == true || form == form.lowercased()) }
                return (parts.isEmpty ? words(form) : parts).map { $0.lowercased() }
            })
        }
        let names = lowercase(people.filter(\.included).flatMap(\.forms)), stays = lowercase(staying.flatMap(\.forms))
        // The genitive, the base of a form that is one, and a number after it. "Han" is the pronoun, not the base of Hans.
        func has(_ lower: String, in names: Set<String>) -> Bool {
            let base = lower.replacing(/(\D)\d+$/) { $0.1 }
            return [lower, base].contains { isNameOrGenitive($0, of: names) || $0 != "han" && names.contains($0 + "s") }
        }
        // Group 1 is there when the word opens a sentence. A summary bullet, a heading, a bold heading or a quote opens one too.
        let regex = try! NSRegularExpression(pattern: #"(?m)((?:^|[.!?:])[\p{Zs}\t\-–—*#"'«»“”„(]*)?([\p{L}\p{N}][\p{L}\p{N}\p{M}]*)"#)
        var found: [String: Leftover] = [:]
        var midSentence: Set<String> = []
        let whole = NSRange(text.startIndex..., in: text)
        // Where the app wrote "Person A": one of its words can be a name elsewhere.
        let labels = Self.names(people.filter { $0.included && isAutomatic($0.label) }.map(\.label))?.matches(in: text, range: whole)
            .reduce(into: IndexSet()) { $0.insert(integersIn: Range($1.range(at: 1))!) } ?? []
        for match in regex.matches(in: text, range: whole) {
            guard !labels.contains(match.range(at: 2).location), let range = Range(match.range(at: 2), in: text) else { continue }
            let word = String(text[range])
            found[word, default: Leftover(word: word, count: 0, first: match.range(at: 2).location)].count += 1
            if match.range(at: 1).location == NSNotFound { midSentence.insert(word) }
        }
        // Likely names first (S54: the missed names were there, among many ordinary words): a company or place the owner keeps,
        // then a capitalized word mid-sentence or in another spelling of a name, then the rest; each by first place.
        // A guess: a capitalized word that is no form of anyone's. The tagger then drops the ordinary words among them.
        let ranked = found.values.compactMap { leftover -> (rank: Int, leftover: Leftover, guess: Bool)? in
            let word = leftover.word, lower = word.lowercased(), capital = word.first?.isUppercase == true
            if has(lower, in: stays) { return (0, leftover, false) }
            if has(lower, in: names) { return (capital ? 1 : 2, leftover, false) }
            if isNameOrGenitive(word, of: known) || !capital { return nil }
            if midSentence.contains(word) { return (1, leftover, true) }
            return found[lower] == nil && !openers.contains(lower) ? (2, leftover, true) : nil
        }
        let ordinary = skippingOrdinary
            ? notNames(ranked.filter(\.guess).map(\.leftover), in: text) { midSentence.contains($0) && found[$0.lowercased()] == nil } : []
        return ranked.filter { !$0.guess || !ordinary.contains($0.leftover.word) }
            .sorted { ($0.rank, $0.leftover.first) < ($1.rank, $1.leftover.first) }.map(\.leftover)
    }

    /// The shareable transcript: title, summary and every turn through `apply`, no recording, language kept.
    public static func anonymize(_ saved: Transcript.Saved, people: [Person]) -> Transcript.Saved {
        Transcript.Saved(title: apply(people, to: saved.title), language: saved.language, recording: nil,
                         summary: apply(people, to: saved.summary),
                         turns: saved.turns.map {
                             Turn(speaker: apply(people, to: $0.speaker), start: $0.start, text: apply(people, to: $0.text), starred: $0.starred)
                         }, anonymized: true)
    }

    /// Plain transcript lines in chunks of at most `words` words, split at line ends; a longer line is split at spaces.
    public static func chunks(_ text: String, words: Int) -> [String] {
        let size = max(words, 1)
        var chunks: [String] = []
        var lines: [String] = []
        var count = 0
        for line in text.components(separatedBy: "\n") {
            let all = line.split(whereSeparator: \.isWhitespace)
            for start in stride(from: 0, to: all.count, by: size) {
                let piece = all[start..<min(start + size, all.count)]
                if count + piece.count > size, !lines.isEmpty {
                    chunks.append(lines.joined(separator: "\n"))
                    (lines, count) = ([], 0)
                }
                lines.append(all.count > size ? piece.joined(separator: " ") : line)
                count += piece.count
            }
        }
        if !lines.isEmpty { chunks.append(lines.joined(separator: "\n")) }
        return chunks
    }

    /// A word that is one of `names`, or the genitive of one.
    static func isNameOrGenitive(_ word: String, of names: Set<String>) -> Bool {
        names.contains(word) || word.hasSuffix("s") && names.contains(String(word.dropLast()))
    }

    /// No repeats, and no form that is another form plus "s": the genitive rule covers it.
    static func tidy(_ forms: [String]) -> [String] {
        let forms = forms.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return forms.filter { !($0.hasSuffix("s") && forms.contains(String($0.dropLast()))) }
    }

    /// A full name the model found also covers its capitalized words said alone ("Elins", "Håkansson"),
    /// unless another person has the word too.
    static func withParts(_ people: [Person], in text: String) -> [Person] {
        // People's words only: "Lindqvist Bygg" must not keep "Lindqvist" from Johan.
        let words = people.map { Set($0.kind == .person ? $0.forms.flatMap { $0.split(separator: " ").map(String.init) } : []) }
        return people.indices.map { index in
            var person = people[index]
            guard person.kind == .person else { return person }
            func mine(_ word: String) -> Bool { !words.indices.contains { $0 != index && words[$0].contains(word) } }
            for form in person.forms where form.contains(" ") {
                let whole = count(form, in: text)
                person.forms += form.split(separator: " ").map(String.init).filter { word in
                    word.first?.isUppercase == true && count(word, in: text) > whole && mine(word)
                }
            }
            // The model sometimes lists only the genitive ("Marias"). "Han" is the pronoun, not the base of Hans.
            for form in person.forms where !form.contains(" ") && form.hasSuffix("s") {
                let stem = String(form.dropLast())
                if stem != "Han", !person.forms.contains(stem), count(stem, in: text) > count(form, in: text), mine(stem) {
                    person.forms.append(stem)
                }
            }
            person.forms = tidy(person.forms)
            return person
        }
    }

    /// A form found as a person and as a company or place is the person's, so it is replaced by default. Between a company
    /// and a place it is the company's. Not when that would turn off what the owner turned on.
    static func personWins(_ people: [Person]) -> [Person] {
        people.compactMap { person in
            var person = person
            for kind in Kind.allCases.prefix(while: { $0 != person.kind }) {
                let taken = Set(people.filter { $0.kind == kind && ($0.included || !person.included) }.flatMap(\.forms))
                person.forms.removeAll { isNameOrGenitive($0, of: taken) }
            }
            return person.forms.isEmpty && person.kind != .person ? nil : person
        }
    }

    /// The label of two who become one: the first's, unless only the second's is the owner's own.
    static func label(_ first: String, or second: String) -> String {
        first.isEmpty || isAutomatic(first) && !second.isEmpty && !isAutomatic(second) ? second : first
    }

    /// A label as `label(_:_:)` gives it.
    static func isAutomatic(_ label: String) -> Bool {
        let kinds = Kind.allCases.map(\.rawValue.capitalized).joined(separator: "|")
        return label.range(of: #"\A(?:\#(kinds)) [A-Z]+\z"#, options: .regularExpression) != nil
    }

    /// "Person A" to "Person Z", then "Person AA", "Person AB", ...
    static func label(_ number: Int, _ kind: Kind = .person) -> String {
        func letters(_ n: Int) -> String { (n < 26 ? "" : letters(n / 26 - 1)) + String(UnicodeScalar(UInt8(65 + n % 26))) }
        return kind.rawValue.capitalized + " " + letters(number)
    }

    /// In this order: an e-mail address can hold digits, and an identity number with a separator
    /// would also fit the phone pattern. Ten digits that start with 0 read as a phone number.
    /// Group 1, where a pattern has it, is a date or a time: it stays, and no number starts inside it.
    static let numberPatterns: [(token: String, pattern: String)] = {
        let dash = #"\u2010-\u2015\u2212-"#, gap = #"[ \u00A0\#(dash)]?"#, dots = #"[ \u00A0./\#(dash)]?"#
        let date = #"(?:19|20)\d\d([-./])\d\d(?:\2\d\d|(?!\2\d))|\d\d([-./])\d\d\3(?:19|20)\d\d|\d\d[./]\d\d (?:19|20)\d\d"#
        let time = #"\d\d([.:/])\d\d\4\d\d|\d\d:\d\d"#
        // Dots only after an area code, not in a longer row of digits and dots ("1.050.000.000").
        let area = [("08", "6,8"), (#"0\d\d\d?"#, "5,8")].map { #"(?:\(\#($0)\)|(?<!\d\.)\#($0)[./])(?:\#(dots)\d){\#($1)}"# }.joined(separator: "|")
        return [
            ("[e-post]", #"[\w.+-]+@[\w-]+(?:\.[\w-]+)+"#),
            // After a space only with a month and a day, or it can be an amount and a year.
            ("[personnummer]", #"(?<!\d)(?:(?:\d\d)?\d{6}[+\#(dash)]\d{4}|(?:\d\d)?\d\d(?:0[1-9]|1[0-2])(?!00)\d\d[ \u00A0]\d{4}|\d{12}|[1-9]\d{9})(?!\d)"#),
            ("[telefon]", #"(?<!\d)(\#(date)|\#(time))(?!\d|[.:]\d)|(?<!\d)(?:(?:\+|00)46(?:\#(gap)\(0\))?(?:\#(dots)\d){7,9}|0(?:\#(gap)\d){7,9}|\#(area))(?!\d)"#),
        ]
    }()

    static func replacingNumbers(in text: String) -> (text: String, counts: [String: Int]) {
        var text = text
        var counts: [String: Int] = [:]
        for (token, pattern) in numberPatterns {
            let regex = try! NSRegularExpression(pattern: pattern)
            let found = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
                .filter { $0.numberOfRanges == 1 || $0.range(at: 1).location == NSNotFound }
            guard !found.isEmpty else { continue }
            counts[token] = found.count
            for match in found.reversed() { text = (text as NSString).replacingCharacters(in: match.range, with: token) }
        }
        return (text, counts)
    }

    /// The forms as whole words (letters and digits bound a word), longest first, then an optional genitive s.
    /// Nil without a usable form: an empty or blank one would match between any two non-letters.
    /// With `compounds`, groups 3 and 4 are one of them at the start of a longer word and the rest, 3 lowercase letters or more.
    static func names(_ forms: [String], compounds: [String] = []) -> NSRegularExpression? {
        func alternatives(_ forms: [String]) -> String {
            forms.flatMap(variants).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.sorted { $0.count > $1.count }
                .map { NSRegularExpression.escapedPattern(for: $0.precomposedStringWithCanonicalMapping) }.joined(separator: "|")
        }
        let whole = alternatives(forms), inside = alternatives(compounds)
        guard !whole.isEmpty else { return nil }
        let compound = inside.isEmpty ? "" : #"|("# + inside + #")(\p{Ll}\p{L}{2,})"#
        // Escaped forms make a valid pattern.
        return try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])(?:("# + whole + #")(s?)"# + compound + #")(?![\p{L}\p{N}])"#)
    }

    /// A form, and its words capitalized: the model lists a speaker named "karin" as written, and "Karin" is in the text.
    /// Not every case: a first name in lowercase is often a word ("björn", "per").
    static func variants(_ form: String) -> [String] {
        let capitalized = form.split(separator: " ", omittingEmptySubsequences: false).map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
        return capitalized == form ? [form] : [form, capitalized]
    }

    /// Detection's model options: the same transcript gives the same copy (S54: 4 of 23 differed at temperature 0.2).
    public static let modelOptions: [String: Int] = ["temperature": 0, "seed": 55]

    /// The second look: the words that may still be names after `people` are replaced, each with the line it stands in, or nil
    /// when there are none. The answer has the detection's shape: read it with `groups(answer:)`.
    public static func checkPrompt(in text: String, people: [Person]) -> String? {
        let anonymized = apply(people, to: text) as NSString
        let known = Set(people.flatMap(\.forms).flatMap(variants))
        let words = leftovers(in: anonymized as String, people: people).filter { $0.word.first?.isUppercase == true && !known.contains($0.word) }
        guard !words.isEmpty else { return nil }
        let lines = words.map { leftover in
            // A turn can be minutes long: the words around it are enough.
            let line = anonymized.lineRange(for: NSRange(location: leftover.first, length: 0))
            let start = max(line.location, leftover.first - 120), end = min(NSMaxRange(line), leftover.first + leftover.word.utf16.count + 120)
            return leftover.word + ": " + anonymized.substring(with: NSRange(location: start, length: end - start)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return """
        These words were left in a transcript after the names found in it were replaced with labels such as "Person A". \
        Some may be names of people, companies or places that were missed. Each word is followed by the words around it. \
        List only the words that are names, exactly as written, grouped by kind, \
        for example {"people": [["Hultgren"]], "companies": [["Ekverken"]], "places": []}. \
        Leave out ordinary words, roles, products and the labels. Answer with only a JSON object of arrays of arrays of strings. \
        Give a kind [] if none is a name.

        Words:
        """ + "\n" + lines.joined(separator: "\n")
    }

    /// A capitalized word left after replacement that is a letter or two off one found name's word joins that name as a form
    /// (Whisper writes "Eloff" for Elof, "Ekvärken" for Ekverken). Close to two names it joins neither: nobody can tell whose it is.
    public static func withLookalikes(_ people: [Person], in text: String) -> [Person] {
        var people = people
        let forms = Set(people.flatMap(\.forms))
        for leftover in leftovers(in: apply(people, to: text), people: people)
        where leftover.word.first?.isUppercase == true && !forms.contains(leftover.word) {
            let owners = people.indices.filter { index in
                people[index].included && people[index].forms.contains { $0.split(separator: " ").contains { isClose(String($0), leftover.word) } }
            }
            if owners.count == 1 { people[owners[0]].forms.append(leftover.word) }
        }
        return people
    }

    /// Same first letter, 4 letters or more, and 1 edit apart up to 5 letters, 2 from 6.
    static func isClose(_ a: String, _ b: String) -> Bool {
        let a = Array(a.lowercased()), b = Array(b.lowercased())
        let limit = max(a.count, b.count) <= 5 ? 1 : 2
        guard min(a.count, b.count) >= 4, a != b, a.first == b.first, abs(a.count - b.count) <= limit else { return false }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...b.count {
                (diagonal, row[j]) = (row[j], min(row[j] + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1)))
            }
        }
        return row[b.count] <= limit
    }
}

extension Anonymizer {
    /// Where the search for names is: the text's parts one by one, then the second look at the words left (S54).
    public struct Progress: Equatable, Sendable {
        public let done: Int
        public let parts: Int

        public init(done: Int, parts: Int) { (self.done, self.parts) = (done, parts) }

        /// The second look counts as one more part.
        public var fraction: Double { Double(done) / Double(parts + 1) }

        public var status: String {
            if done >= parts { return "Checking the words left for names…" }
            return parts > 1 ? "Finding names: part \(done + 1) of \(parts)…" : "Finding names with the local model…"
        }
    }
}
