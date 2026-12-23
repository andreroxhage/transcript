import AppKit
import AVFoundation
import Observation
import SwiftUI
import TranscribeKit

/// Headless run of the app's pipeline, for scripts and tests:
///   Transcript --transcribe meeting.m4a --language sv --speakers 2 --summarize --out meeting.md
/// Without --out the Markdown goes to stdout. Progress goes to stderr.
/// --vocabulary "Nordlykt, Granplattformen" replaces the vocabulary in Settings; --vocabulary "" uses none.
/// --context "Anna Lindqvist from Nordlykt on the budget" is this run's context; without it, none.
/// --notes <folder> also writes the note the notes folder would get there, with a number when the name is taken; its path goes to stderr.
///   Transcript --transcribe meeting.md --anonymize   a saved transcript with every name replaced; the people found go to stderr
///   Transcript --transcribe meeting.md --suggest     the suggested fixes for the vocabulary and the transcript's context, to stderr
///   Transcript --anonymize-selftest                 an anonymized copy prepared, cancelled and saved: one line per fact, exit 1 on
///                                                  the first that is not so; a temporary library and notes folder, no local model
///   Transcript --cancel-selftest meeting.m4a        a run cancelled in each phase: one line per fact, exit 1 on the first that is not
///                                                  so; a long copy of the file in a temporary library
///   Transcript --summarize-selftest                 a summary that arrives after another transcript was opened: one line per fact,
///                                                  exit 1 on the first that is not so; a temporary library, no local model
///   Transcript --migrate-selftest                   the move to the new name's folder and settings: one line per fact, exit 1 on the
///                                                  first that is not so; temporary folders and settings, never the owner's.
///                                                  It also checks which folder this copy's own launch uses
///   Transcript --mcp                               the local, read-only MCP server for agents over stdin and stdout, one message
///                                                  per line, until stdin closes; only projects with agent access (#177)
///   Transcript --mcp-selftest                      a scripted session through the same loop on temporary projects: one line per
///                                                  fact, exit 1 on the first that is not so; never the owner's settings or library.
///                                                  Then a test copy's Connect and Disconnect on made-up homes and a stub `claude`
///   Transcript --playback-selftest                 a generated stereo file read through playback's mix: both sides in both ears,
///                                                  the file unchanged, a mono file played as it is; one line per fact, exit 1 on the first that is not so
///   Transcript --list-microphones                  id and name of every input
///   Transcript --record 10 [--microphone id] [--computer-audio] [--out file.caf]   record, print the file and its levels
///     --computer-audio records a stereo file: left the microphone, right what the Mac plays
/// Recording from a terminal uses the terminal's microphone permission. To use the app's own:
///   open -n -W --stdout /tmp/mic.txt -a Transcript --args --record 10 --out /tmp/test.caf
enum CLI {
    static var requested: Bool {
        ["--transcribe", "--sample", "--record", "--list-microphones"].contains(where: CommandLine.arguments.contains) || selfTests
    }

    private static var selfTests: Bool {
        ["--anonymize-selftest", "--cancel-selftest", "--summarize-selftest", "--sample-selftest", "--migrate-selftest", "--projects-selftest",
         "--fixes-selftest", "--mcp-selftest", "--playback-selftest"].contains(where: CommandLine.arguments.contains)
    }

    /// Where the self-tests work, instead of the owner's library (`Microphone.folder`). Nil in every other run.
    static let selfTestFolder = selfTests
        ? FileManager.default.temporaryDirectory.appending(path: "\(AppInfo.name)-selftest-\(UUID().uuidString)") : nil

    static func run() -> Never {
        Task {
            do {
                try await main()
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        // A real main run loop, not dispatchMain(): AVCapture waits on the main thread when it stops.
        while true { RunLoop.main.run() }
    }

    private static func main() async throws {
        let args = CommandLine.arguments
        func value(_ flag: String) -> String? {
            args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        }
        if let selfTestFolder, let path = value("--cancel-selftest") {
            return try await cancelSelfTest(URL(fileURLWithPath: path), in: selfTestFolder)
        }
        if let selfTestFolder, args.contains("--summarize-selftest") { return try await summarizeSelfTest(in: selfTestFolder) }
        if let selfTestFolder, args.contains("--sample-selftest") { return try await sampleSelfTest(in: selfTestFolder) }
        if let selfTestFolder, args.contains("--projects-selftest") { return try await projectsSelfTest(in: selfTestFolder) }
        if let selfTestFolder, args.contains("--migrate-selftest") { return try migrateSelfTest(in: selfTestFolder) }
        if let selfTestFolder, args.contains("--fixes-selftest") { return try fixesSelfTest(in: selfTestFolder) }
        if let selfTestFolder, args.contains("--playback-selftest") { return try await playbackSelfTest(in: selfTestFolder) }
        if let selfTestFolder, args.contains("--mcp-selftest") {
            try agentsSelfTest(in: selfTestFolder)
            return try await connectSelfTest(in: selfTestFolder)
        }
        if let selfTestFolder { return try anonymizeSelfTest(in: selfTestFolder) }
        // Try a Sample's audio, made with this Mac's voices: `--sample out.caf [--language sv]`.
        if let out = value("--sample") {
            return try await Sample.write(language: value("--language") ?? UserDefaults.standard.string(forKey: "language") ?? "sv", to: URL(fileURLWithPath: out))
        }
        if args.contains("--list-microphones") {
            for device in Microphone.devices { print("\(device.uniqueID)\t\(device.localizedName)") }
            return
        }
        if let seconds = value("--record").flatMap(Double.init) {
            let mic = Microphone.shared
            let computerAudio = args.contains("--computer-audio")
            if computerAudio, ComputerAudio.refused { throw Failure.callAudioRefused }
            try await mic.open(deviceID: value("--microphone") ?? "")
            let url = try await mic.record(to: value("--out").map(URL.init(fileURLWithPath:)), computerAudio: computerAudio)
            var loudest: Float = -160
            var computerLoudest: Float = -160
            for _ in 0..<Int(seconds * 10) {
                try await Task.sleep(for: .seconds(0.1))
                loudest = max(loudest, mic.level ?? -160)
                computerLoudest = max(computerLoudest, mic.computerLevel ?? -160)
            }
            let problem = await mic.stopRecording()
            mic.close()
            if let problem { FileHandle.standardError.write(Data("\(problem.localizedDescription)\n".utf8)) }
            print("\(url.path)\nmicrophone: \(mic.deviceName)\nloudest level: \(Int(loudest)) dBFS")
            if computerAudio { print("computer audio loudest level: \(Int(computerLoudest)) dBFS") }
            return
        }
        guard let path = value("--transcribe") else { throw Failure("usage: Transcript --transcribe <file> [--language sv] [--model name] [--speakers N] [--vocabulary \"a, b\"] [--context \"…\"] [--summarize] [--anonymize] [--suggest] [--notes folder] [--out file.md]") }
        let defaults = UserDefaults.standard
        let file = URL(fileURLWithPath: path)
        var md: String
        if file.pathExtension.lowercased() == "md" {
            md = try String(contentsOf: file, encoding: .utf8)
        } else {
            md = try await transcribe(file, value: value)
        }
        if args.contains("--suggest") {
            let saved = Transcript.parse(markdown: md)
            let fixes = try await Engine.suggestFixes(
                saved.turns.map(\.text), terms: value("--vocabulary").map(Vocabulary.terms) ?? ProjectStore.shared.vocabularyTerms,
                context: saved.context, language: Language.code(english: saved.language), model: defaults.string(forKey: "ollamaModel") ?? "")
            FileHandle.standardError.write(Data("suggested fixes: \(fixes.count)\n".utf8))
            for fix in fixes { FileHandle.standardError.write(Data("\(fix.heard) → \(fix.term)\n".utf8)) }
        }
        if args.contains("--anonymize") {
            let saved = Transcript.parse(markdown: md)
            let people = try await Engine.detectPeople(
                in: Anonymizer.text(of: saved), known: Anonymizer.known(in: saved), model: defaults.string(forKey: "ollamaModel") ?? "")
            for person in people { FileHandle.standardError.write(Data("\(person.label): \(person.forms.joined(separator: ", "))\n".utf8)) }
            let anonymous = Anonymizer.anonymize(saved, people: people)
            md = Transcript.markdown(anonymous)
            let leftovers = Anonymizer.wordsToCheck(in: Anonymizer.text(of: anonymous), people: people)
            if !leftovers.isEmpty { FileHandle.standardError.write(Data("check these words: \(leftovers.map(\.word).joined(separator: ", "))\n".utf8)) }
        }
        if let notes = value("--notes") {
            var saved = Transcript.parse(markdown: md)
            // A library file names its own note in the app's notes folder, not one in this folder.
            saved.notesCopy = nil
            let date = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
            let folder = URL(fileURLWithPath: notes)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let duration = saved.recording.flatMap { AppModel.duration(of: URL(fileURLWithPath: $0)) }
            // A note of the same name already there gets a number, as in the app (#44).
            let note = try NotesFolder.write(saved, to: folder, date: date, duration: duration).name
            FileHandle.standardError.write(Data("note: \(folder.appending(path: note).path)\n".utf8))
        }
        if let out = value("--out") {
            try md.write(toFile: out, atomically: true, encoding: .utf8)
        } else {
            print(md)
        }
    }

    private static func transcribe(_ file: URL, value: (String) -> String?) async throws -> String {
        let defaults = UserDefaults.standard
        let chosen = value("--language") ?? defaults.string(forKey: "language") ?? "sv"
        let started = Date()
        let vocabulary = value("--vocabulary").map(Vocabulary.terms) ?? ProjectStore.shared.vocabularyTerms
        let context = value("--context") ?? ""
        let (turns, language) = try await Engine.transcribe(
            file: file, language: chosen,
            model: value("--model") ?? defaults.string(forKey: "whisperModel") ?? "",
            speakers: value("--speakers").flatMap(Int.init),
            vocabulary: vocabulary, context: context,
            progress: { FileHandle.standardError.write(Data("\($0.line)\n".utf8)) })
        FileHandle.standardError.write(Data("transcribed in \(Int(Date().timeIntervalSince(started))) s\n".utf8))
        var summary = ""
        // Optional (S47-D4): without Ollama the transcript is still written, and the reason goes to stderr.
        if CommandLine.arguments.contains("--summarize") {
            do {
                summary = try await Engine.chat(
                    prompt: Transcript.summaryPrompt(transcript: Transcript.plain(turns), language: Language.english(language),
                                                    terms: vocabulary, context: context),
                    model: defaults.string(forKey: "ollamaModel") ?? "")
            } catch {
                FileHandle.standardError.write(Data("no summary: \(error.localizedDescription)\n".utf8))
            }
        }
        return Transcript.markdown(
            title: file.deletingPathExtension().lastPathComponent,
            language: Language.english(language) ?? "Detected automatically", recording: file.path,
            context: context, turns: turns, summary: summary)
    }

    /// S50-D4: the move on a made-up library in a temporary folder, and on throwaway settings stores; that a test copy has a folder of
    /// its own; and the folder this copy's own launch uses, by its path alone: nothing in it is read or written.
    private static func migrateSelfTest(in dir: URL) throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
        }
        let manager = FileManager.default
        let old = dir.appending(path: DataMove.oldName), new = dir.appending(path: AppInfo.name + "-new")
        let staging = dir.appending(path: ".\(new.lastPathComponent)-moving")
        let oldDomain = "transcript-selftest-old-\(UUID())", newDomain = "transcript-selftest-new-\(UUID())"
        let defaults = UserDefaults.standard
        defer {
            try? manager.removeItem(at: dir)
            // Emptied stores leave empty files behind.
            for domain in [oldDomain, newDomain] {
                defaults.removePersistentDomain(forName: domain)
                CFPreferencesAppSynchronize(domain as CFString)
                try? manager.removeItem(at: URL.libraryDirectory.appending(path: "Preferences/\(domain).plist"))
            }
        }
        try fact("isolated: a temporary folder", dir.path.hasPrefix(manager.temporaryDirectory.path) && !old.path.contains("Application Support"))
        let files = ["Recordings/2026-12-01 Möte.caf": 48_000, "Recordings/2026-12-01 Möte.md": 900, "Models/kb-whisper-large.bin": 70_000,
                     "silero-vad.bin": 2_000, ".hidden": 1]
        for (path, size) in files {
            let url = old.appending(path: path)
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 7, count: size).write(to: url)
        }
        let before = try DataMove.sizes(in: old)
        try fact("made: \(before.count) files in the old folder", before.count == files.count)

