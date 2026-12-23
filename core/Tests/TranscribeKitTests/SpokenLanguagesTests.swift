import Foundation
import Testing
@testable import TranscribeKit

/// A throwaway store, never `.standard`: the owner's own settings stay untouched.
private func withStore(_ body: (UserDefaults) -> Void) {
    let name = "test-\(UUID())"
    let store = UserDefaults(suiteName: name)!
    defer { store.removePersistentDomain(forName: name) }
    body(store)
}

@Test func theKeysAreTheSevenLanguagesInTheirOrder() {
    #expect(SpokenLanguages.keys == ["sv", "en", "no", "da", "fi", "de", "other"])
    #expect(SpokenLanguages.keys.map(SpokenLanguages.name) == ["Swedish", "English", "Norwegian", "Danish", "Finnish", "German", "Other"])
}

@Test func theFirstInKeyOrderIsTheDefaultLanguage() {
    // Pressed English, then Swedish: Swedish still comes first.
    let spoken = SpokenLanguages(["en", "sv"])
    #expect(spoken.codes == ["sv", "en"])
    #expect(spoken.language == "sv")
    #expect(SpokenLanguages(["de", "en"]).language == "en")
}

@Test func otherAloneLetsWhisperDetectTheLanguage() {
    #expect(SpokenLanguages(["other"]).language == "auto")
    #expect(SpokenLanguages(["other", "fi"]).language == "fi")
}

@Test func swedishAmongThemRecommendsKBWhisper() {
    #expect(SpokenLanguages(["sv"]).recommendedModel == "kb-whisper-large")
    #expect(SpokenLanguages(["en", "de", "sv"]).recommendedModel == "kb-whisper-large")
    #expect(SpokenLanguages(["en", "de"]).recommendedModel == "whisper-large-v3-turbo")
    #expect(SpokenLanguages(["other"]).recommendedModel == "whisper-large-v3-turbo")
}

@Test func noLanguageOnStopsContinue() {
    #expect(SpokenLanguages(["sv"]).continues)
    let none = SpokenLanguages([])
    #expect(none.isEmpty && !none.continues)
}

@Test func unknownCodesAndRepeatsAreLeftOut() {
    #expect(SpokenLanguages(["en", "xx", "en"]).codes == ["en"])
}

@Test func theLanguagesAreSavedAsAListBesideTheLanguage() {
    withStore { store in
        SpokenLanguages(["en", "sv"]).save(store)
        #expect(store.stringArray(forKey: "spokenLanguages") == ["sv", "en"])
        #expect(store.string(forKey: "language") == "sv")
        #expect(SpokenLanguages.load(store).codes == ["sv", "en"])
    }
}

@Test func withNoListSavedTheLanguageSettingIsTheStart() {
    withStore { store in
        #expect(SpokenLanguages.load(store).isEmpty)
        store.set("fi", forKey: "language")
        #expect(SpokenLanguages.load(store).codes == ["fi"])
        store.set("fr", forKey: "language")  // a language with no key of its own
        #expect(SpokenLanguages.load(store).codes == ["other"])
        store.set("auto", forKey: "language")
        #expect(SpokenLanguages.load(store).isEmpty)
    }
}

@Test func aFilesLanguageJoinsTheSpokenOnes() {
    #expect(SpokenLanguages(["sv"]).adding("en").codes == ["sv", "en"])
    #expect(SpokenLanguages(["sv"]).adding("fr").codes == ["sv", "other"])  // no key of its own
    #expect(SpokenLanguages(["sv"]).adding("auto").codes == ["sv"])
}

@Test func besideTheAppTheListIsSavedAndTheLanguageStaysAsTheFilePageHasIt() {
    withStore { store in
        store.set("en", forKey: "language")
        SpokenLanguages(["sv", "en"]).save(store, languageToo: false)
        #expect(store.stringArray(forKey: "spokenLanguages") == ["sv", "en"])
        #expect(store.string(forKey: "language") == "en")
    }
}
