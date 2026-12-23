import Foundation
import Testing
@testable import TranscribeKit

private let gib: UInt64 = 1 << 30
private func mac(memory: UInt64 = 16, freeDisk: Int64 = 100_000_000_000) -> ThisMac {
    ThisMac(memory: memory * gib, appleSilicon: true, freeDisk: freeDisk)
}
private let swedishAndEnglish = SpokenLanguages(["sv", "en"])

private func lines(_ choice: SpeechModelChoice) -> [String] { choice.rows.map(\.line) }

@Test func swedishOnABigMacRecommendsAndChoosesKBWhisper() {
    let choice = SpeechModelChoice(languages: swedishAndEnglish, mac: mac(), installed: [], chosenByHand: nil)
    #expect(choice.recommended.name == "kb-whisper-large" && choice.chosen.name == "kb-whisper-large" && choice.chosenFits)
    // The boards keep the catalog's order, whichever is recommended.
    #expect(choice.rows.map(\.model.name) == ["kb-whisper-large", "whisper-large-v3-turbo", "whisper-large-v3"])
    #expect(lines(choice) == ["Recommended. For Swedish. 3.1 GB.", "Fast, for other languages. 1.6 GB.",
                              "Most accurate, other languages. 3.1 GB."])
    #expect(choice.note == nil)
}

@Test func otherLanguagesRecommendTurbo() {
    let choice = SpeechModelChoice(languages: SpokenLanguages(["en", "de"]), mac: mac(), installed: [], chosenByHand: nil)
    #expect(choice.chosen.name == "whisper-large-v3-turbo")
    #expect(lines(choice) == ["For Swedish. 3.1 GB.", "Recommended. Fast, for other languages. 1.6 GB.",
                              "Most accurate, other languages. 3.1 GB."])
}

@Test func aSmallMacRecommendsTheModelThatFitsIt() {
    let choice = SpeechModelChoice(languages: swedishAndEnglish, mac: mac(memory: 4), installed: [], chosenByHand: nil)
    #expect(choice.recommended.name == "whisper-large-v3-turbo" && choice.chosen.name == "whisper-large-v3-turbo")
    #expect(lines(choice) == ["For Swedish. Needs 8 GB of memory. This Mac has 4 GB.", "Recommended for this Mac. 1.6 GB.",
                              "Needs 8 GB of memory."])
    #expect(choice.rows.map(\.fits) == [false, true, false])
    #expect(choice.note == "Turbo runs slowly with 4 GB of memory.")
}

@Test func aRowThatDoesNotFitCanBeChosenButNotDownloaded() {
    let choice = SpeechModelChoice(languages: swedishAndEnglish, mac: mac(memory: 4), installed: [], chosenByHand: "kb-whisper-large")
    #expect(choice.chosen.name == "kb-whisper-large" && !choice.chosenFits)
    #expect(choice.recommended.name == "whisper-large-v3-turbo")
}

@Test func aFullDiskKeepsTheRecommendationAndSaysTheFix() {
    let choice = SpeechModelChoice(languages: swedishAndEnglish, mac: mac(freeDisk: 2_900_000_000), installed: [], chosenByHand: nil)
    #expect(choice.chosen.name == "kb-whisper-large" && !choice.chosenFits)
    #expect(lines(choice)[0] == "Recommended. Needs 4.1 GB free. This Mac has 2.9 GB.")
    #expect(choice.note == "Free up 1.2 GB on the disk, or choose Turbo.")
}

@Test func aModelOnThisMacSaysSoAndIsReady() {
    let choice = SpeechModelChoice(languages: swedishAndEnglish, mac: mac(freeDisk: 0), installed: ["kb-whisper-large"], chosenByHand: nil)
    #expect(choice.chosenFits && lines(choice)[0] == "Recommended. For Swedish. On this Mac.")
    #expect(choice.note == "KB-Whisper Large is ready")
}

@Test func theChosenRowFollowsTheLanguagesUntilChosenByHand() {
    let english = SpokenLanguages(["en"])
    #expect(SpeechModelChoice(languages: english, mac: mac(), installed: [], chosenByHand: nil).chosen.name == "whisper-large-v3-turbo")
    let byHand = SpeechModelChoice(languages: english, mac: mac(), installed: [], chosenByHand: "whisper-large-v3")
    #expect(byHand.chosen.name == "whisper-large-v3" && byHand.recommended.name == "whisper-large-v3-turbo")
    // A name outside the catalog is not a choice.
    #expect(SpeechModelChoice(languages: english, mac: mac(), installed: [], chosenByHand: "gone").chosen.name == "whisper-large-v3-turbo")
}

// MARK: The step and the `whisperModel` setting are one (V5 review)

private func held(_ saved: String, _ languages: [String], memory: UInt64 = 16) -> String? {
    SpeechModelChoice.held(saved: saved, languages: SpokenLanguages(languages), mac: mac(memory: memory))
}

@Test func aSavedModelTheLanguagesDoNotRecommendWasPickedByHandAndStays() {
    #expect(held("whisper-large-v3", ["sv", "en"]) == "whisper-large-v3")
    #expect(held("whisper-large-v3-turbo", ["sv"]) == "whisper-large-v3-turbo")
}

