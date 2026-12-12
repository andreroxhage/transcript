import Testing
@testable import TranscribeKit

@Test func aLanguageIsNamedInEnglishForTheFileAndAutoHasNoName() {
    #expect(Language.english("sv") == "Swedish" && Language.english("en") == "English" && Language.english("ja") == "Japanese")
    #expect(Language.english("auto") == nil)
}

// #115: what Auto-Detect heard is saved by name, and reads back as that language, also one the picker does not offer.
@Test(arguments: Language.codes + ["ja", "pt", "uk"])
func aSavedLanguageReadsBackAsItsCode(code: String) {
    #expect(Language.code(english: Language.english(code) ?? "Detected automatically") == code)
}

@Test func anUnknownLanguageReadsBackAsAutoDetect() {
    #expect(Language.code(english: "") == "auto" && Language.code(english: "Detected automatically") == "auto" && Language.code(english: "Elvish of Rivendell") == "auto")
}
