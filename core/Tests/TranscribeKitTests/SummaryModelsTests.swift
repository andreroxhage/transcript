import Foundation
import Testing
@testable import TranscribeKit

private let gb: UInt64 = 1 << 30
private func mac(memory: UInt64, freeDisk: Int64 = 100_000_000_000) -> ThisMac {
    ThisMac(memory: memory * gb, appleSilicon: true, freeDisk: freeDisk)
}

@Test func theCatalogHasTheUsualModelFirstAndASmallerOne() {
    // Sizes from ollama.com/library/gemma4/tags, read 2026-12-21: 12b is 7.7 to 8.0 GB, e4b 6.6 GB.
    #expect(SummaryModel.catalog.map(\.name) == ["gemma4:12b", "gemma4:e4b"])
    #expect(SummaryModel.named("gemma4:12b")?.bytes == 8_000_000_000)
    #expect(SummaryModel.named("llama3.2") == nil)
}

@Test func aMacWithEnoughMemoryGetsTheUsualModel() {
    #expect(SummaryModel.recommended(on: mac(memory: 16)).name == "gemma4:12b")
    #expect(SummaryModel.named("gemma4:12b")!.fit(on: mac(memory: 16)) == .runsWell)
}

@Test func aMacWithLittleMemoryGetsTheSmallerModel() {
    let small = mac(memory: 8)
    #expect(SummaryModel.recommended(on: small).name == "gemma4:e4b")
    #expect(SummaryModel.named("gemma4:12b")!.fit(on: small) == .doesNotFit("Needs 16 GB of memory. This Mac has 8 GB."))
}

@Test func aFullDiskStopsTheDownloadAndSaysHowMuchIsNeeded() {
    let full = mac(memory: 16, freeDisk: 2_900_000_000)
    #expect(SummaryModel.named("gemma4:12b")!.fit(on: full) == .doesNotFit("Needs 9.0 GB free. This Mac has 2.9 GB."))
    // Already in Ollama: the disk does not matter.
    #expect(SummaryModel.named("gemma4:12b")!.fit(on: full, installed: true) == .runsWell)
}

@Test func whenNoneFitsTheSmallestIsStillNamed() {
    #expect(SummaryModel.recommended(on: mac(memory: 4)).name == "gemma4:e4b")
}

@Test func aRowSaysItIsRecommendedOrWhyItDoesNotFit() {
    let small = mac(memory: 8)
    #expect(SummaryModel.named("gemma4:e4b")!.line(on: small, installed: false) == "Recommended. It fits this Mac.")
    #expect(SummaryModel.named("gemma4:12b")!.line(on: small, installed: false) == "Needs 16 GB of memory. This Mac has 8 GB.")
    #expect(SummaryModel.named("gemma4:12b")!.line(on: mac(memory: 16), installed: true) == "On this Mac. Ready.")
    // Only the recommended one says so.
    #expect(SummaryModel.named("gemma4:12b")!.line(on: mac(memory: 16), installed: false) == "Recommended. It fits this Mac.")
    #expect(SummaryModel.named("gemma4:e4b")!.line(on: mac(memory: 16), installed: false) == "It fits this Mac.")
}

// MARK: The summaries step's state

private func state(installed: Bool = true, answers: Bool = true, hasModel: Bool = false, download: SummaryDownload? = nil,
                   memory: UInt64 = 16) -> SummariesState {
    SummariesState(ollamaInstalled: installed, ollamaAnswers: answers, hasModel: hasModel, download: download, on: mac(memory: memory))
}

@Test func withoutOllamaTheStepSaysWhereToGetIt() {
    #expect(state(installed: false, answers: false) == .noOllama)
    #expect(state(installed: true, answers: false) == .notRunning)
}

@Test func ollamaWithItsModelIsReady() {
    #expect(state(hasModel: true) == .ready)
    #expect(state(hasModel: true, download: .done) == .ready)
    // Pulled, but the setting names another model, which is not there.
    #expect(state(download: .done) == .noModel)
}

@Test func ollamaWithoutTheModelOffersIt() {
    #expect(state() == .noModel)
    #expect(state(memory: 8) == .lowMemory(recommended: SummaryModel.named("gemma4:e4b")!))
}

