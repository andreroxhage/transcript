import CryptoKit
import Foundation
import Testing
@testable import TranscribeKit

private let gib: UInt64 = 1 << 30
private let roomy = ThisMac(memory: 32 * gib, appleSilicon: true, freeDisk: 100_000_000_000)

@Test func theCatalogKnowsItsThreeModels() {
    #expect(WhisperModel.catalog.map(\.name) == ["kb-whisper-large", "whisper-large-v3-turbo", "whisper-large-v3"])
    let large = WhisperModel.named("whisper-large-v3")
    #expect(large?.title == "Whisper Large v3")
    #expect(large?.bytes == 3_095_033_483)
    #expect(WhisperModel.named("kb-whisper-large")?.title == "KB-Whisper Large (Swedish)")
    #expect(WhisperModel.named("ggml-custom-medium") == nil)
}

/// Each address names a commit, which the publisher cannot change, and the hash is the file users have downloaded since 1.0.
@Test func everyModelIsPinnedToACommitAndItsHash() {
    let pinned = WhisperModel.catalog.map { [$0.url.absoluteString, $0.sha256] }
    #expect(pinned == [
        ["https://huggingface.co/KBLab/kb-whisper-large/resolve/d5d5984b4d8f7c4847a8ea203f1976285fb28300/ggml-model.bin",
         "b66f2dda369a88f6c03fe37326d7cc37aa216f6f34e6fc1be686e497ba9c2f39"],
        ["https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin",
         "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69"],
        ["https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3.bin",
         "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2"],
    ])
}

@Test func aModelRunsWellWithFourTimesItsMemoryOnAppleSilicon() {
    let large = WhisperModel.named("whisper-large-v3")!
    #expect(large.fit(on: roomy, installed: false) == .runsWell)
    #expect(large.fit(on: ThisMac(memory: 16 * gib, appleSilicon: true, freeDisk: 0), installed: true) == .runsWell)
}

@Test func aModelDoesNotFitUnderTwiceItsMemory() {
    let large = WhisperModel.named("whisper-large-v3")!
    #expect(large.fit(on: ThisMac(memory: 4 * gib, appleSilicon: true, freeDisk: 100_000_000_000), installed: true)
            == .doesNotFit("Whisper Large v3 needs 8 GB of memory. This Mac has 4 GB."))
    // Turbo uses half as much, so the same Mac runs it, slowly.
    #expect(WhisperModel.named("whisper-large-v3-turbo")!.fit(on: ThisMac(memory: 4 * gib, appleSilicon: true, freeDisk: 0), installed: true)
            == .runsSlowly("Runs slowly with 4 GB of memory."))
}

@Test func aModelNotDownloadedDoesNotFitWithoutRoomForItsDownload() {
    let large = WhisperModel.named("whisper-large-v3")!
    let full = ThisMac(memory: 32 * gib, appleSilicon: true, freeDisk: 1_200_000_000)
    #expect(large.fit(on: full, installed: false)
            == .doesNotFit("Whisper Large v3 needs 4.1 GB free on the disk to download. This Mac has 1.2 GB free."))
    // Downloaded already: the disk does not matter.
    #expect(large.fit(on: full, installed: true) == .runsWell)
    // Memory is checked first.
    #expect(large.fit(on: ThisMac(memory: 4 * gib, appleSilicon: true, freeDisk: 0), installed: false)
            == .doesNotFit("Whisper Large v3 needs 8 GB of memory. This Mac has 4 GB."))
}

@Test func aDownloadUnderWayCountsWhatItHasBrought() {
    let large = WhisperModel.named("whisper-large-v3")!
    var full = ThisMac(memory: 32 * gib, appleSilicon: true, freeDisk: 1_200_000_000, fetched: ["whisper-large-v3": 2_095_033_483])
    #expect(large.fit(on: full, installed: false)
            == .doesNotFit("Whisper Large v3 needs 2.0 GB free on the disk to download. This Mac has 1.2 GB free."))
    // More on the disk than the catalog says still leaves the 1 GB to spare.
    full.fetched = ["whisper-large-v3": 4_000_000_000]
    #expect(large.fit(on: full, installed: false) == .runsWell)
    (full.fetched, full.fetching) = ([:], ["whisper-large-v3"])
    #expect(large.fit(on: full, installed: false) == .runsWell)
}

