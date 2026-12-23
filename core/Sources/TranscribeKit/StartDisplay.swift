import Foundation

/// The line under 0:00 on a start page Record can start from (S58 D12). A download does not block Record, so it is this line, not a
/// title; the privacy fact comes back when it ends.
public enum StartDisplay {
    public struct Download: Sendable, Equatable {
        public var title: String
        public var done: Double
        public var failed: Bool
        public init(title: String, done: Double, failed: Bool) { (self.title, self.done, self.failed) = (title, done, failed) }
    }

    /// A failed download is the file-ready screen's to say (with Try Again), and onboarding has its own line.
    public static func line(download: Download?, onboarding: Bool) -> String {
        guard let download, !download.failed, !onboarding else { return "Everything stays on this Mac." }
        return downloading(download.title, download.done)
    }

    /// The start page's and the file-ready screen's words for one download, so it reads the same on both.
    public static func downloading(_ title: String, _ done: Double) -> String { "Downloading \(title)… \(Int(done * 100)) %" }
}
