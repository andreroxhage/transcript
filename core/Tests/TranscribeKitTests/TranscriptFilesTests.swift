import Foundation
import Testing
@testable import TranscribeKit

// Onboarding V5 step 6: "N transcripts" beside a project, by the rule the agent server lists files with.
struct TranscriptFilesTests {
    @Test func aTranscriptIsAVisibleMarkdownFileInAnyCase() {
        #expect(TranscriptFiles.isTranscript("Kickoff.md"))
        #expect(TranscriptFiles.isTranscript("Kickoff.MD"))
        #expect(!TranscriptFiles.isTranscript(".Kickoff.md"))
        #expect(!TranscriptFiles.isTranscript("Kickoff.caf"))
        #expect(!TranscriptFiles.isTranscript("Kickoff.md.txt"))
    }

    @Test func theCountLeavesOutAnonymizedCopiesHiddenFilesAndRecordings() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "transcript-files-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["Kickoff.md", "Retro.MD", "Kickoff\(Anonymizer.copySuffix).md", ".Draft.md", "Kickoff.caf", "notes.txt"] {
            try Data().write(to: folder.appending(path: name))
        }
        #expect(TranscriptFiles.originals(in: folder.path) == 2)
    }

    @Test func aFolderThatIsGoneHasNone() {
        #expect(TranscriptFiles.originals(in: "/nonexistent-\(UUID().uuidString)") == 0)
    }
}
