import Testing
@testable import TranscribeKit

@Test func aSwedishOnlyModelIsNeverUsedForAnotherLanguage() {
    // KB-Whisper translates any speech into Swedish, so another language gets its usual model.
    #expect(TranscriptionSettings.model("kb-whisper-large", language: "sv") == "kb-whisper-large")
    #expect(TranscriptionSettings.model("kb-whisper-large", language: "en") == "whisper-large-v3-turbo")
    #expect(TranscriptionSettings.model("kb-whisper-large", language: "de") == "whisper-large-v3-turbo")
    // Auto-Detect that could not detect runs the chosen model, as before.
    #expect(TranscriptionSettings.model("kb-whisper-large", language: "auto") == "kb-whisper-large")
}

@Test func autoDetectRunsTheUsualModelOfTheLanguageHeard() {
    #expect(TranscriptionSettings.model("whisper-large-v3-turbo", heard: "sv") == "kb-whisper-large")
    #expect(TranscriptionSettings.model("kb-whisper-large", heard: "sv") == "kb-whisper-large")
    #expect(TranscriptionSettings.model("kb-whisper-large", heard: "en") == "whisper-large-v3-turbo")
    #expect(TranscriptionSettings.model("whisper-large-v3-turbo", heard: "en") == "whisper-large-v3-turbo")
    // A model the owner picked outside the usual pair is kept.
    #expect(TranscriptionSettings.model("whisper-large-v3", heard: "sv") == "whisper-large-v3")
}

@Test func anyOtherModelStaysAsChosen() {
    #expect(TranscriptionSettings.model("whisper-large-v3-turbo", language: "sv") == "whisper-large-v3-turbo")
    #expect(TranscriptionSettings.model("whisper-large-v3-turbo", language: "en") == "whisper-large-v3-turbo")
    #expect(TranscriptionSettings.model("ggml-custom-medium", language: "en") == "ggml-custom-medium")
}

@Test func aSwedishMacStartsInSwedishWithKBWhisper() {
    #expect(TranscriptionSettings.defaults(preferredLanguages: ["sv-SE", "en-US"]) == (language: "sv", model: "kb-whisper-large"))
    #expect(TranscriptionSettings.defaults(preferredLanguages: ["sv"]) == (language: "sv", model: "kb-whisper-large"))
}

@Test func everyOtherMacStartsWithAutoDetectAndTurbo() {
    let auto = (language: "auto", model: "whisper-large-v3-turbo")
    #expect(TranscriptionSettings.defaults(preferredLanguages: ["en-US", "sv-SE"]) == auto)
    #expect(TranscriptionSettings.defaults(preferredLanguages: ["de-DE"]) == auto)
    #expect(TranscriptionSettings.defaults(preferredLanguages: []) == auto)
}
