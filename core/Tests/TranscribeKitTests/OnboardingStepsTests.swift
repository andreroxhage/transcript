import Foundation
import Testing
@testable import TranscribeKit

@Test func theStepsGoWelcomeModelRecordingFilesSummariesFirstTranscript() {
    #expect(Onboarding.steps(summariesReady: false) == [.welcome, .model, .recording, .files, .summaries, .firstTranscript])
}

@Test func summariesThatWorkLeaveTheirStepOut() {
    let steps = Onboarding.steps(summariesReady: true)
    #expect(steps == [.welcome, .model, .recording, .files, .firstTranscript])
    #expect(Onboarding.header(.firstTranscript, in: steps) == "5 of 5")
}

@Test func theHeaderCountsTheWelcomeButShowsNoneOnIt() {
    let steps = Onboarding.steps(summariesReady: false)
    #expect(Onboarding.header(.welcome, in: steps) == nil)
    #expect(Onboarding.header(.model, in: steps) == "2 of 6")
    #expect(Onboarding.header(.firstTranscript, in: steps) == "6 of 6")
}

@Test func eachStepLeadsToTheNextAndTheLastToNone() {
    let steps = Onboarding.steps(summariesReady: true)
    #expect(Onboarding.next(after: .files, in: steps) == .firstTranscript)
    #expect(Onboarding.next(after: .firstTranscript, in: steps) == nil)
}

@Test func theDownloadLineSaysHowMuchAndHowLong() {
    #expect(Onboarding.downloaded(0.12, of: 3_095_033_483, secondsLeft: 230) == "0.4 of 3.1 GB · about 4 min")
    #expect(Onboarding.downloaded(0.61, of: 3_095_033_483, secondsLeft: 20) == "1.9 of 3.1 GB · about 1 min")
    #expect(Onboarding.downloaded(0.01, of: 1_624_555_275, secondsLeft: nil) == "0.0 of 1.6 GB")
}

@Test func aModelsShortTitleLeavesOutItsLanguage() {
    #expect(WhisperModel.named("kb-whisper-large")?.shortTitle == "KB-Whisper Large")
    #expect(WhisperModel.named("whisper-large-v3-turbo")?.shortTitle == "Whisper Large v3 Turbo")
}

@Test func ollamasListTellsWhetherAModelIsThere() {
    let tags = #"{"models":[{"name":"gemma4:12b","model":"gemma4:12b"},{"name":"llama3:latest"}]}"#.data(using: .utf8)!
    #expect(Onboarding.ollamaHas("gemma4:12b", tags: tags))
    #expect(Onboarding.ollamaHas("llama3", tags: tags))
    #expect(!Onboarding.ollamaHas("gemma4:27b", tags: tags))
    #expect(!Onboarding.ollamaHas("gemma4:12b", tags: Data("not json".utf8)))
}
