import Testing
@testable import TranscribeKit

@Test func aSwedishMacGetsTheSwedishSample() {
    #expect(SampleMeeting.script(language: "sv").language == "sv")
    #expect(SampleMeeting.script(language: "auto").language == "en")
    #expect(SampleMeeting.script(language: "de").language == "en")
}

@Test func theSampleIsAboutHalfAMinuteForTwoPeople() {
    for language in ["sv", "en"] {
        let script = SampleMeeting.script(language: language)
        #expect(Set(script.lines.map(\.speaker)) == [0, 1])
        // About 150 spoken words a minute.
        let words = script.lines.map { $0.text.split(separator: " ").count }.reduce(0, +)
        #expect((60...95).contains(words))
    }
}
