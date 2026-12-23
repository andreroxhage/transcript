import Foundation
import Testing
@testable import TranscribeKit

/// A folder of its own with one made-up audio file.
private func made(_ name: String, _ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "RecordingTitle-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: name)
    try Data("ljud".utf8).write(to: file)
    try body(file)
}

@Test func aRecordingKeepsTheTitleAsTypedWithItsFile() throws {
    try made("2026-12-23 Q1-Q2- plan.caf") { (file: URL) throws in
        #expect(RecordingTitle.read(file) == nil)
        RecordingTitle.write("Q1/Q2: plan för Åre", to: file)
        #expect(RecordingTitle.read(file) == "Q1/Q2: plan för Åre")
        // The sound is not touched.
        #expect(try Data(contentsOf: file) == Data("ljud".utf8))
        RecordingTitle.remove(from: file)
        #expect(RecordingTitle.read(file) == nil)
    }
}

/// Renamed or copied in Finder: the name given there is the newer one.
@Test func aTitleIsForTheNameItWasWrittenFor() throws {
    try made("Recording 2026-12-23 10.12.00.caf") { (file: URL) throws in
        RecordingTitle.write("Kickoff", to: file)
        let other = file.deletingLastPathComponent().appending(path: "Intervju.caf")
        try FileManager.default.moveItem(at: file, to: other)
        #expect(RecordingTitle.read(other) == nil)
        RecordingTitle.write("Kickoff", to: other)
        #expect(RecordingTitle.read(other) == "Kickoff")
    }
}

@Test func aFileNameStoredDecomposedStillHasItsTitle() throws {
    try made("Möte.caf".decomposedStringWithCanonicalMapping) { (file: URL) throws in
        RecordingTitle.write("Möte ett", to: file)
        #expect(RecordingTitle.read(file.deletingLastPathComponent().appending(path: "Möte.caf".precomposedStringWithCanonicalMapping)) == "Möte ett")
    }
}

@Test func aFileThatIsGoneHasNoTitle() {
    let gone = URL(fileURLWithPath: "/tmp/\(UUID().uuidString).caf")
    RecordingTitle.write("Kickoff", to: gone)
    #expect(RecordingTitle.read(gone) == nil)
    #expect(!FileManager.default.fileExists(atPath: gone.path))
}
