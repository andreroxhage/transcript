import Foundation

/// Suggested fixes (#168) the owner has not reviewed yet, by transcript, kept across a restart in a file of their own: opening a
/// transcript never rewrites its Markdown.
public struct PendingFixes: Codable, Equatable, Sendable {
    private struct Entry: Codable, Equatable, Sendable {
        /// The transcript's turn starts when its fixes were found: another transcript at the same path does not pick them up.
        var starts: [Double]
        var fixes: [SuggestedFix]
    }
    /// By the transcript's path.
    private var entries: [String: Entry] = [:]

    public init() {}

    /// The file's fixes; none when it is missing or unreadable.
    public static func read(_ file: URL) -> PendingFixes {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(PendingFixes.self, from: $0) } ?? PendingFixes()
    }

    public func write(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }

    /// The fixes of the transcript at `key` that still hold for its `turns`: each only in the turns that still have its heard words
    /// (the guard's check), none where no turn has them.
    public func fixes(at key: String, turns: [Turn]) -> [SuggestedFix] {
        guard let entry = entries[key], entry.starts == turns.map(\.start) else { return [] }
        return SuggestedFixes.fresh(entry.fixes, in: turns.map(\.text))
    }

    /// The transcript at `from` is now at `to`, renamed or moved to another project.
    public mutating func move(_ from: String, to: String) {
        guard from != to, let entry = entries.removeValue(forKey: from) else { return }
        entries[to] = entry
    }

    /// Keeps `fixes` for the transcript at `key`; none forgets it.
    public mutating func set(_ fixes: [SuggestedFix], at key: String, turns: [Turn]) {
        entries[key] = fixes.isEmpty ? nil : Entry(starts: turns.map(\.start), fixes: fixes)
    }
}
