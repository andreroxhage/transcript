import Foundation

/// One word from whisper, in seconds. `text` keeps whisper's leading space.
public struct Word: Sendable, Equatable {
    public var start: Double
    public var end: Double
    public var text: String
    public init(start: Double, end: Double, text: String) { (self.start, self.end, self.text) = (start, end, text) }
}

/// Who spoke when, from the diarizer.
public struct SpeakerSpan: Sendable, Equatable {
    public var speaker: String
    public var start: Double
    public var end: Double
    public init(speaker: String, start: Double, end: Double) { (self.speaker, self.start, self.end) = (speaker, start, end) }
}

/// A run of words by one speaker. `speaker` is "Speaker 1", "Speaker 2", ... in order of first appearance.
/// No `id`: turns read back from Markdown have whole-second times, so two can share a start.
public struct Turn: Sendable, Equatable {
    public var speaker: String
    public var start: Double
    public var text: String
    public var starred: Bool
    public init(speaker: String, start: Double, text: String, starred: Bool = false) {
        (self.speaker, self.start, self.text, self.starred) = (speaker, start, text, starred)
    }
}

public enum Transcript {
    /// Reads `whisper-cli -oj -ml 1` output: one entry per word, offsets in milliseconds.
    public static func words(whisperJSON data: Data) throws -> [Word] {
        struct File: Decodable { let transcription: [Entry] }
        struct Entry: Decodable { let offsets: Offsets; let text: String }
        struct Offsets: Decodable { let from: Int; let to: Int }
        return try JSONDecoder().decode(File.self, from: data).transcription
            .filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { Word(start: Double($0.offsets.from) / 1000, end: Double($0.offsets.to) / 1000, text: $0.text) }
    }

    /// Gives each word the speaker who overlaps it most (or the next one), then joins runs into turns.
    public static func turns(words: [Word], spans: [SpeakerSpan]) -> [Turn] {
        var labels: [String: String] = [:]
        var turns: [Turn] = []
        for word in words {
            let raw = speaker(for: word, in: spans) ?? "?"
            let label = labels[raw] ?? {
                let next = "Speaker \(labels.count + 1)"
                labels[raw] = next
                return next
            }()
            if turns.last?.speaker == label {
                turns[turns.count - 1].text += word.text
            } else {
                turns.append(Turn(speaker: label, start: word.start, text: word.text))
            }
        }
        return turns.map { Turn(speaker: $0.speaker, start: $0.start, text: $0.text.trimmingCharacters(in: .whitespaces)) }
    }

    static func speaker(for word: Word, in spans: [SpeakerSpan]) -> String? {
        func overlap(_ s: SpeakerSpan) -> Double { min(word.end, s.end) - max(word.start, s.start) }
        if let best = spans.max(by: { overlap($0) < overlap($1) }), overlap(best) > 0 { return best.speaker }
        // The word sits in a pause. Whisper times a word early, into the pause before it,
        // so it belongs to whoever speaks next (or the last speaker at the end).
        let next = spans.filter { $0.start >= word.start }.min { $0.start < $1.start }
        return (next ?? spans.max { $0.end < $1.end })?.speaker
    }

    /// Applies the speaker names and joins turns that now have the same name (two clusters, one person).
    public static func named(_ turns: [Turn], names: [String: String]) -> [Turn] {
        var out: [Turn] = []
        for turn in turns {
            let name = names[turn.speaker].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? turn.speaker
            if out.last?.speaker == name {
                out[out.count - 1].text += " " + turn.text
                out[out.count - 1].starred = out[out.count - 1].starred || turn.starred
            } else {
                out.append(Turn(speaker: name, start: turn.start, text: turn.text, starred: turn.starred))
            }
        }
        return out
    }

    /// Each speaker's share of the talking time, 0 to 1. A turn lasts until the next one starts.
    /// The last one has no next turn, so its length comes from its text (about 12 characters a second),
    /// not from the silence after it. With the recording's `length` it lasts until the end, as the machine counts it.
    public static func talkShare(_ turns: [Turn], length: Double? = nil) -> [String: Double] {
        var seconds: [String: Double] = [:]
        for (index, turn) in turns.enumerated() {
            let next = index + 1 < turns.count ? turns[index + 1].start : length ?? turn.start + Double(turn.text.count) / 12 + 1
            seconds[turn.speaker, default: 0] += max(0, next - turn.start)
        }
        let total = seconds.values.reduce(0, +)
        return total > 0 ? seconds.mapValues { $0 / total } : [:]
    }

