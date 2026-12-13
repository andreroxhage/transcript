import Foundation
import Observation
import TranscribeKit

/// Headless run of the app's pipeline, for scripts and tests:
///   Transcript --transcribe meeting.m4a --language sv --speakers 2 --summarize --out meeting.md
/// Without --out the Markdown goes to stdout. Progress goes to stderr.
/// --vocabulary "Nordlykt, Granplattformen" replaces the vocabulary in Settings; --vocabulary "" uses none.
/// --notes <folder> also writes the note the notes folder would get there, with a number when the name is taken; its path goes to stderr.
///   Transcript --transcribe meeting.md --anonymize   a saved transcript with every name replaced; the people found go to stderr
///   Transcript --anonymize-selftest                 an anonymized copy prepared, cancelled and saved: one line per fact, exit 1 on
///                                                  the first that is not so; a temporary library and notes folder, no local model
///   Transcript --cancel-selftest meeting.m4a        a run cancelled in each phase: one line per fact, exit 1 on the first that is not
///                                                  so; a long copy of the file in a temporary library
///   Transcript --summarize-selftest                 a summary that arrives after another transcript was opened: one line per fact,
///                                                  exit 1 on the first that is not so; a temporary library, no local model
///   Transcript --migrate-selftest                   the move to the new name's folder and settings: one line per fact, exit 1 on the
///                                                  first that is not so; temporary folders and settings, never the owner's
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
        ["--anonymize-selftest", "--cancel-selftest", "--summarize-selftest", "--sample-selftest", "--migrate-selftest", "--projects-selftest"].contains(where: CommandLine.arguments.contains)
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
        if let selfTestFolder, args.contains("--projects-selftest") { return try projectsSelfTest(in: selfTestFolder) }
        if let selfTestFolder, args.contains("--migrate-selftest") { return try migrateSelfTest(in: selfTestFolder) }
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
        guard let path = value("--transcribe") else { throw Failure("usage: Transcript --transcribe <file> [--language sv] [--model name] [--speakers N] [--vocabulary \"a, b\"] [--summarize] [--anonymize] [--notes folder] [--out file.md]") }
        let defaults = UserDefaults.standard
        let file = URL(fileURLWithPath: path)
        var md: String
        if file.pathExtension.lowercased() == "md" {
            md = try String(contentsOf: file, encoding: .utf8)
        } else {
            md = try await transcribe(file, value: value)
        }
        if args.contains("--anonymize") {
            let saved = Transcript.parse(markdown: md)
            let people = try await Engine.detectPeople(
                in: Anonymizer.text(of: saved), known: Anonymizer.known(in: saved), model: defaults.string(forKey: "ollamaModel") ?? "")
            for person in people { FileHandle.standardError.write(Data("\(person.label): \(person.forms.joined(separator: ", "))\n".utf8)) }
            let anonymous = Anonymizer.anonymize(saved, people: people)
            md = Transcript.markdown(anonymous)
            let leftovers = Anonymizer.leftovers(in: Anonymizer.text(of: anonymous), people: people)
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
        let (turns, language) = try await Engine.transcribe(
            file: file, language: chosen,
            model: value("--model") ?? defaults.string(forKey: "whisperModel") ?? "",
            speakers: value("--speakers").flatMap(Int.init),
            vocabulary: Vocabulary.terms(from: value("--vocabulary") ?? defaults.string(forKey: "vocabulary") ?? ""),
            progress: { FileHandle.standardError.write(Data("\($0.line)\n".utf8)) })
        FileHandle.standardError.write(Data("transcribed in \(Int(Date().timeIntervalSince(started))) s\n".utf8))
        var summary = ""
        // Optional (S47-D4): without Ollama the transcript is still written, and the reason goes to stderr.
        if CommandLine.arguments.contains("--summarize") {
            do {
                summary = try await Engine.chat(
                    prompt: Transcript.summaryPrompt(transcript: Transcript.plain(turns), language: Language.english(language)),
                    model: defaults.string(forKey: "ollamaModel") ?? "")
            } catch {
                FileHandle.standardError.write(Data("no summary: \(error.localizedDescription)\n".utf8))
            }
        }
        return Transcript.markdown(
            title: file.deletingPathExtension().lastPathComponent,
            language: Language.english(language) ?? "Detected automatically", recording: file.path,
            turns: turns, summary: summary)
    }

    /// S50-D4: the move on a made-up library in a temporary folder, and on throwaway settings stores.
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

        // The test copy never moves: it keeps using the old folder and makes no new one.
        let testCopy = DataMove.folder(old: old, new: new, mayMove: false)
        try fact("the test copy: uses the old folder, makes no new one", testCopy.folder == old && testCopy.failure == nil && !manager.fileExists(atPath: new.path))

        // A failure part way: one file cannot be read, so the copy stops.
        let locked = old.appending(path: "Recordings/2026-12-01 Möte.md")
        try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        let failed = DataMove.folder(old: old, new: new, mayMove: true)
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path)
        try fact("failure part way: the old folder kept and used, one alert", failed.folder == old && failed.failure?.failureReason != nil
                 && !manager.fileExists(atPath: new.path) && !manager.fileExists(atPath: staging.path) && (try DataMove.sizes(in: old)) == before)

        // An empty new folder (made by hand, say) does not stop the move.
        try manager.createDirectory(at: new, withIntermediateDirectories: true)
        let moved = DataMove.folder(old: old, new: new, mayMove: true)
        let after = try DataMove.sizes(in: new)
        try fact("copied: \(after.count) files in the new folder", after.keys.sorted() == before.keys.sorted())
        try fact("checked: every file at its size", FolderMove.mismatch(original: before, copy: after) == nil)
        try fact("switched: the new folder is used", moved.folder == new && moved.failure == nil && !manager.fileExists(atPath: staging.path))
        try fact("old folder kept: every file, unchanged", (try DataMove.sizes(in: old)) == before)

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

    /// Projects (S56) on temporary folders: a new title names the files, Move to Project moves them, and a project's new folder takes
    /// its recordings along. The projects are the self-test's own, never saved.
    private static func projectsSelfTest(in dir: URL) throws {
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
        defaults.setVolatileDomain(defaults.volatileDomain(forName: UserDefaults.argumentDomain).merging(["language": "sv", "vocabulary": ""]) { $1 },
                                   forName: UserDefaults.argumentDomain)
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