        // A test copy, and a binary outside an app: a folder of its own, whichever of the owner's are there. Nothing is copied.
        let testID = "com.example.app.run", itsOwn = dir.appending(path: new.lastPathComponent + "-run")
        func testCopyIsApart() throws -> Bool {
            let there = try manager.contentsOfDirectory(atPath: dir.path).sorted()
            return try [testID, nil].allSatisfy { DataMove.launch(in: dir, name: new.lastPathComponent, bundleID: $0, headless: false).folder == itsOwn }
                && manager.contentsOfDirectory(atPath: dir.path).sorted() == there && !manager.fileExists(atPath: itsOwn.path)
        }
        try fact("the test copy: a folder of its own, the old folder not moved", try testCopyIsApart() && !manager.fileExists(atPath: new.path))
        let testCopy = DataMove.launch(in: dir, name: new.lastPathComponent, bundleID: testID, headless: false)
        let shared = testCopy.installedApp.map(ModelFolders.sharedFolder)
        try fact("the test copy: finds the models under the old name before the move", shared == old
                 && ModelFolders(own: testCopy.folder, shared: shared).installed == ["kb-whisper-large"])
        // The real launch of the copy that runs this: the same for a window, a headless run and the agent server.
        let launch = DataMove.atLaunch, isTestCopy = FolderMove.isTestCopy(bundleID: Bundle.main.bundleIdentifier)
        try fact("this copy: its data is in \(Projects.shown(launch.folder.path))", isTestCopy
                 ? launch.folder == .applicationSupportDirectory.appending(path: AppInfo.name + "-run") && launch.installedApp != nil
                 : launch.installedApp == nil)
        // A headless run of the owner's app moves nothing and reads the old folder until the app has moved it.
        let headless = DataMove.launch(in: dir, name: new.lastPathComponent, bundleID: "com.example.app", headless: true)
        try fact("a headless run: uses the old folder, makes no new one", headless.folder == old && headless.installedApp == nil && !manager.fileExists(atPath: new.path))