@Test func aSavedModelTheLanguagesRecommendGoesOnFollowingThem() {
    #expect(held("kb-whisper-large", ["sv", "en"]) == nil)
    #expect(held("whisper-large-v3-turbo", ["en"]) == nil)
    #expect(held("whisper-large-v3-turbo", []) == nil)
}

@Test func aSavedModelThisMacCannotRunOrTheCatalogLacksIsNotHeld() {
    // A new user's Mac in Swedish with 4 GB: the default setting is KB-Whisper, the recommendation Turbo.
    #expect(held("kb-whisper-large", ["sv"], memory: 4) == nil)
    #expect(held("my-own-model", ["sv"]) == nil)
}

private func needed(_ saved: String, _ languages: [String] = ["sv", "en"], file: String?, installed: Set<String> = [], memory: UInt64 = 16) -> String? {
    SpeechModelChoice.needed(saved: saved, languages: SpokenLanguages(languages), fileLanguage: file, mac: mac(memory: memory), installed: installed)
}

@Test func getModelOpensOnTheModelTheSettingNames() {
    #expect(needed("whisper-large-v3-turbo", file: "en") == "whisper-large-v3-turbo")
    #expect(needed("whisper-large-v3", file: nil) == "whisper-large-v3")
    #expect(needed("whisper-large-v3", file: "auto") == "whisper-large-v3")
}

@Test func getModelFollowsTheLanguagesWhenTheModelNeededIsTheRecommendedOne() {
    #expect(needed("kb-whisper-large", file: "auto") == nil)
    #expect(needed("whisper-large-v3-turbo", ["en"], file: nil) == nil)
    // An English file with KB-Whisper needs Turbo, which English alone recommends too.
    #expect(needed("kb-whisper-large", ["en"], file: "en", installed: ["kb-whisper-large"]) == nil)
}

@Test func getModelFromAFileOpensOnTheModelItsLanguageLacks() {
    // KB-Whisper only knows Swedish: an English file runs with Turbo, so Turbo is what is missing.
    #expect(needed("kb-whisper-large", file: "en", installed: ["kb-whisper-large"]) == "whisper-large-v3-turbo")
    // Turbo is here: the setting's own model, which English alone does not recommend.
    #expect(needed("kb-whisper-large", ["en"], file: "en", installed: ["whisper-large-v3-turbo"]) == "kb-whisper-large")
}

@Test func getModelNeverOpensOnAModelThisMacCannotRun() {
    #expect(needed("kb-whisper-large", file: "sv", memory: 4) == nil)
    #expect(needed("my-own-model", file: nil) == nil)
}

@Test func aModelOfTheOwnersOwnStaysTheSettingUntilARowIsPicked() {
    let choice = SpeechModelChoice(languages: swedishAndEnglish, mac: mac(), installed: ["my-own-model"], chosenByHand: nil)
    #expect(choice.setting(saved: "my-own-model", installed: ["my-own-model"]) == "my-own-model")
    // Its file is gone, or it is one of the catalog's: the chosen row is what the app uses.
    #expect(choice.setting(saved: "my-own-model", installed: []) == "kb-whisper-large")
    #expect(choice.setting(saved: "whisper-large-v3", installed: ["whisper-large-v3"]) == "kb-whisper-large")
}

// MARK: A download under way has used some of the disk (V5 review)

@Test func aStoppedDownloadNeedsRoomOnlyForTheRest() {
    // 6 GB were free; KB-Whisper (3.1 GB) stopped at 2.2 GB.
    var disk = mac(freeDisk: 3_800_000_000)
    #expect(!SpeechModelChoice(languages: swedishAndEnglish, mac: disk, installed: [], chosenByHand: nil).chosenFits)
    disk.fetched = ["kb-whisper-large": 2_200_000_000]
    let choice = SpeechModelChoice(languages: swedishAndEnglish, mac: disk, installed: [], chosenByHand: nil)
    #expect(choice.chosenFits && choice.note == nil)
    #expect(lines(choice)[0] == "Recommended. For Swedish. 3.1 GB.")
    // Its bytes are of no use to another model.
    #expect(lines(choice)[2] == "Needs 4.1 GB free. This Mac has 3.8 GB.")
}

@Test func aStoppedDownloadWithoutRoomForTheRestSaysWhatTheRestNeeds() {
    var full = mac(freeDisk: 1_000_000_000)
    full.fetched = ["kb-whisper-large": 2_095_033_483]
    let choice = SpeechModelChoice(languages: swedishAndEnglish, mac: full, installed: [], chosenByHand: nil)
    #expect(!choice.chosenFits && lines(choice)[0] == "Recommended. Needs 2.0 GB free. This Mac has 1.0 GB.")
    #expect(choice.note == "Free up 1.0 GB on the disk.")
}

@Test func aRunningDownloadNeverAsksForDisk() {
    var full = mac(freeDisk: 0)
    full.fetching = ["kb-whisper-large"]
    let choice = SpeechModelChoice(languages: swedishAndEnglish, mac: full, installed: [], chosenByHand: nil)
    #expect(choice.chosenFits && lines(choice)[0] == "Recommended. For Swedish. 3.1 GB.")
}
