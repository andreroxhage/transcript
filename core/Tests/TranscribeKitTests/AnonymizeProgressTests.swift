import Testing
@testable import TranscribeKit

@Test func aShortTranscriptIsOneSearchThenTheSecondLook() {
    #expect(Anonymizer.Progress(done: 0, parts: 1).status == "Finding names with the local model…")
    #expect(Anonymizer.Progress(done: 0, parts: 1).fraction == 0)
    #expect(Anonymizer.Progress(done: 1, parts: 1).status == "Checking the words left for names…")
    #expect(Anonymizer.Progress(done: 1, parts: 1).fraction == 0.5)
}

@Test func aLongTranscriptCountsItsParts() {
    #expect(Anonymizer.Progress(done: 1, parts: 3).status == "Finding names: part 2 of 3…")
    #expect(Anonymizer.Progress(done: 1, parts: 3).fraction == 0.25)
    #expect(Anonymizer.Progress(done: 3, parts: 3).status == "Checking the words left for names…")
}