        // A failure part way: one file cannot be read, so the copy stops.
        let locked = old.appending(path: "Recordings/2026-12-01 Möte.md")
        try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        let failed = DataMove.folder(old: old, new: new, mayMove: true)
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path)
        try fact("failure part way: the old folder kept and used, one alert", failed.folder == old && failed.failure?.failureReason != nil
                 && !manager.fileExists(atPath: new.path) && !manager.fileExists(atPath: staging.path) && (try DataMove.sizes(in: old)) == before)

        // An empty new folder (made by hand, say) does not stop the move.
        try manager.createDirectory(at: new, withIntermediateDirectories: true)
        let moved = DataMove.launch(in: dir, name: new.lastPathComponent, bundleID: "com.example.app", headless: false)
        let after = try DataMove.sizes(in: new)
        try fact("copied: \(after.count) files in the new folder", after.keys.sorted() == before.keys.sorted())
        try fact("checked: every file at its size", FolderMove.mismatch(original: before, copy: after) == nil)
        try fact("switched: the new folder is used", moved.folder == new && moved.failure == nil && !manager.fileExists(atPath: staging.path))
        try fact("old folder kept: every file, unchanged", (try DataMove.sizes(in: old)) == before)
        try fact("the test copy: still its own folder after the move, the models under the new name", try testCopyIsApart()
                 && testCopy.installedApp.map(ModelFolders.sharedFolder) == new)

        try manager.removeItem(at: new.appending(path: "silero-vad.bin"))
        let again = DataMove.folder(old: old, new: new, mayMove: true)
        try fact("second run does nothing: the new folder used as it is", again.folder == new && again.failure == nil
                 && !manager.fileExists(atPath: new.appending(path: "silero-vad.bin").path))

        defaults.setPersistentDomain(["language": "sv", "ollamaModel": "gemma4:12b", "onboarded": true], forName: oldDomain)
        try fact("settings: copied into the empty new store", DataMove.copySettings(from: oldDomain, to: defaults, domain: newDomain)
                 && defaults.persistentDomain(forName: newDomain)?["ollamaModel"] as? String == "gemma4:12b")
        try fact("settings: the old store kept", defaults.persistentDomain(forName: oldDomain)?.count == 3)
        defaults.setPersistentDomain(["language": "en"], forName: newDomain)
        try fact("settings: a second run does nothing", !DataMove.copySettings(from: oldDomain, to: defaults, domain: newDomain)
                 && defaults.persistentDomain(forName: newDomain)?["language"] as? String == "en")
    }

    static var servesAgents: Bool { CommandLine.arguments.contains("--mcp") }

    /// `--mcp`: the settings are read again for every message, so a change in Settings counts at the agent's next call.
    /// Stdout carries replies only: anything else there breaks the client.
    nonisolated static func serveAgents() -> Never {
        let library = Engine.support.appending(path: "Recordings").path
        let server = AgentServer(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1") {
            // The app writes the settings from another process: read them from disk, not this process's cache.
            CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
            return Projects.load(.standard, library: library, offLimits: DataMove.atLaunch.offLimits).list
        }
        server.serve(read: { FileHandle.standardInput.availableData }, write: { FileHandle.standardOutput.write($0) })
        exit(0)
    }

    /// `--mcp` on temporary projects: no access, anonymized copies only, full access, a folder that is gone.
    private static func agentsSelfTest(in dir: URL) throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
        }
        let manager = FileManager.default
        try fact("isolated: a temporary library", dir.path.hasPrefix(manager.temporaryDirectory.path))
        defer { try? manager.removeItem(at: dir) }
        func folder(_ name: String) throws -> URL {
            let url = dir.appending(path: name)
            try manager.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        func write(_ base: String, in folder: URL, marked: Bool? = nil) throws {
            try Transcript.markdown(title: base, language: "Swedish", turns: [Turn(speaker: "Anna", start: 0, text: "Hej.", starred: true)],
                                    summary: "- Budget.", anonymized: marked ?? base.hasSuffix(Anonymizer.copySuffix))
                .write(to: folder.appending(path: base + ".md"), atomically: true, encoding: .utf8)
        }
        let secret = try folder("Hemligt"), shared = try folder("Nordlykt"), own = try folder("Eget")
        try write("Lönesamtal", in: secret)
        try write("Kickoff", in: shared)
        try write("Kickoff" + Anonymizer.copySuffix, in: shared)
        // An original renamed as a copy, without Anonymize's mark: under anonymized only it is neither listed nor found.
        try write("Avtal" + Anonymizer.copySuffix, in: shared, marked: false)
        try write("Veckomöte", in: own)
        try write("Veckomöte" + Anonymizer.copySuffix, in: own)
        let projects = [
            Project(name: "Hemligt", folder: secret.path),
            Project(name: "Nordlykt", folder: shared.path, agents: .init(enabled: true)),
            Project(name: "Eget", folder: own.path, agents: .init(enabled: true, anonymizedOnly: false)),
            Project(name: "Borta", folder: dir.appending(path: "Borta").path, agents: .init(enabled: true)),
        ]
        // read_transcript (#180): the original under full access, and the original under anonymized only by its would-be id.
        func readCall(_ id: Int, _ transcript: String) -> String {
            #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"name":"read_transcript","arguments":{"id":"\#(transcript)","part":"turns"}}}"#
        }
        let read = [readCall(7, AgentServer.id(project: projects[2].id, file: "Veckomöte.md")),
                    readCall(8, AgentServer.id(project: projects[1].id, file: "Kickoff.md")),
                    // search_transcripts (#181): in every project, as the library folds it.
                    #"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"search_transcripts","arguments":{"query":"HEJ"}}}"#]
        let session = [
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"selftest","version":"1"}}}"#,
            #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#,
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_transcripts","arguments":{}}}"#,
            #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"list_transcripts","arguments":{"project":"Hemligt"}}}"#,
            #"{"jsonrpc":"2.0","id":5,"method":"resources/list"}"#,
            #"{"jsonrpc":"2.0","id":6,"method":"ping"}"#,
        ] + read
        let input = Pipe()
        input.fileHandleForWriting.write(Data(session.joined(separator: "\n").utf8))
        try input.fileHandleForWriting.close()
        var output = Data()
        AgentServer { projects }.serve(read: { input.fileHandleForReading.availableData }, write: { output.append($0) })

        let lines = String(decoding: output, as: UTF8.self).split(separator: "\n").map(String.init)
        let replies = lines.compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        try fact("one reply per request, none for the notification: \(lines.count)", lines.count == session.count - 1 && replies.count == lines.count)
        func reply(_ id: Int) -> [String: Any] { replies.first { $0["id"] as? Int == id } ?? [:] }
        func result(_ id: Int) -> [String: Any] { reply(id)["result"] as? [String: Any] ?? [:] }
        func text(_ id: Int) -> String { (result(id)["content"] as? [[String: Any]])?.first?["text"] as? String ?? "" }
        try fact("initialize: protocol 2025-06-18", result(1)["protocolVersion"] as? String == "2025-06-18")
        let tools = (result(2)["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        try fact("tools: \(tools.joined(separator: ", "))", tools == ["list_transcripts", "read_transcript", "search_transcripts"])
        let listed = (try? JSONSerialization.jsonObject(with: Data(text(3).utf8))) as? [String: Any] ?? [:]
        let rows = (listed["transcripts"] as? [[String: Any]] ?? []).map { "\($0["project"] as? String ?? "") \($0["kind"] as? String ?? "")" }.sorted()
        try fact("anonymized only: the copy, not the original or one renamed as a copy", rows.filter { $0.hasPrefix("Nordlykt") } == ["Nordlykt anonymized copy"])
        try fact("full access: the original and the copy, marked", rows.filter { $0.hasPrefix("Eget") } == ["Eget anonymized copy", "Eget original"])
        try fact("access off: not there", !lines.joined().contains("Lönesamtal") && !text(3).contains("Hemligt"))
        try fact("access off: not found by name", result(4)["isError"] as? Bool == true && text(4).hasPrefix("not found"))
        try fact("missing folder: said as such", (listed["unavailable"] as? [[String: Any]])?.first?["project"] as? String == "Borta")
        try fact("no folder path", !lines.joined().contains(dir.path))
        try fact("unknown method: method not found", (reply(5)["error"] as? [String: Any])?["code"] as? Int == -32601)
        try fact("ping: answered", reply(6)["result"] != nil)
        let turns = ((try? JSONSerialization.jsonObject(with: Data(text(7).utf8))) as? [String: Any])?["turns"] as? [[String: Any]] ?? []
        try fact("read: turn 1 of the original, with speaker and time",
                 turns.count == 1 && turns[0]["turn"] as? Int == 1 && turns[0]["speaker"] as? String == "Anna" && turns[0]["start"] as? String == "0:00")
        try fact("read: an original under anonymized only is a permission error",
                 result(8)["isError"] as? Bool == true && text(8).hasPrefix("permission:") && !text(8).contains("Kickoff"))
        let hits = (((try? JSONSerialization.jsonObject(with: Data(text(9).utf8))) as? [String: Any])?["hits"] as? [[String: Any]] ?? [])
            .map { "\($0["project"] as? String ?? "") \($0["kind"] as? String ?? "") \($0["turn"] as? Int ?? 0)" }.sorted()
        try fact("search: a turn in each transcript agents may read, and nowhere else",
                 hits == ["Eget anonymized copy 1", "Eget original 1", "Nordlykt anonymized copy 1"])
    }

    /// Connect and Disconnect as the keys do them in a test copy: a made-up real home keeps every byte.
    private static func connectSelfTest(in dir: URL) async throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
        }
        let manager = FileManager.default, real = dir.appending(path: "Home"), stub = dir.appending(path: "claude")
        defer { try? manager.removeItem(at: dir) }
        let home = AgentHome(real: real, support: dir.appending(path: "Support"), bundleID: "com.example.app.run"), gone = "/gone/Transcript"
        for app in AgentApp.all { try app.connect(home: real, binary: gone) }
        try ClaudeConnection.connectDesktop(config: ClaudeConnection.desktopConfig(home: real), binary: gone)
        try Data("{}".utf8).write(to: ClaudeConnection.codeConfig(home: real))
        func files() throws -> [String: Data?] {
            try DataMove.sizes(in: real).reduce(into: [:]) { $0[$1.key] = manager.contents(atPath: real.appending(path: $1.key).path) }
        }
        let before = try files(), codeConfig = ClaudeConnection.codeConfig(home: home.settings)
        // Writes its arguments where Claude Code keeps its config, and only in this test's folder.
        try Data("""
            #!/bin/sh
            [ "$CLAUDE_CONFIG_DIR" = "\(home.settings.path)" ] && echo "$*" > "$CLAUDE_CONFIG_DIR/.claude.json"
            """.utf8).write(to: stub)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
        // `announce` asks it for the key window: there is none.
        _ = NSApplication.shared
        let apps = ConnectApps(home: home), links = ClaudeLinks(home: home), binary = AgentSetup.binary
        links.claude = .init(path: stub.path, searchPath: "/bin:/usr/bin")

        for app in AgentApp.all { apps.connect(app) }
        for client in [ClaudeLinks.Client.code, .desktop] { await links.connect(client) }
        try fact("a test copy's Connect: every app, in its own folder", links.code.connected && links.desktop.connected
                 && AgentApp.all.allSatisfy { apps[$0].connected && (try? $0.state(home: home.settings, binary: binary)) == .connected }
                 && ClaudeConnection.desktopState(config: ClaudeConnection.desktopConfig(home: home.settings), binary: binary) == .connected
                 && String(contentsOf: codeConfig, encoding: .utf8) == ClaudeConnection.codeAdd(binary: binary).joined(separator: " ") + "\n")
        for app in AgentApp.all { apps.disconnect(app) }
        for client in [ClaudeLinks.Client.code, .desktop] { await links.disconnect(client) }
        try fact("a test copy's Disconnect: every app, in its own folder", !links.code.connected && !links.desktop.connected
                 && AgentApp.all.allSatisfy { !apps[$0].connected && (try? $0.state(home: home.settings, binary: binary)) == .notConnected }
                 && String(contentsOf: codeConfig, encoding: .utf8) == ClaudeConnection.codeRemove.joined(separator: " ") + "\n")
        try fact("a test copy's Connect and Disconnect: the real settings as they were", try files() == before && before.count == AgentApp.all.count + 2)
        // This launch's own home, by its path alone.
        try fact("this copy's AI app settings: \(Projects.shown(AgentHome.atLaunch.settings.path))",
                 (AgentHome.atLaunch.settings == AgentHome.atLaunch.real) == !FolderMove.isTestCopy(bundleID: Bundle.main.bundleIdentifier))
    }

    /// Projects (S56) on temporary folders: a new title names the files, Move to Project moves them, and a project's new folder takes
    /// its recordings along; each project's vocabulary is what its runs get (#174). The projects are the self-test's own, never saved.
    private static func projectsSelfTest(in dir: URL) async throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
        }
        let manager = FileManager.default, library = dir.appending(path: "Recordings")
        let defaults = UserDefaults.standard
        defaults.setVolatileDomain(defaults.volatileDomain(forName: UserDefaults.argumentDomain).merging(["notesEnabled": false, "language": "sv"]) { $1 },
                                   forName: UserDefaults.argumentDomain)
        try fact("isolated: a temporary library", AppModel.folder == library && library.path.hasPrefix(manager.temporaryDirectory.path)
                 && ProjectStore.shared.isolated)
        defer { try? manager.removeItem(at: dir) }
        let other = dir.appending(path: "Other"), moved = dir.appending(path: "Moved")
        try manager.createDirectory(at: library, withIntermediateDirectories: true)
        try manager.createDirectory(at: other, withIntermediateDirectories: true)
        let audio = library.appending(path: "Recording 2026-12-12 10.12.00.wav")
        try Engine.writeWAV([Float](repeating: 0, count: 16_000), to: audio)
        let files = { (folder: URL) in (try? manager.contentsOfDirectory(atPath: folder.path))?.sorted() ?? [] }
        let recording = { (md: URL) in (try? String(contentsOf: md, encoding: .utf8)).flatMap { Transcript.parse(markdown: $0).recording } }

        let model = AppModel()
        model.open(audio)
        model.turns = [Turn(speaker: "Speaker 1", start: 0, text: "Hej.")]
        model.title = "Kickoff med Nordlykt"
        model.saveTitle()
        let base = FileNames.base(date: .now, title: "Kickoff med Nordlykt", taken: [])
        try fact("renamed: \(files(library))", files(library) == [base + ".md", base + ".wav"] && model.error == nil)
        try fact("renamed: the transcript names the recording's new path", recording(library.appending(path: base + ".md")) == library.appending(path: base + ".wav").path)
        model.title = "kickoff med nordlykt"
        model.saveTitle()
        let lower = FileNames.base(date: .now, title: "kickoff med nordlykt", taken: [])
        try fact("renamed, case only: \(files(library))", files(library) == [lower + ".md", lower + ".wav"] && model.error == nil)
        model.title = "Kickoff med Nordlykt"
        model.saveTitle()

        var project: Project?
        try ProjectStore.shared.change { project = try $0.add(name: "Other", folder: other.path) }
        model.refreshLibrary()
        guard let item = model.library.first, let project else { throw Failure("not so: one recording in the library") }
        model.move(item, to: project.id)
        try fact("moved: \(files(other))", files(library).isEmpty && files(other) == [base + ".md", base + ".wav"] && model.error == nil)
        try fact("moved: the transcript names the recording's new path", recording(other.appending(path: base + ".md")) == other.appending(path: base + ".wav").path)

        model.setFolder(of: project.id, to: moved, move: true)
        try fact("new folder: \(files(moved))", files(other).isEmpty && files(moved) == [base + ".md", base + ".wav"] && model.error == nil
                 && ProjectStore.shared.projects.list.last?.folder == moved.path)
        try fact("new folder: the transcript names the recording's new path", recording(moved.appending(path: base + ".md")) == moved.appending(path: base + ".wav").path)

        let second = library.appending(path: "Recording 2026-12-12 11.00.00.wav")
        try Engine.writeWAV([Float](repeating: 0, count: 16_000), to: second)
        model.open(second)
        model.turns = [Turn(speaker: "Speaker 1", start: 0, text: "Hej igen.")]
        model.busy = true
        model.title = "Kickoff med Nordlykt"
        model.saveTitle()
        try fact("waits: the files keep their names during a run", files(library).contains(second.lastPathComponent))
        model.busy = false
        try fact("waits: renamed when the run ends, \(files(library))", files(library) == [base + ".md", base + ".wav"] && model.error == nil)
        model.refreshLibrary()
        guard let clash = model.library.first else { throw Failure("not so: the second recording in the library") }
        model.move(clash, to: project.id)
        try fact("moved, name taken: \(files(moved))", files(moved) == [base + " 2.md", base + " 2.wav", base + ".md", base + ".wav"] && model.error == nil
                 && recording(moved.appending(path: base + " 2.md")) == moved.appending(path: base + " 2.wav").path)

        let store = ProjectStore.shared, mine = store.current.id
        store.vocabulary = "Granplattformen"
        store.change { $0.setVocabulary(project.id, to: "Nordlykt\nAlva Lindqvist") }
        final class Heard { var prompt = "", run: [String]?, fixes: [String]? }
        let heard = Heard()
        AppModel.chat = { prompt, _ in heard.prompt = prompt; return "- Klart." }
        AppModel.hear = { _, _, _, _, vocabulary, _, _ in heard.run = vocabulary; return ([Turn(speaker: "Speaker 1", start: 0, text: "Hej.")], "sv") }
        AppModel.suggest = { _, terms, _, _ in heard.fixes = terms; return [] }
        // What a run hands to Whisper and the spelling pass, and what its suggested fixes then get.
        func run(_ file: URL) async throws -> (run: [String]?, fixes: [String]?) {
            (heard.run, heard.fixes) = (nil, nil)
            model.open(file)
            await model.transcribe()
            for _ in 0..<200 { if heard.fixes != nil { break }; try await Task.sleep(for: .milliseconds(10)) }
            return (heard.run, heard.fixes)
        }
        let third = library.appending(path: "Recording 2026-12-12 12.00.00.wav")
        try Engine.writeWAV([Float](repeating: 0, count: 16_000), to: third)
        let here = try await run(third)
        try fact("vocabulary: a run and its suggested fixes get the current project's terms", store.vocabularyTerms == ["Granplattformen"]
                 && here.run == ["Granplattformen"] && here.fixes == ["Granplattformen"])
        model.switchProject(to: project.id)
        model.open(moved.appending(path: base + ".md"))
        await model.summarize()
        try fact("vocabulary after Move to Project and a switch: that project's terms, in the summary too",
                 store.vocabularyTerms == ["Nordlykt", "Alva Lindqvist"] && heard.prompt.contains("Alva Lindqvist")
                 && !heard.prompt.contains("Granplattformen") && model.summary == "- Klart.")
        let there = try await run(moved.appending(path: base + ".wav"))
        try fact("vocabulary after Move to Project and a switch: Transcribe Again and its suggested fixes get that project's terms",
                 there.run == ["Nordlykt", "Alva Lindqvist"] && there.fixes == ["Nordlykt", "Alva Lindqvist"] && model.error == nil)
        model.switchProject(to: mine)
        try fact("vocabulary: switched back, its own terms again", store.vocabularyTerms == ["Granplattformen"]
                 && store.projects.list.first { $0.id == project.id }?.vocabulary == "Nordlykt\nAlva Lindqvist")

        // #175: Add to Vocabulary and its Undo go to one project's list, by id, and never to the old global setting.
        let legacy = defaults.object(forKey: "vocabulary") as? String
        let theirs = { store.projects.list.first { $0.id == project.id }?.vocabulary }
        let planning = [Turn(speaker: "Speaker 1", start: 0, text: "Vi möter nordlyckt i dag.")]
        try Transcript.markdown(title: "Planering", language: "Swedish", turns: planning, summary: "")
            .write(to: library.appending(path: "Planering.md"), atomically: true, encoding: .utf8)
        let undo = UndoManager()
        undo.groupsByEvent = false
        func step(_ action: () -> Void) { undo.beginUndoGrouping(); action(); undo.endUndoGrouping() }
        model.refreshLibrary()
        model.select("Planering")
        step { model.edit(at: 0, from: planning[0].text, to: "Vi möter Nordlykt i dag.", undoManager: undo) }
        try fact("add to vocabulary: offered, though another project's list has the word", model.canAddToVocabulary(store.vocabulary))
        step { model.addToVocabulary(undoManager: undo) }
        try fact("add to vocabulary: in the current project's list only", store.vocabulary == "Granplattformen\nNordlykt"
                 && theirs() == "Nordlykt\nAlva Lindqvist" && !model.canAddToVocabulary(store.vocabulary))
        model.switchProject(to: project.id)
        undo.undo()
        try fact("add to vocabulary undone after a switch: out of the first project's list", store.vocabulary == "Nordlykt\nAlva Lindqvist"
                 && store.projects.list.first { $0.id == mine }?.vocabulary == "Granplattformen")
        undo.redo()
        try fact("add to vocabulary redone after a switch: back in the first project's list",
                 store.projects.list.first { $0.id == mine }?.vocabulary == "Granplattformen\nNordlykt" && theirs() == "Nordlykt\nAlva Lindqvist")
        try fact("add to vocabulary: the old global setting untouched", defaults.object(forKey: "vocabulary") as? String == legacy)

        // A test copy: a made-up installed app's folder is refused for a project and for notes, before any file moves.
        let installed = dir.appending(path: "Installed app"), before = files(library)
        try manager.createDirectory(at: installed, withIntermediateDirectories: true)
        store.show(Projects(Project(name: "Mine", folder: library.path), offLimits: [installed.path]))
        for folder in [installed, installed.appending(path: "Recordings")] {
            model.error = nil
            model.setFolder(of: store.current.id, to: folder, move: true)
            try fact("the installed app's folder: refused, no file moved", store.current.folder == library.path && !before.isEmpty
                     && files(library) == before && files(installed).isEmpty && model.error?.recoverySuggestion?.contains("test copy") == true)
        }
        model.error = nil
        model.setNotes(of: store.current.id) { ($0.enabled, $0.folder) = (true, installed.path) }
        try fact("the installed app's folder: refused for notes", store.current.notes == .init() && model.error != nil)
        model.error = nil
        try await namedFirstSelfTest(in: dir)
        try await movedAfterStopSelfTest(in: dir)
    }

    /// A recording named before it is transcribed, in the emptied library under `dir`: the name goes with the file, through a run and a
    /// quit, to the transcript, its files and its note.
    private static func namedFirstSelfTest(in dir: URL) async throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: named first, \(text)") }
            print("named first, \(text)")
        }
        let manager = FileManager.default, library = dir.appending(path: "Recordings"), notes = dir.appending(path: "Named notes"), elsewhere = dir.appending(path: "Elsewhere")
        // The self-tests' own temporary library, emptied of what came before.
        guard AppModel.folder == library, library.path.hasPrefix(manager.temporaryDirectory.path) else { throw Failure("not so: named first, isolated") }
        try manager.removeItem(at: library)
        for folder in [library, notes, elsewhere] { try manager.createDirectory(at: folder, withIntermediateDirectories: true) }
        let store = ProjectStore.shared
        store.show(Projects(Project(name: "Named", folder: library.path)))
        // A self-test's notes settings are the arguments'.
        let defaults = UserDefaults.standard
        defaults.setVolatileDomain(defaults.volatileDomain(forName: UserDefaults.argumentDomain).merging(["notesEnabled": true, "notesFolder": notes.path]) { $1 },
                                   forName: UserDefaults.argumentDomain)
        let files = { (folder: URL) in (try? manager.contentsOfDirectory(atPath: folder.path))?.sorted() ?? [] }
        let saved = { (name: String) in (try? String(contentsOf: library.appending(path: name), encoding: .utf8)).map { Transcript.parse(markdown: $0) } }
        // Made on another day than today: the day and time are the recording's, not the rename's.
        let day = Date(timeIntervalSince1970: 1_765_530_720)
        func record(_ name: String, in folder: URL, seconds: Int = 1) throws -> URL {
            var url = folder.appending(path: name)
            try Engine.writeWAV([Float](repeating: 0, count: 16_000 * seconds), to: url)
            var values = URLResourceValues()
            values.creationDate = day
            try url.setResourceValues(values)
            return url
        }
        let named = { (title: String, number: Int) in String(Transcript.noteFileName(date: day, title: title, number: number).dropLast(3)) }
        let turns = [Turn(speaker: "Speaker 1", start: 0, text: "Hej.")]
        AppModel.hear = { _, _, _, _, _, _, _ in (turns, "sv") }
        AppModel.suggest = { _, _, _, _ in [] }
        let model = AppModel()
        func item(_ model: AppModel, _ title: String) throws -> LibraryItem {
            guard let item = model.library.first(where: { $0.displayTitle == title }) else { throw Failure("not so: named first, a row “\(title)”") }
            return item
        }

        func item(_ title: String) throws -> LibraryItem { try item(model, title) }

        // The page of a recording that has just stopped.
        let first = try record("Recording 2025-12-12 10.12.00.wav", in: library, seconds: 4)
        model.refreshLibrary()
        (model.recordingURL, model.recordingStarted) = (first, .now)
        await model.toggleRecording()
        model.play(from: 0)
        for _ in 0..<100 where model.currentTime < 0.3 { try await Task.sleep(for: .milliseconds(20)) }
        let opened = model.opened
        model.title = "Q1/Q2: plan"
        model.saveTitle()
        let slashed = named("Q1/Q2: plan", 1)
        try fact("the page: \(files(library))", files(library) == [slashed + ".wav"] && slashed.hasSuffix(" Q1-Q2- plan") && model.error == nil
                 && model.file?.lastPathComponent == slashed + ".wav" && model.selection == slashed && model.title == "Q1/Q2: plan")
        let at = model.currentTime
        for _ in 0..<100 where model.currentTime < at + 0.5 { try await Task.sleep(for: .milliseconds(20)) }
        try fact("playing goes on, on the same player", at > 0 && model.playing && model.currentTime >= at + 0.5 && model.opened == opened)
        model.seek(to: 3)
        model.play(from: 3)
        for _ in 0..<100 where model.currentTime < 3.3 { try await Task.sleep(for: .milliseconds(20)) }
        try fact("playing from another place after it", model.currentTime >= 3.3 && model.duration == 4)
        model.stop()
        try fact("the row: the title as typed, with the recording's day", try item("Q1/Q2: plan").date == day)

        // The row, from here on: `rename` is what its field gives.
        for typed in ["", " \n", "Q1/Q2: plan "] { model.rename(try item("Q1/Q2: plan"), to: typed) }
        try fact("no words or the same: nothing changed", files(library) == [slashed + ".wav"] && model.title == "Q1/Q2: plan" && model.error == nil)
        model.rename(try item("Q1/Q2: plan"), to: "kickoff")
        model.rename(try item("kickoff"), to: "Kickoff")
        try fact("case only: \(files(library))", files(library) == [named("Kickoff", 1) + ".wav"] && model.title == "Kickoff" && model.error == nil)

        // Another recording, not open: named where it lies, the open one as it was.
        _ = try record("Intervju.wav", in: library)
        model.refreshLibrary()
        model.context = "Alva"
        model.rename(try item("Intervju"), to: "KICKOFF")
        try fact("the name taken: a number, \(files(library))", files(library) == [named("KICKOFF", 2) + ".wav", named("Kickoff", 1) + ".wav"].sorted()
                 && model.title == "Kickoff" && model.context == "Alva" && model.error == nil)
        try fact("the name taken: both rows by their titles", try item("KICKOFF").id == named("KICKOFF", 2) && item("Kickoff").id == named("Kickoff", 1))

        // Transcribed: the transcript, both files and the note get it.
        await model.transcribe()
        let note = named("Kickoff", 1) + ".md"
        try fact("transcribed: \(files(library))", files(library) == [named("KICKOFF", 2) + ".wav", named("Kickoff", 1) + ".md", named("Kickoff", 1) + ".wav"].sorted()
                 && saved(note)?.title == "Kickoff" && saved(note)?.recording == model.file?.path && files(notes) == [note] && model.error == nil)
        try fact("transcribed: the row's title, day and time", try item("Kickoff").date == day && item("Kickoff").markdown != nil)

        // Named while it runs; the app quits before the run ends, and a new one opens the library.
        let third = try record("Recording 2025-12-12 11.00.00.wav", in: library)
        model.refreshLibrary()
        model.open(third)
        model.busy = true
        model.rename(try item(model.item?.displayTitle ?? ""), to: "Styrelsen")
        try fact("during a run: the title at once, the file as it was", try item("Styrelsen").audio?.lastPathComponent == third.lastPathComponent && model.title == "Styrelsen")
        try fact("during a run: no other row", try !model.canRename(item("KICKOFF")) && model.canRename(item("Styrelsen")))
        let next = AppModel()
        next.refreshLibrary()
        next.open(third)
        try fact("after a quit: the title is there", next.title == "Styrelsen" && next.library.contains { $0.displayTitle == "Styrelsen" })
        await next.transcribe()
        let board = named("Styrelsen", 1)
        try fact("after a quit, transcribed: the files follow", files(library).filter { $0.contains("Styrelsen") } == [board + ".md", board + ".wav"]
                 && !files(library).contains(third.lastPathComponent) && saved(board + ".md")?.title == "Styrelsen"
                 && saved(board + ".md")?.recording == library.appending(path: board + ".wav").path && files(notes).contains(board + ".md") && next.error == nil)

        // Named while it runs, to the run's end.
        let fourth = try record("Recording 2025-12-12 12.00.00.wav", in: library)
        next.refreshLibrary()
        next.open(fourth)
        AppModel.hear = { _, _, _, _, _, _, _ in
            await MainActor.run { next.title = "Budget"; next.saveTitle() }
            return (turns, "sv")
        }
        await next.transcribe()
        let budget = named("Budget", 1)
        try fact("during a run, to its end: the files follow", files(library).filter { $0.contains("Budget") } == [budget + ".md", budget + ".wav"]
                 && !files(library).contains(fourth.lastPathComponent) && saved(budget + ".md")?.title == "Budget" && files(notes).contains(budget + ".md") && next.error == nil)
        AppModel.hear = { _, _, _, _, _, _, _ in (turns, "sv") }

        // A file from elsewhere keeps its name and place; its transcript gets the title.
        let outside = try record("Telefonsamtal.wav", in: elsewhere)
        next.open(outside)
        next.title = "Samtal med Nordlykt"
        next.saveTitle()
        try fact("a file from elsewhere: not renamed", files(elsewhere) == ["Telefonsamtal.wav"] && RecordingTitle.read(outside) == nil && next.title == "Samtal med Nordlykt")
        await next.transcribe()
        let call = files(library).filter { $0.contains("Samtal med Nordlykt") }
        try fact("a file from elsewhere, transcribed: \(call)", call.count == 1 && saved(call[0])?.title == "Samtal med Nordlykt"
                 && saved(call[0])?.recording == outside.path && files(elsewhere) == ["Telefonsamtal.wav"] && !files(library).contains("Telefonsamtal.md") && next.error == nil)

        // Named while it runs, a file from elsewhere: only its transcript's file follows.
        let outside2 = try record("Lunch.wav", in: elsewhere)
        next.open(outside2)
        AppModel.hear = { _, _, _, _, _, _, _ in
            await MainActor.run { next.title = "Lunch med Alva"; next.saveTitle() }
            return (turns, "sv")
        }
        await next.transcribe()
        try fact("a file from elsewhere, during a run: its transcript follows", files(library).contains { $0.contains("Lunch med Alva") }
                 && !files(library).contains("Lunch.md") && files(elsewhere) == ["Lunch.wav", "Telefonsamtal.wav"] && next.error == nil)

        // Stopped or failed with an edit under way in the page's field: empty keeps the old title, on disk too.
        let fifth = try record("Recording 2025-12-12 13.00.00.wav", in: library)
        next.refreshLibrary()
        next.open(fifth)
        next.title = "Planering"
        next.saveTitle()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PageTitle(style: .displayTitle).environment(next))
        window.contentView?.layoutSubtreeIfNeeded()
        AppModel.hear = { _, _, _, _, _, _, _ in
            try await MainActor.run {
                guard let field = window.contentView.flatMap({ InPlaceField.field(showing: "Planering", in: $0) }) else { throw Failure("not so: named first, a field") }
                window.makeFirstResponder(field)
            }
            try await Task.sleep(for: .milliseconds(200))
            await MainActor.run { (window.firstResponder as? NSTextView)?.insertText("", replacementRange: NSRange(location: 0, length: 9)) }
            try await Task.sleep(for: .milliseconds(200))
            throw Failure(await MainActor.run { "typed: “\(next.title)”" })
        }
        await next.transcribe()
        window.contentView = nil
        try fact("a run that fails while the title is empty: the old one, \(next.error?.errorDescription ?? "")", next.title == "Planering"
                 && next.file?.lastPathComponent == named("Planering", 1) + ".wav" && next.file.flatMap(RecordingTitle.read) == "Planering")
        next.error = nil

        // Another transcript's summary is being written when the run ends, and the owner opens a third.
        AppModel.hear = { _, _, _, _, _, _, _ in
            await MainActor.run { next.title = "Retro"; next.saveTitle() }
            return (turns, "sv")
        }
        next.summarizingURL = library.appending(path: budget + ".md")
        await next.transcribe()
        try fact("another summary under way: the files follow all the same", files(library).contains(named("Retro", 1) + ".md") && files(library).contains(named("Retro", 1) + ".wav"))
        next.summarizingURL = nil
        AppModel.hear = { _, _, _, _, _, _, _ in (turns, "sv") }

        // A row's field left open while another file's run began.
        next.open(outside)
        let page = next.markdownURL
        next.busy = true
        next.rename(try item(next, "Budget"), to: "Budget 2")
        try fact("another file's run: its page stays, and it says so", next.markdownURL == page && next.error != nil && files(library).contains(budget + ".md"))
        next.busy = false
        next.error = nil

        // The sample waiting for its model, named from its row while another is open.
        let sample = try record("Exempelmöte.wav", in: library)
        next.refreshLibrary()
        next.waitingSample = sample
        next.rename(try item(next, "Exempelmöte"), to: "Prov")
        try fact("the waiting sample: still the one that waits", next.waitingSample?.lastPathComponent == named("Prov", 1) + ".wav")
        next.waitingSample = nil

        // Gone from the folder before the title is given.
        let gone = try item(next, "KICKOFF"), before = files(library), title = next.title
        try manager.removeItem(at: library.appending(path: named("KICKOFF", 2) + ".wav"))
        next.refreshLibrary()
        next.rename(gone, to: "Borta")
        try fact("the file gone: said, nothing else changed", next.error != nil && files(library) == before.filter { $0 != named("KICKOFF", 2) + ".wav" }
                 && next.title == title)
    }

    /// A recording goes to another project right after Stop, in the same run of the app, also named first; one that still records stays.
    private static func movedAfterStopSelfTest(in dir: URL) async throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: just stopped, \(text)") }
            print("just stopped, \(text)")
        }
        let manager = FileManager.default, library = dir.appending(path: "Recordings"), other = dir.appending(path: "Moved after Stop")
        guard AppModel.folder == library, library.path.hasPrefix(manager.temporaryDirectory.path) else { throw Failure("not so: just stopped, isolated") }
        try manager.removeItem(at: library)
        for folder in [library, other] { try manager.createDirectory(at: folder, withIntermediateDirectories: true) }
        var project: Project?
        try ProjectStore.shared.change { project = try $0.add(name: "After Stop", folder: other.path) }
        guard let project else { throw Failure("not so: just stopped, a second project") }
        let files = { (folder: URL) in (try? manager.contentsOfDirectory(atPath: folder.path))?.sorted() ?? [] }
        let model = AppModel()
        // As Record leaves it: its file in the library, no microphone in use.
        func startRecording(_ name: String) throws -> LibraryItem {
            try Engine.writeWAV([Float](repeating: 0, count: 16_000), to: library.appending(path: name))
            model.refreshLibrary()
            guard let item = model.library.first(where: { $0.audio?.lastPathComponent == name }) else { throw Failure("not so: just stopped, a row “\(name)”") }
            (model.recordingURL, model.recordingStarted) = (item.audio, .now)
            return item
        }

        let first = "Recording 2025-12-12 10.12.00.wav"
        let running = try startRecording(first)
        model.move(running, to: project.id)
        try fact("still recording: it stays, \(files(library))", files(library) == [first] && files(other).isEmpty && model.stage(of: running) == .recording)
        await model.toggleRecording()
        guard let stopped = model.item else { throw Failure("not so: just stopped, its page is open") }
        model.move(stopped, to: project.id)
        try fact("moved: \(files(other))", files(library).isEmpty && files(other) == [first] && model.file == nil && model.library.isEmpty && model.error == nil)

        _ = try startRecording("Recording 2025-12-12 11.00.00.wav")
        await model.toggleRecording()
        model.title = "Kickoff"
        model.saveTitle()
        guard let named = model.item, let name = named.audio?.lastPathComponent else { throw Failure("not so: just stopped, the named one is open") }
        model.move(named, to: project.id)
        try fact("named, then moved: \(files(other))", name.contains("Kickoff") && files(library).isEmpty && files(other) == [name, first].sorted()
                 && RecordingTitle.read(other.appending(path: name)) == "Kickoff" && model.error == nil)

        // The next recording is locked again, and the one before it is not opened by its Stop.
        let third = "Recording 2025-12-12 12.00.00.wav", next = try startRecording(third)
        model.move(next, to: project.id)
        try fact("the next recording: it stays", files(library) == [third])
        await model.toggleRecording()
        try fact("the next recording: its own page opens", model.file?.lastPathComponent == third)
    }

    /// File › Try a Sample twice in a temporary library: the first adds one recording and transcribes it with two speakers, the second
    /// only opens it (S47-D6).
    private static func sampleSelfTest(in dir: URL) async throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
        }
        let manager = FileManager.default, library = dir.appending(path: "Recordings")
        try fact("isolated: a temporary library", AppModel.folder == library && library.path.hasPrefix(manager.temporaryDirectory.path))
        defer { try? manager.removeItem(at: dir) }
        let model = AppModel()
        await model.trySample()
        let files = { (try? manager.contentsOfDirectory(atPath: library.path))?.sorted() ?? [] }
        try fact("the sample: one recording and its transcript, \(files())", files().count == 2 && model.error == nil)
        try fact("transcribed: two speakers", Set(model.turns.map(\.speaker)).count == 2)
        // A Mac without Ollama (`TRANSCRIBE_NO_OLLAMA=1`, check.sh): the transcript arrives the same, no summary runs or waits, and
        // Summarize says what is missing in the summary's place, not in an alert.
        if Engine.ollamaHidden {
            try fact("no Ollama: no summary running, none written, no error", model.summarizingURL == nil && model.summary.isEmpty
                     && model.summaryError == nil)
            await model.checkSummaries()
            try fact("no Ollama: onboarding's summaries step says so", model.summaries == .noOllama)
            await model.summarize()
            try fact("no Ollama: Summarize says Ollama is not installed, in place", model.error == nil
                     && model.summaryError?.failureReason == Failure.ollamaMissing.failureReason)
        }
        await model.trySample()
        try fact("again: nothing added", files().count == 2)
    }

    /// Cancel in each phase of a run (`RunPhase`): nothing of the run is left, and the file is ready to transcribe again.
    private static func cancelSelfTest(_ audio: URL, in dir: URL) async throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
            fflush(stdout)
        }
        let manager = FileManager.default, library = dir.appending(path: "Recordings")
        let defaults = UserDefaults.standard
        defaults.setVolatileDomain(defaults.volatileDomain(forName: UserDefaults.argumentDomain).merging(["language": "sv"]) { $1 },
                                   forName: UserDefaults.argumentDomain)
        ProjectStore.shared.vocabulary = ""
        try fact("isolated: a temporary library", AppModel.folder == library && library.path.hasPrefix(manager.temporaryDirectory.path))
        try manager.createDirectory(at: library, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: dir) }
        // Twenty minutes of it, so reading the audio and whisper take long enough to be cancelled in.
        let samples = try Engine.readAudio(audio)
        let file = library.appending(path: "Recording at 10:12.wav")
        try Engine.writeWAV(Array([[Float]](repeating: samples, count: max(1, 1_200 * 16_000 / max(1, samples.count))).joined()), to: file)
        let bytes = try Data(contentsOf: file)
        let model = AppModel()
        model.open(file)

        /// Runs Transcribe, cancels it the first time `at` holds, and waits until it has stopped.
        func cancel(_ name: String, at: @escaping (RunPhase?) -> Bool) async throws {
            let run = Task { await model.transcribe() }
            // Yields, not sleeps: the main actor's jobs run in turn, so even the one turn of Starting is seen.
            let deadline = Date.now.addingTimeInterval(120)
            while !at(model.phase) {
                guard Date.now < deadline else { throw Failure("not so: \(name) reached") }
                await Task.yield()
            }
            let phase = model.phase, reached = at(phase), whisper = Engine.whisperPID.withLock { $0 }, started = Date()
            model.cancelTranscription()
            await run.value
            let after = Date().timeIntervalSince(started)
            try fact("\(name): cancelled at \(phase?.line ?? "nothing"), stopped in \(Int(after * 1000)) ms", reached)
            try fact("\(name): no whisper-cli left", Engine.whisperPID.withLock { $0 } == 0 && (whisper == 0 || kill(whisper, 0) != 0))
            try fact("\(name): no transcript, the audio unchanged",
                     try manager.contentsOfDirectory(atPath: library.path) == [file.lastPathComponent] && Data(contentsOf: file) == bytes)
            try fact("\(name): the file ready, no error", !model.busy && !model.transcribing && model.phase == nil && model.error == nil
                     && model.turns.isEmpty && model.file == file && model.showsStart)
        }
        try await cancel("starting", at: { $0 == .starting })
        try await cancel("reading audio", at: { $0 == .reading })
        // Auto-Detect first runs whisper-cli on its own to find the language (#115): cancel while that one runs.
        func language(_ code: String) {
            defaults.setVolatileDomain(defaults.volatileDomain(forName: UserDefaults.argumentDomain).merging(["language": code]) { $1 },
                                       forName: UserDefaults.argumentDomain)
        }
        language("auto")
        try await cancel("detecting the language", at: { $0 == .reading && Engine.whisperPID.withLock { $0 } != 0 })
        language("sv")
        try await cancel("transcribing", at: { phase in
            // In the middle: whisper has said how far it is, and the diarizer runs beside it.
            guard case .transcribing(let percent?) = phase else { return false }
            return percent > 0 && Engine.whisperPID.withLock { $0 } != 0
        })
    }

    /// A summary saves into the transcript it started from, also when another one was opened meanwhile (#62). The local model is
    /// replaced by one that answers when the test says so.
    private static func summarizeSelfTest(in dir: URL) async throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
        }
        let manager = FileManager.default, library = dir.appending(path: "Recordings")
        let defaults = UserDefaults.standard
        defaults.setVolatileDomain(defaults.volatileDomain(forName: UserDefaults.argumentDomain).merging(["notesEnabled": false, "language": "sv"]) { $1 },
                                   forName: UserDefaults.argumentDomain)
        try fact("isolated: a temporary library", AppModel.folder == library && library.path.hasPrefix(manager.temporaryDirectory.path))
        try manager.createDirectory(at: library, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: dir) }
        let first = library.appending(path: "Planering.md"), second = library.appending(path: "Budget.md")
        for (url, text) in [(first, "Vi planerar."), (second, "Vi räknar.")] {
            try Transcript.markdown(title: url.deletingPathExtension().lastPathComponent, language: "Swedish",
                                    turns: [Turn(speaker: "Anna", start: 0, text: text)], summary: "").write(to: url, atomically: true, encoding: .utf8)
        }
        func saved(_ url: URL) throws -> Transcript.Saved { Transcript.parse(markdown: try String(contentsOf: url, encoding: .utf8)) }
        final class Model { var answer: CheckedContinuation<String, Never>? }
        let local = Model()
        AppModel.chat = { _, _ in await withCheckedContinuation { local.answer = $0 } }
        let model = AppModel()
        model.refreshLibrary()
        /// Summarizes the open transcript; `meanwhile` runs while the model writes.
        func summarize(answer: String, meanwhile: () throws -> Void) async throws {
            local.answer = nil
            let run = Task { await model.summarize() }
            let deadline = Date.now.addingTimeInterval(10)
            while local.answer == nil {
                guard Date.now < deadline else { throw Failure("not so: the summary started") }
                await Task.yield()
            }
            try meanwhile()
            local.answer?.resume(returning: answer)
            await run.value
        }
        model.select("Planering")
        let before = try Data(contentsOf: second)
        try await summarize(answer: "- Planen är klar.") {
            try fact("summarizing: its row says so", model.library.first { $0.id == "Planering" }.map(model.stage) == .summarizing)
            model.select("Budget")
            try fact("another transcript opened meanwhile: its page is not summarizing", model.markdownURL?.lastPathComponent == "Budget.md" && !model.summarizing)
        }
        try fact("the summary in the transcript it started from", try saved(first).summary == "- Planen är klar."
                 && saved(first).turns == [Turn(speaker: "Anna", start: 0, text: "Vi planerar.")])
        try fact("the open transcript unchanged, on the page and on disk", model.summary.isEmpty && model.error == nil
                 && (try Data(contentsOf: second)) == before)
        try await summarize(answer: "- Budgeten räcker.") {}
        try fact("the open transcript: on the page and on disk", model.summary == "- Budgeten räcker." && (try saved(second).summary) == model.summary)
    }

    /// Playback's mix read back offline through the same tap: generated tones, never a recording.
    private static func playbackSelfTest(in dir: URL) async throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
        }
        let manager = FileManager.default
        try manager.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: dir) }
        // A tone on the left (the microphone), silence on the right (the call), as a recording with computer audio stores it.
        func write(_ name: String, channels: AVAudioChannelCount) throws -> URL {
            let url = dir.appending(path: name), frames: AVAudioFrameCount = 48_000
            let format = try AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: channels) ?? { throw Failure("not so: a format") }()
            let buffer = try AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) ?? { throw Failure("not so: a buffer") }()
            buffer.frameLength = frames
            for i in 0..<Int(frames) { buffer.floatChannelData![0][i] = 0.5 * sin(2 * .pi * 440 * Float(i) / 48_000) }
            var settings = format.settings
            settings[AVLinearPCMIsNonInterleaved] = false  // a file is interleaved; say so, or AVAudioFile logs it
            try AVAudioFile(forWriting: url, settings: settings).write(from: buffer)
            return url
        }
        let stereo = try write("stereo.caf", channels: 2), mono = try write("mono.caf", channels: 1)
        let before = try Data(contentsOf: stereo)
        let asset = AVURLAsset(url: stereo)
        let mix = await PlaybackMix.audioMix(for: asset)
        try fact("stereo: a mix", mix != nil)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: try await asset.loadTracks(withMediaType: .audio), audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000])
        output.audioMix = mix
        reader.add(output)
        guard reader.startReading() else { throw Failure("not so: reading \(reader.error?.localizedDescription ?? "")") }
        var power: (left: Float, right: Float) = (0, 0)
        while let sample = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sample) {
            let data = try block.dataBytes()
            data.withUnsafeBytes { raw in
                let lr = raw.bindMemory(to: Float.self)
                for i in Swift.stride(from: 0, to: lr.count - 1, by: 2) { power.left += lr[i] * lr[i]; power.right += lr[i + 1] * lr[i + 1] }
            }
        }
        let ratio = (power.right / max(power.left, .leastNonzeroMagnitude)).squareRoot(), expected = (1 - Stereo.playbackNear) / Stereo.playbackNear
        try fact("stereo: the left side heard in the right ear too, \(String(format: "%.2f", ratio)) as loud", abs(ratio - expected) < 0.02)
        try fact("stereo: the file unchanged", try Data(contentsOf: stereo) == before)
        try fact("mono: played as it is", await PlaybackMix.audioMix(for: AVURLAsset(url: mono)) == nil)
    }

    /// Learn from edits (#166) under Undo and Redo, and suggested fixes (#168) kept across a restart, in a temporary library and
    /// settings. Every name is made up.
    private static func fixesSelfTest(in dir: URL) throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
        }
        let manager = FileManager.default, library = dir.appending(path: "Recordings")
        let vocabulary = { ProjectStore.shared.vocabulary }
        defer { try? manager.removeItem(at: dir) }
        let store = try AppModel.pendingFixesFile ?? { throw Failure("not so: a store") }()
        try fact("isolated: a temporary library and store", AppModel.folder == library && store.path.hasPrefix(dir.path)
                 && dir.path.hasPrefix(manager.temporaryDirectory.path))
        try manager.createDirectory(at: library, withIntermediateDirectories: true)
        let url = library.appending(path: "Planering.md")
        let turns = [Turn(speaker: "Speaker 1", start: 0, text: "Vi möter nordlyckt i dag, nordlyckt är ny."),
                     Turn(speaker: "Speaker 2", start: 5, text: "Bra, nordlyckt och gran plattformen."),
                     Turn(speaker: "Speaker 1", start: 9, text: "Sedan budget.")]
        try Transcript.markdown(title: "Planering", language: "Swedish", turns: turns, summary: "").write(to: url, atomically: true, encoding: .utf8)
        let undo = UndoManager()
        undo.groupsByEvent = false
        func step(_ action: () -> Void) { undo.beginUndoGrouping(); action(); undo.endUndoGrouping() }
        var model = AppModel()
        model.refreshLibrary()
        model.select("Planering")
        step { model.edit(at: 0, from: turns[0].text, to: "Vi möter Nordlykt i dag, nordlyckt är ny.", undoManager: undo) }
        try fact("learn: the offer after the edit", model.currentOffer?.lesson.more == 2 && model.canAddToVocabulary(""))
        step { model.fixMore(undoManager: undo) }
        try fact("fix more: done, its key gone", model.turns[1].text == "Bra, Nordlykt och gran plattformen." && model.currentOffer?.lesson.more == 0)
        undo.undo()
        try fact("fix more undone: the offer as it was", model.turns[1].text == turns[1].text && model.currentOffer?.lesson.more == 2)
        undo.redo()
        try fact("fix more redone: its key gone again", model.turns[1].text == "Bra, Nordlykt och gran plattformen." && model.currentOffer?.lesson.more == 0)
        undo.undo()
        step { model.addToVocabulary(undoManager: undo) }
        try fact("add to vocabulary: added, its key gone", vocabulary() == "Nordlykt"
                 && !model.canAddToVocabulary(vocabulary()) && model.currentOffer?.lesson.more == 2)
        undo.undo()
        try fact("add to vocabulary undone: the offer as it was", vocabulary().isEmpty
                 && model.canAddToVocabulary("") && model.currentOffer?.lesson.more == 2)
        undo.redo()
        try fact("add to vocabulary redone: its key gone again", !model.canAddToVocabulary(vocabulary()))
        undo.undo()
        undo.undo()
        try fact("the edit undone: no offer", model.turns[0].text == turns[0].text && model.currentOffer == nil)

        // Suggested fixes, not reviewed, across a restart.
        let fixes = [SuggestedFix(heard: "nordlyckt", term: "Nordlykt", turns: [0, 1]), SuggestedFix(heard: "gran plattformen", term: "Granplattformen", turns: [1])]
        let markdown = try Data(contentsOf: url)
        guard let open = model.markdownURL else { throw Failure("not so: open") }
        model.fixes[open] = .found(fixes)
        model = AppModel()
        model.refreshLibrary()
        model.select("Planering")
        try fact("restart: the fixes back", model.suggested == fixes)
        try fact("restart: the transcript not rewritten", (try Data(contentsOf: url)) == markdown)
        model.title = "Planering Q4"
        model.saveTitle()
        guard let renamed = model.selection, renamed != "Planering" else { throw Failure("not so: renamed") }
        model = AppModel()
        model.refreshLibrary()
        model.select(renamed)
        try fact("renamed: the fixes follow", model.suggested == fixes)
        try Transcript.markdown(title: "Planering", language: "Swedish", turns: [Turn(speaker: "Speaker 1", start: 2, text: "Bra, nordlyckt och gran plattformen.")],
                                summary: "").write(to: url, atomically: true, encoding: .utf8)
        model = AppModel()
        model.refreshLibrary()
        model.select("Planering")
        try fact("another transcript at the old name: no fixes", model.suggested.isEmpty)
        model.select(renamed)
        step { model.edit(at: 1, from: turns[1].text, to: "Bra, nordlyckt och plattformen.", undoManager: undo) }
        model = AppModel()
        model.refreshLibrary()
        model.select(renamed)
        try fact("edited: a stale fix dropped", model.suggested == [fixes[0]])
        step { model.acceptFixes([], undoManager: undo) }
        model = AppModel()
        model.refreshLibrary()
        model.select(renamed)
        try fact("reviewed: gone", model.suggested.isEmpty && PendingFixes.read(store) == PendingFixes())
    }

    /// The two steps of Anonymize on a made-up transcript with names in every place a copy could leak them from.
    private static func anonymizeSelfTest(in dir: URL) throws {
        func fact(_ text: String, _ holds: Bool) throws {
            guard holds else { throw Failure("not so: \(text)") }
            print(text)
        }
        let manager = FileManager.default
        let library = dir.appending(path: "Recordings"), notes = dir.appending(path: "Notes"), audio = dir.appending(path: "Björn Wikander")
        // Read before every other setting, for this run only and never saved. Only anonymized: no note of the original.
        let defaults = UserDefaults.standard
        let settings: [String: Any] = ["notesFolder": notes.path, "notesEnabled": true, "notesAnonymizedOnly": true, "language": "sv"]
        defaults.setVolatileDomain(defaults.volatileDomain(forName: UserDefaults.argumentDomain).merging(settings) { $1 }, forName: UserDefaults.argumentDomain)
        // Before anything is written: the owner's library and notes folder are out of reach.
        try fact("isolated: a temporary library and notes folder", AppModel.folder == library
                 && library.path.hasPrefix(manager.temporaryDirectory.path) && !library.path.hasPrefix(Engine.support.path)
                 && defaults.string(forKey: "notesFolder") == notes.path && defaults.bool(forKey: "notesEnabled"))
        for folder in [library, notes, audio] { try manager.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer { try? manager.removeItem(at: dir) }

        let names = ["Björn", "Wikander", "Nora", "Ekström", "Ekverken"]
        let recording = audio.appending(path: "Nora Ekström.caf"), original = library.appending(path: "Samtal med Björn Wikander.md")
        // An empty file: a recording that is not there is dropped when the transcript opens.
        try Data().write(to: recording)
        try Transcript.markdown(
            title: "Björn Wikander och Nora", language: "Swedish", recording: recording.path,
            turns: [Turn(speaker: "Nora Ekström", start: 0, text: "Hej Björn, hur är det på Ekverken?", starred: true),
                    Turn(speaker: "Björn", start: 6, text: "Bra. Noras förslag och Wikanders svar är klara, sa Kerstin.", starred: true)],
            summary: "- Nora Ekström ringer Björn om Ekverkens avtal.").write(to: original, atomically: true, encoding: .utf8)
        try Transcript.markdown(title: "Budget", language: "Swedish", turns: [Turn(speaker: "Speaker 1", start: 0, text: "Hej.")], summary: "")
            .write(to: library.appending(path: "Budget.md"), atomically: true, encoding: .utf8)

        /// Every file in the library and the notes folder, with its bytes.
        func files() throws -> [String: Data] {
            try [library, notes].reduce(into: [:]) { files, folder in
                for file in try manager.contentsOfDirectory(atPath: folder.path) {
                    files["\(folder.lastPathComponent)/\(file)"] = try Data(contentsOf: folder.appending(path: file))
                }
            }
        }
        let model = AppModel()
        model.refreshLibrary()
        model.select("Samtal med Björn Wikander")
        let people = Anonymizer.labeled([
            Person(forms: ["Björn Wikander", "Björn", "Wikander"]), Person(forms: ["Nora Ekström", "Nora", "Ekström"]),
            Person(forms: ["Ekverken"], kind: .company),
        ], in: model.detectionText)
        let start = try files()

        guard let cancelled = model.prepare(people) else { throw Failure("not so: the made-up transcript opens") }
        try fact("to check: \(cancelled.leftovers.map(\.word).joined(separator: ", "))", cancelled.leftovers.map(\.word) == ["Kerstin", "Samtal"])
        try fact("to check: the place in the text", (cancelled.text as NSString).substring(from: cancelled.leftovers[0].first).hasPrefix("Kerstin."))
        try fact("cancel: no file in the library or the notes folder is new or changed", try files() == start && model.people.isEmpty)

        model.select("Budget")
        try fact("another transcript open: refused with an error, nothing written",
                 try !model.write(cancelled) && model.error != nil && files() == start && model.people.isEmpty)
        model.error = nil
        model.select("Samtal med Björn Wikander")

        guard let copy = model.prepare(people) else { throw Failure("not so: the transcript opens again") }
        let copyFile = "Samtal med Person A (anonymized).md"
        // A folder where the copy goes makes its write fail, after the mapping is saved.
        try manager.createDirectory(at: library.appending(path: copyFile), withIntermediateDirectories: false)
        let refused = !model.write(copy)
        try manager.removeItem(at: library.appending(path: copyFile))
        try fact("failed write: an error, no copy, no note, no mapping", try refused && model.error != nil && files() == start && model.people.isEmpty)
        model.error = nil

        try fact("save: done without an error", model.write(copy) && model.error == nil)
        let saved = try files()
        let new = saved.keys.filter { start[$0] == nil }.sorted()
        try fact("save: the copy and its note", new.count == 2 && new[0].hasPrefix("Notes/") && new[0].hasSuffix(" Person A och Person B.md") && new[1] == "Recordings/\(copyFile)")
        func text(_ file: String) -> String { String(decoding: saved[file] ?? Data(), as: UTF8.self) }
        try fact("save: the mapping in the original only", text("Recordings/Samtal med Björn Wikander.md").contains("## Anonymization")
                 && saved.filter { String(decoding: $0.value, as: UTF8.self).contains("## Anonymization") }.count == 1
                 && saved["Recordings/Budget.md"] == start["Recordings/Budget.md"])
        try fact("save: the copy as it was checked", Transcript.parse(markdown: text(new[1])).turns == copy.saved.turns
                 && text(new[1]).contains("- Notes copy: \(new[0].dropFirst("Notes/".count))"))
        for file in new {
            let whole = (file + "\n" + text(file)).lowercased()
            try fact("save: no name, recording or mapping in \(file)", whole.contains("## highlights") && whole.contains("kerstin")
                     && !names.contains { whole.contains($0.lowercased()) } && !whole.contains("recording:") && !whole.contains(".caf"))
        }
        try fact("save: the copy marked as Anonymize's in its file, the original not", Transcript.parse(markdown: text(new[1])).anonymized
                 && !Transcript.parse(markdown: text("Recordings/Samtal med Björn Wikander.md")).anonymized)
        // Agents tell a copy by its mark: an edit of the copy keeps it.
        model.select(String(copyFile.dropLast(3)))
        model.summary += "\n- Uppföljning."
        model.save()
        try fact("an edit of the copy: still marked", Transcript.parse(markdown: try String(contentsOf: library.appending(path: copyFile), encoding: .utf8)).anonymized)
        model.select("Samtal med Björn Wikander")
        func write(_ people: [Person]) -> Bool { model.prepare(people).map(model.write) == true }
        func notesCopy(_ file: String) throws -> String? {
            Transcript.parse(markdown: try String(contentsOf: library.appending(path: file), encoding: .utf8)).notesCopy
        }
        try fact("again: the same two files", try write(people) && Set(files().keys) == Set(saved.keys))

        // The first one's label is the second one's name, and the note's name has it.
        var pseudonyms = people
        (pseudonyms[0].label, pseudonyms[1].label) = ("Nora", "Anna")
        let pseudonymCopy = "Samtal med Nora (anonymized).md"
        let first = write(pseudonyms) && model.error == nil, pseudonymFiles = try Set(files().keys)
        try fact("again with a name as a label: the same two files, and the copy names its note", try first && write(pseudonyms) && model.error == nil
                 && Set(files().keys) == pseudonymFiles && notesCopy(pseudonymCopy)?.hasSuffix(" Nora och Anna.md") == true)

        // A note from before its title changed, named after someone who is not in the mapping.
        let note = new[0].dropFirst("Notes/".count), away = dir.appending(path: "Away")
        func renameNote() throws {
            let old = try String(contentsOf: library.appending(path: copyFile), encoding: .utf8)
            try old.replacing("- Notes copy: \(note)", with: "- Notes copy: 2026-01-02 Lena.md").write(to: library.appending(path: copyFile), atomically: true, encoding: .utf8)
            try manager.moveItem(at: notes.appending(path: note), to: notes.appending(path: "2026-01-02 Lena.md"))
        }
        func saysLost() -> Bool {
            defer { model.error = nil }
            return model.error?.recoverySuggestion?.contains("“2026-01-02 Lena.md”") == true
        }
        try renameNote()
        try manager.moveItem(at: notes, to: away)
        let written = write(people)
        try manager.moveItem(at: away, to: notes)
        try fact("no notes folder: the copy does not keep a note's unchecked name, and the error says so", try written && saysLost() && notesCopy(copyFile) == nil)
        try manager.removeItem(at: notes.appending(path: "2026-01-02 Lena.md"))
        try fact("the next time: a note of its own", try write(people) && model.error == nil && notesCopy(copyFile) == String(note))
        try renameNote()
        func setNotes(enabled: Bool) {
            defaults.setVolatileDomain(defaults.volatileDomain(forName: UserDefaults.argumentDomain).merging(["notesEnabled": enabled]) { $1 }, forName: UserDefaults.argumentDomain)
        }
        setNotes(enabled: false)
        let off = write(people)
        setNotes(enabled: true)
        try fact("notes off: the same", try off && saysLost() && notesCopy(copyFile) == nil)

        for name in ["Björn", "Nora"] {
            try Transcript.markdown(title: "Intervju", language: "Swedish", turns: [Turn(speaker: name, start: 0, text: "Hej.")], summary: "")
                .write(to: library.appending(path: "Intervju \(name).md"), atomically: true, encoding: .utf8)
        }
        model.refreshLibrary()
        model.select("Intervju Björn")
        let björn = [Person(label: "Person A", forms: ["Björn"])]
        try fact("the first of two: saved", write(björn) && model.error == nil)
        let one = try files()
        model.select("Intervju Nora")
        for label in ["Person A", "person a"] {
            let refused = !write([Person(label: label, forms: ["Nora"])]), message = model.error?.errorDescription ?? ""
            model.error = nil
            try fact("the second with the same label, \(label): refused with an error without a name, nothing written", try refused
                     && message.contains("Intervju \(label)") && !message.contains("Nora") && !message.contains("Björn") && files() == one && model.people.isEmpty)
        }
        try fact("the second with another label: saved", write([Person(label: "Person B", forms: ["Nora"])]) && model.error == nil)
        model.select("Intervju Björn")
        try fact("the first again: saved over its own copy", write(björn) && model.error == nil)

        model.select("Budget")
        guard let budget = model.prepare(people) else { throw Failure("not so: Budget opens") }
        try manager.createDirectory(at: library.appending(path: "Budget (anonymized).md"), withIntermediateDirectories: false)
        // The mapping is set, saved, and set back: then nothing more can be written.
        withObservationTracking { _ = model.people } onChange: {
            MainActor.assumeIsolated {
                withObservationTracking { _ = model.people } onChange: {
                    try? FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: library.path)
                }
            }
        }
        let failed = !model.write(budget)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: library.path)
        try fact("failed write that cannot be taken back: the error says the labels are saved in the original", failed
                 && model.error?.recoverySuggestion?.contains("The labels are saved in “Budget”") == true
                 && Transcript.parse(markdown: try String(contentsOf: library.appending(path: "Budget.md"), encoding: .utf8)).people == model.people && !model.people.isEmpty)

        // A rename in the library's row (S26) takes the page's title edit: the note moves with the title.
        model.error = nil
        try manager.removeItem(at: library.appending(path: "Budget (anonymized).md"))
        defaults.setVolatileDomain(defaults.volatileDomain(forName: UserDefaults.argumentDomain).merging(["notesAnonymizedOnly": false]) { $1 }, forName: UserDefaults.argumentDomain)
        try Transcript.markdown(title: "Lansering, avstämning", language: "Swedish", turns: [Turn(speaker: "Speaker 1", start: 0, text: "Hej.")], summary: "")
            .write(to: library.appending(path: "Lansering.md"), atomically: true, encoding: .utf8)
        model.refreshLibrary()
        model.select("Lansering")
        model.save()
        guard let before = try notesCopy("Lansering.md"), let item = model.library.first(where: { $0.id == "Lansering" }) else { throw Failure("not so: the transcript has a note") }
        model.rename(item, to: "  Lansering, beslut \n")
        // A new title names the files too (S56-Q4).
        let lansering = FileNames.base(date: .now, title: "Lansering, beslut", taken: [])
        let after = try notesCopy(lansering + ".md") ?? ""
        try fact("rename in the row: the note moves to the new title, the old name is gone", model.error == nil && after.hasSuffix(" Lansering, beslut.md")
                 && manager.fileExists(atPath: notes.appending(path: after).path) && !manager.fileExists(atPath: notes.appending(path: before).path)
                 && Transcript.parse(markdown: try String(contentsOf: library.appending(path: lansering + ".md"), encoding: .utf8)).title == "Lansering, beslut"
                 && !manager.fileExists(atPath: library.appending(path: "Lansering.md").path)
                 && model.library.first { $0.id == lansering }?.displayTitle == "Lansering, beslut" && model.selection == lansering)
        let renamed = try files()
        for typed in ["", " \n", "Lansering, beslut"] { model.rename(model.library.first { $0.id == lansering }!, to: typed) }
        try fact("rename to nothing or the same title: refused, nothing written", try files() == renamed)

        // A rename finished by a click on another row: its own file is renamed, the row clicked stays chosen and open.
        try Transcript.markdown(title: "Intervju", language: "Swedish", turns: [Turn(speaker: "Speaker 1", start: 0, text: "Hej.")], summary: "")
            .write(to: library.appending(path: "Intervju.md"), atomically: true, encoding: .utf8)
        model.refreshLibrary()
        model.select(lansering)
        model.rename(model.library.first { $0.id == "Intervju" }!, to: "Intervju 2")
        let intervju = FileNames.base(date: .now, title: "Intervju 2", taken: [])
        try fact("rename of a row that is not open: that file renamed, the open one kept", model.selection == lansering && model.title == "Lansering, beslut"
                 && Transcript.parse(markdown: try String(contentsOf: library.appending(path: intervju + ".md"), encoding: .utf8)).title == "Intervju 2"
                 && Transcript.parse(markdown: try String(contentsOf: library.appending(path: lansering + ".md"), encoding: .utf8)).title == "Lansering, beslut")
        // Its file gone before the rename ends: nothing is renamed, least of all the transcript that is open.
        let gone = model.library.first { $0.id == intervju }!
        try manager.removeItem(at: library.appending(path: intervju + ".md"))
        model.refreshLibrary()
        let kept = try files()
        model.rename(gone, to: "Fel titel")
        try fact("rename of a row whose file is gone: the open transcript keeps its title, nothing written", try files() == kept
                 && model.selection == lansering && model.title == "Lansering, beslut")
    }
}
