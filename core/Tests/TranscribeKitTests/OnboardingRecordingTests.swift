import Foundation
import Testing
@testable import TranscribeKit

/// The record guard's facts on a Mac with one microphone and the lid open.
private func facts(microphone: RecordGate.Access, callAudio: Bool?, inputs: Int = 1, lidClosed: Bool = false) -> RecordGate.Facts {
    var facts = RecordGate.fine
    (facts.microphone, facts.callAudio, facts.inputs, facts.builtInWithLidClosed) = (microphone, callAudio, inputs, lidClosed)
    return facts
}

@Test func grantsComeFromMacOSsAnswers() {
    #expect(Grant(RecordGate.Access.notAsked) == .notAsked)
    #expect(Grant(RecordGate.Access.allowed) == .allowed)
    #expect(Grant(RecordGate.Access.denied) == .notAllowed)
    #expect(Grant(RecordGate.Access.restricted) == .blocked)
    #expect(Grant(callAudio: nil) == .notAsked)
    #expect(Grant(callAudio: true) == .allowed)
    #expect(Grant(callAudio: false) == .notAllowed)
}

@Test func beforeMacOSIsAskedTheStepOffersNotNowAndAllow() {
    let state = RecordingStepState(facts(microphone: .notAsked, callAudio: nil))
    #expect(state.kind == .notAsked)
    #expect(state.keys == [.notNow, .allow])
    #expect(state.card(.microphone, app: "Transcript").lines == ["Turn on Transcript under Microphone."])
    #expect(state.card(.callAudio, app: "Transcript").lines == ["Turn on Transcript under System Audio Recording."])
    #expect(state.card(.microphone, app: "Transcript").status == nil)
}

@Test func whileMacOSAsksTheKeysStay() {
    let state = RecordingStepState(facts(microphone: .notAsked, callAudio: nil), asking: true)
    #expect(state.kind == .asking && state.keys == [.notNow, .allow])
}

@Test func bothAllowedLeavesOnlyContinue() {
    let state = RecordingStepState(facts(microphone: .allowed, callAudio: true))
    #expect(state.kind == .bothAllowed && state.keys == [.continue])
    let card = state.card(.microphone, app: "Transcript")
    #expect(card.status == "Allowed" && card.lit && card.fix == nil)
}

@Test func anAllowedCardNoLongerSaysWhereToTurnItOn() {
    let state = RecordingStepState(facts(microphone: .allowed, callAudio: true))
    #expect(state.card(.microphone, app: "Transcript").lines == [])
    #expect(state.card(.callAudio, app: "Transcript").lines == [])
    #expect(RecordingStepState(facts(microphone: .denied, callAudio: true)).card(.callAudio, app: "Transcript").lines == [])
}

@Test func callAudioNotAllowedGetsTheRecordGuardsFix() {
    let state = RecordingStepState(facts(microphone: .allowed, callAudio: false))
    #expect(state.kind == .callNotAllowed && state.keys == [.continue])
    let call = state.card(.callAudio, app: "Transcript")
    #expect(call.status == "Not allowed" && !call.lit)
    #expect(call.lines == ["Without it, only your side is recorded."])
    #expect(call.fix == .allowCallAudio && call.fix?.title == "Allow Call Audio…")
}

@Test func bothNotAllowedGetsAFixOnEachCard() {
    let state = RecordingStepState(facts(microphone: .denied, callAudio: false))
    #expect(state.kind == .bothNotAllowed && state.keys == [.continue])
    let microphone = state.card(.microphone, app: "Transcript")
    #expect(microphone.lines == ["Without it, you can only transcribe files."])
    #expect(microphone.fix?.title == "Allow Microphone…")
}

@Test func onlyTheMicrophoneNotAllowedIsItsOwnState() {
    let state = RecordingStepState(facts(microphone: .denied, callAudio: true))
    #expect(state.kind == .microphoneNotAllowed)
    #expect(state.card(.callAudio, app: "Transcript").status == "Allowed")
}