    /// The turns with one turn's text corrected. Nil when there is nothing to change: the turn is gone,
    /// it no longer says `old` (turns go by position, and another transcript may be open by now), or the text is the same.
    /// Time and speaker stay. Newlines at either end are dropped: they do not survive the Markdown round trip.
    public static func edit(_ turns: [Turn], at index: Int, from old: String, to new: String) -> [Turn]? {
        let text = new.trimmingCharacters(in: .newlines)
        guard turns.indices.contains(index), turns[index].text == old, old != text else { return nil }
        var turns = turns
        turns[index].text = text
        return turns
    }

    /// The transcript as plain lines for the summary prompt.
    public static func plain(_ turns: [Turn]) -> String {
        turns.map { "\($0.speaker): \($0.text)" }.joined(separator: "\n")
    }

    /// With `people`, the original also keeps its anonymization mapping, so Anonymize Again gives the same labels.
    public static func markdown(title: String, language: String, recording: String? = nil, notesCopy: String? = nil, context: String = "",
                                turns: [Turn], summary: String, people: [Person] = [], anonymized: Bool = false) -> String {
        var md = "# \(title)\n\n"
        md += "- Language: \(language)\n- Speakers: \(speakers(in: turns).joined(separator: ", "))\n"
        // Only a run with context writes the line, so a transcript without one stays as it was (#167).
        let context = context.trimmingCharacters(in: .whitespacesAndNewlines)
        if !context.isEmpty { md += "- Context: \(escaped(context, []))\n" }
        if let recording { md += "- Recording: \(recording)\n" }
        if let notesCopy { md += "- Notes copy: \(notesCopy)\n" }
        if anonymized { md += "- Anonymized: yes\n" }
        md += body(turns: turns, summary: summary)
        if !people.isEmpty {
            md += "\n## Anonymization\n\n"
            // People have no heading, as before there were kinds.
            md += Kind.allCases.compactMap { kind in
                let lines = people.filter { $0.kind == kind }.map { person in
                    "- \(escaped(person.label, [(notReplaced, " &#40;not replaced)")]))\(person.included ? "" : notReplaced): "
                        + person.forms.map { escaped($0, [(", ", ",&#32;"), (": ", ":&#32;")]) }.joined(separator: ", ") + "\n"
                }
                return lines.isEmpty ? nil : (kind == .person ? "" : "### \(kind.stored)\n\n") + lines.joined()
            }.joined(separator: "\n")
        }
        return md
    }

    public static func markdown(_ saved: Saved) -> String {
        markdown(title: saved.title, language: saved.language, recording: saved.recording, notesCopy: saved.notesCopy,
                 context: saved.context, turns: saved.turns, summary: saved.summary, people: saved.people, anonymized: saved.anonymized)
    }

    /// Summary, Highlights and Transcript, the same in the library file and the note.
    static func body(turns: [Turn], summary: String) -> String {
        // A local model may answer with its own `## ` headings: escaped as turn text is, so they read back as summary.
        let summary = escapedHeads(summary.trimmingCharacters(in: .whitespacesAndNewlines))
        var md = summary.isEmpty ? "" : "\n## Summary\n\n\(summary)\n"
        let quotes = highlights(turns)
        if !quotes.isEmpty { md += "\n## Highlights\n\n\(quotes)\n" }
        md += "\n## Transcript\n"
        for turn in turns {
            md += "\n**\(turn.speaker)** [\(timestamp(turn.start))]\(turn.starred ? " ★" : "")\n\(escapedHeads(turn.text))\n"
        }
        return md
    }

    /// A line of turn text that would read back as a section or a turn header, with any backslashes before it. The writer adds
    /// one backslash, which Markdown shows as nothing, and the reader takes one off (#43).
    private static func escapedHeads(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { readsAsHead($0) ? "\\" + $0 : String($0) }.joined(separator: "\n")
    }

    private static func withoutHeadEscape(_ line: String) -> String {
        line.hasPrefix("\\") && readsAsHead(line[...]) ? String(line.dropFirst()) : line
    }

    static func readsAsHead(_ line: Substring) -> Bool {
        let rest = line.drop { $0 == "\\" }
        return rest.hasPrefix("## ") || rest.wholeMatch(of: turnHead) != nil
    }

