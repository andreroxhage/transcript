import AVFoundation
import FluidAudio
import Foundation
import Synchronization
import TranscribeKit

struct Failure: LocalizedError {
    let errorDescription: String?
    /// The problem and the fix apart, for the summary's inline error (S10-D2); `errorDescription` says both.
    var failureReason: String?
    var recoverySuggestion: String?
    init(_ message: String) { errorDescription = message }
    /// The problem is an alert's title, so it has no closing period. The fix may mark a command as `code`; the CLI gets
    /// it without the backticks.
    init(_ problem: String, fix: String) {
        (failureReason, recoverySuggestion) = (problem, fix)
        errorDescription = problem + ". " + fix.replacingOccurrences(of: "`", with: "")
    }

    /// `error` itself when it names its problem; otherwise `problem`, with the error's text as the message.
    static func of(_ error: Error, problem: String) -> Failure {
        (error as? Failure).flatMap { $0.failureReason == nil ? nil : $0 } ?? Failure(problem, fix: error.localizedDescription)
    }

    /// Named, so the snapshots of `S-7-a-part-is-missing` and `S-7-lid-is-closed` show the app's own words.
    nonisolated static let whisperMissing = Failure("whisper-cli is missing", fix: "Download the app again, or install it with `brew\u{00A0}install\u{00A0}whisper.cpp`.")
    nonisolated static let lidClosed = Failure("The microphone is silent",
                                               fix: "The lid is closed, so the built-in microphone is off. Open the lid, or choose another microphone.")
    /// Named, so Record, the CLI and the snapshot `call-audio-denied` say the same.
    nonisolated static let callAudioRefused = Failure("Call audio is not allowed",
                                                      fix: "Open System Settings › Privacy & Security › Screen & System Audio Recording, turn on \(AppInfo.name) under System Audio Recording Only, then press Record again.")
    /// The current project's folder is gone (S56-G6): the board `S-12-folder-missing`'s words.
    nonisolated static func projectGone(_ name: String) -> Failure {
        Failure("Can’t save to \(name)", fix: "The folder of \(name) is not there. Connect its drive, or locate the folder.")
    }
    nonisolated static func projectProblem(_ error: Error) -> Failure {
        switch error as? Projects.Problem {
        case .noName: Failure("A project needs a name", fix: "Type a name for it.")
        case .nameTaken(let name): Failure("“\(name)” is already a project", fix: "Choose another name.")
        case .folderTaken(let name): Failure("That folder is “\(name)”’s", fix: "Choose a folder that is not in another project, or has none inside it.")
        case .offLimits:
            Failure("That folder belongs to your installed \(AppInfo.name)", fix: "This is a test copy, and it must not change your own recordings. Choose another folder.")
        case .lastProject: Failure("The last project stays", fix: "Add another project first.")
        case nil: Failure.of(error, problem: "Could not change the project")
        }
    }
    /// Named for the boards `S-3-file-unreadable`, `S-3-silent-recording` and `S-3-model-missing`.
    nonisolated static func unreadable(_ file: URL) -> Failure {
        Failure("\(AppInfo.name) can’t read the audio in “\(file.lastPathComponent)”", fix: "Convert it to M4A or WAV, then try again.")
    }
    nonisolated static let silent = Failure("The recording is silent",
                                            fix: "Test the microphone (File > Test Microphone…) and check that \(AppInfo.name) is on in System Settings > Privacy & Security > Microphone.")
    nonisolated static func modelMissing(_ model: String) -> Failure {
        Failure("The model \(model) is missing", fix: "Put \(model).bin in the Whisper models folder, or choose another model.")
    }
    /// The three reasons a summary cannot be written, told apart (S47-D4). Summaries are optional: transcription never waits on them.
    nonisolated static let ollamaMissing = Failure("Ollama is not installed", fix: "Summaries need it. Download it from ollama.com, open it, then try again.")
    nonisolated static func ollamaStopped(app: Bool) -> Failure {
        Failure("Ollama is not running", fix: app ? "Open Ollama, then try again." : "Start it with `brew services start ollama`.")
    }
    /// The summary model's pull ended without Ollama saying why.
    nonisolated static let pullStopped = Failure(OllamaPull.stopped.problem, fix: OllamaPull.stopped.fix)
    /// A summary asked for while the model that will write it still comes in (onboarding's step 5, which it outlives).
    nonisolated static func summaryModelDownloading(_ model: String) -> Failure {
        Failure("The model \(model) is still downloading", fix: "Try again when it is on this Mac.")
    }
    nonisolated static func summaryModelMissing(_ model: String) -> Failure {
        Failure("The model \(model) is not installed", fix: "Get it with `ollama pull \(model)`.")
    }
    /// Named, so the display and the CLI say the same (S43-D6).
    nonisolated static func doesNotFit(_ title: String, _ reason: String) -> Failure {
        Failure("\(title) does not fit this Mac", fix: "\(reason) Choose another model.")
    }
}

