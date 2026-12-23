import CryptoKit
import Darwin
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
    /// At a fixed commit, so the publisher cannot change the file behind it.
    public let url: URL
    /// The file's SHA-256 in hex: a download that does not match it is deleted.
    public let sha256: String
    /// The download's size.
    public let bytes: Int64
    /// The peak memory a transcription uses (S40's measure).
    public let memory: UInt64
    /// Runs best on Apple Silicon (whisper.cpp's Metal path).
    public let appleSilicon: Bool

    public static let catalog = [
        WhisperModel(name: "kb-whisper-large", title: "KB-Whisper Large (Swedish)",
                     url: URL(string: "https://huggingface.co/KBLab/kb-whisper-large/resolve/d5d5984b4d8f7c4847a8ea203f1976285fb28300/ggml-model.bin")!,
                     sha256: "b66f2dda369a88f6c03fe37326d7cc37aa216f6f34e6fc1be686e497ba9c2f39",
                     bytes: 3_095_033_483, memory: 4 << 30, appleSilicon: true),
        WhisperModel(name: "whisper-large-v3-turbo", title: "Whisper Large v3 Turbo",
                     url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin")!,
                     sha256: "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69",
                     bytes: 1_624_555_275, memory: 2 << 30, appleSilicon: true),
        WhisperModel(name: "whisper-large-v3", title: "Whisper Large v3",
                     url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3.bin")!,
                     sha256: "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2",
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
    public let sha256: String
    public let bytes: Int64

    public static let silero = VoiceModel(
        file: "silero-vad.bin",
        url: URL(string: "https://huggingface.co/ggml-org/whisper-vad/resolve/9ffd54a1e1ee413ddf265af9913beaf518d1639b/ggml-silero-v6.2.0.bin")!,
        sha256: "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987", bytes: 885_098)
}

/// Downloads a model so that its final name only ever holds a whole file, and only the file its hash names.
/// A stopped download keeps its partial file and resumes from it.
public enum ModelDownload {
    public enum Failure: Error, Equatable {
        case status(Int), incomplete, mismatch

        /// The reason after "The download stopped.": the problem, and the fix where there is one.
        public var words: String {
            switch self {
            case .status(let code): "The server answered \(code). Download it again."
            case .incomplete: "The download ended before the whole file arrived. Download it again."
            case .mismatch: "The file that arrived is not the one Transcript expects, so it was deleted. Download it again."
            }
        }
    }

    /// Beside the destination, so the last step is a rename, and with a stable name, so the next try finds it.
    public static func partial(for destination: URL) -> URL {
        destination.deletingLastPathComponent().appending(path: ".\(destination.lastPathComponent).partial")
    }

    /// The bytes a stopped or running download has put there.
    public static func fetched(for destination: URL) -> Int64 {
        (try? partial(for: destination).resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    /// Downloads `url` to `destination`, reporting the fraction done (0…1). Task cancellation stops it; a failure replaces nothing.
    /// Only `Range` and `If-Range` headers are added to a plain GET. The file lands only if its SHA-256 is `sha256`.
    public static func file(from url: URL, to destination: URL, sha256: String, configuration: URLSessionConfiguration = .default,
                            progress: @escaping @Sendable (Double) -> Void) async throws {
        let partial = partial(for: destination)
        // A second try only after a range that started somewhere else: by then the partial is gone, so it asks for the whole file.
        for _ in 0..<2 {
            let offset = fetched(for: destination)
            var request = URLRequest(url: url)
            if offset > 0 {
                request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
                // The file this partial began: if it changed since, the server sends the new one whole and the partial starts over.
                if let validator = Validator.read(partial) { request.setValue(validator, forHTTPHeaderField: "If-Range") }
            }
            let fetch = Fetch(partial: partial, offset: offset, report: progress)
            let session = URLSession(configuration: configuration, delegate: fetch, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            let task = session.dataTask(with: request)
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { fetch.done = $0; task.resume() }
            } onCancel: { task.cancel() }
            try Task.checkCancellation()
            if !fetch.restart { break }
        }
        // A second wrong range leaves no partial.
        guard FileManager.default.fileExists(atPath: partial.path) else { throw Failure.incomplete }
        guard try hash(of: partial) == sha256.lowercased() else {
            try? FileManager.default.removeItem(at: partial)
            throw Failure.mismatch
        }
        Validator.remove(partial)
        _ = try FileManager.default.replaceItemAt(destination, withItemAt: partial)
        progress(1)
    }

    /// In 1 MB pieces: a model is 3 GB.
    static func hash(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The `If-Range` value for a partial file, kept in an extended attribute so it goes wherever the partial goes.
    enum Validator {
        static let name = "transcript.download.validator"

        /// A strong ETag, else Last-Modified. A weak ETag cannot be used in `If-Range` (RFC 9110, 13.1.5).
        static func of(_ response: HTTPURLResponse) -> String? {
            if let etag = response.value(forHTTPHeaderField: "ETag"), !etag.hasPrefix("W/") { return etag }
            return response.value(forHTTPHeaderField: "Last-Modified")
        }

        static func read(_ file: URL) -> String? {
            let size = getxattr(file.path, name, nil, 0, 0, 0)
            guard size > 0 else { return nil }
            var bytes = [UInt8](repeating: 0, count: size)
            guard getxattr(file.path, name, &bytes, size, 0, 0) == size else { return nil }
            return String(decoding: bytes, as: UTF8.self)
        }

        static func write(_ value: String?, to file: URL) {
            guard let value else { return remove(file) }
            let bytes = Array(value.utf8)
            setxattr(file.path, name, bytes, bytes.count, 0, 0)
        }

        static func remove(_ file: URL) { removexattr(file.path, name, 0) }
    }

    /// Writes the body's chunks straight to the partial file: a model is 3 GB. Its callbacks come one at a time on the session's queue.
    private final class Fetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let partial: URL, offset: Int64, report: @Sendable (Double) -> Void
        var done: CheckedContinuation<Void, Error>?
        var file: FileHandle?
        var written: Int64 = 0, expected: Int64?
        var failure: Error?
        /// The server sent a range other than the one asked for: the partial is gone and the download starts over.
        var restart = false
        /// Nothing is left past the partial's end: the hash decides.
        var whole = false

        init(partial: URL, offset: Int64, report: @escaping @Sendable (Double) -> Void) {
            (self.partial, self.offset, self.report) = (partial, offset, report)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            // A file URL (the tests) has no status: it is the whole file.
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 200
            do {
                guard (200..<300).contains(status) else {
                    // 416: the partial already holds the whole file (the app quit while hashing it) or is longer than the file. The
                    // hash decides: it lands, or it is deleted so the next try starts clean.
                    if status == 416, offset > 0 {
                        whole = true
                        completionHandler(.cancel)
                        return
                    }
                    throw Failure.status(status)
                }
                // A 206 must continue exactly where the partial ends, or the file would be stitched from the wrong pieces.
                if status == 206, Self.start(of: http?.value(forHTTPHeaderField: "Content-Range")) != offset {
                    try? FileManager.default.removeItem(at: partial)
                    restart = true
                    completionHandler(.cancel)
                    return
                }
                if !FileManager.default.fileExists(atPath: partial.path) { FileManager.default.createFile(atPath: partial.path, contents: nil) }
                let file = try FileHandle(forWritingTo: partial)
                self.file = file
                // 206 continues the partial; any other 2xx is the whole file: the server ignored the range, or the file changed.
                written = status == 206 ? Int64(try file.seekToEnd()) : 0
                if status != 206 {
                    try file.truncate(atOffset: 0)
                    Validator.write(http.flatMap(Validator.of), to: partial)
                }
                if response.expectedContentLength > 0 { expected = written + response.expectedContentLength }
                completionHandler(.allow)
            } catch {
                failure = error
                completionHandler(.cancel)
            }
        }

        /// The first byte of "bytes 4000-9999/10000".
        static func start(of contentRange: String?) -> Int64? {
            guard let contentRange, contentRange.hasPrefix("bytes ") else { return nil }
            return Int64(contentRange.dropFirst(6).prefix { $0 != "-" })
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
            if restart || whole { done?.resume() } else if let error = failure ?? error { done?.resume(throwing: error) } else { done?.resume() }
            done = nil
        }
    }
}
