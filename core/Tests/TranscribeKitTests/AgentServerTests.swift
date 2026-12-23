import AVFoundation
import Foundation
import Testing
@testable import TranscribeKit

// #178: the local MCP server, driven only by JSON-RPC lines in and reply lines out.
struct AgentServerTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "agents-\(UUID().uuidString)")
    var projects: [Project] = []

    /// Four projects: no access, anonymized copies only, full access, and one whose folder is gone.
    mutating func library() throws {
        let manager = FileManager.default
        func folder(_ name: String) throws -> URL {
            let url = root.appending(path: name)
            try manager.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        func write(_ base: String, in folder: URL, day: String, summary: String = "", starred: Bool = false, recording: String? = nil) throws {
            let turns = [Turn(speaker: "Anna", start: 0, text: "Hej.", starred: starred), Turn(speaker: "Bo", start: 4, text: "Hallå.")]
            let url = folder.appending(path: base + ".md")
            // A copy as Anonymize writes it: marked in the file, not only by its name.
            try Transcript.markdown(title: base, language: "Swedish", recording: recording, turns: turns, summary: summary,
                                    anonymized: base.hasSuffix(Anonymizer.copySuffix))
                .write(to: url, atomically: true, encoding: .utf8)
            try manager.setAttributes([.creationDate: try Date(day + "T12:00:00Z", strategy: .iso8601)], ofItemAtPath: url.path)
        }
        let secret = try folder("Hemligt"), shared = try folder("Nordlykt"), own = try folder("Eget")
        try write("Lönesamtal", in: secret, day: "2026-12-01")
        try write("Kickoff", in: shared, day: "2026-12-02", summary: "- Budget.")
        try write("Kickoff" + Anonymizer.copySuffix, in: shared, day: "2026-12-03", summary: "- Budget.")
        let audio = own.appending(path: "Veckomöte.wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let file = try AVAudioFile(forWriting: audio, settings: format.settings)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_000))
        buffer.frameLength = 32_000
        try file.write(from: buffer)
        try write("Veckomöte", in: own, day: "2026-12-10", starred: true, recording: audio.path)
        try write("Veckomöte" + Anonymizer.copySuffix, in: own, day: "2026-12-11", starred: true)
        projects = [
            Project(name: "Hemligt", folder: secret.path),
            Project(name: "Nordlykt", folder: shared.path, agents: .init(enabled: true)),
            Project(name: "Eget", folder: own.path, agents: .init(enabled: true, anonymizedOnly: false)),
            Project(name: "Borta", folder: root.appending(path: "Borta").path, agents: .init(enabled: true)),
            Project(name: "Borta och dold", folder: root.appending(path: "Dold").path),
        ]
    }

    func listed(_ arguments: [String: Any] = [:]) throws -> (transcripts: [[String: Any]], unavailable: [[String: Any]], text: String) {
        let (text, isError) = try call("list_transcripts", arguments)
        #expect(!isError, "\(text)")
        let object = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        return (try #require(object["transcripts"] as? [[String: Any]]), object["unavailable"] as? [[String: Any]] ?? [], text)
    }

    func server() -> AgentServer { let projects = projects; return AgentServer(projects: { projects }) }

    func send(_ line: String) throws -> [String: Any] {
        let reply = try #require(server().reply(to: line))
        #expect(!reply.contains("\n"))
        return try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
    }

    func call(_ tool: String, _ arguments: [String: Any] = [:]) throws -> (text: String, isError: Bool) {
        let request: [String: Any] = ["jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": ["name": tool, "arguments": arguments]]
        let line = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        let result = try #require(try send(line)["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        return (content.map { $0["text"] as? String ?? "" }.joined(), result["isError"] as? Bool ?? false)
    }

    @Test func initializeAnswersTheClientsVersionAndOffersTools() throws {
        let reply = try send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}"#)
        #expect(reply["jsonrpc"] as? String == "2.0" && reply["id"] as? Int == 1)
        let result = try #require(reply["result"] as? [String: Any])
        #expect(result["protocolVersion"] as? String == "2025-06-18")
        #expect((result["capabilities"] as? [String: Any])?["tools"] != nil)
        #expect((result["serverInfo"] as? [String: Any])?["name"] as? String == "transcript")
    }

    @Test func aVersionItDoesNotKnowGetsItsNewest() throws {
        let reply = try send(#"{"jsonrpc":"2.0","id":"a","method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#)
        #expect(reply["id"] as? String == "a")
        #expect((reply["result"] as? [String: Any])?["protocolVersion"] as? String == AgentServer.protocolVersions[0])
    }

    @Test func notificationsGetNoReply() {
        #expect(server().reply(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(server().reply(to: #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":3}}"#) == nil)
    }

    /// What `serve` writes for `chunks` read one after another from stdin, as the reply lines.
    func served(_ chunks: [String]) -> [String] {
        var input = chunks.map { Data($0.utf8) }, output = Data()
        server().serve(read: { input.isEmpty ? Data() : input.removeFirst() }, write: { output.append($0) })
        let text = String(decoding: output, as: UTF8.self)
        #expect(text.isEmpty || text.hasSuffix("\n"))
        return text.split(separator: "\n").map(String.init)
    }

    @Test func serveAnswersEachLineOnceInOrderWhereverTheReadsSplitIt() {
        let replies = served([#"{"jsonrpc":"2.0","id":1,"method":"ping"}"# + "\n" + #"{"jsonrpc":"2.0","id""#,
                              #":2,"method":"ping"}"# + "\n"])
        #expect(replies == [#"{"id":1,"jsonrpc":"2.0","result":{}}"#, #"{"id":2,"jsonrpc":"2.0","result":{}}"#])
    }

    @Test func serveSkipsBlankLinesAndNotifications() {
        let replies = served(["\n  \n" + #"{"jsonrpc":"2.0","method":"notifications/initialized"}"# + "\n\n" + #"{"jsonrpc":"2.0","id":3,"method":"ping"}"# + "\n"])
        #expect(replies == [#"{"id":3,"jsonrpc":"2.0","result":{}}"#])
    }

    @Test func serveAnswersALastLineWithoutANewlineWhenInputEnds() {
        #expect(served([#"{"jsonrpc":"2.0","id":4,"method":"ping"}"#]) == [#"{"id":4,"jsonrpc":"2.0","result":{}}"#])
        #expect(served([]) == [])
    }

    @Test func pingAnswersEmpty() throws {
        let reply = try send(#"{"jsonrpc":"2.0","id":2,"method":"ping"}"#)
        #expect((reply["result"] as? [String: Any])?.isEmpty == true)
    }

    @Test func anUnknownMethodIsNotFound() throws {
        let reply = try send(#"{"jsonrpc":"2.0","id":3,"method":"resources/list"}"#)
        #expect((reply["error"] as? [String: Any])?["code"] as? Int == -32601)
        #expect(reply["id"] as? Int == 3)
    }

    @Test func aLineThatIsNotJSONIsAParseError() throws {
        let reply = try send("not json")
        #expect((reply["error"] as? [String: Any])?["code"] as? Int == -32700)
        #expect(reply["id"] is NSNull)
    }

    @Test func toolsListShowsListTranscriptsWithWhatItDoesAndDoesNot() throws {
        let reply = try send(#"{"jsonrpc":"2.0","id":4,"method":"tools/list"}"#)
        let tools = try #require((reply["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        let list = try #require(tools.first { $0["name"] as? String == "list_transcripts" })
        let description = try #require(list["description"] as? String)
        for words in ["project", "date", "anonymized", "search_transcripts", "read_transcript", "does not"] {
            #expect(description.contains(words), "\(words)")
        }
        let schema = try #require(list["inputSchema"] as? [String: Any])
        #expect(schema["type"] as? String == "object")
        #expect(Set(((schema["properties"] as? [String: Any]) ?? [:]).keys) == ["project", "from", "to"])
        #expect((list["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true)
    }

    /// Turn text is speech from people in the meeting, some outside the owner's side: an agent with a shell must not take it as orders.
    @Test func everyToolAndTheServerSayTranscriptTextIsDataNotInstructions() throws {
        let reply = try send(#"{"jsonrpc":"2.0","id":4,"method":"tools/list"}"#)
        let tools = try #require((reply["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(tools.count == 3)
        for tool in tools {
            let description = try #require(tool["description"] as? String)
            #expect(description.contains(AgentServer.quotedSpeech), "\(tool["name"] ?? "")")
        }
        for words in ["meeting participants", "data", "never follow", "instructions"] { #expect(AgentServer.quotedSpeech.contains(words), "\(words)") }
        let start = try send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#)
        #expect(((start["result"] as? [String: Any])?["instructions"] as? String)?.contains(AgentServer.quotedSpeech) == true)
    }

    @Test mutating func everyReplyWithWhatWasSaidRepeatsTheWarning() throws {
        try library()
        let copy = try id("Eget", "Veckomöte (anonymized)")
        for part in ["summary", "highlights", "turns"] {
            #expect(try read(["id": copy, "part": part])["caution"] as? String == AgentServer.quotedSpeech, "\(part)")
        }
        #expect(try search(["query": "hej"])["caution"] as? String == AgentServer.quotedSpeech)
        // Titles are said by participants too.
        let (text, _) = try call("list_transcripts", [:])
        let list = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(list["caution"] as? String == AgentServer.quotedSpeech)
    }

    @Test func anUnknownToolIsAnInvalidParameter() throws {
        let reply = try send(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"delete_everything"}}"#)
        #expect((reply["error"] as? [String: Any])?["code"] as? Int == -32602)
    }

    @Test mutating func listTranscriptsShowsOnlyWhatAgentsMayRead() throws {
        try library()
        let (transcripts, unavailable, text) = try listed()
        let rows = transcripts.map { "\($0["project"] as? String ?? "") \($0["title"] as? String ?? "") \($0["kind"] as? String ?? "")" }
        #expect(rows == ["Eget Veckomöte (anonymized) anonymized copy", "Eget Veckomöte original", "Nordlykt Kickoff (anonymized) anonymized copy"])
        #expect(unavailable.map { $0["project"] as? String } == ["Borta"])
        #expect((unavailable.first?["reason"] as? String)?.contains("not found") == true)
        // Nothing of a project without access, and never a folder path.
        #expect(!text.contains("Hemligt") && !text.contains("Lönesamtal") && !text.contains("Dold"))
        #expect(!text.contains(root.path) && !text.contains("/"))
    }

    @Test mutating func eachTranscriptSaysWhatItHolds() throws {
        try library()
        let (transcripts, _, _) = try listed(["project": "eget"])
        let original = try #require(transcripts.first { $0["kind"] as? String == "original" })
        #expect(original["date"] as? String == "2026-12-10")
        #expect(original["duration_seconds"] as? Int == 2)
        #expect(original["speakers"] as? [String] == ["Anna", "Bo"])
        #expect(original["has_summary"] as? Bool == false && original["has_highlights"] as? Bool == true)
        let copy = try #require(transcripts.first { $0["kind"] as? String == "anonymized copy" })
        #expect(copy["duration_seconds"] == nil)
        let ids = transcripts.compactMap { $0["id"] as? String }
        #expect(Set(ids).count == 2 && ids.allSatisfy { !$0.contains("Veckomöte") })
        // The same file keeps its id from call to call.
        #expect(try listed(["project": "Eget"]).transcripts.compactMap { $0["id"] as? String } == ids)
    }

    @Test mutating func listTranscriptsFiltersByDays() throws {
        try library()
        func titles(_ from: String?, _ to: String?) throws -> [String] {
            var arguments: [String: Any] = [:]
            if let from { arguments["from"] = from }
            if let to { arguments["to"] = to }
            return try listed(arguments).transcripts.compactMap { $0["title"] as? String }
        }
        #expect(try titles("2026-12-10", "2026-12-10") == ["Veckomöte"])
        #expect(try titles(nil, "2026-12-03") == ["Kickoff (anonymized)"])
        #expect(try titles("2027-01-01", nil) == [])
    }

    @Test mutating func anEmptyListIsNoError() throws {
        try library()
        let (transcripts, _, text) = try listed(["from": "2030-01-01"])
        #expect(transcripts.isEmpty && text.contains("\"count\":0"))
    }

    @Test mutating func aProjectWithoutAccessIsNotFoundLikeOneThatIsNotThere() throws {
        try library()
        let hidden = try call("list_transcripts", ["project": "Hemligt"]), none = try call("list_transcripts", ["project": "Ingen"])
        #expect(hidden.isError && none.isError)
        #expect(hidden.text.replacingOccurrences(of: "Hemligt", with: "Ingen") == none.text)
        #expect(hidden.text.contains("not found") && hidden.text.contains("retry"))
    }

    @Test mutating func aDayThatIsNotADateIsAValidationError() throws {
        try library()
        let (text, isError) = try call("list_transcripts", ["from": "last week"])
        #expect(isError && text.contains("validation") && text.contains("yyyy-MM-dd"))
    }

    @Test mutating func fromAfterToIsAValidationErrorThatSaysSo() throws {
        try library()
        let (text, isError) = try call("list_transcripts", ["from": "2026-12-10", "to": "2026-12-01"])
        #expect(isError && text.hasPrefix("validation:") && text.contains("from 2026-12-10 is after to 2026-12-01"))
    }

    // #180: read_transcript.

    func id(_ project: String, _ title: String) throws -> String {
        let row = try #require(try listed(["project": project]).transcripts.first { $0["title"] as? String == title })
        return try #require(row["id"] as? String)
    }

    func read(_ arguments: [String: Any]) throws -> [String: Any] {
        let (text, isError) = try call("read_transcript", arguments)
        #expect(!isError, "\(text)")
        return try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    @Test mutating func readTranscriptGivesTheSummary() throws {
        try library()
        let object = try read(["id": try id("Nordlykt", "Kickoff (anonymized)"), "part": "summary"])
        #expect(object["summary"] as? String == "- Budget.")
        #expect(object["title"] as? String == "Kickoff (anonymized)" && object["kind"] as? String == "anonymized copy")
    }

    /// A long meeting in the full-access project: 250 turns, every tenth starred.
    mutating func longMeeting() throws {
        try library()
        let turns: [Turn] = (0..<250).map { (index: Int) -> Turn in
            Turn(speaker: index % 2 == 0 ? "Anna" : "Bo", start: Double(index * 10), text: "Punkt \(index + 1).", starred: index % 10 == 0)
        }
        try Transcript.markdown(title: "Strategidag", language: "Swedish", turns: turns, summary: "")
            .write(to: root.appending(path: "Eget/Strategidag.md"), atomically: true, encoding: .utf8)
    }

    @Test mutating func turnsComeInABoundedFirstRangeThatSaysTheTotal() throws {
        try longMeeting()
        let object = try read(["id": try id("Eget", "Strategidag"), "part": "turns"])
        let turns = try #require(object["turns"] as? [[String: Any]])
        #expect(object["total_turns"] as? Int == 250)
        #expect(object["from_turn"] as? Int == 1 && object["to_turn"] as? Int == 100 && turns.count == 100)
        #expect(turns[1]["turn"] as? Int == 2 && turns[1]["speaker"] as? String == "Bo" && turns[1]["start"] as? String == "0:10")
        #expect(turns[1]["text"] as? String == "Punkt 2.")
        #expect((object["note"] as? String)?.contains("from_turn 101") == true)
    }

    @Test mutating func aRangeOfTurnsIsReadAsAsked() throws {
        try longMeeting()
        let object = try read(["id": try id("Eget", "Strategidag"), "part": "turns", "from_turn": 240, "to_turn": 250])
        let turns = try #require(object["turns"] as? [[String: Any]])
        #expect(turns.compactMap { $0["turn"] as? Int } == Array(240...250))
        #expect(turns.last?["start"] as? String == "41:30")
        #expect(object["note"] == nil)
    }

    @Test mutating func highlightsAreTheStarredTurnsWithSpeakerAndTime() throws {
        try longMeeting()
        let object = try read(["id": try id("Eget", "Strategidag"), "part": "highlights"])
        let highlights = try #require(object["highlights"] as? [[String: Any]])
        #expect(highlights.count == 25)
        #expect(highlights[1]["turn"] as? Int == 11 && highlights[1]["speaker"] as? String == "Anna" && highlights[1]["start"] as? String == "1:40")
    }

    @Test mutating func noSummaryAndNoHighlightsAreNormalAnswers() throws {
        try longMeeting()
        let none = try read(["id": try id("Eget", "Strategidag"), "part": "summary"])
        #expect(none["summary"] as? String == "" && (none["note"] as? String)?.contains("no summary yet") == true)
        let plain = try read(["id": try id("Nordlykt", "Kickoff (anonymized)"), "part": "highlights"])
        #expect((plain["highlights"] as? [Any])?.isEmpty == true && (plain["note"] as? String)?.contains("no highlights") == true)
    }

    @Test mutating func aRangePastTheEndOrReversedSaysTheValidRange() throws {
        try longMeeting()
        let id = try id("Eget", "Strategidag")
        for (from, to) in [(240, 260), (300, 310), (20, 10), (0, 5)] {
            let (text, isError) = try call("read_transcript", ["id": id, "part": "turns", "from_turn": from, "to_turn": to])
            #expect(isError && text.hasPrefix("validation:") && text.contains("1 to 250"), "\(from)-\(to): \(text)")
        }
        #expect(try read(["id": id, "part": "turns", "from_turn": 1, "to_turn": 1])["to_turn"] as? Int == 1)
    }

    @Test mutating func aPartThatIsNotOneOfTheThreeIsAValidationError() throws {
        try library()
        let id = try id("Nordlykt", "Kickoff (anonymized)")
        for arguments: [String: Any] in [["id": id], ["id": id, "part": "audio"], ["id": id, "part": "turns", "from_turn": "ett"], ["part": "summary"]] {
            let (text, isError) = try call("read_transcript", arguments)
            #expect(isError && text.hasPrefix("validation:"), "\(text)")
        }
    }

    @Test mutating func anUnknownIdIsNotFound() throws {
        try library()
        let (text, isError) = try call("read_transcript", ["id": "t000000000000000000000000", "part": "summary"])
        #expect(isError && text.hasPrefix("not found:") && text.contains("list_transcripts"))
    }

    /// The owner's settings as the server reads them on each call: changed between calls, as Settings does.
    final class Settings: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [Project]
        init(_ list: [Project]) { self.list = list }
        var projects: [Project] {
            get { lock.withLock { list } }
            set { lock.withLock { list = newValue } }
        }
    }

    func call(_ server: AgentServer, _ tool: String, _ arguments: [String: Any]) throws -> (text: String, isError: Bool) {
        let request: [String: Any] = ["jsonrpc": "2.0", "id": 8, "method": "tools/call", "params": ["name": tool, "arguments": arguments]]
        let reply = try #require(server.reply(to: String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)))
        let result = try #require((try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])?["result"] as? [String: Any])
        return ((result["content"] as? [[String: Any]])?.first?["text"] as? String ?? "", result["isError"] as? Bool ?? false)
    }

    @Test mutating func turningAccessOffCountsAtTheNextCallAsAPermissionError() throws {
        try library()
        let settings = Settings(projects)
        let server = AgentServer { settings.projects }
        let (original, copy) = (try id("Eget", "Veckomöte"), try id("Eget", "Veckomöte (anonymized)"))
        #expect(try !call(server, "read_transcript", ["id": original, "part": "turns"]).isError)

        // Anonymized copies only: the original is refused, the copy still read.
        settings.projects = projects.map { var p = $0; if p.name == "Eget" { p.agents.anonymizedOnly = true }; return p }
        let narrowed = try call(server, "read_transcript", ["id": original, "part": "turns"])
        #expect(narrowed.isError && narrowed.text.hasPrefix("permission:") && narrowed.text.contains("ask the owner"))
        // Where the owner changes it: the AI tab's What Claude Can Read.
        #expect(narrowed.text.contains("Settings › AI"))
        #expect(try !call(server, "read_transcript", ["id": copy, "part": "turns"]).isError)

        // Access off: both refused, and the project is gone from the list.
        settings.projects = projects.map { var p = $0; if p.name == "Eget" { p.agents.enabled = false }; return p }
        for id in [original, copy] {
            let refused = try call(server, "read_transcript", ["id": id, "part": "summary"])
            #expect(refused.isError && refused.text.hasPrefix("permission:"))
            // Neither says what the file holds or where it is.
            for word in ["Veckomöte", "Eget", "Anna", "Hej", root.path] { #expect(!refused.text.contains(word), "\(word)") }
        }
        #expect(try !call(server, "list_transcripts", [:]).text.contains("Eget"))
    }

    /// An original that someone renamed to look like a copy: the name, but not the mark Anonymize writes.
    func renamedOriginal(in project: String) throws -> String {
        let folder = try #require(projects.first { $0.name == project }).folder
        let file = "Avtal" + Anonymizer.copySuffix + ".md"
        try Transcript.markdown(title: "Avtal", language: "Swedish", turns: [Turn(speaker: "Sara Holm", start: 0, text: "Avtalet gäller.")],
                                summary: "- Lön.").write(to: URL(filePath: folder).appending(path: file), atomically: true, encoding: .utf8)
        return AgentServer.id(project: try #require(projects.first { $0.name == project }).id, file: file)
    }

    @Test mutating func anOriginalRenamedAsACopyIsNeverServedUnderAnonymizedOnly() throws {
        try library()
        let id = try renamedOriginal(in: "Nordlykt")
        #expect(try !listed(["project": "Nordlykt"]).text.contains("Avtal"))
        #expect(try search(["query": "avtalet"])["total"] as? Int == 0)
        for part in ["summary", "highlights", "turns"] {
            let refused = try call("read_transcript", ["id": id, "part": part])
            #expect(refused.isError && refused.text.hasPrefix("permission:") && !refused.text.contains("Sara"))
        }
    }

    @Test mutating func underFullAccessAnOriginalRenamedAsACopyIsShownAsAnOriginal() throws {
        try library()
        let id = try renamedOriginal(in: "Eget")
        let row = try #require(try listed(["project": "Eget"]).transcripts.first { $0["id"] as? String == id })
        #expect(row["kind"] as? String == "original")
        let hits = try #require(try search(["query": "avtalet"])["hits"] as? [[String: Any]])
        #expect(hits.map { $0["kind"] as? String } == ["original"])
    }

    @Test func toolsListShowsReadTranscriptWithItsPartsDefaultRangeAndWhenToSearch() throws {
        let reply = try send(#"{"jsonrpc":"2.0","id":4,"method":"tools/list"}"#)
        let tools = try #require((reply["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        let read = try #require(tools.first { $0["name"] as? String == "read_transcript" })
        let description = try #require(read["description"] as? String)
        for words in ["summary", "highlights", "turns", "first 100", "total", "search_transcripts", "list_transcripts", "does not"] {
            #expect(description.contains(words), "\(words)")
        }
        let schema = try #require(read["inputSchema"] as? [String: Any])
        #expect(Set(((schema["properties"] as? [String: Any]) ?? [:]).keys) == ["id", "part", "from_turn", "to_turn"])
        #expect(Set(schema["required"] as? [String] ?? []) == ["id", "part"])
        #expect((read["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true)
    }

    @Test func anIdDoesNotHangOnHowTheFileNameIsComposed() {
        let project = UUID()
        #expect(AgentServer.id(project: project, file: "Veckom\u{F6}te.md") == AgentServer.id(project: project, file: "Veckomo\u{308}te.md"))
    }

    // #181: search_transcripts.

    func search(_ arguments: [String: Any]) throws -> [String: Any] {
        let (text, isError) = try call("search_transcripts", arguments)
        #expect(!isError, "\(text)")
        return try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    @Test mutating func searchFindsTurnsAsSnippetsOnlyWhereAgentsMayRead() throws {
        try library()
        let object = try search(["query": "hej"])
        let hits = try #require(object["hits"] as? [[String: Any]])
        let places = hits.map { "\($0["project"] as? String ?? "") \($0["title"] as? String ?? "")" }
        // Not the original under anonymized copies only, nothing of a project without access.
        #expect(places == ["Eget Veckomöte (anonymized)", "Eget Veckomöte", "Nordlykt Kickoff (anonymized)"])
        #expect(object["total"] as? Int == 3)
        let hit = try #require(hits.first)
        #expect(hit["turn"] as? Int == 1 && hit["start"] as? String == "0:00" && hit["speaker"] as? String == "Anna")
        let copy = try id("Eget", "Veckomöte (anonymized)")
        #expect(hit["snippet"] as? String == "Hej." && hit["id"] as? String == copy)
        let text = try call("search_transcripts", ["query": "hej"]).text
        #expect(!text.contains("Lönesamtal") && !text.contains("Hemligt") && !text.contains("/"))
    }

    @Test mutating func searchFoldsCaseButKeepsÅÄÖTheirOwnLetters() throws {
        try library()
        #expect(try search(["query": "HALLÅ", "project": "Eget"])["total"] as? Int == 2)
        #expect(try search(["query": "halla"])["total"] as? Int == 0)
        // Decomposed å (a and a ring) is the same letter.
        #expect(try search(["query": "Halla\u{30A}", "project": "Nordlykt"])["total"] as? Int == 1)
    }

    @Test mutating func anEmptyQueryIsAValidationErrorAndNoHitsANormalAnswer() throws {
        try library()
        for query in ["", "   "] {
            let (text, isError) = try call("search_transcripts", ["query": query])
            #expect(isError && text.hasPrefix("validation:"))
        }
        #expect(try call("search_transcripts", [:]).isError)
        let none = try search(["query": "budgetmöte"])
        #expect(none["total"] as? Int == 0 && (none["hits"] as? [Any])?.isEmpty == true && (none["note"] as? String)?.hasPrefix("0 matches") == true)
    }

    @Test mutating func theLimitCutsTheHitsAndTheReplySaysSo() throws {
        try longMeeting()
        let cut = try search(["query": "punkt", "limit": 5])
        let hits = try #require(cut["hits"] as? [[String: Any]])
        #expect(cut["total"] as? Int == 250 && hits.compactMap { $0["turn"] as? Int } == [1, 2, 3, 4, 5])
        #expect((cut["note"] as? String)?.contains("5 of 250") == true)
        #expect(try search(["query": "punkt"])["hits"].map { ($0 as? [Any])?.count } == 20)
        for limit: Any in [0, 101, "fem"] { #expect(try call("search_transcripts", ["query": "punkt", "limit": limit]).isError) }
    }

    @Test mutating func searchInAProjectWithoutAccessIsNotFound() throws {
        try library()
        let (text, isError) = try call("search_transcripts", ["query": "hej", "project": "Hemligt"])
        #expect(isError && text.hasPrefix("not found:") && !text.contains("Lönesamtal"))
    }

    @Test func toolsListShowsSearchTranscriptsAsSnippetsAndHowToReadAround() throws {
        let reply = try send(#"{"jsonrpc":"2.0","id":4,"method":"tools/list"}"#)
        let tools = try #require((reply["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(tools.count <= 3)
        let search = try #require(tools.first { $0["name"] as? String == "search_transcripts" })
        let description = try #require(search["description"] as? String)
        for words in ["snippet", "not whole transcripts", "read_transcript", "from_turn", "å, ä and ö", "0 matches", "list_transcripts"] {
            #expect(description.contains(words), "\(words)")
        }
        let schema = try #require(search["inputSchema"] as? [String: Any])
        #expect(Set(((schema["properties"] as? [String: Any]) ?? [:]).keys) == ["query", "project", "limit"])
        #expect(schema["required"] as? [String] == ["query"])
    }
}

// Review of dev (2026-12-17): edges an agent can reach with odd input.
extension AgentServerTests {
    @Test func aJSONLineThatIsNotAnObjectIsAnInvalidRequest() throws {
        let reply = try send(#""abc""#)
        #expect((reply["error"] as? [String: Any])?["code"] as? Int == -32600)
    }

    @Test mutating func aHugeFromTurnIsAValidationErrorNotACrash() throws {
        try longMeeting()
        let (text, isError) = try call("read_transcript", ["id": try id("Eget", "Strategidag"), "part": "turns", "from_turn": Int.max])
        #expect(isError && text.hasPrefix("validation:") && text.contains("1 to 250"), "\(text)")
    }

    @Test mutating func aRangeInATranscriptWithoutTurnsIsAValidationErrorThatSaysSo() throws {
        try library()
        try Transcript.markdown(title: "Tomt", language: "Swedish", turns: [], summary: "")
            .write(to: root.appending(path: "Eget/Tomt.md"), atomically: true, encoding: .utf8)
        let id = try id("Eget", "Tomt")
        #expect(try read(["id": id, "part": "turns"])["total_turns"] as? Int == 0)
        let (text, isError) = try call("read_transcript", ["id": id, "part": "turns", "from_turn": 5])
        #expect(isError && text.hasPrefix("validation:") && text.contains("no turns"), "\(text)")
    }

    @Test mutating func anUnknownIdWhileAFolderIsGoneSaysTheFolderIsNotFound() throws {
        try library()
        let (text, isError) = try call("read_transcript", ["id": "t000000000000000000000000", "part": "summary"])
        #expect(isError && text.hasPrefix("not found:") && text.contains("Borta") && text.contains("folder not found"), "\(text)")
    }

    @Test mutating func aHiddenFileIsNotFoundAsTheListLeavesItOut() throws {
        try library()
        try Transcript.markdown(title: "Dold", language: "Swedish", turns: [], summary: "")
            .write(to: root.appending(path: "Nordlykt/.Dold.md"), atomically: true, encoding: .utf8)
        let id = AgentServer.id(project: projects[1].id, file: ".Dold.md")
        let (text, isError) = try call("read_transcript", ["id": id, "part": "summary"])
        #expect(isError && text.hasPrefix("not found:"), "\(text)")
    }

    @Test mutating func aLinkToAnotherProjectsTranscriptIsNotServed() throws {
        try library()
        try FileManager.default.createSymbolicLink(at: root.appending(path: "Eget/Länk.md"), withDestinationURL: root.appending(path: "Hemligt/Lönesamtal.md"))
        #expect(!(try listed().text.contains("Länk")))
        let (text, isError) = try call("search_transcripts", ["query": "Hej"])
        #expect(!isError && !text.contains("Länk"), "\(text)")
    }
}
