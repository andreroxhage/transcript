import Foundation
import Testing
@testable import TranscribeKit

/// A throwaway store, never `.standard`: the owner's own settings stay untouched.
private func withStore(_ body: (UserDefaults, String) -> Void) {
    let name = "test-\(UUID())"
    let store = UserDefaults(suiteName: name)!
    defer { store.removePersistentDomain(forName: name) }
    body(store, name)
}

@Test func aNewStoreShowsOnboarding() {
    withStore { store, name in
        Onboarding.markReturning(store, domain: name)
        #expect(Onboarding.shows(store))
    }
}

@Test func aStoreWithSettingsIsAReturningUser() {
    withStore { store, name in
        store.set("sv", forKey: "language")
        Onboarding.markReturning(store, domain: name)
        #expect(store.bool(forKey: Onboarding.key))
        #expect(!Onboarding.shows(store))
    }
}

@Test func onboardingDoesNotShowAfterItEnds() {
    withStore { store, name in
        Onboarding.markReturning(store, domain: name)
        Onboarding.finish(store)
        Onboarding.markReturning(store, domain: name)
        #expect(!Onboarding.shows(store))
    }
}

@Test func aNewUserWhoQuitsBeforeAnyStepSeesOnboardingAgain() {
    withStore { store, name in
        Onboarding.markReturning(store, domain: name)
        CallAudio.switchOnOnce(store)  // the first launch writes the store
        Onboarding.markReturning(store, domain: name)
        #expect(Onboarding.shows(store))
    }
}

@Test func aNewUserStartsAtTheWelcome() {
    withStore { store, name in
        Onboarding.markReturning(store, domain: name)
        #expect(Onboarding.start(store, hasModel: false) == .welcome)
        #expect(Onboarding.start(store, hasModel: true) == .welcome)
    }
}

@Test func aReturningUserWithNoSpeechModelStartsAtTheModelStep() {
    withStore { store, name in
        store.set("sv", forKey: "language")  // settings copied from the old app, or onboarding ended before a model
        Onboarding.markReturning(store, domain: name)
        #expect(Onboarding.start(store, hasModel: false) == .model)
        #expect(Onboarding.start(store, hasModel: true) == nil)
    }
}

// MARK: Onboarding V5: the steps and their dots

@Test func theV5StepsGoFromTheWelcomeToReady() {
    #expect(Onboarding.steps(summariesReady: false) == [.welcome, .languages, .model, .recording, .projects, .summaries, .agents, .ready])
    #expect(Onboarding.steps(summariesReady: true) == [.welcome, .languages, .model, .recording, .projects, .agents, .ready])
    #expect(Onboarding.steps(summariesReady: false, modelOnly: true) == [.model])
}

@Test func theDotsCountSevenWithSummariesAndSixWithout() {
    let all = Onboarding.steps(summariesReady: false)
    #expect(Onboarding.dots(.welcome, in: all)! == (1, 7))
    // Languages and the speech model are both step 2.
    #expect(Onboarding.dots(.languages, in: all)! == (2, 7))
    #expect(Onboarding.dots(.model, in: all)! == (2, 7))
    #expect(Onboarding.dots(.recording, in: all)! == (3, 7))
    #expect(Onboarding.dots(.summaries, in: all)! == (5, 7))
    #expect(Onboarding.dots(.ready, in: all)! == (7, 7))
    let short = Onboarding.steps(summariesReady: true)
    #expect(Onboarding.dots(.agents, in: short)! == (5, 6))
    #expect(Onboarding.dots(.ready, in: short)! == (6, 6))
}

@Test func summariesDropOutWhenReadyBeforeTheUserReachesThem() {
    let all = Onboarding.steps(summariesReady: false), short = Onboarding.steps(summariesReady: true)
    // Ollama answers with its model while the user is on step 3: the dots recount to six.
    #expect(Onboarding.steps(all, on: .recording, summariesReady: true) == short)
    #expect(Onboarding.steps(all, on: .projects, summariesReady: true) == short)
    // On the summaries step it stays (V5-summaries-ready), and after it nothing changes under the user.
    #expect(Onboarding.steps(all, on: .summaries, summariesReady: true) == all)
    #expect(Onboarding.steps(all, on: .agents, summariesReady: true) == all)
    // Ollama loses its model before the step: it comes back.
    #expect(Onboarding.steps(short, on: .languages, summariesReady: false) == all)
    #expect(Onboarding.steps(short, on: .agents, summariesReady: false) == short)
    #expect(Onboarding.steps([.model], on: .model, summariesReady: false) == [.model])
}

@Test func theModelStepAloneHasNoDots() {
    #expect(Onboarding.dots(.model, in: Onboarding.steps(summariesReady: false, modelOnly: true)) == nil)
}

@Test func eachV5StepLeadsToTheNextAndReadyToTheEnd() {
    let steps = Onboarding.steps(summariesReady: true)
    #expect(Onboarding.next(after: .welcome, in: steps) == .languages)
    #expect(Onboarding.next(after: .projects, in: steps) == .agents)
    #expect(Onboarding.next(after: .ready, in: steps) == nil)
    #expect(Onboarding.next(after: .model, in: [.model]) == nil)
}

@Test func aNewUserStartsAtTheV5Welcome() {
    withStore { store, name in
        Onboarding.markReturning(store, domain: name)
        #expect(Onboarding.start(store, hasModel: false) == .welcome)
    }
}

// MARK: Onboarding V5: the bar's keys

