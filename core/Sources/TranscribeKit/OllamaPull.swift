import Foundation

/// A summary model's pull through the local Ollama (`POST /api/pull`), which answers in lines of JSON as it goes: what a line says,
/// how far the whole pull is, the time it has left, and its errors in plain words. The app does only the HTTP (`Engine.pull`).
public enum OllamaPull {
    /// One line of Ollama's answer.
    public enum Line: Sendable, Equatable {
        /// So many bytes of one part (a layer, by its digest) of so many.
        case part(String, bytes: Int64, of: Int64)
        case success
        /// Ollama's own words.
        case error(String)
        /// "pulling manifest", "verifying sha256 digest" and the like: nothing to show.
        case other
    }

    private struct Status: Decodable { let status: String?, error: String?, digest: String?, total: Int64?, completed: Int64? }
    private static let decoder = JSONDecoder()

    public static func line(_ data: Data) -> Line {
        guard let status = try? decoder.decode(Status.self, from: data) else { return .other }
        if let error = status.error { return .error(error) }
        if let digest = status.digest, let total = status.total, total > 0 { return .part(digest, bytes: min(status.completed ?? 0, total), of: total) }
        return status.status == "success" ? .success : .other
    }

    /// The whole pull: the parts Ollama has named, against the catalog's size until they add up to more.
    public struct Progress: Sendable, Equatable {
        private var parts: [String: Part] = [:]
        private let expected: Int64
        /// The part done, 0…1. It never goes back, though a new part makes the whole larger.
        public private(set) var done = 0.0

        private struct Part: Sendable, Equatable { var bytes, total: Int64 }

        /// `expected`: the catalog's bytes, 0 for a model outside it.
        public init(expected: Int64) { self.expected = expected }

        public var bytes: Int64 { parts.values.reduce(0) { $0 + $1.bytes } }
        public var total: Int64 { max(expected, parts.values.reduce(0) { $0 + $1.total }) }

        public mutating func add(_ line: Line) {
            guard case .part(let digest, let bytes, let total) = line else { return }
            parts[digest] = Part(bytes: bytes, total: total)
            if self.total > 0 { done = max(done, min(1, Double(self.bytes) / Double(self.total))) }
        }
    }

    /// The time left from the pace since the first part done that was seen (as the speech model's download).
    public struct Pace: Sendable {
        private var start: (date: Date, done: Double)?

        public init() {}

        /// Nil until the pace is known, and while nothing moves.
        public mutating func secondsLeft(_ done: Double, at date: Date = .now) -> Double? {
            guard let start else { self.start = (date, done); return nil }
            let pace = (done - start.done) / date.timeIntervalSince(start.date)
            return pace > 0 ? (1 - done) / pace : nil
        }
    }

    /// The download stopped without Ollama saying why: the connection, Ollama's or the internet's.
    public static let stopped = (problem: "The download stopped", fix: "Check the internet connection, then try again.")

    /// Ollama's error as a problem and its fix.
    public static func failure(_ said: String, model: String) -> (problem: String, fix: String) {
        let words = said.lowercased()
        if words.contains("file does not exist") || words.contains("not found") {
            return ("Ollama has no model \(model)", "Check its name on ollama.com, then try again.")
        }
        if words.contains("no space left") { return ("This Mac is out of disk space", "Free some space, then try again.") }
        if ["dial tcp", "no such host", "connection", "timeout", "i/o", "eof"].contains(where: words.contains) { return stopped }
        return ("The download stopped", "Ollama says “\(said)”. Try again.")
    }
}

extension SummariesState {
    /// No Ollama, or it does not answer: the step asks it again every 2 s.
    public var waitsForOllama: Bool { self == .noOllama || self == .notRunning }
    /// The pull's ruler shows under the list.
    public var showsPull: Bool { self == .downloading || self == .failed }
    /// Nothing writes the summary: the picture's page stays empty.
    public var emptyPage: Bool { waitsForOllama || self == .failed }
}
