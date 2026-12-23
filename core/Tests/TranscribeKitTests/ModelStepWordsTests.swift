import Testing
@testable import TranscribeKit

@Test func everyModelSaysWhatItIsAndTheMemoryItNeeds() {
    for model in WhisperModel.catalog {
        #expect(model.about.hasSuffix("Needs \(model.memory >> 30) GB of memory."))
        #expect(model.about.count > "Needs 4 GB of memory.".count + 10)
    }
    #expect(WhisperModel.named("kb-whisper-large")?.about
        == "From the National Library of Sweden, trained on Swedish speech. The best for Swedish meetings. Needs 4 GB of memory.")
}

@Test func theDisplayCountsItsVoicesInWords() {
    #expect(SpokenLanguages([]).voicesLabel == "No voices yet")
    #expect(SpokenLanguages(["sv"]).voicesLabel == "One voice")
    #expect(SpokenLanguages(["sv", "en"]).voicesLabel == "Two voices")
    #expect(SpokenLanguages(SpokenLanguages.keys).voicesLabel == "Seven voices")
}

@Test func aStoppedDownloadKeepsTheFailureAsTheSystemWroteIt() {
    #expect(Onboarding.downloadStopped("The Internet connection appears to be offline.")
        == "The download stopped. The Internet connection appears to be offline.")
}

@Test func aStoppedDownloadWithNoReasonSaysOnlyThat() {
    #expect(Onboarding.downloadStopped("The server answered 404.") == "The download stopped. The server answered 404.")
    #expect(Onboarding.downloadStopped("") == "The download stopped.")
}

@Test func voiceOverHearsWhichDownloadStopped() {
    #expect(Onboarding.downloadStopped(.speech, "The server answered 404.") == "The speech model's download stopped. The server answered 404.")
    #expect(Onboarding.downloadStopped(.summary, "") == "The summary model's download stopped.")
}