@Test func aMacWithNoMicrophoneCanStillBeAsked() {
    let state = RecordingStepState(facts(microphone: .notAsked, callAudio: nil, inputs: 0))
    #expect(state.kind == .noMicrophone && state.keys == [.notNow, .allow])
    let card = state.card(.microphone, app: "Transcript")
    #expect(card.lines == ["No microphone found. Connect one to record your voice.", "You can still transcribe files."])
    #expect(card.fix == nil && card.status == nil)
}

@Test func aClosedLidSaysSoAndIsCheckedAgain() {
    let state = RecordingStepState(facts(microphone: .allowed, callAudio: true, lidClosed: true))
    #expect(state.kind == .lidClosed && state.keys == [.continue] && state.checksAgain)
    #expect(state.card(.microphone, app: "Transcript").lines
            == ["The lid is closed, so the built-in microphone is off.", "Open the lid, or choose another microphone when you record."])
    #expect(!RecordingStepState(facts(microphone: .allowed, callAudio: true)).checksAgain)
}

@Test func aBlockedMicrophoneStillLetsCallAudioBeAsked() {
    let state = RecordingStepState(facts(microphone: .restricted, callAudio: nil))
    #expect(state.kind == .microphoneBlocked && state.keys == [.notNow, .allow])
    let card = state.card(.microphone, app: "Transcript")
    #expect(card.status == "Blocked" && card.fix == nil)
    #expect(card.lines == ["The person who manages this Mac has turned the microphone off.", "You can still transcribe files."])
    #expect(RecordingStepState(facts(microphone: .restricted, callAudio: true)).keys == [.continue])
}

@Test func notNowAsksNothingAndSaysWhenMacOSWill() {
    let state = RecordingStepState(facts(microphone: .notAsked, callAudio: nil), notNow: true)
    #expect(state.kind == .notNow)
    #expect(state.note == "macOS asks the first time you press Record.")
    #expect(RecordingStepState(facts(microphone: .notAsked, callAudio: nil)).note == nil)
}

@Test func theCardsAreTitledByWhatTheyRecord() {
    let state = RecordingStepState(facts(microphone: .notAsked, callAudio: nil))
    #expect(state.card(.microphone, app: "Transcript").title == "Your voice")
    #expect(state.card(.callAudio, app: "Transcript").title == "The call")
}

@Test func aClosedLidShowsBeforeMacOSIsAsked() {
    // As the record guard: the lid is a fact of the Mac, read whatever macOS has answered, unless the microphone is refused.
    let state = RecordingStepState(facts(microphone: .notAsked, callAudio: nil, lidClosed: true))
    #expect(state.kind == .lidClosed && state.keys == [.notNow, .allow] && state.checksAgain)
    let card = state.card(.microphone, app: "Transcript")
    #expect(card.status == nil && card.lines.first == "The lid is closed, so the built-in microphone is off.")
    #expect(RecordingStepState(facts(microphone: .denied, callAudio: true, lidClosed: true)).kind == .microphoneNotAllowed)
}

@Test func allowAsksOnlyWhatMacOSHasNotAnswered() {
    let new = RecordingStepState(facts(microphone: .notAsked, callAudio: nil))
    #expect(new.asks(.microphone) && new.asks(.callAudio))
    let answered = RecordingStepState(facts(microphone: .allowed, callAudio: nil))
    #expect(!answered.asks(.microphone) && answered.asks(.callAudio))
    let blocked = RecordingStepState(facts(microphone: .restricted, callAudio: nil))
    #expect(!blocked.asks(.microphone) && blocked.asks(.callAudio))
}

@Test func notNowWhileMacOSAsksForTheMicrophoneAsksNothingMore() {
    let notNow = RecordingStepState(facts(microphone: .allowed, callAudio: nil), notNow: true)
    #expect(!notNow.asks(.microphone) && !notNow.asks(.callAudio))
}
