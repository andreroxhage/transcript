import Testing
@testable import TranscribeKit

private func label(microphone: Grant = .allowed, callAudio: Grant = .allowed, model: ReadyState.Model = .ready,
                   summaries: ReadyState.Summaries = .ready) -> String {
    ReadyWords.label(ReadyState(microphone: microphone, callAudio: callAudio, model: model, summaries: summaries))
}

@Test func aListJoinsItsLastWithAnd() {
    #expect(ReadyWords.list([]) == "")
    #expect(ReadyWords.list(["a"]) == "a")
    #expect(ReadyWords.list(["a", "b"]) == "a and b")
    #expect(ReadyWords.list(["a", "b", "c"]) == "a, b and c")
}

@Test func everyLampLitSaysTheSpecsLabel() {
    #expect(label() == "The microphone, the display, the level meter and the summary printer, cabled together, every lamp green: ready")
}

@Test func eachBoardsLabelForOnePartOff() {
    // The boards' own words: what is ready starts after the part that is off, going round the rig.
    #expect(label(callAudio: .notAllowed) == "The display and the microphone are ready; the level meter lamp is off")
    #expect(label(microphone: .notAllowed) == "The level meter and the display are ready; the microphone lamp is off")
    #expect(label(model: .noModel) == "The microphone and the level meter are ready; the display has no speech model")
    #expect(label(model: .stopped) == "The microphone and the level meter are ready; the display has no speech model")
    #expect(label(summaries: .off) == "The microphone, the display and the level meter are ready; the summary printer lamp is off")
    #expect(label(model: .downloading) == "The microphone and the level meter are ready; the display waits for the speech model")
}

@Test func theLabelSaysWhereALoosePlugIs() {
    #expect(ReadyWords.label(plug: .home) == nil)
    #expect(ReadyWords.label(plug: .held) == "The microphone plug is out of its jack; the microphone lamp is off")
    #expect(ReadyWords.label(plug: .desk) == "The microphone is unplugged; the microphone lamp is off")
}

@Test func severalOffShareOneClause() {
    #expect(label(microphone: .notAllowed, callAudio: .notAllowed, summaries: .off)
            == "The display is ready; the microphone, level meter and summary printer lamps are off")
    #expect(label(callAudio: .notAllowed, summaries: .downloading)
            == "The display and the microphone are ready; the level meter and summary printer lamps are off")
    #expect(label(model: .noModel, summaries: .off)
            == "The microphone and the level meter are ready; the summary printer lamp is off and the display has no speech model")
    #expect(label(microphone: .notAsked, callAudio: .notAsked) == "The display is ready; the microphone and level meter lamps are off")
    #expect(label(microphone: .notAllowed, model: .downloading)
            == "The level meter is ready; the microphone lamp is off and the display waits for the speech model")
}

@Test func nothingReadyStillStartsWithACapital() {
    #expect(label(microphone: .notAsked, callAudio: .notAsked, model: .noModel, summaries: .off)
            == "Nothing is ready yet; the microphone, level meter and summary printer lamps are off and the display has no speech model")
}

@Test func thePrinterAloneIsNotNothing() {
    // The boards leave a lit printer out where another part is off; on its own it is what is ready.
    #expect(label(microphone: .notAsked, callAudio: .notAsked, model: .noModel)
            == "The summary printer is ready; the microphone and level meter lamps are off and the display has no speech model")
}

@Test func aSentenceStartsWithACapitalWhateverItsFirstWord() {
    #expect(ReadyWords.capitalized("level meter") == "Level meter")
    #expect(ReadyWords.capitalized("") == "")
}
