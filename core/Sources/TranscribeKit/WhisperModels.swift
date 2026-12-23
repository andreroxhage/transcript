import Foundation

/// What this Mac has for a model, read by the app: `ProcessInfo.physicalMemory`, the chip, the models folder's free disk.
public struct ThisMac: Sendable, Equatable {
    public let memory: UInt64
    public let appleSilicon: Bool
    public let freeDisk: Int64
    /// What stopped and running downloads have put on the disk, by model name, read with `freeDisk`: it is not needed again.
    public var fetched: [String: Int64]
    /// The models downloading now: each had room when it started, and `freeDisk` falls because of it.
    public var fetching: Set<String> = []

    public init(memory: UInt64, appleSilicon: Bool, freeDisk: Int64, fetched: [String: Int64] = [:]) {
        self.memory = memory
        self.appleSilicon = appleSilicon
        self.freeDisk = freeDisk
        self.fetched = fetched
    }

    /// The free disk a model's download needs, speech or summary: what is left of it, and 1 GB to spare.
    func room(for name: String, bytes: Int64) -> Int64 { max(0, bytes - (fetched[name] ?? 0)) + 1_000_000_000 }
    func hasRoom(for name: String, bytes: Int64) -> Bool { fetching.contains(name) || freeDisk >= room(for: name, bytes: bytes) }
}

/// How a model fits this Mac. The reason is one sentence for the display.
public enum ModelFit: Sendable, Equatable {
    case runsWell
    case runsSlowly(String)
    case doesNotFit(String)
}

/// A whisper.cpp model the app can download from the address setup uses.
public struct WhisperModel: Sendable, Equatable {
    public let name: String
    public let title: String
    public let url: URL
    /// The download's size.
    public let bytes: Int64
    /// The peak memory a transcription uses (S40's measure).
    public let memory: UInt64
    /// Runs best on Apple Silicon (whisper.cpp's Metal path).
    public let appleSilicon: Bool

    public static let catalog = [
        WhisperModel(name: "kb-whisper-large", title: "KB-Whisper Large (Swedish)",
                     url: URL(string: "https://huggingface.co/KBLab/kb-whisper-large/resolve/main/ggml-model.bin")!,
                     bytes: 3_095_033_483, memory: 4 << 30, appleSilicon: true),
        WhisperModel(name: "whisper-large-v3-turbo", title: "Whisper Large v3 Turbo",
                     url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin")!,
                     bytes: 1_624_555_275, memory: 2 << 30, appleSilicon: true),
        WhisperModel(name: "whisper-large-v3", title: "Whisper Large v3",
                     url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3.bin")!,
                     bytes: 3_095_033_483, memory: 4 << 30, appleSilicon: true),
    ]

    /// Without the language it is for: "KB-Whisper Large", as the download line names it.
    public var shortTitle: String { title.components(separatedBy: " (").first ?? title }

    public static func named(_ name: String) -> WhisperModel? { catalog.first { $0.name == name } }

    /// Twice and four times what the model uses, because macOS, the speaker model and the summary model share the memory.
    public func fit(on mac: ThisMac, installed: Bool) -> ModelFit {
        if mac.memory < 2 * memory {
            return .doesNotFit("\(title) needs \(Self.memory(2 * memory)) of memory. This Mac has \(Self.memory(mac.memory)).")
        }
        if !installed && !mac.hasRoom(for: name, bytes: bytes) {
            return .doesNotFit("\(title) needs \(Self.disk(mac.room(for: name, bytes: bytes))) free on the disk to download. This Mac has \(Self.disk(mac.freeDisk)) free.")
        }
        if mac.memory < 4 * memory { return .runsSlowly("Runs slowly with \(Self.memory(mac.memory)) of memory.") }
        if appleSilicon && !mac.appleSilicon { return .runsSlowly("Runs slowly without Apple Silicon.") }
        return .runsWell
    }

    /// The menu item's second line: "Uses 4 GB of memory · 3.1 GB download · Apple Silicon · Runs well on this Mac".
    public func needs(on mac: ThisMac, installed: Bool) -> String {
        let fit: String = switch fit(on: mac, installed: installed) {
        case .runsWell: "Runs well on this Mac"
        case .runsSlowly: "Runs slowly on this Mac"
        case .doesNotFit: "Does not fit this Mac"
        }
        let parts: [String?] = ["Uses \(Self.memory(memory)) of memory", installed ? "Downloaded" : "\(Self.disk(bytes)) download",
                                appleSilicon ? "Apple Silicon" : nil, fit]
        return parts.compactMap(\.self).joined(separator: " · ")
    }

