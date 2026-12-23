import Foundation

/// Connects Transcript's agent server to Claude Desktop (its config file) and Claude Code (its own `claude mcp` command), so the owner
/// never edits a file or types a command.
public enum ClaudeConnection {
    public enum State: Equatable, Sendable {
        case notConnected, connected
        /// Connected to another copy of the app, at this path.
        case moved(from: String)
        /// Another tool's server has Transcript's name (its command, or empty when it has none): never changed or taken out.
        case taken(command: String)
    }

    public enum Failure: Error, Equatable {
        /// The file is not a JSON object with an object of servers: never overwritten.
        case unreadable
        /// Another tool's server has Transcript's name: never overwritten or taken out.
        case taken
    }

    static let name = "transcript"

    /// Whether an entry's command is a copy of this app: the installed one, a test copy, or one that was moved. Any other command
    /// (`npx`, a script, a tool installed as `transcript`) is another tool's.
    public static func isTranscript(command: String) -> Bool {
        command.hasPrefix("/") && command.hasSuffix(".app/Contents/MacOS/Transcript")
    }

    /// An entry with this command, seen from this binary.
    static func state(command: String, binary: String) -> State {
        command == binary ? .connected : isTranscript(command: command) ? .moved(from: command) : .taken(command: command)
    }

    /// What the owner reads when another tool's server has Transcript's name in this app.
    public static func conflict(app: String) -> String {
        "\(app) already has a server named \u{201C}transcript\u{201D} from another tool, so Transcript left it alone. "
            + "To connect, rename or remove that server in \(app)'s MCP settings, then try again."
    }

    /// Claude Desktop's config file, in this home folder (`AgentHome`).
    public static func desktopConfig(home: URL) -> URL { home.appending(path: "Library/Application Support/Claude/claude_desktop_config.json") }

    /// The config as it was before Transcript first changed it: made once, never replaced.
    public static func backup(of config: URL) -> URL { MCPConfig.backup(of: config) }

    public static func desktopState(config: URL, binary: String) throws -> State {
        try MCPConfig.state(config: config, binary: binary)
    }

    /// Adds Transcript to the config, or points it at this binary. Every other key stays.
    public static func connectDesktop(config: URL, binary: String) throws {
        try MCPConfig.connect(config: config, binary: binary)
    }

    public static func disconnectDesktop(config: URL) throws {
        try MCPConfig.disconnect(config: config)
    }

    /// Points an entry at this binary when the app it named is gone (moved or renamed).
    public static func repairDesktop(config: URL, binary: String, exists: (String) -> Bool = FileManager.default.fileExists) throws -> State {
        let found = try desktopState(config: config, binary: binary)
        guard repairs(found, exists: exists) else { return found }
        try connectDesktop(config: config, binary: binary)
        return .connected
    }

    /// Whether an entry is a copy of this app that is gone. One for a copy that is still there (a test copy) stays, and so does
    /// another tool's (`taken`), even when its command is gone.
    public static func repairs(_ state: State, exists: (String) -> Bool = FileManager.default.fileExists) -> Bool {
        guard case .moved(let old) = state else { return false }
        return isTranscript(command: old) && !exists(old)
    }

    /// Claude Code's state from its user config (`~/.claude.json`), which only `claude` itself writes.
    public static func codeState(config: Data?, binary: String) -> State {
        guard let config, let object = try? JSONSerialization.jsonObject(with: config) as? [String: Any],
              let servers = object["mcpServers"] as? [String: Any] else { return .notConnected }
        return MCPConfig.state(of: servers, binary: binary)
    }

    public static func codeConfig(home: URL) -> URL { home.appending(path: ".claude.json") }

    /// `claude`'s arguments to add Transcript for every project of this user.
    public static func codeAdd(binary: String) -> [String] { ["mcp", "add", "-s", "user", name, "--", binary, "--mcp"] }
    public static let codeRemove = ["mcp", "remove", "-s", "user", name]
}

