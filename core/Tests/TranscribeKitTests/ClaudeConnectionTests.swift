import Foundation
import Testing
import TranscribeKit

private let binary = "/Users/x/Applications/Transcript.app/Contents/MacOS/Transcript"

/// A temporary Claude folder: never the real config.
private func folder() throws -> URL {
    let url = URL(filePath: NSTemporaryDirectory()).appending(path: "Transcribe-claude-\(UUID().uuidString)/Claude")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func read(_ url: URL) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}

private func server(_ url: URL) throws -> [String: Any]? {
    (try read(url)["mcpServers"] as? [String: Any])?["transcript"] as? [String: Any]
}

@Test func connectingMakesTheConfigWhenItIsMissing() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    #expect(try ClaudeConnection.desktopState(config: config, binary: binary) == .notConnected)
    try ClaudeConnection.connectDesktop(config: config, binary: binary)
    let entry = try #require(try server(config))
    #expect(entry["command"] as? String == binary)
    #expect(entry["args"] as? [String] == ["--mcp"])
    #expect(try ClaudeConnection.desktopState(config: config, binary: binary) == .connected)
}

@Test func connectingKeepsEveryOtherKeyAndServerAndBacksUpFirst() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    let before = #"{"globalShortcut":"Cmd+K","mcpServers":{"files":{"command":"/usr/bin/files","args":["-v"],"env":{"A":"1"}}},"theme":{"dark":true}}"#
    try Data(before.utf8).write(to: config)
    try ClaudeConnection.connectDesktop(config: config, binary: binary)
    let after = try read(config)
    #expect(after["globalShortcut"] as? String == "Cmd+K")
    #expect((after["theme"] as? [String: Any])?["dark"] as? Bool == true)
    let servers = try #require(after["mcpServers"] as? [String: Any])
    let files = try #require(servers["files"] as? [String: Any])
    #expect(files["command"] as? String == "/usr/bin/files" && files["args"] as? [String] == ["-v"])
    #expect((files["env"] as? [String: String]) == ["A": "1"])
    #expect(servers["transcript"] != nil)
    #expect(try String(contentsOf: ClaudeConnection.backup(of: config), encoding: .utf8) == before)
}

@Test func anInvalidConfigIsRefusedAndLeftAlone() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    let broken = #"{"mcpServers": {"files": "#
    try Data(broken.utf8).write(to: config)
    #expect(throws: ClaudeConnection.Failure.unreadable) { try ClaudeConnection.connectDesktop(config: config, binary: binary) }
    #expect(throws: ClaudeConnection.Failure.unreadable) { try ClaudeConnection.disconnectDesktop(config: config) }
    #expect(throws: ClaudeConnection.Failure.unreadable) { try ClaudeConnection.desktopState(config: config, binary: binary) }
    #expect(try String(contentsOf: config, encoding: .utf8) == broken)
    #expect(!FileManager.default.fileExists(atPath: ClaudeConnection.backup(of: config).path))
}

@Test func aConfigThatIsNotAnObjectOrHasOddServersIsRefused() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    for text in [#"["a"]"#, #"{"mcpServers": []}"#] {
        try Data(text.utf8).write(to: config)
        #expect(throws: ClaudeConnection.Failure.unreadable) { try ClaudeConnection.connectDesktop(config: config, binary: binary) }
        #expect(try String(contentsOf: config, encoding: .utf8) == text)
    }
}

@Test func anEmptyConfigCountsAsNone() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    try Data("  \n".utf8).write(to: config)
    #expect(try ClaudeConnection.desktopState(config: config, binary: binary) == .notConnected)
    try ClaudeConnection.connectDesktop(config: config, binary: binary)
    #expect(try ClaudeConnection.desktopState(config: config, binary: binary) == .connected)
}

