import Foundation
import Testing
@testable import TranscribeKit

@Test func everythingSetUpLightsEveryLampWithNoNote() {
    let ready = ReadyState(microphone: .allowed, callAudio: .allowed, model: .ready, summaries: .ready)
    #expect(ready.lamps == .init(microphone: true, level: true, ready: true, summary: true))
    #expect(ready.note == nil && ready.status == "Ready")
}

@Test func theLampsFollowTheirParts() {
    // The meter's LEVEL lamp is call audio, the display's MIC lamp the microphone, the Ready lamp the speech model (decision 28), the printer's
    // SUMMARY lamp the summary model.
    let ready = ReadyState(microphone: .notAllowed, callAudio: .allowed, model: .downloading, summaries: .ready)
    #expect(ready.lamps == .init(microphone: false, level: true, ready: false, summary: true))
    for summaries in [ReadyState.Summaries.downloading, .off] {
        let ready = ReadyState(microphone: .allowed, callAudio: .allowed, model: .ready, summaries: summaries)
        #expect(ready.lamps == .init(microphone: true, level: true, ready: true, summary: false))
    }
}

@Test func oneThingMissingSaysWhereToFixIt() {
    #expect(ReadyState(microphone: .notAsked, callAudio: .allowed, model: .ready, summaries: .ready).note
            == "No microphone access. You can allow it later in System Settings.")
    #expect(ReadyState(microphone: .allowed, callAudio: .notAllowed, model: .ready, summaries: .ready).note
            == "No call audio access. You can allow it later in System Settings.")
    #expect(ReadyState(microphone: .allowed, callAudio: .allowed, model: .ready, summaries: .off).note
            == "Summaries are off. You can set them up later in Settings.")
}

@Test func severalMissingMakeOneNoteInStepOrder() {
    #expect(ReadyState(microphone: .notAsked, callAudio: .notAsked, model: .ready, summaries: .off).note
            == "Not set up yet: microphone, call audio and summaries. You can do it later in Settings.")
    #expect(ReadyState(microphone: .notAllowed, callAudio: .allowed, model: .ready, summaries: .off).note
            == "Not set up yet: microphone and summaries. You can do it later in Settings.")
}

@Test func theSpeechModelsStateIsSaidInTheGlass() {
    #expect(ReadyState.Model(onDisk: true, downloading: true, failed: false) == .ready)
    #expect(ReadyState.Model(onDisk: false, downloading: true, failed: false) == .downloading)
    #expect(ReadyState.Model(onDisk: false, downloading: false, failed: true) == .stopped)
    #expect(ReadyState.Model(onDisk: false, downloading: false, failed: false) == .noModel)
    let words = [ReadyState.Model.ready, .downloading, .stopped, .noModel].map {
        ReadyState(microphone: .allowed, callAudio: .allowed, model: $0, summaries: .ready).status
    }
    #expect(words == ["Ready", "Downloading", "Stopped", "No speech model"])
}

@Test func aBlockedMicrophoneIsNotPromisedASetting() {
    // Whoever manages the Mac turned it off: System Settings cannot (V5-3-microphone-blocked).
    #expect(ReadyState(microphone: .blocked, callAudio: .allowed, model: .ready, summaries: .ready).note
            == "The person who manages this Mac has turned the microphone off. You can still transcribe files.")
    #expect(ReadyState(microphone: .blocked, callAudio: .notAsked, model: .ready, summaries: .off).note
            == "The person who manages this Mac has turned the microphone off. Not set up yet: call audio and summaries. You can do it later in Settings.")
    #expect(ReadyState(microphone: .blocked, callAudio: .notAllowed, model: .ready, summaries: .ready).note
            == "The person who manages this Mac has turned the microphone off. No call audio access. You can allow it later in System Settings.")
}

@Test func summariesAreReadyOnlyWhenTheirModelIsThere() {
    // One that works lights the lamp, whatever still downloads.
    #expect(ReadyState.Summaries(there: true, coming: true) == .ready)
    #expect(ReadyState.Summaries(there: true, coming: false) == .ready)
    #expect(ReadyState.Summaries(there: false, coming: true) == .downloading)
    #expect(ReadyState.Summaries(there: false, coming: false) == .off)
}

@Test func aSummaryModelStillDownloadingIsSaidWhenNothingIsLeftToDo() {
    let words = "The summary model is still downloading. Summaries work when it is here."
    #expect(ReadyState(microphone: .allowed, callAudio: .allowed, model: .ready, summaries: .downloading).note == words)
    // Never two notes: what the user has to do goes first, and says nothing of summaries, which come by themselves.
    #expect(ReadyState(microphone: .notAsked, callAudio: .allowed, model: .ready, summaries: .downloading).note
            == "No microphone access. You can allow it later in System Settings.")
    #expect(ReadyState(microphone: .blocked, callAudio: .allowed, model: .ready, summaries: .downloading).note
            == "The person who manages this Mac has turned the microphone off. You can still transcribe files.")
}
