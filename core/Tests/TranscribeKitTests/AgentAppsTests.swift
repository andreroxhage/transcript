import Foundation
import Testing
import TranscribeKit

private let binary = "/Users/x/Applications/Transcript.app/Contents/MacOS/Transcript"

/// A temporary home folder: never the real configs on this Mac.
private func home() throws -> URL {
    let url = URL(filePath: NSTemporaryDirectory()).appending(path: "Transcribe-apps-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func app(_ id: String) throws -> AgentApp { try #require(AgentApp.all.first { $0.id == id }) }

private func object(_ url: URL) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}

@Test func everyAppHasItsOwnConfigFileUnderTheHomeFolder() throws {
    let ids = AgentApp.all.map(\.id), files = AgentApp.all.map(\.config)
    #expect(Set(ids).count == ids.count && Set(files).count == files.count)
    let root = try home()
    for app in AgentApp.all {
        let url = app.configURL(home: root)
        #expect(url.path.hasPrefix(root.path + "/"), "\(app.name)")
        #expect(!app.config.contains(".."), "\(app.name)")
        #expect(["json", "toml"].contains(url.pathExtension), "\(app.name)")
    }
}

@Test func theOneClickAppsAreTheResearchedOnes() throws {
    let paths = AgentApp.all.map { $0.configURL(home: URL(filePath: "/Users/x")).path }
    #expect(paths == ["/Users/x/.codex/config.toml", "/Users/x/.cursor/mcp.json", "/Users/x/.copilot/mcp-config.json", "/Users/x/.config/devin/mcp_config.json",
                      "/Users/x/.cline/data/settings/cline_mcp_settings.json", "/Users/x/.lmstudio/mcp.json"])
    #expect(AgentApp.all.filter(\.reloads).map(\.id) == ["vscode", "cline", "lmstudio"])
}

@Test func connectingCursorMakesItsConfigAndAddsOnlyTranscript() throws {
    let root = try home(), cursor = try app("cursor")
    #expect(try cursor.state(home: root, binary: binary) == .notConnected)
    try cursor.connect(home: root, binary: binary)
    let servers = try #require(try object(cursor.configURL(home: root))["mcpServers"] as? [String: Any])
    let entry = try #require(servers["transcript"] as? [String: Any])
    #expect(entry["command"] as? String == binary && entry["args"] as? [String] == ["--mcp"])
    #expect(entry["type"] as? String == "stdio")
    #expect(try cursor.state(home: root, binary: binary) == .connected)
}