@Test func disconnectingTakesOutOnlyTranscript() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    try Data(#"{"mcpServers":{"files":{"command":"/usr/bin/files"}},"theme":"dark"}"#.utf8).write(to: config)
    try ClaudeConnection.connectDesktop(config: config, binary: binary)
    try ClaudeConnection.disconnectDesktop(config: config)
    let after = try read(config)
    #expect(after["theme"] as? String == "dark")
    #expect((after["mcpServers"] as? [String: Any])?.keys.sorted() == ["files"])
    #expect(try ClaudeConnection.desktopState(config: config, binary: binary) == .notConnected)
}

@Test func disconnectingWithoutAConfigWritesNothing() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    try ClaudeConnection.disconnectDesktop(config: config)
    #expect(!FileManager.default.fileExists(atPath: config.path))
}

@Test func anEntryForAnotherPathIsMovedAndRepairedOnlyWhenThatPathIsGone() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    let old = "/Applications/Transcript.app/Contents/MacOS/Transcript"
    try ClaudeConnection.connectDesktop(config: config, binary: old)
    #expect(try ClaudeConnection.desktopState(config: config, binary: binary) == .moved(from: old))

    // Another copy of the app that is still there (a test copy) never takes the entry over.
    #expect(try ClaudeConnection.repairDesktop(config: config, binary: binary, exists: { _ in true }) == .moved(from: old))
    #expect(try server(config)?["command"] as? String == old)

    #expect(try ClaudeConnection.repairDesktop(config: config, binary: binary, exists: { $0 != old }) == .connected)
    #expect(try server(config)?["command"] as? String == binary)
}

@Test func claudeCodeIsConnectedWhenItsUserConfigHasTranscript() throws {
    let user = Data(#"{"numStartups":3,"mcpServers":{"transcript":{"type":"stdio","command":"\#(binary)","args":["--mcp"],"env":{}}}}"#.utf8)
    #expect(ClaudeConnection.codeState(config: user, binary: binary) == .connected)
    #expect(ClaudeConnection.codeState(config: user, binary: "/elsewhere/Transcript") == .moved(from: binary))
    #expect(ClaudeConnection.codeState(config: Data(#"{"mcpServers":{}}"#.utf8), binary: binary) == .notConnected)
    #expect(ClaudeConnection.codeState(config: nil, binary: binary) == .notConnected)
    #expect(ClaudeConnection.codeState(config: Data("not json".utf8), binary: binary) == .notConnected)
}

@Test func claudeCodeIsToldToAddTranscriptForThisUser() {
    #expect(ClaudeConnection.codeAdd(binary: "/A B/Transcript") == ["mcp", "add", "-s", "user", "transcript", "--", "/A B/Transcript", "--mcp"])
    #expect(ClaudeConnection.codeRemove == ["mcp", "remove", "-s", "user", "transcript"])
}

@Test func onlyACommandInsideTranscriptsAppIsOurs() {
    for ours in ["/Applications/Transcript.app/Contents/MacOS/Transcript",
                 "/Users/x/Library/Developer/Transcript/run/Transcript.app/Contents/MacOS/Transcript",
                 "/Volumes/Old Mac/Apps/Transcript 2.app/Contents/MacOS/Transcript"] {
        #expect(ClaudeConnection.isTranscript(command: ours), "\(ours)")
    }
    for foreign in ["npx", "npx -y transcript-mcp", "/usr/local/bin/transcript", "/usr/local/bin/Transcript", "/usr/bin/python3",
                    "/Users/x/tools/transcript/server.py", "uvx", "", "Transcript.app/Contents/MacOS/Transcript",
                    "/Applications/Transcript.app/Contents/MacOS/Transcript-helper", "/Applications/Other.app/Contents/MacOS/Other"] {
        #expect(!ClaudeConnection.isTranscript(command: foreign), "\(foreign)")
    }
}

@Test func anotherToolsEntryNamedTranscriptIsTakenAndNeverChanged() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    for entry in [#"{"url":"http://localhost:1"}"#, #"{"command":"npx","args":["transcript"]}"#,
                  #"{"command":"/usr/local/bin/transcript"}"#, #"{"command":"/usr/bin/python3","args":["/gone/transcript.py"]}"#, #""transcript""#] {
        let text = #"{"mcpServers":{"transcript":\#(entry)}}"#
        try Data(text.utf8).write(to: config)
        guard case .taken = try ClaudeConnection.desktopState(config: config, binary: binary) else {
            Issue.record("\(entry) is not taken"); continue
        }
        // Its command is gone too: still another tool's.
        #expect(try ClaudeConnection.repairDesktop(config: config, binary: binary, exists: { _ in false }) != .connected)
        #expect(throws: ClaudeConnection.Failure.taken) { try ClaudeConnection.connectDesktop(config: config, binary: binary) }
        #expect(throws: ClaudeConnection.Failure.taken) { try ClaudeConnection.disconnectDesktop(config: config) }
        #expect(try String(contentsOf: config, encoding: .utf8) == text)
    }
    #expect(ClaudeConnection.repairs(.moved(from: "/gone/Transcript.app/Contents/MacOS/Transcript"), exists: { _ in false }))
    #expect(!ClaudeConnection.repairs(.moved(from: "/here/Transcript.app/Contents/MacOS/Transcript"), exists: { _ in true }))
    #expect(!ClaudeConnection.repairs(.taken(command: "/usr/local/bin/transcript"), exists: { _ in false }))
    #expect(!ClaudeConnection.repairs(.connected, exists: { _ in false }))
}

