import Foundation

/// The home folder whose AI app settings Transcript reads and writes.
public struct AgentHome: Sendable, Equatable {
    /// This Mac's own: tells which apps are here.
    public let real: URL
    /// A test copy connects in a folder of its own (`support`, its data's), so the real apps' settings stay as they are.
    private let testCopy: URL?

    public init(real: URL, support: URL, bundleID: String?) {
        self.real = real
        testCopy = FolderMove.isTestCopy(bundleID: bundleID) ? support.appending(path: "AI app settings") : nil
    }

    /// Every config file is under this one (`configURL(home:)`, `ClaudeConnection.desktopConfig(home:)`, `codeConfig(home:)`).
    public var settings: URL { testCopy ?? real }

    /// What `claude` runs with: `CLAUDE_CONFIG_DIR` is where Claude Code keeps its `.claude.json`
    /// (code.claude.com/docs/en/claude-directory, read 2026-12-22).
    public func claudeEnvironment(_ current: [String: String], path: String) -> [String: String] {
        var environment = current
        environment["PATH"] = path
        if let testCopy { environment["CLAUDE_CONFIG_DIR"] = testCopy.path }
        return environment
    }
}

/// An AI app that starts Transcript's agent server (`Transcript --mcp`) from its own config file, which Transcript can write: strict JSON,
/// or Codex's TOML (ChatGPT). Apps whose config is anything else (comments, YAML, a form) get the setup to copy instead
/// (`docs/research/mcp-clients-macos.md`).
public struct AgentApp: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    /// The config file, from the home folder. Transcript never writes anywhere else for this app.
    public let config: String
    /// Its entries name their transport (`"type": "stdio"`).
    let typed: Bool
    /// Its app on this Mac, as Launch Services knows it.
    public let bundleIDs: [String]
    /// It reads its config again by itself: no restart after Connect.
    public let reloads: Bool
    /// Folders, from the home folder, that it makes when it is installed; nil: its config's folder. Empty: only its app tells.
    var folders: [String]? = nil

    public func configURL(home: URL) -> URL { home.appending(path: config) }

    /// Its app is installed, or it has left its config folder here.
    public func isOnThisMac(home: URL, hasApp: (String) -> Bool) -> Bool {
        bundleIDs.contains(where: hasApp)
            || (folders.map { $0.map { home.appending(path: $0) } } ?? [configURL(home: home).deletingLastPathComponent()])
            .contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Codex's TOML file (ChatGPT), or a JSON one.
    private var toml: Bool { config.hasSuffix(".toml") }

    public func state(home: URL, binary: String) throws -> ClaudeConnection.State {
        toml ? try TOMLConfig.state(config: configURL(home: home), binary: binary)
            : try MCPConfig.state(config: configURL(home: home), binary: binary)
    }

    public func connect(home: URL, binary: String) throws {
        if toml { try TOMLConfig.connect(config: configURL(home: home), binary: binary) }
        else { try MCPConfig.connect(config: configURL(home: home), binary: binary, typed: typed) }
    }

    public func disconnect(home: URL) throws {
        if toml { try TOMLConfig.disconnect(config: configURL(home: home)) } else { try MCPConfig.disconnect(config: configURL(home: home)) }
    }

    /// Points an entry at this binary when the app it named is gone, as Claude Desktop's.
    public func repair(home: URL, binary: String, exists: (String) -> Bool = FileManager.default.fileExists) throws -> ClaudeConnection.State {
        let found = try state(home: home, binary: binary)
        guard ClaudeConnection.repairs(found, exists: exists) else { return found }
        try connect(home: home, binary: binary)
        return .connected
    }

    /// The apps with one-click Connect: each one's own user-level file of servers, in strict JSON or (ChatGPT) TOML
    /// (`docs/research/mcp-clients-macos.md`, read 2026-12-19). Grok Build was Cursor and keeps its folder; Devin Desktop was Windsurf.
    public static let all: [AgentApp] = [
        // ChatGPT for Mac starts local servers from Codex's file, which Codex CLI shares: only the app means ChatGPT is here.
        AgentApp(id: "chatgpt", name: "ChatGPT", config: ".codex/config.toml", typed: false,
                 bundleIDs: ["com.openai.chat"], reloads: false, folders: []),
        AgentApp(id: "cursor", name: "Grok Build (Cursor)", config: ".cursor/mcp.json", typed: true,
                 bundleIDs: ["com.todesktop.230313mzl4w4u92"], reloads: false),
        // Copilot's own file: VS Code's profile `mcp.json` is JSONC and goes away in February 2027.
        AgentApp(id: "vscode", name: "VS Code", config: ".copilot/mcp-config.json", typed: true,
                 bundleIDs: ["com.microsoft.VSCode"], reloads: true),
        AgentApp(id: "devin", name: "Devin Desktop (Windsurf)", config: ".config/devin/mcp_config.json", typed: false,
                 bundleIDs: [], reloads: false, folders: [".config/devin", ".codeium/windsurf"]),
        AgentApp(id: "cline", name: "Cline", config: ".cline/data/settings/cline_mcp_settings.json", typed: false,
                 bundleIDs: [], reloads: true, folders: [".cline"]),
        AgentApp(id: "lmstudio", name: "LM Studio", config: ".lmstudio/mcp.json", typed: false,
                 bundleIDs: ["ai.elementlabs.lmstudio"], reloads: true),
    ]

    /// What any other app needs: the usual `mcpServers` block, to paste into its MCP settings.
    public static func setup(binary: String) -> String {
        let block: [String: Any] = ["mcpServers": [ClaudeConnection.name: MCPConfig.entry(binary: binary)]]
        let data = (try? JSONSerialization.data(withJSONObject: block, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// Beside Connect App…, in Settings and onboarding: which apps are connected.
    public static func connected(_ names: [String]) -> String? {
        switch names.count {
        case 0: nil
        case 1: "\(names[0]) is connected"
        case 2: "\(names[0]) and \(names[1]) are connected"
        default: "\(names.count) apps are connected"
        }
    }

    /// What to do after connecting these apps: those that don't read their file again by themselves must start again.
    public static func restart(_ apps: [AgentApp]) -> String? {
        let lines = apps.filter { !$0.reloads }.map { "Quit and reopen \($0.name) to use it." }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }
}