    static func memory(_ bytes: UInt64) -> String { Size.memory(bytes) }
    static func disk(_ bytes: Int64) -> String { Size.disk(bytes) }
}

/// A model's sizes in words, the same for speech and summary models.
enum Size {
    // Memory in GiB, so a Mac sold as 8 GB (8 GiB physical) reads "8 GB"; disk and downloads in decimal GB, as Finder shows them.
    static func memory(_ bytes: UInt64) -> String { String(format: "%.0f GB", Double(bytes) / Double(1 << 30)) }
    static func disk(_ bytes: Int64) -> String { String(format: "%.1f GB", Double(bytes) / 1_000_000_000) }
}

/// The Silero voice-activity model whisper.cpp uses to skip silence, downloaded beside the Models folder.
public struct VoiceModel: Sendable, Equatable {
    public let file: String
    public let url: URL
    public let bytes: Int64

    public static let silero = VoiceModel(file: "silero-vad.bin",
                                          url: URL(string: "https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin")!,
                                          bytes: 885_098)
}

/// Downloads a model so that its final name only ever holds a whole file. A stopped download keeps its partial file and resumes from it.
public enum ModelDownload {
    public enum Failure: Error, Equatable { case status(Int), incomplete }

    /// Beside the destination, so the last step is a rename, and with a stable name, so the next try finds it.
    public static func partial(for destination: URL) -> URL {
        destination.deletingLastPathComponent().appending(path: ".\(destination.lastPathComponent).partial")
    }

    /// The bytes a stopped or running download has put there.
    public static func fetched(for destination: URL) -> Int64 {
        (try? partial(for: destination).resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    /// Downloads `url` to `destination`, reporting the fraction done (0…1). Task cancellation stops it; a failure replaces nothing.
    /// Only a `Range` header is added to a plain GET.
    public static func file(from url: URL, to destination: URL, configuration: URLSessionConfiguration = .default,
                            progress: @escaping @Sendable (Double) -> Void) async throws {
        let partial = partial(for: destination)
        let offset = fetched(for: destination)
        var request = URLRequest(url: url)
        if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        let fetch = Fetch(partial: partial, report: progress)
        let session = URLSession(configuration: configuration, delegate: fetch, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { fetch.done = $0; task.resume() }
        } onCancel: { task.cancel() }
        try Task.checkCancellation()
        _ = try FileManager.default.replaceItemAt(destination, withItemAt: partial)
        progress(1)
    }

    /// Writes the body's chunks straight to the partial file: a model is 3 GB. Its callbacks come one at a time on the session's queue.
    private final class Fetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let partial: URL, report: @Sendable (Double) -> Void
        var done: CheckedContinuation<Void, Error>?
        var file: FileHandle?
        var written: Int64 = 0, expected: Int64?
        var failure: Error?

        init(partial: URL, report: @escaping @Sendable (Double) -> Void) {
            (self.partial, self.report) = (partial, report)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            // A file URL (the tests) has no status: it is the whole file.
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            do {
                guard (200..<300).contains(status) else {
                    // 416: the partial is longer than the file, or the file changed; start clean next time.
                    if status == 416 { try? FileManager.default.removeItem(at: partial) }
                    throw Failure.status(status)
                }
                if !FileManager.default.fileExists(atPath: partial.path) { FileManager.default.createFile(atPath: partial.path, contents: nil) }
                let file = try FileHandle(forWritingTo: partial)
                self.file = file
                // 206 continues the partial; any other 2xx is the whole file, so the server ignored the range.
                written = status == 206 ? Int64(try file.seekToEnd()) : 0
                if status != 206 { try file.truncate(atOffset: 0) }
                if response.expectedContentLength > 0 { expected = written + response.expectedContentLength }
                completionHandler(.allow)
            } catch {
                failure = error
                completionHandler(.cancel)
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            do {
                try file?.write(contentsOf: data)
                written += Int64(data.count)
                if let expected { report(Double(written) / Double(expected)) }
            } catch {
                failure = error
                dataTask.cancel()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            try? file?.close()
            if error == nil, failure == nil, let expected, written != expected {
                // The server closed early or sent more than it said: the partial cannot be trusted.
                try? FileManager.default.removeItem(at: partial)
                failure = Failure.incomplete
            }
            if let error = failure ?? error { done?.resume(throwing: error) } else { done?.resume() }
            done = nil
        }
    }
}
