import Foundation

/// Onboarding step 2's words: what a speech model is, the display's voices, a download that stopped.
extension WhisperModel {
    /// What each model of the catalog is, in a sentence or three.
    private static let what = [
        "kb-whisper-large": "From the National Library of Sweden, trained on Swedish speech. The best for Swedish meetings.",
        "whisper-large-v3-turbo": "OpenAI's Whisper, made faster. Good for English and many other languages.",
        "whisper-large-v3": "OpenAI's Whisper at its most accurate, for many languages. Slower than Turbo.",
    ]

    /// "About <model>": what it is and the memory it needs.
    public var about: String {
        [Self.what[name], "Needs \(memory >> 30) GB of memory."].compactMap { $0 }.joined(separator: " ")
    }
}

extension SpokenLanguages {
    /// The display's name for what it shows: a voice for each language.
    public var voicesLabel: String {
        let words = ["No voices yet", "One voice", "Two voices", "Three voices", "Four voices", "Five voices", "Six voices", "Seven voices"]
        return words[min(codes.count, words.count - 1)]
    }
}

extension Onboarding {
    /// The line in place of the download: the failure as the system wrote it.
    public static func downloadStopped(_ failure: String) -> String { failure.isEmpty ? "The download stopped." : "The download stopped. \(failure)" }

    public enum Download: String, Sendable { case speech, summary }

    /// As VoiceOver says it, on whichever step: which of the two downloads stopped, and why.
    public static func downloadStopped(_ download: Download, _ why: String) -> String {
        "The \(download) model's download stopped.\(why.isEmpty ? "" : " " + why)"
    }
}