@Test func connectingAnAppKeepsEveryOtherKeyAndServerAndBacksUpFirst() throws {
    let root = try home(), code = try app("vscode"), url = code.configURL(home: root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let before = #"{"inputs":[{"id":"key","type":"promptString"}],"mcpServers":{"github":{"type":"http","url":"https://api.example"}}}"#
    try Data(before.utf8).write(to: url)
    try code.connect(home: root, binary: binary)
    let after = try object(url)
    #expect((after["inputs"] as? [[String: Any]])?.first?["id"] as? String == "key")
    let servers = try #require(after["mcpServers"] as? [String: Any])
    #expect((servers["github"] as? [String: Any])?["url"] as? String == "https://api.example")
    let entry = try #require(servers["transcript"] as? [String: Any])
    #expect(entry["type"] as? String == "stdio" && entry["command"] as? String == binary && entry["args"] as? [String] == ["--mcp"])
    #expect(try String(contentsOf: MCPConfig.backup(of: url), encoding: .utf8) == before)
}

@Test func connectingAgainChangesNothing() throws {
    let root = try home(), devin = try app("devin"), url = devin.configURL(home: root)
    try devin.connect(home: root, binary: binary)
    let first = try Data(contentsOf: url)
    try devin.connect(home: root, binary: binary)
    #expect(try Data(contentsOf: url) == first)
    #expect(try devin.state(home: root, binary: binary) == .connected)
}

@Test func aConfigWithCommentsIsRefusedAndLeftAlone() throws {
    let root = try home(), code = try app("vscode"), url = code.configURL(home: root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let text = "{\n  // my servers\n  \"mcpServers\": {}\n}\n"
    try Data(text.utf8).write(to: url)
    #expect(throws: ClaudeConnection.Failure.unreadable) { try code.connect(home: root, binary: binary) }
    #expect(throws: ClaudeConnection.Failure.unreadable) { try code.disconnect(home: root) }
    #expect(try String(contentsOf: url, encoding: .utf8) == text)
    #expect(!FileManager.default.fileExists(atPath: MCPConfig.backup(of: url).path))
}

@Test func disconnectingTakesOutOnlyTranscriptAndWritesNothingWhenItIsNotThere() throws {
    let root = try home(), studio = try app("lmstudio"), url = studio.configURL(home: root)
    try studio.disconnect(home: root)
    #expect(!FileManager.default.fileExists(atPath: url.path))
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(#"{"mcpServers":{"files":{"command":"/usr/bin/files"}}}"#.utf8).write(to: url)
    try studio.connect(home: root, binary: binary)
    try studio.disconnect(home: root)
    #expect((try object(url)["mcpServers"] as? [String: Any])?.keys.sorted() == ["files"])
    #expect(try studio.state(home: root, binary: binary) == .notConnected)
}

@Test func anEntryForAMovedAppIsRepairedOnlyWhenItsPathIsGone() throws {
    let root = try home(), cursor = try app("cursor"), old = "/Applications/Transcript.app/Contents/MacOS/Transcript"
    try cursor.connect(home: root, binary: old)
    #expect(try cursor.repair(home: root, binary: binary, exists: { _ in true }) == .moved(from: old))
    #expect(try cursor.repair(home: root, binary: binary, exists: { $0 != old }) == .connected)
    #expect(try cursor.state(home: root, binary: binary) == .connected)
}

@Test func anotherToolsEntryIsLeftAloneInEveryAppsFile() throws {
    let root = try home(), foreign = "/usr/local/bin/transcript"
    for app in AgentApp.all {
        let url = app.configURL(home: root)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = url.pathExtension == "toml" ? "[mcp_servers.transcript]\ncommand = \"\(foreign)\"\n"
            : #"{"mcpServers":{"transcript":{"command":"\#(foreign)"}}}"#
        try Data(text.utf8).write(to: url)
        #expect(try app.state(home: root, binary: binary) == .taken(command: foreign), "\(app.name)")
        #expect(try app.repair(home: root, binary: binary, exists: { _ in false }) == .taken(command: foreign), "\(app.name)")
        #expect(throws: ClaudeConnection.Failure.taken, "\(app.name)") { try app.connect(home: root, binary: binary) }
        #expect(throws: ClaudeConnection.Failure.taken, "\(app.name)") { try app.disconnect(home: root) }
        #expect(try String(contentsOf: url, encoding: .utf8) == text, "\(app.name)")
        #expect(!FileManager.default.fileExists(atPath: MCPConfig.backup(of: url).path), "\(app.name)")
    }
    // A table with no command (a URL server) is another tool's too.
    let chat = try app("chatgpt"), url = chat.configURL(home: root)
    try Data("[mcp_servers.transcript]\nurl = \"https://example.com/mcp\"\n".utf8).write(to: url)
    #expect(try chat.state(home: root, binary: binary) == .taken(command: ""))
}

@Test func reconnectingKeepsTheKeysTheOwnerAddedToTranscriptsEntry() throws {
    let root = try home(), cline = try app("cline"), url = cline.configURL(home: root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(#"{"mcpServers":{"transcript":{"command":"/gone/Transcript.app/Contents/MacOS/Transcript","args":["--mcp"],"disabled":false,"autoApprove":["search_transcripts"]}}}"#.utf8).write(to: url)
    try cline.connect(home: root, binary: binary)
    let entry = try #require((try object(url))["mcpServers"] as? [String: Any])["transcript"] as? [String: Any]
    #expect(entry?["command"] as? String == binary)
    #expect(entry?["autoApprove"] as? [String] == ["search_transcripts"])
    #expect(entry?["disabled"] as? Bool == false)
    let written = try Data(contentsOf: url)
    try cline.connect(home: root, binary: binary)
    #expect(try Data(contentsOf: url) == written)
}

@Test func clineAndDevinAreFoundByTheirAppFolders() throws {
    let root = try home(), cline = try app("cline"), devin = try app("devin")
    #expect(!cline.isOnThisMac(home: root, hasApp: { _ in false }))
    try FileManager.default.createDirectory(at: root.appending(path: ".cline"), withIntermediateDirectories: true)
    #expect(cline.isOnThisMac(home: root, hasApp: { _ in false }))
    #expect(!devin.isOnThisMac(home: root, hasApp: { _ in false }))
    try FileManager.default.createDirectory(at: root.appending(path: ".codeium/windsurf"), withIntermediateDirectories: true)
    #expect(devin.isOnThisMac(home: root, hasApp: { _ in false }))
}

@Test func anAppIsOnThisMacWhenItsAppOrItsConfigFolderIs() throws {
    let root = try home(), cursor = try app("cursor")
    #expect(!cursor.isOnThisMac(home: root, hasApp: { _ in false }))
    #expect(cursor.isOnThisMac(home: root, hasApp: { cursor.bundleIDs.contains($0) }))
    try FileManager.default.createDirectory(at: cursor.configURL(home: root).deletingLastPathComponent(), withIntermediateDirectories: true)
    #expect(cursor.isOnThisMac(home: root, hasApp: { _ in false }))
}

@Test func theSetupToCopyIsTheGenericJSONBlockForThisBinary() throws {
    let setup = AgentApp.setup(binary: "/A B/Transcript")
    let parsed = try #require(try JSONSerialization.jsonObject(with: Data(setup.utf8)) as? [String: Any])
    let entry = try #require((parsed["mcpServers"] as? [String: Any])?["transcript"] as? [String: Any])
    #expect(entry["command"] as? String == "/A B/Transcript" && entry["args"] as? [String] == ["--mcp"])
    #expect(setup.contains("\n  ")) // indented to read and paste
}

@Test func theAIAppsRowSaysWhichAreConnected() {
    #expect(AgentApp.connected([]) == nil)
    #expect(AgentApp.connected(["Cline"]) == "Cline is connected")
    #expect(AgentApp.connected(["Cline", "LM Studio"]) == "Cline and LM Studio are connected")
    #expect(AgentApp.connected(["A", "B", "C"]) == "3 apps are connected")
}

@Test func onlyAnAppThatDoesNotReadItsFileAgainIsToldToStartAgain() throws {
    #expect(AgentApp.restart([try app("lmstudio"), try app("vscode")]) == nil)
    #expect(AgentApp.restart([try app("cursor"), try app("cline"), try app("devin")])
            == "Quit and reopen Grok Build (Cursor) to use it. Quit and reopen Devin Desktop (Windsurf) to use it.")
}

// ChatGPT for Mac reads Codex's TOML file: Transcript adds and removes only its own table.

@Test func connectingChatGPTAddsOnlyTranscriptsTableAndKeepsEverythingElse() throws {
    let root = try home(), chat = try app("chatgpt"), url = chat.configURL(home: root)
    #expect(url.path == root.path + "/.codex/config.toml")
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let before = "model = \"gpt-6\" # mine\n\n[mcp_servers.files]\ncommand = \"/usr/bin/files\"\n"
    try Data(before.utf8).write(to: url)
    #expect(try chat.state(home: root, binary: binary) == .notConnected)
    try chat.connect(home: root, binary: binary)
    let after = try String(contentsOf: url, encoding: .utf8)
    #expect(after == before + "\n[mcp_servers.transcript]\ncommand = \"\(binary)\"\nargs = [\"--mcp\"]\n")
    #expect(try chat.state(home: root, binary: binary) == .connected)
    #expect(try String(contentsOf: MCPConfig.backup(of: url), encoding: .utf8) == before)
    try chat.connect(home: root, binary: binary)
    #expect(try String(contentsOf: url, encoding: .utf8) == after)
    try chat.disconnect(home: root)
    #expect(try String(contentsOf: url, encoding: .utf8) == before)
}

@Test func reconnectingChatGPTPointsItsTableAtThisAppAndKeepsItsOtherKeys() throws {
    let root = try home(), chat = try app("chatgpt"), url = chat.configURL(home: root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("[mcp_servers.transcript]\ncommand = '/gone/Transcript.app/Contents/MacOS/Transcript'\nargs = [\"--mcp\"]\nenabled = true\n\n[tools]\nweb = true\n".utf8).write(to: url)
    #expect(try chat.state(home: root, binary: binary) == .moved(from: "/gone/Transcript.app/Contents/MacOS/Transcript"))
    try chat.connect(home: root, binary: binary)
    #expect(try String(contentsOf: url, encoding: .utf8)
            == "[mcp_servers.transcript]\ncommand = \"\(binary)\"\nargs = [\"--mcp\"]\nenabled = true\n\n[tools]\nweb = true\n")
    try chat.disconnect(home: root)
    #expect(try String(contentsOf: url, encoding: .utf8) == "[tools]\nweb = true\n")
}

@Test func aPathWithQuotesIsWrittenAsATOMLString() throws {
    let root = try home(), chat = try app("chatgpt"), odd = #"/A "B"\C/Transcript"#
    try chat.connect(home: root, binary: odd)
    #expect(try String(contentsOf: chat.configURL(home: root), encoding: .utf8).contains(#"command = "/A \"B\"\\C/Transcript""#))
    #expect(try chat.state(home: root, binary: odd) == .connected)
}

@Test func aChatGPTTableTranscriptCannotSafelyEditIsRefused() throws {
    let root = try home(), chat = try app("chatgpt"), url = chat.configURL(home: root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    for text in ["[mcp_servers]\ntranscript = { command = \"/x\" }\n",
                 "[mcp_servers.transcript]\ncommand = \"/x\"\n\n[mcp_servers.transcript.env]\nA = \"1\"\n",
                 "[mcp_servers.transcript]\ncommand = \"/x\"\nargs = [\n  \"--mcp\",\n]\n",
                 "mcp_servers.transcript.command = \"/x\"\n"] {
        try Data(text.utf8).write(to: url)
        #expect(throws: ClaudeConnection.Failure.unreadable) { try chat.connect(home: root, binary: binary) }
        #expect(throws: ClaudeConnection.Failure.unreadable) { try chat.disconnect(home: root) }
        #expect(try String(contentsOf: url, encoding: .utf8) == text)
    }
}

@Test func disconnectingChatGPTKeepsTheCommentAboveTheNextTable() throws {
    let root = try home(), chat = try app("chatgpt"), url = chat.configURL(home: root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("a = 1\n\n[mcp_servers.transcript]\ncommand = \"/Old/Transcript.app/Contents/MacOS/Transcript\"\n\n# my tools\n[tools]\nweb = true\n".utf8).write(to: url)
    try chat.disconnect(home: root)
    #expect(try String(contentsOf: url, encoding: .utf8) == "a = 1\n\n# my tools\n[tools]\nweb = true\n")
}

@Test func aChatGPTFileWithMultiLineStringsOrDottedKeysIsLeftAlone() throws {
    let root = try home(), chat = try app("chatgpt"), url = chat.configURL(home: root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    for text in ["note = \"\"\"\n[mcp_servers.transcript]\n\"\"\"\n", "[mcp_servers]\ntranscript.command = \"/x\"\n"] {
        try Data(text.utf8).write(to: url)
        #expect(throws: ClaudeConnection.Failure.unreadable) { try chat.connect(home: root, binary: binary) }
        #expect(try String(contentsOf: url, encoding: .utf8) == text)
    }
}

@Test func chatGPTIsFoundOnlyByItsApp() throws {
    let root = try home(), chat = try app("chatgpt")
    try FileManager.default.createDirectory(at: root.appending(path: ".codex"), withIntermediateDirectories: true)
    #expect(!chat.isOnThisMac(home: root, hasApp: { _ in false }))
    #expect(chat.isOnThisMac(home: root, hasApp: { chat.bundleIDs.contains($0) }))
}

@Test func transcriptsTableInAnyFormIsNeverAddedTwice() throws {
    let root = try home(), chat = try app("chatgpt"), url = chat.configURL(home: root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    for text in ["[mcp_servers.transcript]\r\ncommand = \"/x\"\r\n", "\u{FEFF}[mcp_servers.transcript]\ncommand = \"/x\"\n",
                 "[mcp_servers]\n\"transcript\" = { command = \"/x\" }\n", "mcp_servers = { transcript = { command = \"/x\" } }\n",
                 "[mcp_servers.'transcript'.env]\nA = \"1\"\n"] {
        try Data(text.utf8).write(to: url)
        #expect(throws: ClaudeConnection.Failure.unreadable) { try chat.connect(home: root, binary: binary) }
        #expect(try Data(contentsOf: url) == Data(text.utf8))
    }
    for header in ["[ mcp_servers.transcript ]", "[mcp_servers.\"transcript\"]", "[mcp_servers.'transcript'] # mine"] {
        try Data("\(header)\ncommand = \"\(binary)\" # mine\nargs = [\"--mcp\"]\n".utf8).write(to: url)
        let before = try Data(contentsOf: url)
        #expect(try chat.state(home: root, binary: binary) == .connected)
        try chat.connect(home: root, binary: binary)
        #expect(try Data(contentsOf: url) == before)
    }
}

@Test func chatGPTsTableIsReadRightPastArraysQuotedKeysAndOtherServers() throws {
    let root = try home(), chat = try app("chatgpt"), url = chat.configURL(home: root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("[mcp_servers.transcript]\ncommand = \"/Old/Transcript.app/Contents/MacOS/Transcript\"\n\"args\" = [\"--mcp\"]\n".utf8).write(to: url)
    try chat.connect(home: root, binary: binary)
    #expect(try String(contentsOf: url, encoding: .utf8) == "[mcp_servers.transcript]\ncommand = \"\(binary)\"\n\"args\" = [\"--mcp\"]\n")
    let other = "[[profiles]]\nname = \"a\"\n\n[mcp_servers.transcripts]\ncommand = \"/y\"\n\n[mcp_servers.transcript]\ncommand = \"/Old/Transcript.app/Contents/MacOS/Transcript\"\nenv_vars = [\n  [\"A\"],\n]\n\"[k]\" = 1\n"
    try Data(other.utf8).write(to: url)
    try chat.disconnect(home: root)
    #expect(try String(contentsOf: url, encoding: .utf8) == "[[profiles]]\nname = \"a\"\n\n[mcp_servers.transcripts]\ncommand = \"/y\"\n")
}

// A test copy (`….run`) leaves the real AI apps' settings alone: it writes them in a folder of its own.

private let support = URL(filePath: "/Users/x/Library/Application Support/Transcript-run")

@Test func theInstalledAppUsesTheRealHomeAndATestCopyAFolderOfItsOwn() {
    let real = URL(filePath: "/Users/x")
    let installed = AgentHome(real: real, support: support, bundleID: "com.andreroxhage.transcript")
    #expect(installed.settings == real)
    #expect(ClaudeConnection.desktopConfig(home: installed.settings).path == "/Users/x/Library/Application Support/Claude/claude_desktop_config.json")
    #expect(ClaudeConnection.codeConfig(home: installed.settings).path == "/Users/x/.claude.json")
    for id in ["com.andreroxhage.transcript.run", nil] {
        let testCopy = AgentHome(real: real, support: support, bundleID: id)
        #expect(testCopy.real == real)
        #expect(testCopy.settings.path == support.path + "/AI app settings")
    }
}

/// Every file under a folder with its bytes.
private func files(_ root: URL) throws -> [String: Data] {
    let paths = try FileManager.default.subpathsOfDirectory(atPath: root.path)
    return Dictionary(uniqueKeysWithValues: paths.compactMap { path in
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: root.appending(path: path).path, isDirectory: &isFolder)
        return isFolder.boolValue ? nil : (path, FileManager.default.contents(atPath: root.appending(path: path).path) ?? Data())
    })
}

@Test func aTestCopysConnectDisconnectAndRepairLeaveTheRealHomeAsItIs() throws {
    let real = try home(), own = try home(), gone = "/Users/x/Gone/Transcript.app/Contents/MacOS/Transcript"
    defer { for root in [real, own] { try? FileManager.default.removeItem(at: root) } }
    // Every app of the real home names a copy of Transcript that is gone: what a repair would change.
    for app in AgentApp.all { try app.connect(home: real, binary: gone) }
    try ClaudeConnection.connectDesktop(config: ClaudeConnection.desktopConfig(home: real), binary: gone)
    try Data(#"{"mcpServers":{}}"#.utf8).write(to: ClaudeConnection.codeConfig(home: real))
    let before = try files(real)
    #expect(before.count == AgentApp.all.count + 2)

    let testCopy = AgentHome(real: real, support: own, bundleID: "com.andreroxhage.transcript.run").settings
    for app in AgentApp.all {
        #expect(try app.repair(home: testCopy, binary: binary, exists: { _ in false }) == .notConnected, "\(app.name)")
        try app.connect(home: testCopy, binary: gone)
        #expect(try app.repair(home: testCopy, binary: binary, exists: { _ in false }) == .connected, "\(app.name)")
        #expect(app.configURL(home: testCopy).path.hasPrefix(own.path + "/AI app settings/"))
        #expect(FileManager.default.fileExists(atPath: app.configURL(home: testCopy).path), "\(app.name)")
        try app.disconnect(home: testCopy)
        #expect(try app.state(home: testCopy, binary: binary) == .notConnected, "\(app.name)")
    }
    let desktop = ClaudeConnection.desktopConfig(home: testCopy)
    try ClaudeConnection.connectDesktop(config: desktop, binary: gone)
    #expect(try ClaudeConnection.repairDesktop(config: desktop, binary: binary, exists: { _ in false }) == .connected)
    try ClaudeConnection.disconnectDesktop(config: desktop)
    #expect(try ClaudeConnection.desktopState(config: desktop, binary: binary) == .notConnected)
    #expect(try files(real) == before)
}

/// Runs a stub `claude`, never the real one: it writes its arguments where Claude Code keeps its user config.
private func runStub(_ home: AgentHome) throws {
    let bin = home.real.appending(path: "bin"), claude = bin.appending(path: "claude")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: home.settings, withIntermediateDirectories: true)
    try Data("#!/bin/sh\necho \"$PATH $*\" > \"${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json\"\n".utf8).write(to: claude)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)
    let process = Process()
    (process.executableURL, process.arguments) = (claude, ClaudeConnection.codeRemove)
    process.environment = home.claudeEnvironment(["HOME": home.real.path, "PATH": "/nowhere"], path: "/bin:/usr/bin")
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
}

@Test func claudeWritesItsConfigInTheTestCopysFolderAndInTheRealHomeForTheInstalledApp() throws {
    let real = try home(), own = try home()
    defer { for root in [real, own] { try? FileManager.default.removeItem(at: root) } }
    let wrote = "/bin:/usr/bin mcp remove -s user transcript\n"

    let testCopy = AgentHome(real: real, support: own, bundleID: "com.andreroxhage.transcript.run")
    try runStub(testCopy)
    #expect(try String(contentsOf: ClaudeConnection.codeConfig(home: testCopy.settings), encoding: .utf8) == wrote)
    #expect(!FileManager.default.fileExists(atPath: ClaudeConnection.codeConfig(home: real).path))

    let installed = AgentHome(real: real, support: own, bundleID: "com.andreroxhage.transcript")
    try runStub(installed)
    #expect(try String(contentsOf: ClaudeConnection.codeConfig(home: real), encoding: .utf8) == wrote)
    // Nothing but the PATH is set for it, and a CLAUDE_CONFIG_DIR the app was started with stays.
    #expect(installed.claudeEnvironment(["A": "1", "CLAUDE_CONFIG_DIR": "/c"], path: "/b") == ["A": "1", "CLAUDE_CONFIG_DIR": "/c", "PATH": "/b"])
    #expect(testCopy.claudeEnvironment(["A": "1", "CLAUDE_CONFIG_DIR": "/c"], path: "/b")
            == ["A": "1", "CLAUDE_CONFIG_DIR": testCopy.settings.path, "PATH": "/b"])
}