/// One app's MCP config file: Transcript's own entry in its object of servers, merged in and taken out. Every other key and server stays;
/// a file that is not plain JSON (comments too) is never written.
public enum MCPConfig {
    static let name = ClaudeConnection.name

    /// The config as it was before Transcript first changed it: made once, never replaced.
    public static func backup(of config: URL) -> URL {
        config.deletingLastPathComponent().appending(path: config.lastPathComponent + ".backup")
    }

    /// Transcript's entry: this binary with `--mcp`. `typed`: for apps whose entries name their transport.
    static func entry(binary: String, typed: Bool = false) -> [String: Any] {
        var entry: [String: Any] = ["command": binary, "args": ["--mcp"]]
        if typed { entry["type"] = "stdio" }
        return entry
    }

    public static func state(config: URL, binary: String) throws -> ClaudeConnection.State {
        state(of: try servers(in: try load(config)), binary: binary)
    }

    /// Adds Transcript's entry, or points it at this binary. Keys the owner added to it (`env`, `autoApprove`) stay.
    /// Nothing is written when it is already this one, and another tool's entry under the name is never replaced.
    public static func connect(config: URL, binary: String, typed: Bool = false) throws {
        let servers = try servers(in: try load(config.resolvingSymlinksInPath()))
        if case .taken = state(of: servers, binary: binary) { throw ClaudeConnection.Failure.taken }
        let current = servers[name] as? [String: Any] ?? [:]
        let entry = current.merging(entry(binary: binary, typed: typed)) { $1 }
        if (current as NSDictionary).isEqual(to: entry) { return }
        try change(config) { $0[name] = entry }
    }

    /// Takes out Transcript's entry; another tool's under the name stays.
    public static func disconnect(config: URL) throws {
        let servers = try servers(in: try load(config.resolvingSymlinksInPath()))
        guard servers[name] != nil else { return }
        guard ClaudeConnection.isTranscript(command: command(of: servers)) else { throw ClaudeConnection.Failure.taken }
        try change(config) { $0[name] = nil }
    }

    static func state(of servers: [String: Any], binary: String) -> ClaudeConnection.State {
        servers[name] == nil ? .notConnected : ClaudeConnection.state(command: command(of: servers), binary: binary)
    }

    /// Transcript's entry's command; empty when it has none (a URL server) or is not an object.
    private static func command(of servers: [String: Any]) -> String {
        (servers[name] as? [String: Any])?["command"] as? String ?? ""
    }

    /// The file's object, or an empty one when it is missing or blank.
    private static func load(_ config: URL) throws -> [String: Any] {
        guard let data = FileManager.default.contents(atPath: config.path),
              !String(decoding: data, as: UTF8.self).allSatisfy(\.isWhitespace) else { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ClaudeConnection.Failure.unreadable }
        return object
    }

    private static func servers(in object: [String: Any]) throws -> [String: Any] {
        guard let value = object["mcpServers"] else { return [:] }
        guard let servers = value as? [String: Any] else { throw ClaudeConnection.Failure.unreadable }
        return servers
    }

    private static func change(_ link: URL, _ edit: (inout [String: Any]) -> Void) throws {
        // A config kept elsewhere (dotfiles) stays a link: the file it points at is written.
        let config = link.resolvingSymlinksInPath()
        var object = try load(config)
        var servers = try servers(in: object)
        edit(&servers)
        object["mcpServers"] = servers
        try save(try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), to: link)
    }

    /// Writes a config whole, through its link, after a backup of the file as it was before Transcript first changed it.
    static func save(_ data: Data, to link: URL) throws {
        let config = link.resolvingSymlinksInPath()
        let manager = FileManager.default
        try manager.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        let backup = backup(of: link)
        if manager.fileExists(atPath: config.path), !manager.fileExists(atPath: backup.path) {
            try manager.copyItem(at: config, to: backup)
        }
        try data.write(to: config, options: .atomic)
    }
}