    /// One blockquote per starred turn, then `— Name, M:SS`. A blank line between them, or Markdown joins them into one quote.
    public static func highlights(_ turns: [Turn]) -> String {
        turns.filter(\.starred).map { turn in
            (turn.text.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> \($0)" } + ["> — \(turn.speaker), \(clock(turn.start))"])
                .joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    /// "1:05", or "1:02:05" from one hour.
    public static func clock(_ seconds: Double) -> String {
        let s = Int(max(0, seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Each speaker once, in order of first appearance.
    static func speakers(in turns: [Turn]) -> [String] {
        turns.reduce(into: [String]()) { if !$0.contains($1.speaker) { $0.append($1.speaker) } }
    }

    /// The copy for the notes folder: YAML properties for Obsidian, then the same body.
    /// Never the anonymization mapping: it must not leave the library.
    public static func note(_ saved: Saved, date: Date, duration: TimeInterval?) -> String {
        func quoted(_ text: String) -> String { "\"\(text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\""))\"" }
        let names = speakers(in: saved.turns)
        var md = "---\ntitle: \(quoted(saved.title))\ndate: \(day(date))\n"
        if let duration, duration.isFinite { md += "duration: \(Int((duration / 60).rounded()))\n" }
        md += "language: \(quoted(saved.language))\n"
        let context = oneLine(saved.context)
        if !context.isEmpty { md += "context: \(quoted(context))\n" }
        md += names.isEmpty ? "speakers: []\n" : "speakers:\n" + names.map { "  - \(quoted($0))\n" }.joined()
        if let recording = saved.recording { md += "recording: \(quoted(recording))\n" }
        md += "tags: [transcript]\n---\n\n<!-- Copied from Transcribe. Edit the transcript in Transcribe; changes here are replaced. -->\n"
        return md + body(turns: saved.turns, summary: saved.summary)
    }

    static let notReplaced = " (not replaced)"

    /// What would read back as a separator or another line, as a Markdown character reference, so a name never moves into a label.
    static func escaped(_ text: String, _ special: [(String, String)]) -> String {
        ([("&#", "&#38;#"), ("\n", "&#10;"), ("\r", "&#13;")] + special).reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .literal) }
    }

    static func unescaped(_ text: some StringProtocol) -> String {
        String(text).replacing(/&#(10|13|32|38|40);/) { String(UnicodeScalar(UInt8($0.1)!)) }
    }

    /// `text`'s lines joined with spaces, trimmed: a context or a title where only one line fits.
    public static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// A title typed in the library's row, on one line and trimmed. Nil when it is empty or the same: then nothing is saved.
    public static func renamed(_ typed: String, from old: String) -> String? {
        let title = oneLine(typed)
        return title.isEmpty || title == old ? nil : title
    }

    /// `<day> <title>.md`, with the characters a file name may not hold made hyphens. From 2, `number` tells
    /// notes with the same day and title apart: `<day> <title> 2.md`.
    /// A long title is cut to 200 bytes (#44): a file name holds 255, and the day and number need room.
    public static func noteFileName(date: Date, title: String, number: Int = 1) -> String {
        var safe = String(title.map { #"/:\?*"<>|"#.contains($0) ? "-" : $0 })
        // Counted decomposed: the disk may store "ö" as two characters.
        while safe.decomposedStringWithCanonicalMapping.utf8.count > 200 { safe.removeLast() }
        return "\(day(date)) \(safe)\(number > 1 ? " \(number)" : "").md"
    }

    /// Whether `noteFileName` gives `name`, with any number. Another name, such as one from before the title changed, can hold
    /// what nobody checked.
    public static func isNoteFileName(_ name: String, date: Date, title: String) -> Bool {
        let base = String(noteFileName(date: date, title: title).dropLast(3))
        return name.hasPrefix(base) && name.dropFirst(base.count).wholeMatch(of: /( \d+)?\.md/) != nil
    }

    /// The local calendar day as yyyy-MM-dd. Without the time zone, ISO8601FormatStyle uses UTC and can give the day before or after.
    static func day(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }

    /// What `markdown` wrote, read back, so a saved transcript opens for editing again.
    public struct Saved: Equatable {
        public var title = ""
        public var language = ""
        public var recording: String?
        /// The copy's file name in the notes folder, so a rename moves it. Never a path: see `parse`.
        public var notesCopy: String?
        /// What the owner said about the recording before it was transcribed (#167); "" for none and for files from before.
        public var context = ""
        public var summary = ""
        public var turns: [Turn] = []
        public var people: [Person] = []
        /// Made by Anonymize: the name's " (anonymized)" alone does not say so, as anyone can rename a file.
        public var anonymized = false
    }

    // Once: a literal in parse's loop is compiled again for every line (S39). Regex is not Sendable; it is only read.
    nonisolated(unsafe) private static let turnHead = /\*\*(.+)\*\* \[(\d+):(\d\d):(\d\d)\]( ★)?/

    public static func parse(markdown: String) -> Saved {
        var saved = Saved()
        var section = ""
        var kind = Kind.person
        var summary: [String] = []
        // A file saved by an editor with Windows line ends (#43).
        for line in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if section.isEmpty, saved.title.isEmpty, line.hasPrefix("# ") {
                saved.title = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("## ") {
                section = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                kind = .person
            } else if section.isEmpty, line.hasPrefix("- Language: ") {
                saved.language = String(line.dropFirst(12))
            } else if section.isEmpty, line.hasPrefix("- Context: ") {
                saved.context = unescaped(line.dropFirst(11))
            } else if section.isEmpty, line == "- Anonymized: yes" {
                saved.anonymized = true
            } else if section.isEmpty, line.hasPrefix("- Recording: ") {
                saved.recording = String(line.dropFirst(13))
            } else if section.isEmpty, line.hasPrefix("- Notes copy: "),
                      case let name = String(line.dropFirst(14)), !name.contains("/"), name.count > 3, name.hasSuffix(".md") {
                // Only a file name: the app resolves it in the notes folder, and a hand-edited path must not lead elsewhere.
                saved.notesCopy = name
            } else if section == "Summary" {
                summary.append(withoutHeadEscape(line))
            } else if section == "Transcript" {
                if let head = line.wholeMatch(of: turnHead) {
                    // An hour no recording has (a typo, a script) would overflow and trap: it reads as 0.
                    let hours = Int(head.2).flatMap { $0 < 1_000_000 ? $0 : nil } ?? 0
                    let seconds = hours * 3600 + (Int(head.3) ?? 0) * 60 + (Int(head.4) ?? 0)
                    saved.turns.append(Turn(speaker: String(head.1), start: Double(seconds), text: "", starred: head.5 != nil))
                } else if let last = saved.turns.indices.last {
                    saved.turns[last].text += (saved.turns[last].text.isEmpty ? "" : "\n") + withoutHeadEscape(line)
                }
            } else if section == "Anonymization", line.hasPrefix("### ") {
                // "### People" is no heading the app writes; a heading of the owner's own changes nothing.
                let heading = line.dropFirst(4).trimmingCharacters(in: .whitespaces)
                kind = Kind.allCases.first { $0 != .person && $0.stored == heading } ?? kind
            } else if section == "Anonymization", line.hasPrefix("- "), let colon = line.range(of: ": ", options: .backwards) {
                // A label may hold ": " (the owner names it); in a form it is escaped.
                let label = line.dropFirst(2)[..<colon.lowerBound]
                let forms = line[colon.upperBound...].components(separatedBy: ", ").filter { !$0.isEmpty }.map(unescaped)
                let kept = label.hasSuffix(notReplaced)
                if !forms.isEmpty {
                    saved.people.append(Person(label: unescaped(kept ? label.dropLast(notReplaced.count) : label), forms: forms, included: !kept, kind: kind))
                }
            }
        }
        // The blank line before the next turn and the file's last newline separate turns; they are not text.
        for index in saved.turns.indices { saved.turns[index].text = saved.turns[index].text.trimmingCharacters(in: .newlines) }
        saved.summary = summary.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return saved
    }

    public static func timestamp(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    /// With `terms` or `context`, the summary spells names as the owner does and knows the topic (#167, probe #165); without, as before.
    public static func summaryPrompt(transcript: String, language: String?, terms: [String] = [], context: String = "") -> String {
        let lang = language ?? "the language of the transcript"
        let context = oneLine(context)
        let parts = [terms.isEmpty ? nil : "Names and terms that may appear in the transcript, spelled right: \(terms.joined(separator: ", ")). "
                        + "Write them this way, even where the transcript spells them differently.",
                     context.isEmpty ? nil : "What the meeting is about, in the owner's words: \(context)"]
            .compactMap(\.self).map { $0 + "\n\n" }.joined()
        return """
        Summarize this meeting transcript in \(lang).
        Use Markdown with "-" bullets: 3 to 6 short bullets with the main points. Then, only if the transcript \
        has any, a bold heading with bullets for decisions, and one for action items with the owner when it is said. \
        Write the headings in \(lang) too. Use the speakers' names. Do not invent facts. \
        Start directly with the first bullet, with no introduction.

        \(parts)Transcript:
        \(transcript)
        """
    }
}