/// The app's name from its Info.plist, which mac/build.sh fills from mac/app.env: its folders, devices and window carry it.
enum AppInfo {
    nonisolated static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Transcript"
}

/// The pipeline: audio -> 16 kHz samples -> whisper.cpp (words) and FluidAudio (speakers) in parallel -> turns.
/// Everything runs on this Mac. Only the first diarization downloads its CoreML models.
enum Engine {
    nonisolated static var support: URL { DataMove.atLaunch.folder }
    /// Where downloads go. A model already on this Mac may be elsewhere: `models`.
    nonisolated static var modelsDir: URL { ModelFolders.models(in: support) }

    /// `TRANSCRIBE_NO_SHARED_MODELS=1`: a test copy does not see the owner's models, so it runs as on a new user's Mac, which has none.
    /// The owner's app has nothing to share with, so it does nothing there.
    nonisolated static let models = ModelFolders(
        own: support,
        shared: ProcessInfo.processInfo.environment["TRANSCRIBE_NO_SHARED_MODELS"] == "1" ? nil : DataMove.atLaunch.installedApp.map(ModelFolders.sharedFolder))

    static func installedModels() -> [String] { models.installed }

    /// This Mac's memory, chip, the models folder's free disk and what is there of each speech model's download, read here; nothing is
    /// sent (S43-D3).
    nonisolated static func thisMac() -> ThisMac {
        var arm: Int32 = 0
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.optional.arm64", &arm, &size, nil, 0)
        // Before the first model the folder may not exist; its nearest existing parent is on the same volume.
        var folder = modelsDir
        while !FileManager.default.fileExists(atPath: folder.path), folder.pathComponents.count > 1 { folder = folder.deletingLastPathComponent() }
        let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        // Free disk that cannot be read is no reason to refuse a model.
        return ThisMac(memory: ProcessInfo.processInfo.physicalMemory, appleSilicon: arm == 1, freeDisk: free.flatMap(\.self) ?? .max,
                       fetched: Dictionary(uniqueKeysWithValues: WhisperModel.catalog.map {
                           ($0.name, ModelDownload.fetched(for: ModelFolders.model($0.name, in: support)))
                       }))
    }