@Test func claudeCodesEntryForAnotherToolIsTaken() {
    let user = Data(#"{"mcpServers":{"transcript":{"type":"stdio","command":"/usr/local/bin/transcript","args":[]}}}"#.utf8)
    #expect(ClaudeConnection.codeState(config: user, binary: binary) == .taken(command: "/usr/local/bin/transcript"))
    let remote = Data(#"{"mcpServers":{"transcript":{"type":"http","url":"https://example.com/mcp"}}}"#.utf8)
    #expect(ClaudeConnection.codeState(config: remote, binary: binary) == .taken(command: ""))
}

@Test func theConflictSaysWhatIsWrongAndWhatToDo() {
    #expect(ClaudeConnection.conflict(app: "Claude Code")
            == "Claude Code already has a server named \u{201C}transcript\u{201D} from another tool, so Transcript left it alone. "
            + "To connect, rename or remove that server in Claude Code's MCP settings, then try again.")
}

@Test func disconnectingWhenTranscriptIsNotThereLeavesTheFileAsItIs() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    let text = #"{"theme": "dark"}"#
    try Data(text.utf8).write(to: config)
    try ClaudeConnection.disconnectDesktop(config: config)
    #expect(try String(contentsOf: config, encoding: .utf8) == text)
    #expect(!FileManager.default.fileExists(atPath: ClaudeConnection.backup(of: config).path))
}

@Test func theBackupKeepsTheFileAsItWasBeforeTranscriptFirstChangedIt() throws {
    let config = try folder().appending(path: "claude_desktop_config.json")
    let original = #"{"theme":"dark"}"#
    try Data(original.utf8).write(to: config)
    try ClaudeConnection.connectDesktop(config: config, binary: binary)
    try ClaudeConnection.disconnectDesktop(config: config)
    try ClaudeConnection.connectDesktop(config: config, binary: "/elsewhere/Transcript")
    #expect(try String(contentsOf: ClaudeConnection.backup(of: config), encoding: .utf8) == original)
}

@Test func aConfigThatIsALinkIsWrittenThroughTheLink() throws {
    let dir = try folder()
    let target = dir.appending(path: "dotfiles.json"), config = dir.appending(path: "claude_desktop_config.json")
    try Data(#"{"theme":"dark"}"#.utf8).write(to: target)
    try FileManager.default.createSymbolicLink(at: config, withDestinationURL: target)
    try ClaudeConnection.connectDesktop(config: config, binary: binary)
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: config.path) == target.path)
    #expect(try server(target)?["command"] as? String == binary)
}
