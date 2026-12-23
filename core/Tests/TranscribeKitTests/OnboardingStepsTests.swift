import Foundation
import Testing
@testable import TranscribeKit

@Test func aDownloadSaysHowLongOrHowMuch() {
    // Decision 27: the time left once the pace is known.
    #expect(Onboarding.downloaded(0.12, of: 3_095_033_483, secondsLeft: 230) == "about 4 min left")
    #expect(Onboarding.downloaded(0.61, of: 3_095_033_483, secondsLeft: 20) == "about 1 min left")
    // Before its pace is known: how much of it is here.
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

@Test func onboardingClosesEarlyOnlyWithAModelInHandOrNoneThatFits() {
    #expect(!Onboarding.mayClose(modelOnDisk: false, downloading: false, anyModelFits: true))
    #expect(Onboarding.mayClose(modelOnDisk: true, downloading: false, anyModelFits: true))
    #expect(Onboarding.mayClose(modelOnDisk: false, downloading: true, anyModelFits: true))
    // Nothing to download on this Mac: the library stays reachable.
    #expect(Onboarding.mayClose(modelOnDisk: false, downloading: false, anyModelFits: false))
}