/// A new user's Mac: Swedish on, nothing downloaded, macOS not asked, Ollama runs without its model.
private func newMac() -> Onboarding.State {
    var facts = RecordGate.fine
    (facts.microphone, facts.callAudio) = (.notAsked, nil)
    return Onboarding.State(languages: SpokenLanguages(["sv"]), modelOnDisk: false, modelDownloading: false,
                            chosenModel: WhisperModel.named("kb-whisper-large"), chosenModelFits: true,
                            recording: RecordingStepState(facts), summaries: .noModel, summaryModel: "gemma4:12b", summaryModelFits: true)
}

private func keys(_ step: Onboarding.Step, _ state: Onboarding.State) -> [Onboarding.Key] { Onboarding.keys(step, state).map(\.key) }

@Test func theWelcomeAgentsAndProjectsGoOn() {
    #expect(keys(.welcome, newMac()) == [.continue])
    #expect(keys(.agents, newMac()) == [.continue])
    #expect(keys(.projects, newMac()) == [.addProject, .continue])
    #expect(keys(.ready, newMac()) == [.getStarted])
}

@Test func continueOnTheLanguagesIsOffWhileNoneIsOn() {
    var state = newMac()
    #expect(Onboarding.keys(.languages, state) == [.init(.continue)])
    state.languages = SpokenLanguages([])
    #expect(Onboarding.keys(.languages, state) == [.init(.continue, enabled: false)])
}

@Test func theModelStepDownloadsTheChosenModelBySize() {
    let state = newMac()
    #expect(Onboarding.keys(.model, state) == [.init(.downloadModel(bytes: 3_095_033_483))])
    #expect(Onboarding.Key.downloadModel(bytes: 3_095_033_483).title == "Download 3.1 GB")
}

@Test func aModelThatDoesNotFitDrawsDownloadOff() {
    var state = newMac()
    state.chosenModelFits = false
    #expect(Onboarding.keys(.model, state) == [.init(.downloadModel(bytes: 3_095_033_483), enabled: false)])
}

@Test func aModelOnDiskOrOnItsWayLeavesContinue() {
    var state = newMac()
    state.modelDownloading = true  // running or stopped: Try Again is in the line (decision 2)
    #expect(keys(.model, state) == [.continue])
    state = newMac()
    state.modelOnDisk = true
    #expect(keys(.model, state) == [.continue])
}

@Test func theModelStepHasNoKeyWhenNoModelCanBeHad() {
    var state = newMac()
    state.chosenModel = nil
    #expect(keys(.model, state).isEmpty)
}

@Test func theRecordingStepsKeysComeFromItsState() {
    #expect(keys(.recording, newMac()) == [.notNow, .allow])
}

@Test func theSummariesKeysFollowOllama() {
    var state = newMac()
    #expect(keys(.summaries, state) == [.notNow, .downloadSummaryModel("gemma4:12b")])
    #expect(Onboarding.Key.downloadSummaryModel("gemma4:12b").title == "Download gemma4:12b")
    state.summaryModelFits = false
    #expect(Onboarding.keys(.summaries, state).last == .init(.downloadSummaryModel("gemma4:12b"), enabled: false))
    state.summaries = .noOllama
    #expect(keys(.summaries, state) == [.notNow, .getOllama])
    state.summaries = .notRunning
    #expect(keys(.summaries, state) == [.notNow, .openOllama])
    state.summaries = .failed
    #expect(keys(.summaries, state) == [.notNow, .tryAgain])
    state.summaries = .downloading
    #expect(keys(.summaries, state) == [.continue])
    state.summaries = .ready
    #expect(keys(.summaries, state) == [.notNow, .continue])
    state.summaries = .lowMemory(recommended: SummaryModel.named("gemma4:e4b")!)
    state.summaryModel = "gemma4:e4b"
    #expect(keys(.summaries, state) == [.notNow, .downloadSummaryModel("gemma4:e4b")])
}

@Test func theKeysSayNotNowNeverSkip() {
    let words = [Onboarding.Key.continue, .notNow, .allow, .tryAgain, .getOllama, .openOllama, .addProject, .getStarted].map(\.title)
    #expect(words == ["Continue", "Not Now", "Allow", "Try Again", "Get Ollama", "Open Ollama", "Add Project", "Get Started"])
}

@Test func everyV5StepHasAKeyThatGoesOnToTheEnd() {
    // Pressing, on each step, the last key that is on and goes on; Allow first, after which macOS has answered.
    var state = newMac(), step: Onboarding.Step? = .welcome, seen: [Onboarding.Step] = []
    let steps = Onboarding.steps(summariesReady: false)
    while let now = step {
        seen.append(now)
        if keys(now, state).contains(.allow) {
            var facts = RecordGate.fine
            (facts.microphone, facts.callAudio) = (.allowed, false)
            state.recording = RecordingStepState(facts)
        }
        let on = Onboarding.keys(now, state).filter(\.enabled).map(\.key.lead)
        step = Onboarding.next(after: now, in: steps)
        #expect(step == nil ? on.contains(.end) : on.contains(.next))
        if seen.count > steps.count { break }
    }
    #expect(seen == steps)
}

@Test func theSameKeyOnAnotherStepIsAnotherKey() {
    // Keyboard focus follows a key's id: Continue on one step must not become Continue, or Not Now, on the next.
    #expect(Onboarding.BarKey(.continue).id(on: .languages) != Onboarding.BarKey(.continue).id(on: .projects))
    #expect(Onboarding.BarKey(.notNow).id(on: .recording) != Onboarding.BarKey(.allow).id(on: .recording))
    // Drawn off, it is still the same key.
    #expect(Onboarding.BarKey(.continue, enabled: false).id(on: .languages) == Onboarding.BarKey(.continue).id(on: .languages))
}
