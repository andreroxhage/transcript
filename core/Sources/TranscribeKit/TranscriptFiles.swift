import Foundation

/// Which files in a project's folder are transcripts: the agent server lists them by this rule, and onboarding counts them by it, so
/// "N transcripts" is what the apps can read.
public enum TranscriptFiles {
    /// A Markdown file, in any case, that Finder shows.
    public static func isTranscript(_ name: String) -> Bool { !name.hasPrefix(".") && name.lowercased().hasSuffix(".md") }

    /// The transcripts in `folder` that are not Anonymize's copies; none when it is gone. Only names are read.
    public static func originals(in folder: String) -> Int {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter { isTranscript($0) && !($0 as NSString).deletingPathExtension.hasSuffix(Anonymizer.copySuffix) }.count
    }
}
