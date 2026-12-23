import AppKit
import Observation
import TranscribeKit

/// Whether Claude Code and Claude Desktop can start Transcript's agent server, and the Connect and Disconnect behind their keys.
/// Desktop: its config file, merged here. Code: its own `claude mcp`, found through the owner's shell.
@MainActor @Observable final class ClaudeLinks {
    static let shared = ClaudeLinks()

    /// Snapshot mode never reads or writes the owner's Claude configs: Claude Code is found, neither client connected, until a state says
    /// otherwise.
    init(home: AgentHome = .atLaunch) {
        self.home = home
        if snapshot { (claude, searched) = (Self.madeUp, true) }
    }

    private static let madeUp = Claude(path: "/usr/local/bin/claude", searchPath: "")

    /// A board's made-up state: both clients just connected, or neither, and Claude Code found or not.
    func show(connected: Bool, claudeFound: Bool) {
        (claude, searched) = (claudeFound ? Self.madeUp : nil, true)
        code = Link(state: connected ? .connected : .notConnected, justConnected: connected)
        desktop = code
    }

    enum Client: String { case code = "Claude Code", desktop = "Claude Desktop" }

    struct Link: Equatable {
        var state: ClaudeConnection.State = .notConnected
        /// Connected in this run: the client must start again to see it.
        var justConnected = false
        var busy = false
        /// The problem and its fix, after a Connect or Disconnect that failed.
        var problem: String?
        var connected: Bool { state == .connected }
    }

    /// `claude`, and the PATH it runs with (it needs `node`).
    struct Claude: Equatable { let path: String; let searchPath: String }

    var code = Link()
    var desktop = Link()
    /// Nil when `claude` is not on this Mac: the command is shown to copy.
    var claude: Claude?
    /// False until `claude` was looked for: no Connect key flickers to the command before.
    var searched = false

    subscript(client: Client) -> Link {
        get { client == .code ? code : desktop }
        set { if client == .code { code = newValue } else { desktop = newValue } }
    }

    /// The line under the clients: what went wrong, what to do after connecting, or what stands in the way.
    var note: String? {
        let problems = [code.problem, desktop.problem].compactMap(\.self)
        if !problems.isEmpty { return problems.joined(separator: " ") }
        let next = [code.justConnected && code.connected ? "Start a new Claude Code session to use it." : nil,
                    desktop.justConnected && desktop.connected ? "Quit and reopen Claude Desktop to use it." : nil].compactMap(\.self)
        if !next.isEmpty { return next.joined(separator: " ") }
        if searched, claude == nil, code.connected { return Self.noClaudeToDisconnect }
        let others = [Client.code, .desktop].filter { if case .moved = self[$0].state { true } else { false } }
        return others.isEmpty ? nil : others.map { "\($0.rawValue) uses another copy of Transcript. Connect to use this one." }.joined(separator: " ")
    }

    private static let noClaudeToDisconnect = "Claude Code isn't found on this Mac, so it can't be disconnected from here."

    @ObservationIgnored private let home: AgentHome
    private var desktopConfig: URL { ClaudeConnection.desktopConfig(home: home.settings) }
    private var binary: String { AgentSetup.binary }
    private var snapshot: Bool { ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil }

    /// Reads both clients again, and points either at this app when the copy of Transcript it named was moved. Another tool's server
    /// under Transcript's name stays, and the note says so.
    func refresh() async {
        guard !snapshot, !code.busy, !desktop.busy else { return }
        let binary = binary
        desktop.problem = nil
        do {
            desktop.state = try ClaudeConnection.repairDesktop(config: desktopConfig, binary: binary)
            if case .taken = desktop.state { desktop.problem = ClaudeConnection.conflict(app: Client.desktop.rawValue) }
        } catch {
            desktop.state = .notConnected
            desktop.problem = unreadable
        }
        claude = await Self.findClaude()
        searched = true
        code.state = codeState
        if case .taken = code.state { code.problem = ClaudeConnection.conflict(app: Client.code.rawValue) } else { code.problem = nil }
        if ClaudeConnection.repairs(code.state), !code.busy { await connect(.code, quietly: true) }
    }

    /// Claude Code's entry as its config says now.
    private var codeState: ClaudeConnection.State {
        ClaudeConnection.codeState(config: FileManager.default.contents(atPath: ClaudeConnection.codeConfig(home: home.settings).path), binary: binary)
    }

