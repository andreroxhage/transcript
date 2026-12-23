import Foundation

/// Codex's `config.toml`, which ChatGPT for Mac reads: Transcript's own `[mcp_servers.transcript]` table, added, pointed at this app and
/// taken out line by line, so every other line stays as the owner wrote it. A file where Transcript's entry has another form (an inline
/// table, dotted keys, its own subtables, a multi-line `args`) is never written: the owner edits it.
public enum TOMLConfig {
    static let header = "[mcp_servers.\(ClaudeConnection.name)]"

    public static func state(config: URL, binary: String) throws -> ClaudeConnection.State {
        let lines = try load(config)
        guard let table = try table(in: lines) else { return .notConnected }
        return ClaudeConnection.state(command: command(in: lines[table]), binary: binary)
    }

    private static func command(in table: ArraySlice<String>) -> String {
        table.compactMap { value(of: "command", in: $0) }.first ?? ""
    }

    /// Adds the table, or points its `command` and `args` at this binary. Nothing is written when it is already this one, and another
    /// tool's table under the name is never changed.
    public static func connect(config: URL, binary: String) throws {
        let lines = try load(config.resolvingSymlinksInPath())
        let command = "command = \(quoted(binary))", args = #"args = ["--mcp"]"#
        var changed = lines
        if let table = try table(in: lines) {
            if case .taken = ClaudeConnection.state(command: self.command(in: lines[table]), binary: binary) { throw ClaudeConnection.Failure.taken }
            var body = Array(lines[table].dropFirst())
            // A line that already says this keeps its own spacing and comment.
            let at = { (key: String) in body.firstIndex { plain(self.key(of: $0) ?? "") == key } }
            if let line = at("command") { if value(of: "command", in: body[line]) != binary { body[line] = command } } else { body.insert(command, at: 0) }
            if let line = at("args") { if plain(bare(body[line])).split(separator: "=").last != #"[--mcp]"# { body[line] = args } }
            else { body.insert(args, at: (at("command") ?? -1) + 1) }
            changed.replaceSubrange(table, with: [lines[table.lowerBound]] + body)
        } else {
            // A blank line before it: the file's last line is empty when it ends with a line break.
            if changed == [""] { changed = [] } else if changed.last != "" { changed.append("") }
            changed += [header, command, args, ""]
        }
        if changed != lines { try MCPConfig.save(Data(changed.joined(separator: "\n").utf8), to: config) }
    }

    public static func disconnect(config: URL) throws {
        var lines = try load(config.resolvingSymlinksInPath())
        guard let table = try table(in: lines) else { return }
        guard ClaudeConnection.isTranscript(command: command(in: lines[table])) else { throw ClaudeConnection.Failure.taken }
        let last = table.upperBound == lines.count
        lines.removeSubrange(table)
        if last, lines.last != "" { lines.append("") }
        try MCPConfig.save(Data(lines.joined(separator: "\n").utf8), to: config)
    }

    /// The file's lines; none when it is missing.
    private static func load(_ config: URL) throws -> [String] {
        guard let data = FileManager.default.contents(atPath: config.path) else { return [""] }
        // Multi-line strings can hold lines that look like tables: such a file is not read line by line.
        // So do Windows line ends and a byte-order mark, which hide a table from this reading.
        guard let text = String(data: data, encoding: .utf8), !text.contains("\"\"\""), !text.contains("'''"), !data.contains(13),
              !data.starts(with: [0xEF, 0xBB, 0xBF]) else {
            throw ClaudeConnection.Failure.unreadable
        }
        return text.components(separatedBy: "\n")
    }

    /// Transcript's table: its header up to the next header. Throws when Transcript's entry is in any form this file does not write.
    private static func table(in lines: [String]) throws -> Range<Int>? {
        let name = ClaudeConnection.name, ours = plain(header), dotted = "mcp_servers.\(name)"
        var start: Int?, end: Int?, section = "", open = 0
        for (at, line) in lines.enumerated() {
            let text = bare(line)
            // Inside an array that runs over lines, a line starting with `[` is an element, not a table.
            if open > 0 { open += depth(text); continue }
            if text.hasPrefix("[") {
                section = plain(text)
                if start != nil, end == nil { end = at }
                if section == ours {
                    guard start == nil else { throw ClaudeConnection.Failure.unreadable }
                    start = at
                } else if section.hasPrefix("[\(dotted).") || section.hasPrefix("[[\(dotted)") {
                    throw ClaudeConnection.Failure.unreadable
                }
                continue
            }
            let key = plain(key(of: line) ?? "")
            open = max(0, depth(text))
            if key == dotted || key.hasPrefix(dotted + ".") || (key == "mcp_servers" && text.contains("{"))
                || (section == "[mcp_servers]" && (key == name || key.hasPrefix(name + ".")))
                || (section == ours && key == "args" && open > 0)
                || (section == ours && key == "command" && value(of: "command", in: line) == nil) {
                throw ClaudeConnection.Failure.unreadable
            }
        }
        guard let start else { return nil }
        // Comments right above the next table belong to it.
        var stop = end ?? lines.count
        if end != nil {
            var tail = stop
            while tail - 1 > start, bare(lines[tail - 1]).isEmpty { tail -= 1 }
            if let first = (tail..<stop).first(where: { lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("#") }) { stop = first }
        }
        return start..<stop
    }

    /// Brackets opened minus closed, outside strings.
    private static func depth(_ text: String) -> Int {
        var quote: Character?, depth = 0
        for character in text {
            if let open = quote { if character == open { quote = nil } } else if character == "\"" || character == "'" { quote = character }
            else if character == "[" { depth += 1 } else if character == "]" { depth -= 1 }
        }
        return depth
    }

    /// Without spaces and quotes: `[ mcp_servers."transcript" ]` is `[mcp_servers.transcript]`.
    private static func plain(_ text: String) -> String { text.filter { !" \t\"'".contains($0) } }

    /// The line without its comment, trimmed. A `#` inside a string is kept only for the lines Transcript reads: keys and headers.
    private static func bare(_ line: String) -> String {
        var inString: Character?, out = ""
        for character in line {
            if let quote = inString { if character == quote { inString = nil } } else if character == "\"" || character == "'" { inString = character } else if character == "#" { break }
            out.append(character)
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    private static func key(of line: String) -> String? {
        let text = bare(line)
        guard !text.hasPrefix("["), let equals = text.firstIndex(of: "=") else { return nil }
        return text[..<equals].trimmingCharacters(in: .whitespaces)
    }

    /// A key's string value: basic (`"…"`, with escapes) or literal (`'…'`).
    private static func value(of key: String, in line: String) -> String? {
        guard self.key(of: line) == key, let equals = line.firstIndex(of: "=") else { return nil }
        let rest = line[line.index(after: equals)...].drop { $0 == " " || $0 == "\t" }
        guard let quote = rest.first, quote == "\"" || quote == "'" else { return nil }
        var out = "", escaped = false
        for character in rest.dropFirst() {
            if escaped { out.append(["n": "\n", "t": "\t"][character] ?? character); escaped = false } else if quote == "\"", character == "\\" { escaped = true } else if character == quote { return out } else { out.append(character) }
        }
        return nil
    }

    private static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: "\\t") + "\""
    }
}
