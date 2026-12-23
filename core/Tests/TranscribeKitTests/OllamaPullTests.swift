import Foundation
import Testing
@testable import TranscribeKit

private func read(_ json: String) -> OllamaPull.Line { OllamaPull.line(Data(json.utf8)) }

@Test func aPullLineWithAPartSaysHowFarThatPartIs() {
    #expect(read(#"{"status":"pulling a1","digest":"sha256:a1","total":1000,"completed":400}"#) == .part("sha256:a1", bytes: 400, of: 1000))
    // Ollama names a part before it has any of it: no "completed" yet.
    #expect(read(#"{"status":"pulling b2","digest":"sha256:b2","total":10}"#) == .part("sha256:b2", bytes: 0, of: 10))
}

@Test func theOtherPullLinesAreSuccessErrorOrNothingToShow() {
    #expect(read(#"{"status":"success"}"#) == .success)
    #expect(read(#"{"error":"pull model manifest: file does not exist"}"#) == .error("pull model manifest: file does not exist"))
    #expect(read(#"{"status":"pulling manifest"}"#) == .other)
    #expect(read(#"{"status":"verifying sha256 digest"}"#) == .other)
    #expect(read("not json") == .other)
}

@Test func progressAddsThePartsAndNeverGoesBack() {
    var progress = OllamaPull.Progress(expected: 1000)
    progress.add(.part("a", bytes: 500, of: 900))
    #expect(progress.bytes == 500 && progress.total == 1000 && progress.done == 0.5)
    // A new part makes the whole larger than the catalog said: the part done may fall, the ruler does not.
    progress.add(.part("b", bytes: 0, of: 600))
    #expect(progress.total == 1500 && progress.bytes == 500)
    #expect(progress.done == 0.5)
    progress.add(.part("a", bytes: 900, of: 900))
    progress.add(.part("b", bytes: 600, of: 600))
    #expect(progress.done == 1)
    // A line that is not a part changes nothing.
    progress.add(.other)
    #expect(progress.bytes == 1500)
}

@Test func progressOfAModelOutsideTheCatalogCountsOnlyWhatOllamaNames() {
    var progress = OllamaPull.Progress(expected: 0)
    #expect(progress.done == 0)
    progress.add(.part("a", bytes: 25, of: 100))
    #expect(progress.done == 0.25 && progress.total == 100)
}

@Test func theTimeLeftIsKnownOnceThePaceIs() {
    var pace = OllamaPull.Pace()
    let start = Date(timeIntervalSinceReferenceDate: 0)
    #expect(pace.secondsLeft(0.1, at: start) == nil)
    #expect(pace.secondsLeft(0.2, at: start.addingTimeInterval(10)) == 80)
    // Standing still: no pace, so no time.
    var still = OllamaPull.Pace()
    _ = still.secondsLeft(0.3, at: start)
    #expect(still.secondsLeft(0.3, at: start.addingTimeInterval(5)) == nil)
}

@Test func ollamasErrorsSayTheProblemAndTheFixInPlainWords() {
    #expect(OllamaPull.failure("pull model manifest: file does not exist", model: "lama9") ==
            ("Ollama has no model lama9", "Check its name on ollama.com, then try again."))
    #expect(OllamaPull.failure(#"model "x" not found"#, model: "x") == ("Ollama has no model x", "Check its name on ollama.com, then try again."))
    #expect(OllamaPull.failure("Get \"https://registry.ollama.ai/v2/\": dial tcp: lookup registry.ollama.ai: no such host", model: "m") ==
            OllamaPull.stopped)
    #expect(OllamaPull.failure("write /models/blobs: no space left on device", model: "m") ==
            ("This Mac is out of disk space", "Free some space, then try again."))
    #expect(OllamaPull.failure("something new", model: "m") == ("The download stopped", "Ollama says “something new”. Try again."))
    #expect(OllamaPull.stopped == ("The download stopped", "Check the internet connection, then try again."))
}

@Test func theSummariesStepsStatesGroupAsTheStepDrawsThem() {
    #expect(SummariesState.noOllama.waitsForOllama && SummariesState.notRunning.waitsForOllama && !SummariesState.noModel.waitsForOllama)
    #expect(SummariesState.downloading.showsPull && SummariesState.failed.showsPull && !SummariesState.ready.showsPull)
    #expect([SummariesState.noOllama, .notRunning, .failed].allSatisfy { $0.emptyPage })
    #expect(!SummariesState.ready.emptyPage && !SummariesState.downloading.emptyPage)
}