    /// `quietly`: a repair the owner did not ask for, so nothing is said and nothing waits on a restart.
    func connect(_ client: Client, quietly: Bool = false) async {
        guard !self[client].busy else { return }
        self[client].busy = true
        defer { self[client].busy = false }
        self[client].problem = nil
        if snapshot {
            self[client].state = .connected
            self[client].justConnected = !quietly
            return
        }
        let binary = binary
        switch client {
        case .desktop:
            do {
                try ClaudeConnection.connectDesktop(config: desktopConfig, binary: binary)
                desktop.state = .connected
                desktop.justConnected = !quietly
            } catch {
                desktop.problem = switch error as? ClaudeConnection.Failure {
                case .unreadable: unreadable
                case .taken: ClaudeConnection.conflict(app: Client.desktop.rawValue)
                case nil: "Transcript can't save Claude Desktop's settings. Check that you can edit its folder, then try again."
                }
            }
        case .code:
            guard let claude else { return }
            // Read again: `claude mcp remove` must never take out another tool's server.
            code.state = codeState
            if case .taken = code.state {
                code.problem = ClaudeConnection.conflict(app: Client.code.rawValue)
                break
            }
            // An entry for another copy of the app must go first: `claude mcp add` never replaces one.
            if code.state != .notConnected { await run(claude, ClaudeConnection.codeRemove) }
            if await run(claude, ClaudeConnection.codeAdd(binary: binary)) {
                code.state = .connected
                code.justConnected = !quietly
            } else {
                code.problem = "Claude Code didn't accept the connection. Try again. If it fails again, update Claude Code."
            }
        }
        if !quietly, let note { announce(note) }
    }

    func disconnect(_ client: Client) async {
        guard !self[client].busy else { return }
        self[client].busy = true
        defer { self[client].busy = false }
        self[client].problem = nil
        if snapshot { self[client] = Link(); return }
        switch client {
        case .desktop:
            do {
                try ClaudeConnection.disconnectDesktop(config: desktopConfig)
                desktop = Link()
            } catch {
                desktop.problem = error as? ClaudeConnection.Failure == .taken ? ClaudeConnection.conflict(app: Client.desktop.rawValue) : unreadable
            }
        case .code:
            guard let claude else { return }
            code.state = codeState
            if case .taken = code.state { code.problem = ClaudeConnection.conflict(app: Client.code.rawValue); break }
            if await run(claude, ClaudeConnection.codeRemove) { code = Link() } else { code.problem = "Claude Code didn't disconnect. Try again." }
        }
        announce(self[client].problem ?? "\(client.rawValue) disconnected")
    }

    /// VoiceOver reads what changed beside the key just pressed.
    private func announce(_ text: String) {
        guard let window = NSApp.keyWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private var unreadable: String {
        "Claude Desktop's settings file is damaged, so Transcript left it alone. Move claude_desktop_config.json in "
            + "\(Projects.shown(desktopConfig.deletingLastPathComponent().path)) to the Trash, then try again."
    }

    /// `claude` as the owner's own shell finds it (login and interactive, so `.zshrc` too, where nvm puts it), or where its installers
    /// put it. The markers keep out whatever the shell's files print.
    nonisolated private static func findClaude() async -> Claude? {
        let out = await launch("/bin/zsh", ["-l", "-i", "-c", #"print -r -- "@@PATH=$PATH"; print -r -- "@@CLAUDE=$(whence -p claude)""#])
        let lines = out.output.split(separator: "\n").map(String.init)
        let value = { (key: String) in lines.last { $0.hasPrefix(key) }.map { String($0.dropFirst(key.count)) } }
        let home = NSHomeDirectory()
        let found = value("@@CLAUDE=").flatMap { $0.hasPrefix("/") ? $0 : nil }
            ?? ["\(home)/.claude/local/claude", "\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
                .first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let found else { return nil }
        let path = value("@@PATH=").flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/bin:/bin"
        return Claude(path: found, searchPath: (found as NSString).deletingLastPathComponent + ":" + path)
    }

    /// Runs `claude` with these arguments: whether it worked. Its output is never shown: it speaks of servers and scopes.
    @discardableResult
    private func run(_ claude: Claude, _ arguments: [String]) async -> Bool {
        // A test copy's folder is not there before its first connection.
        try? FileManager.default.createDirectory(at: home.settings, withIntermediateDirectories: true)
        return await Self.launch(claude.path, arguments, environment: home.claudeEnvironment(ProcessInfo.processInfo.environment, path: claude.searchPath)).status == 0
    }

    /// Starts a program and waits up to 30 seconds for it: its exit status and what it printed. Output goes to a file, not a pipe: a
    /// pipe nobody reads yet fills (as Engine's whisper-cli log), and a child the shell leaves behind would hold it open.
    nonisolated private static func launch(_ program: String, _ arguments: [String], environment: [String: String]? = nil) async -> (status: Int32, output: String) {
        let log = FileManager.default.temporaryDirectory.appending(path: "Transcript-claude-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: log.path, contents: nil), let handle = try? FileHandle(forWritingTo: log) else { return (-1, "") }
        return await withCheckedContinuation { done in
            let process = Process()
            process.executableURL = URL(filePath: program)
            process.arguments = arguments
            if let environment { process.environment = environment }
            (process.standardOutput, process.standardError, process.standardInput) = (handle, FileHandle.nullDevice, FileHandle.nullDevice)
            process.terminationHandler = { process in
                try? handle.close()
                let output = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
                try? FileManager.default.removeItem(at: log)
                done.resume(returning: (process.terminationStatus, output))
            }
            do { try process.run() } catch {
                try? handle.close()
                try? FileManager.default.removeItem(at: log)
                done.resume(returning: (-1, ""))
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 30) { if process.isRunning { process.terminate() } }
        }
    }
}