    @concurrent
    nonisolated static func transcribe(
        file: URL, language: String, model: String, speakers: Int?, vocabulary: [String], context: String,
        progress: @escaping @Sendable (RunPhase) -> Void
    ) async throws -> (turns: [Turn], language: String) {
        // Before any work: a model too large for this Mac would fail late, or stall it.
        if let entry = WhisperModel.named(model), case .doesNotFit(let reason) = entry.fit(on: thisMac(), installed: true) {
            throw Failure.doesNotFit(entry.title, reason)
        }
        progress(.reading)
        let samples = (try? readAudio(file)) ?? []
        try Task.checkCancellation()
        guard !samples.isEmpty else {
            throw Failure.unreadable(file)
        }
        // A live microphone never peaks below about -66 dBFS; less means macOS sent silence.
        guard samples.contains(where: { abs($0) > 0.0005 }) else {
            throw Failure.silent
        }
        let dir = FileManager.default.temporaryDirectory.appending(path: "\(AppInfo.name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appending(path: "audio.wav")
        try writeWAV(samples, to: wav)

        // whisper.cpp runs on the GPU and the diarizer on the Neural Engine, so they run side by side.
        async let spans = diarize(samples, speakers: speakers)
        // KB-Whisper turns every language into Swedish, so Auto-Detect first finds the language and then runs as if it was chosen.
        let heard = language == "auto" ? await detectLanguage(wav: wav) : nil
        let model = heard.map { TranscriptionSettings.model(model, heard: $0) } ?? TranscriptionSettings.model(model, language: language)
        let language = heard ?? language
        async let words = whisper(wav: wav, language: language, model: model, prompt: Vocabulary.prompt(vocabulary, context: context), progress: progress)
        var turns = Transcript.turns(words: try await words, spans: try await spans)
        // Every term and every name in the context, also those cut from the prompt. Without a dictionary only names of several
        // words: a name that is also a word would be capitalized everywhere.
        let spellings = await MainActor.run {
            Vocabulary.spellings(vocabulary, context: context, isWord: SpellingDictionary.words(language) ?? { _ in true })
        }
        for index in turns.indices { turns[index].text = Vocabulary.respell(turns[index].text, terms: spellings) }
        // What Auto-Detect heard, for the transcript's header (#115); "auto" when it heard nothing.
        return (turns, language)
    }

    /// 16 kHz mono Float32. A file with more channels, such as a recording with computer audio (microphone left,
    /// computer right), is averaged to mono; FluidAudio would keep only the first channel.
    nonisolated static func readAudio(_ file: URL) throws -> [Float] {
        let audio = try AVAudioFile(forReading: file)
        guard audio.processingFormat.channelCount > 1 else { return try AudioConverter().resampleAudioFile(file) }
        let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        guard let converter = AVAudioConverter(from: audio.processingFormat, to: mono) else { return [] }
        converter.downmix = true
        // About a second at a time, so an hour at 48 kHz is never in memory at once.
        let chunk = AVAudioFrameCount(audio.processingFormat.sampleRate)
        let input = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: chunk)!
        let output = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: chunk)!
        var samples: [Float] = []
        samples.reserveCapacity(Int(Double(audio.length) * 16_000 / audio.processingFormat.sampleRate) + Int(chunk))
        var status = AVAudioConverterOutputStatus.haveData
        while status == .haveData {
            var error: NSError?
            status = converter.convert(to: output, error: &error) { _, inputStatus in
                // An MP3 or AAC file can end a few frames before its estimated length and throw there.
                guard (try? audio.read(into: input, frameCount: chunk)) != nil, input.frameLength > 0 else {
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                inputStatus.pointee = .haveData
                return input
            }
            guard status != .error else { return [] }
            samples.append(contentsOf: UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
        }
        return samples
    }

    nonisolated static func writeWAV(_ samples: [Float], to url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let file = try AVAudioFile(
            forWriting: url,
            settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
                       AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false],
            commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        try file.write(from: buffer)
        file.close()
    }

    /// Runs whisper-cli (whisper.cpp, Metal) with one segment per word, so each word gets a speaker.
    @concurrent
    nonisolated static func whisper(
        wav: URL, language: String, model: String, prompt: String, progress: @escaping @Sendable (RunPhase) -> Void
    ) async throws -> [Word] {
        guard let cli = whisperCLI else { throw Failure.whisperMissing }
        let modelFile = models.model(model)
        guard FileManager.default.fileExists(atPath: modelFile.path) else {
            throw Failure.modelMissing(model)
        }
        let out = wav.deletingPathExtension()
        var args = ["-m", modelFile.path, "-f", wav.path, "-l", language, "-oj", "-of", out.path,
                    "-ml", "1", "-sow", "-pp", "-t", "\(max(4, ProcessInfo.processInfo.activeProcessorCount / 2))"]
        args += vadArguments
        // Carried into every window, so a name said late in a long meeting is heard too.
        if !prompt.isEmpty { args += ["--prompt", prompt, "--carry-initial-prompt"] }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: cli)
        process.arguments = args
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = FileHandle.nullDevice
        let lastLines = Mutex("")
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let text = String(decoding: handle.availableData, as: UTF8.self)
            lastLines.withLock { $0 = String(($0 + text).suffix(2000)) }
            if let phase = RunPhase(whisper: text) { progress(phase) }
        }
        progress(.transcribing(nil))
        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                process.terminationHandler = {
                    whisperPID.withLock { $0 = 0 }
                    done.resume(returning: $0.terminationStatus)
                }
                do {
                    try process.run()
                    whisperPID.withLock { $0 = process.processIdentifier }
                    // Cancelled before it ran: `onCancel` found nothing to stop.
                    if Task.isCancelled { process.terminate() }
                } catch { done.resume(throwing: error) }
            }
        } onCancel: { if process.isRunning { process.terminate() } }
        stderr.fileHandleForReading.readabilityHandler = nil
        try Task.checkCancellation()
        guard status == 0 else {
            throw Failure("Transcription stopped", fix: "whisper-cli ended with exit code \(status). Try again.\n\n\(lastLines.withLock { $0 }.suffix(600))")
        }
        return try Transcript.words(whisperJSON: Data(contentsOf: out.appendingPathExtension("json")))
    }

    /// The app's own (mac/tools/build-whisper.sh), else Homebrew's, for a build run outside the app bundle.
    nonisolated static var whisperCLI: String? {
        [Bundle.main.bundleURL.appending(path: "Contents/Helpers/whisper-cli").path, "/opt/homebrew/bin/whisper-cli", "/usr/local/bin/whisper-cli"]
            .first(where: FileManager.default.isExecutableFile(atPath:))
    }

    nonisolated static var vadFile: URL { models.voice }

    /// Silero VAD skips silence, where Whisper tends to invent text ("Tack för att ni tittade") and guesses the language wrong.
    nonisolated static var vadArguments: [String] {
        FileManager.default.fileExists(atPath: vadFile.path) ? ["--vad", "-vm", vadFile.path] : []
    }

    /// The spoken language's code ("en"), from the general model on the first 30 s of speech; nil when it is missing or fails.
    @concurrent
    nonisolated static func detectLanguage(wav: URL) async -> String? {
        let model = models.model(TranscriptionSettings.usualModel(language: "auto"))
        guard let cli = whisperCLI, FileManager.default.fileExists(atPath: model.path) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: cli)
        process.arguments = ["-m", model.path, "-f", wav.path, "-l", "auto", "-dl"] + vadArguments
        // A file, not a pipe: whisper-cli's log could fill a pipe nobody reads yet.
        let log = wav.deletingPathExtension().appendingPathExtension("language.txt")
        guard FileManager.default.createFile(atPath: log.path, contents: nil), let logHandle = try? FileHandle(forWritingTo: log)
        else { return nil }
        defer { try? logHandle.close() }
        process.standardError = logHandle
        process.standardOutput = FileHandle.nullDevice
        let status: Int32? = await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                process.terminationHandler = {
                    whisperPID.withLock { $0 = 0 }
                    done.resume(returning: $0.terminationStatus)
                }
                do {
                    try process.run()
                    // Quitting stops it as it stops a run.
                    whisperPID.withLock { $0 = process.processIdentifier }
                    if Task.isCancelled { process.terminate() }
                } catch { done.resume(returning: nil) }
            }
        } onCancel: { if process.isRunning { process.terminate() } }
        // "whisper_full_with_state: auto-detected language: en (p = 0.999828)"
        guard status == 0, let text = try? String(contentsOf: log, encoding: .utf8),
              let code = text.firstMatch(of: /auto-detected language: (\w+)/)?.1
        else { return nil }
        return String(code)
    }

    /// A child process outlives the app, so quitting stops a running whisper-cli here.
    nonisolated static let whisperPID = Mutex<Int32>(0)
    nonisolated static func stopWhisper() {
        let pid = whisperPID.withLock { $0 }
        if pid > 0 { kill(pid, SIGTERM) }
    }

    @concurrent
    nonisolated static func diarize(_ samples: [Float], speakers: Int?) async throws -> [SpeakerSpan] {
        // One speaker at a time, so every word maps to exactly one person.
        var config = OfflineDiarizerConfig(exclusiveSegments: true)
        config.clustering.numSpeakers = speakers
        let manager = OfflineDiarizerManager(config: config)
        try await manager.prepareModels()
        do {
            return try await manager.process(audio: samples).segments.map {
                SpeakerSpan(speaker: $0.speakerId, start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds))
            }
        } catch OfflineDiarizationError.noSpeechDetected {
            // A short or quiet clip can have words but no speaker segment. Keep the words, as one speaker.
            return []
        }
    }

    /// Finds the people, companies and places named in a transcript with the local model and gives each one label.
    /// 1,500 words a chunk: as many names as 800 in less time; 3,000 loses genitives (S7 probe).
    @concurrent
    nonisolated static func detectPeople(in text: String, known: [Person], model: String,
                                         progress: @escaping @MainActor (Anonymizer.Progress) -> Void = { _ in }) async throws -> [Person] {
        var people = known
        func ask(_ prompt: String) async throws {
            let answer = try await chat(prompt: prompt, model: model, options: Anonymizer.modelOptions)
            // Never the answer itself in the error: it can hold names.
            guard let groups = Anonymizer.groups(answer: answer) else {
                throw Failure("The search for names failed", fix: "The answer from \(model) was not a readable list of names. Try again, or choose another summary model in Settings > General.")
            }
            for kind in Kind.allCases { people = Anonymizer.merge(people, groups[kind] ?? [], kind: kind) }
        }
        let chunks = Anonymizer.chunks(text, words: 1_500)
        for (done, chunk) in chunks.enumerated() {
            await progress(.init(done: done, parts: chunks.count))
            try await ask(Anonymizer.prompt(text: chunk, known: people))
        }
        await progress(.init(done: chunks.count, parts: chunks.count))
        // A second look at the words still left: a name said once is easy to miss in a long chunk (S54).
        people = Anonymizer.labeled(people, in: text)
        if let check = Anonymizer.checkPrompt(in: text, people: people) { try await ask(check) }
        return Anonymizer.withLookalikes(Anonymizer.labeled(people, in: text), in: text)
    }

    /// Suggested fixes (#168): the local model proposes (heard → term) pairs for each part of the transcript, and the guard keeps
    /// only near misses of the allowed terms that are not real words. Temperature 0: the probe's measure. An answer that cannot be
    /// read proposes nothing for its part; a model that does not answer throws.
    static func suggestFixes(_ texts: [String], terms: [String], context: String, language: String, model: String) async throws -> [SuggestedFix] {
        guard let isWord = SpellingDictionary.words(language) else { throw SpellingDictionary.missing(language) }
        let allowed = SuggestedFixes.allowedTerms(terms, context: context, isWord: isWord)
        guard !allowed.isEmpty else { return [] }
        var kept: [SuggestedFix] = []
        for chunk in SuggestedFixes.chunks(texts) {
            try Task.checkCancellation()
            let prompt = SuggestedFixes.prompt(chunk: texts[chunk].joined(separator: "\n"), terms: allowed, context: context,
                                               language: Language.english(language) ?? "the language spoken")
            let answer = try await chat(prompt: prompt, model: model, options: ["temperature": 0])
            kept = SuggestedFixes.kept(SuggestedFixes.proposals(answer: answer), allowed: allowed, turns: texts[chunk], isWord: isWord, after: kept)
        }
        return kept
    }

    /// `TRANSCRIBE_NO_OLLAMA=1`: this run sees a Mac without Ollama (no app, no command, nothing on its port), so a test copy can
    /// walk onboarding and a first transcript as such a user does, without uninstalling anything.
    nonisolated static let ollamaHidden = ProcessInfo.processInfo.environment["TRANSCRIBE_NO_OLLAMA"] == "1"
    /// Ollama's server. Port 9 (discard) has nothing listening on a Mac, so a request there fails as it does without Ollama.
    nonisolated static var ollama: URL { URL(string: ollamaHidden ? "http://127.0.0.1:9" : "http://127.0.0.1:11434")! }

    /// Ollama's own app, which starts its server when opened; else Homebrew's command, `ollamaTool` (`OllamaStart`).
    nonisolated static var ollamaApp: URL? {
        guard !ollamaHidden else { return nil }
        return [URL.applicationDirectory, FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications")]
            .map { $0.appending(path: "Ollama.app") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
    nonisolated static var ollamaTool: URL? {
        ollamaHidden ? nil : ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"].first(where: FileManager.default.isExecutableFile(atPath:))
            .map { URL(fileURLWithPath: $0) }
    }

    /// Ollama's list of its models (`/api/tags`), or nil when its server does not answer.
    @concurrent
    nonisolated static func ollamaTags() async -> Data? {
        var request = URLRequest(url: ollama.appending(path: "api/tags"))
        request.timeoutInterval = 3
        return try? await URLSession.shared.data(for: request).0
    }

    /// Downloads a model into the local Ollama, as `ollama pull` does; returns when it is in. `heard`: each part's progress as
    /// Ollama says it (`OllamaPull` reads its lines). Cancelling the task closes the request, and Ollama stops the pull (it keeps the parts it has,
    /// and a later pull goes on from there).
    @concurrent
    nonisolated static func pull(_ model: String, heard: @escaping @Sendable (OllamaPull.Line) -> Void) async throws {
        var request = URLRequest(url: ollama.appending(path: "api/pull"))
        request.httpMethod = "POST"
        // The longest quiet between two lines: Ollama checks a part's digest before it says so, which takes a while for 8 GB.
        request.timeoutInterval = 300
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model])
        let failure = { (said: String) in let words = OllamaPull.failure(said, model: model); return Failure(words.problem, fix: words.fix) }
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            if (response as? HTTPURLResponse)?.statusCode != 200 {
                // Ollama says why in a line of JSON of its own.
                var body = Data()
                for try await byte in bytes.prefix(65_536) { body.append(byte) }
                if case .error(let said) = OllamaPull.line(body) { throw failure(said) }
                throw Failure.pullStopped
            }
            for try await text in bytes.lines {
                let line = OllamaPull.line(Data(text.utf8))
                switch line {
                case .success: return
                case .error(let said): throw failure(said)
                case .part: heard(line)
                case .other: continue
                }
            }
        } catch let error as URLError where error.code != .cancelled {
            throw error.code == .cannotConnectToHost ? Failure.ollamaStopped(app: ollamaApp != nil) : Failure.pullStopped
        }
        // The answer ended without "success": Ollama stopped, or the connection did.
        throw Failure.pullStopped
    }

    /// Asks the local Ollama server for a summary, or for the names in a transcript.
    @concurrent
    nonisolated static func chat(prompt: String, model: String, options: [String: Int] = [:]) async throws -> String {
        var request = URLRequest(url: ollama.appending(path: "api/chat"))
        request.httpMethod = "POST"
        request.timeoutInterval = 900
        // Ollama's default context is small and it drops the start of long prompts. About 3 bytes per token.
        let context = min(131_072, max(8_192, prompt.utf8.count / 3 + 2_048))
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "stream": false, "think": false,
            "messages": [["role": "user", "content": prompt]],
            "options": (["num_ctx": context, "temperature": 0.2] as [String: Any]).merging(options) { $1 },
        ] as [String: Any])
        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cannotConnectToHost {
            throw ollamaApp != nil ? Failure.ollamaStopped(app: true)
                : ollamaTool != nil ? Failure.ollamaStopped(app: false) : Failure.ollamaMissing
        }
        struct Reply: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message?
            let error: String?
        }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        if let error = reply.error {
            // Ollama 0.40 answers "model 'x' not found".
            throw error.contains("not found") ? Failure.summaryModelMissing(model)
                : Failure("Ollama returned an error", fix: "It said “\(error)”. Try again.")
        }
        return reply.message?.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