@Test func aRunningOrStoppedPullShows() {
    #expect(state(download: .running(0.4)) == .downloading)
    #expect(state(download: .failed) == .failed)
}

@Test func theStepNoticesThatOllamaQuitWhateverItShowed() {
    #expect(state(answers: false, hasModel: false, download: .done) == .notRunning)
    #expect(state(answers: false, download: .failed) == .notRunning)
    #expect(state(answers: false, download: .failed).waitsForOllama)
    // Ollama is back: the pull that failed can be tried again.
    #expect(state(download: .failed) == .failed)
}

// MARK: The model summaries use

private let tags = Data(#"{"models":[{"name":"gemma4:e4b"},{"name":"llama3.2:latest"}]}"#.utf8)

@Test func theModelThatIsReadyIsNamed() {
    let small = mac(memory: 8)
    // The setting's model is not in Ollama, the smaller one this Mac should have is.
    #expect(SummaryModel.found(chosen: nil, saved: "gemma4:12b", on: small, tags: tags) == "gemma4:e4b")
    // The setting's own model first.
    #expect(SummaryModel.found(chosen: nil, saved: "llama3.2", on: small, tags: tags) == "llama3.2")
    #expect(SummaryModel.found(chosen: nil, saved: "gemma4:12b", on: mac(memory: 16), tags: tags) == nil)
}

@Test func onlyTheModelSummariesWillUseCountsAsThere() {
    #expect(SummaryModel.isThere("gemma4:12b", found: "gemma4:12b", pulled: nil))
    // Pulled and set: there, before Ollama is asked again, and when it has quit since.
    #expect(SummaryModel.isThere("gemma4:12b", found: nil, pulled: "gemma4:12b"))
    // Pulled, but Settings named another meanwhile.
    #expect(!SummaryModel.isThere("llama3.2", found: nil, pulled: "gemma4:12b"))
    #expect(!SummaryModel.isThere("llama3.2", found: "gemma4:12b", pulled: "gemma4:12b"))
    // The other one is on this Mac already.
    #expect(SummaryModel.isThere("llama3.2", found: "llama3.2", pulled: "gemma4:12b"))
    #expect(!SummaryModel.isThere("gemma4:12b", found: nil, pulled: nil))
}

@Test func aModelChosenOnTheStepIsTheOnlyOneThatWillDo() {
    let small = mac(memory: 8)
    #expect(SummaryModel.found(chosen: "llama3.2", saved: "gemma4:12b", on: small, tags: tags) == "llama3.2")
    #expect(SummaryModel.found(chosen: "lama9", saved: "gemma4:e4b", on: small, tags: tags) == nil)
    #expect(SummaryModel.found(chosen: "", saved: "gemma4:e4b", on: small, tags: tags) == nil)
}

@Test func aModelPulledOrFoundBecomesTheSettingUnlessItWasChangedMeanwhile() {
    #expect(SummaryModel.setting(to: "gemma4:e4b", from: "gemma4:12b", now: "gemma4:12b") == "gemma4:e4b")
    #expect(SummaryModel.setting(to: "gemma4:e4b", from: "gemma4:12b", now: "llama3.2") == "llama3.2")
}

// MARK: A pull has used some of the disk (V5 review)

@Test func theModelBeingPulledFitsAndStaysTheRecommendedOne() {
    // 10 GB were free, and the usual model's 8 GB are half in.
    var disk = mac(memory: 16, freeDisk: 6_000_000_000)
    #expect(SummaryModel.recommended(on: disk).name == "gemma4:e4b")
    disk.fetching = ["gemma4:12b"]
    #expect(SummaryModel.recommended(on: disk).name == "gemma4:12b")
    #expect(SummaryModel.named("gemma4:12b")!.line(on: disk, installed: false) == "Recommended. It fits this Mac.")
}

@Test func aPullThatStoppedNeedsRoomOnlyForTheRest() {
    var disk = mac(memory: 16, freeDisk: 6_000_000_000)
    disk.fetched = ["gemma4:12b": 4_000_000_000]
    #expect(SummaryModel.recommended(on: disk).name == "gemma4:12b")
    disk.fetched = ["gemma4:12b": 1_000_000_000]
    #expect(SummaryModel.named("gemma4:12b")!.fit(on: disk) == .doesNotFit("Needs 8.0 GB free. This Mac has 6.0 GB."))
}
