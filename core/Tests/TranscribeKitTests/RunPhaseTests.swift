import Testing
import TranscribeKit

// Board `S-3-transcribing`: what the display says in each phase of a run.
@Test func whisperProgressLineIsTranscribingWithItsPercent() {
    #expect(RunPhase(whisper: "whisper_print_progress_callback: progress =  42%\n") == .transcribing(42))
    #expect(RunPhase(whisper: "whisper_full_with_state: auto-detect language\n") == nil)
}

@Test func eachPhaseHasTheBoardsWordAndTheCLIsLine() {
    #expect(RunPhase.reading.word == "Reading audio")
    #expect(RunPhase.transcribing(62).word == "Transcribing")
    // The CLI's progress lines stay as they were.
    #expect(RunPhase.reading.line == "Reading audio")
    #expect(RunPhase.transcribing(nil).line == "Transcribing")
    #expect(RunPhase.transcribing(62).line == "Transcribing 62%")
}

@Test func onlyTranscribingHasAPercent() {
    #expect(RunPhase.transcribing(62).fraction == 0.62)
    #expect(RunPhase.transcribing(nil).fraction == nil)
    #expect(RunPhase.starting.fraction == nil)
}
