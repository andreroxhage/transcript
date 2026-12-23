import Foundation

/// Connects Transcript's agent server to Claude Desktop (its config file) and Claude Code (its own `claude mcp` command), so the owner
/// never edits a file or types a command.
public enum ClaudeConnection {
    public enum State: Equatable, Sendable {
        case notConnected, connected
        /// Connected to another copy of the app, at this path.
        case moved(from: String)
    }

    public enum Failure: Error, Equatable {
        /// The file is not a JSON object with an object of servers: never overwritten.
        case unreadable
    }

    static let name = "transcript"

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

    /// Whether an entry is this app's, moved: one for a copy that is still there (a test copy) or that names no path of its own
    /// (`npx`, a URL) is someone else's and stays.
    public static func repairs(_ state: State, exists: (String) -> Bool = FileManager.default.fileExists) -> Bool {
        guard case .moved(let old) = state else { return false }
        return old.hasPrefix("/") && !exists(old)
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
    /// Nothing is written when it is already this one.
    public static func connect(config: URL, binary: String, typed: Bool = false) throws {
        let current = try servers(in: try load(config.resolvingSymlinksInPath()))[name] as? [String: Any] ?? [:]
        let entry = current.merging(entry(binary: binary, typed: typed)) { $1 }
        if (current as NSDictionary).isEqual(to: entry) { return }
        try change(config) { $0[name] = entry }
    }

    public static func disconnect(config: URL) throws {
        guard try servers(in: try load(config.resolvingSymlinksInPath()))[name] != nil else { return }
        try change(config) { $0[name] = nil }
    }

    static func state(of servers: [String: Any], binary: String) -> ClaudeConnection.State {
        guard let entry = servers[name] as? [String: Any] else { return .notConnected }
        let command = entry["command"] as? String ?? ""
        return command == binary ? .connected : .moved(from: command)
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