@Test func aModelRunsSlowlyUnderFourTimesItsMemoryOrWithoutAppleSilicon() {
    let large = WhisperModel.named("whisper-large-v3")!
    #expect(large.fit(on: ThisMac(memory: 8 * gib, appleSilicon: true, freeDisk: 0), installed: true) == .runsSlowly("Runs slowly with 8 GB of memory."))
    #expect(large.fit(on: ThisMac(memory: 32 * gib, appleSilicon: false, freeDisk: 0), installed: true) == .runsSlowly("Runs slowly without Apple Silicon."))
}

@Test func theMenuItemSaysWhatTheModelNeedsAndHowItFits() {
    let large = WhisperModel.named("whisper-large-v3")!
    #expect(large.needs(on: roomy, installed: false) == "Uses 4 GB of memory · 3.1 GB download · Apple Silicon · Runs well on this Mac")
    #expect(large.needs(on: roomy, installed: true) == "Uses 4 GB of memory · Downloaded · Apple Silicon · Runs well on this Mac")
    #expect(WhisperModel.named("whisper-large-v3-turbo")!.needs(on: roomy, installed: false)
            == "Uses 2 GB of memory · 1.6 GB download · Apple Silicon · Runs well on this Mac")
    #expect(large.needs(on: ThisMac(memory: 8 * gib, appleSilicon: true, freeDisk: 0), installed: true)
            == "Uses 4 GB of memory · Downloaded · Apple Silicon · Runs slowly on this Mac")
    #expect(large.needs(on: ThisMac(memory: 4 * gib, appleSilicon: true, freeDisk: 0), installed: false)
            == "Uses 4 GB of memory · 3.1 GB download · Apple Silicon · Does not fit this Mac")
}

@Test func theNewLargeModelKeepsItsLanguageAndKBWhisperGivesWay() {
    #expect(TranscriptionSettings.model("whisper-large-v3", language: "en") == "whisper-large-v3")
    #expect(TranscriptionSettings.model("whisper-large-v3", language: "sv") == "whisper-large-v3")
    #expect(TranscriptionSettings.model("kb-whisper-large", language: "en") == "whisper-large-v3-turbo")
    #expect(TranscriptionSettings.model("kb-whisper-large", language: "sv") == "kb-whisper-large")
}

private final class Fractions: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []
    func add(_ value: Double) { lock.withLock { values.append(value) } }
    var all: [Double] { lock.withLock { values } }
}

@Test func aDownloadArrivesWholeUnderItsNameAndReportsProgress() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = folder.appending(path: "source.bin"), destination = folder.appending(path: "Models/whisper-large-v3.bin")
    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = Data((0..<2_000_000).map { UInt8($0 % 251) })
    try data.write(to: source)
    let fractions = Fractions()

    let sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    try await ModelDownload.file(from: source, to: destination, sha256: sha256) { fractions.add($0) }

    #expect(try Data(contentsOf: destination) == data)
    #expect(fractions.all.last == 1)
    #expect(fractions.all.allSatisfy { (0...1).contains($0) })
    // Nothing else is left beside the model.
    #expect(try FileManager.default.contentsOfDirectory(atPath: destination.deletingLastPathComponent().path) == ["whisper-large-v3.bin"])
}

@Test func aFailedDownloadLeavesNothingUnderTheName() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appending(path: "whisper-large-v3.bin")

    await #expect(throws: (any Error).self) {
        try await ModelDownload.file(from: folder.appending(path: "missing.bin"), to: destination, sha256: "") { _ in }
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
}
