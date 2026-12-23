import Foundation
import Testing
@testable import TranscribeKit

@Test func readsWhisperWordsAndDropsEmptyOnes() throws {
    let json = """
    {"transcription":[
      {"timestamps":{"from":"00:00:00,000","to":"00:00:00,400"},"offsets":{"from":0,"to":400},"text":" Hej"},
      {"timestamps":{"from":"00:00:00,400","to":"00:00:00,400"},"offsets":{"from":400,"to":400},"text":" "},
      {"timestamps":{"from":"00:00:00,400","to":"00:00:01,000"},"offsets":{"from":400,"to":1000},"text":" Anna."}
    ]}
    """
    let words = try Transcript.words(whisperJSON: Data(json.utf8))
    #expect(words == [Word(start: 0, end: 0.4, text: " Hej"), Word(start: 0.4, end: 1, text: " Anna.")])
}

@Test func givesEachWordTheSpeakerItOverlapsMost() {
    let words = [
        Word(start: 0, end: 0.5, text: " Hej"),
        Word(start: 0.5, end: 1, text: " där."),
        Word(start: 1.1, end: 1.6, text: " Tjena!"),  // mostly in S2
        Word(start: 5, end: 5.5, text: " Ja."),  // in no span: nearest is S1
    ]
    let spans = [
        SpeakerSpan(speaker: "S2", start: 1.2, end: 2),
        SpeakerSpan(speaker: "S7", start: 0, end: 1.2),
        SpeakerSpan(speaker: "S7", start: 4, end: 4.5),
    ]
    #expect(Transcript.turns(words: words, spans: spans) == [
        Turn(speaker: "Speaker 1", start: 0, text: "Hej där."),
        Turn(speaker: "Speaker 2", start: 1.1, text: "Tjena!"),
        Turn(speaker: "Speaker 1", start: 5, text: "Ja."),
    ])
}

@Test func aWordInAPauseGoesToTheNextSpeaker() {
    // Real case: "Det" timed at 37.76-38.0, Nora ends at 37.57, Alva starts at 38.44.
    let words = [Word(start: 37.04, end: 37.62, text: " sena."), Word(start: 37.76, end: 38.0, text: " Det"),
                 Word(start: 38.9, end: 39.65, text: " rimligt.")]
    let spans = [SpeakerSpan(speaker: "S2", start: 31, end: 37.57), SpeakerSpan(speaker: "S1", start: 38.44, end: 43)]
    #expect(Transcript.turns(words: words, spans: spans).map(\.text) == ["sena.", "Det rimligt."])
}

@Test func withoutSpeakersEverythingIsOneSpeaker() {
    let turns = Transcript.turns(words: [Word(start: 0, end: 1, text: " Hej")], spans: [])
    #expect(turns == [Turn(speaker: "Speaker 1", start: 0, text: "Hej")])
}

@Test func namesMergeTurnsOfTheSamePerson() {
    let turns = [
        Turn(speaker: "Speaker 1", start: 0, text: "Hej."),
        Turn(speaker: "Speaker 3", start: 2, text: "Det var jag också."),
        Turn(speaker: "Speaker 2", start: 4, text: "Okej."),
    ]
    let named = Transcript.named(turns, names: ["Speaker 1": "Anna", "Speaker 3": "Anna", "Speaker 2": "  "])
    #expect(named == [
        Turn(speaker: "Anna", start: 0, text: "Hej. Det var jag också."),
        Turn(speaker: "Speaker 2", start: 4, text: "Okej."),
    ])
}

@Test func savedMarkdownReadsBack() {
    let turns = [Turn(speaker: "Anna", start: 3725, text: "Hej."), Turn(speaker: "Speaker 2", start: 3726, text: "Tjena!")]
    let summary = "- Kort.\n\n**Beslut**\n- Inget."
    let md = Transcript.markdown(title: "Möte", language: "Swedish", recording: "/tmp/möte.caf", turns: turns, summary: summary)
    #expect(Transcript.parse(markdown: md) == Transcript.Saved(
        title: "Möte", language: "Swedish", recording: "/tmp/möte.caf", summary: summary, turns: turns))
}

@Test func markdownWithoutSummaryReadsBack() {
    let md = Transcript.markdown(title: "Möte", language: "Swedish", turns: [Turn(speaker: "A", start: 0, text: "Ja.")], summary: "")
    #expect(Transcript.parse(markdown: md) == Transcript.Saved(title: "Möte", language: "Swedish", turns: [Turn(speaker: "A", start: 0, text: "Ja.")]))
}

// The edited turn comes before another turn and last, so it crosses both the blank line before a header and the file's end.
@Test(arguments: [
    "Första raden.\nÅsa sa: även öl är åt.",
    "- En punkt.\n- Language: inte metadata.\n**Fet** text.\n**Anna** sa hej.",
    "Första stycket.\n\nAndra stycket.",
    "",
    // Lines the reader would take for a section or a turn header (#43).
    "## Inte en rubrik",
    "Före.\n## Anonymization\n- Anna: Bo",
    "**Bo** [00:00:05]",
    "Före.\n**Bo** [01:02:03] ★\nEfter.",
    "\\## Redan med snedstreck\n\\\\**Bo** [00:00:05]",
])
func editedTurnTextReadsBack(text: String) {
    let turns = [Turn(speaker: "Anna", start: 0, text: text), Turn(speaker: "Bo", start: 5, text: "Ja."),
                 Turn(speaker: "Anna", start: 9, text: text)]
    let md = Transcript.markdown(title: "Möte", language: "Swedish", turns: turns, summary: "")
    #expect(Transcript.parse(markdown: md).turns == turns)
}

@Test func aFileWithWindowsLineEndsReadsBack() {
    let turns = [Turn(speaker: "Anna", start: 0, text: "Hej.\nAndra raden.", starred: true), Turn(speaker: "Bo", start: 5, text: "Ja.")]
    let md = Transcript.markdown(title: "Möte", language: "Swedish", recording: "/tmp/möte.caf", turns: turns, summary: "- Kort.",
                                 people: [Person(label: "Person A", forms: ["Kerstin"])])
    let saved = Transcript.parse(markdown: md)
    #expect(Transcript.parse(markdown: md.replacingOccurrences(of: "\n", with: "\r\n")) == saved)
    #expect(saved.title == "Möte" && saved.turns == turns && saved.people.count == 1)
}

@Test func anOldFileWithATurnLikeHeaderInTextReadsAsBefore() {
    // Written before #43: the line splits the turn, as it always did. Only lines the app escapes read back whole.
    let md = "# Möte\n\n## Transcript\n\n**Anna** [00:00:00]\nHej.\n**Bo** [00:00:05]\nJa.\n"
    #expect(Transcript.parse(markdown: md).turns.count == 2)
}

@Test func anEditChangesOnlyTheTextOfATurnThatStillSaysTheOldText() {
    let turns = [Turn(speaker: "Anna", start: 0, text: "Hej."), Turn(speaker: "Bo", start: 5, text: "Tjena Ana!")]
    #expect(Transcript.edit(turns, at: 1, from: "Tjena Ana!", to: "Tjena Anna!\n") ==
            [turns[0], Turn(speaker: "Bo", start: 5, text: "Tjena Anna!")])
    #expect(Transcript.edit(turns, at: 0, from: "Hej.", to: "")?[0].text == "")
    // Another transcript is open by now, or nothing changes.
    #expect(Transcript.edit(turns, at: 1, from: "Något annat.", to: "X") == nil)
    #expect(Transcript.edit(turns, at: 2, from: "", to: "X") == nil)
    #expect(Transcript.edit(turns, at: 1, from: "Tjena Ana!", to: "Tjena Ana!\n") == nil)
}

@Test func talkShareCountsEachTurnUntilTheNext() {
    // The last turn: 108 characters, about 9 seconds, plus 1.
    let turns = [Turn(speaker: "A", start: 0, text: ""), Turn(speaker: "B", start: 30, text: ""),
                 Turn(speaker: "A", start: 40, text: String(repeating: "a", count: 108))]
    #expect(Transcript.talkShare(turns) == ["A": 0.8, "B": 0.2])
    #expect(Transcript.talkShare([]).isEmpty)
}

/// The machine's "Talks 43 %" (`speakers` in `S-4-transcript`): with the recording's length the last turn lasts until its end.
@Test func talkShareWithTheLengthLetsTheLastTurnRunToTheEnd() {
    let turns = [Turn(speaker: "Alva", start: 0, text: "Hej"), Turn(speaker: "Speaker 2", start: 11, text: "Tack"),
                 Turn(speaker: "Alva", start: 24, text: "Okej"), Turn(speaker: "Speaker 2", start: 32, text: "Senast")]
    let share = Transcript.talkShare(turns, length: 44)
    #expect(share.mapValues { ($0 * 100).rounded() } == ["Alva": 43, "Speaker 2": 57])
    // A last turn that starts after the end still counts nothing negative.
    #expect(Transcript.talkShare([Turn(speaker: "A", start: 0, text: ""), Turn(speaker: "B", start: 50, text: "")], length: 44) == ["A": 1, "B": 0])
}

@Test func markdownHasSummaryAndTimestampedTurns() {
    let md = Transcript.markdown(
        title: "Möte", language: "Swedish",
        turns: [Turn(speaker: "Anna", start: 3725, text: "Hej.")], summary: "- Kort.\n")
    #expect(md == "# Möte\n\n- Language: Swedish\n- Speakers: Anna\n\n## Summary\n\n- Kort.\n\n## Transcript\n\n**Anna** [01:02:05]\nHej.\n")
}

@Test func theAnonymizationMappingReadsBack() {
    let people = [Person(label: "Person A", forms: ["Sara Holm", "Sara", "Holm"]), Person(label: "Kunden", forms: ["Maria"]),
                  Person(label: "Person C", forms: ["Peter"], included: false), Person(label: "Rådgivaren: Bo", forms: ["Bo Ek"])]
    let md = Transcript.markdown(title: "Möte", language: "Swedish", turns: [Turn(speaker: "Sara Holm", start: 0, text: "Hej.")],
                                 summary: "", people: people)
    #expect(md.hasSuffix("""
        **Sara Holm** [00:00:00]
        Hej.

        ## Anonymization

        - Person A: Sara Holm, Sara, Holm
        - Kunden: Maria
        - Person C (not replaced): Peter
        - Rådgivaren: Bo: Bo Ek

        """))
    #expect(Transcript.parse(markdown: md).people == people)
    // A hand-edited section: lines that do not fit are skipped.
    #expect(Transcript.parse(markdown: md + "Notering.\n- Inget kolon\n- Tom: \n").people == people)
}

@Test func theMappingReadsBackWithTheKind() {
    let people = [Person(label: "Person A", forms: ["Sara Holm", "Sara"]), Person(label: "Kunden", forms: ["Maria"], included: false),
                  Person(label: "Company A", forms: ["Fyrbo", "Fyrbo AB"], kind: .company), Person(label: "Company B", forms: ["Nordpil"], included: false, kind: .company),
                  Person(label: "Place A", forms: ["Lund"], kind: .place), Person(label: "Place B", forms: ["Norra Kliniken"], included: false, kind: .place)]
    func md(_ people: [Person]) -> String {
        Transcript.markdown(title: "Möte", language: "Swedish", turns: [Turn(speaker: "Sara", start: 0, text: "Hej.")], summary: "", people: people)
    }
    #expect(md(people).hasSuffix("""
        ## Anonymization

        - Person A: Sara Holm, Sara
        - Kunden (not replaced): Maria

        ### Companies

        - Company A: Fyrbo, Fyrbo AB
        - Company B (not replaced): Nordpil

        ### Places

        - Place A: Lund
        - Place B (not replaced): Norra Kliniken

        """))
    #expect(Transcript.parse(markdown: md(people)).people == people)
    #expect(Transcript.markdown(Transcript.parse(markdown: md(people))) == md(people))
    // Only some kinds, and only places.
    for some in [Array(people[0...1]), [people[2]], [people[5]], [people[0], people[5]]] {
        #expect(Transcript.parse(markdown: md(some)).people == some)
    }
    #expect(md([people[4]]).hasSuffix("## Anonymization\n\n### Places\n\n- Place A: Lund\n"))
    #expect(!Transcript.note(Transcript.parse(markdown: md(people)), date: noteDate, duration: nil).contains("Fyrbo"))
}

// Written by the app before it had kinds. Every line is a person, also one whose owner-made label says otherwise.
@Test func anOldMappingIsAllPeople() {
    let md = """
        # Möte

        - Language: Swedish
        - Speakers: Sara

        ## Transcript

        **Sara** [00:00:00]
        Hej.

        ## Anonymization

        - Person A: Sara
        - Kunden (company): Nordpil
        - Company A (not replaced): Fyrbo
        - Places: Lund
        - Rådgivaren: Bo: Bo Ek

        """
    #expect(Transcript.parse(markdown: md).people == [
        Person(label: "Person A", forms: ["Sara"]), Person(label: "Kunden (company)", forms: ["Nordpil"]),
        Person(label: "Company A", forms: ["Fyrbo"], included: false), Person(label: "Places", forms: ["Lund"]),
        Person(label: "Rådgivaren: Bo", forms: ["Bo Ek"]),
    ])
    #expect(Transcript.markdown(Transcript.parse(markdown: md)) == md)
    // A heading the owner added does not make what follows another kind.
    let edited = md.replacing("- Places: Lund", with: "### Fler\n\n- Places: Lund")
    #expect(Transcript.parse(markdown: edited).people == Transcript.parse(markdown: md).people)
}

// Whatever is written reads back as the same one: a name that moves into a label would be written in the copy.
@Test(arguments: [
    "Eva Norrby: kund", "Norrby, Eva", "Eva\nNorrby", "Eva\r\nNorrby", "Eva, kund: Norrby,", "Eva:", ",", ": ", "Eva &#32;", ",&#32;", "Eva (not replaced)", "# Eva", "- Eva: kund",
])
func aNameWithASeparatorStaysTheSamePersons(form: String) {
    for label in ["Person A", "Kund: ny", "Kund, ny", "Kund:", "Kunden\nBjörn", "Kunden (not replaced)", "Kund &#10;"] {
        for (kind, included) in [(Kind.person, true), (.person, false), (.company, true)] {
            let people = [Person(label: label, forms: [form, "Norrby"], included: included, kind: kind),
                          Person(label: "Person B", forms: ["Bo", form], kind: kind), Person(label: "Person C", forms: [form], kind: kind)]
            let saved = Transcript.Saved(title: "Möte", turns: [Turn(speaker: "Eva", start: 0, text: "Hej.")], people: people)
            #expect(Transcript.parse(markdown: Transcript.markdown(saved)) == saved)
        }
    }
}

// The invariant of S7: anonymizing only adds the mapping to the original; it reads back as the same transcript.
@Test func theMappingLeavesTheTranscriptAsItWas() {
    let turns = [Turn(speaker: "Sara Holm", start: 0, text: "Hej Maria."),
                 Turn(speaker: "Speaker 2", start: 7, text: "Hej Sara.\n\n- Language: inte metadata.")]
    let people = [Person(label: "Person A", forms: ["Sara Holm", "Sara"]), Person(label: "Kunden", forms: ["Maria"], included: false)]
    func saved(_ people: [Person]) -> Transcript.Saved {
        Transcript.parse(markdown: Transcript.markdown(title: "Möte med Sara", language: "Swedish", recording: "/tmp/möte.caf",
                                                       turns: turns, summary: "- Sara och Maria pratade.", people: people))
    }
    var after = saved(people)
    #expect(after.people == people)
    // What was read back writes the same file again.
    #expect(Transcript.parse(markdown: Transcript.markdown(after)) == after)
    after.people = []
    #expect(after == saved([]))
    #expect(saved([]).turns == turns)
}

@Test func theNotesCopyNameReadsBack() {
    var saved = Transcript.Saved(title: "Möte", language: "Swedish", recording: "/tmp/möte.caf", turns: [Turn(speaker: "A", start: 0, text: "Ja.")])
    #expect(!Transcript.markdown(saved).contains("Notes copy"))
    saved.notesCopy = "2026-11-07 Möte.md"
    let md = Transcript.markdown(saved)
    #expect(md.contains("- Recording: /tmp/möte.caf\n- Notes copy: 2026-11-07 Möte.md\n"))
    #expect(Transcript.parse(markdown: md) == saved)
    #expect(Anonymizer.anonymize(saved, people: []).notesCopy == nil)
}

// The line can be edited by hand. A path would let a rename or the Trash reach outside the notes folder.
@Test func aNotesCopyThatIsNotANoteNameIsIgnored() {
    for value in ["../Hemligt.md", "/Users/x/Valv/2026-11-07 Möte.md", "2026-11-07 Möte.txt", ".md"] {
        #expect(Transcript.parse(markdown: "# Möte\n\n- Notes copy: \(value)\n\n## Transcript\n").notesCopy == nil)
    }
}

// Just after midnight: in Sweden (east of UTC) a UTC date would still be the day before.
let noteDate = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 0, minute: 30))!

@Test func theNoteFileNameIsTheDayAndASafeTitle() {
    #expect(Transcript.noteFileName(date: noteDate, title: "Kund/Leverantör: möte") == "2026-11-07 Kund-Leverantör- möte.md")
    #expect(Transcript.noteFileName(date: noteDate, title: #"a\b?c*d"e<f>g|h"#) == "2026-11-07 a-b-c-d-e-f-g-h.md")
    #expect(Transcript.noteFileName(date: noteDate, title: "Åsa, Ärla och Östen") == "2026-11-07 Åsa, Ärla och Östen.md")
    #expect(Transcript.noteFileName(date: noteDate, title: "Möte", number: 1) == "2026-11-07 Möte.md")
    #expect(Transcript.noteFileName(date: noteDate, title: "Möte", number: 3) == "2026-11-07 Möte 3.md")
}

@Test(arguments: [
    ("Person A: möte", "2026-11-07 Person A- möte.md", true), ("Möte", "2026-11-07 Möte 3.md", true),
    // A file name can have digits that look like a phone number, and its letters and marks apart.
    ("0701234567", "2026-11-07 0701234567.md", true), ("Möte", "2026-11-07 Mo\u{308}te.md", true),
    // Another title, another day, or more than the title: nobody checked the rest.
    ("Person A", "2026-11-07 Kerstin.md", false), ("Person A", "2026-11-06 Person A.md", false), ("Möte", "2026-11-07 Möte med Kerstin.md", false),
    ("Person A", "2026-11-07 Person AB.md", false), ("Möte", "2026-11-07 Möte Kerstin 2.md", false), ("Möte", "2026-11-07 Möte 2 Kerstin.md", false), ("Möte", "2026-11-07 Möte", false),
])
func aNoteKeepsItsNameOnlyWhenTheTitleGivesIt(title: String, name: String, keeps: Bool) {
    #expect(Transcript.isNoteFileName(name, date: noteDate, title: title) == keeps)
}

@Test func theNoteHasFrontMatterAndTheSameBodyWithoutTheMapping() {
    let saved = Transcript.Saved(
        title: #"Möte: "Q3" \ #1"#, language: "Swedish", recording: "/tmp/möte.caf", notesCopy: "x.md", summary: "- Kort.",
        turns: [Turn(speaker: "Anna", start: 0, text: "Hej."), Turn(speaker: "Speaker 2", start: 65, text: "Tjena!"),
                Turn(speaker: "Anna", start: 70, text: "Ja.")],
        people: [Person(label: "Person A", forms: ["Anna"])])
    // 755 seconds is 12.6 minutes.
    #expect(Transcript.note(saved, date: noteDate, duration: 755) == #"""
        ---
        title: "Möte: \"Q3\" \\ #1"
        date: 2026-11-07
        duration: 13
        language: "Swedish"
        speakers:
          - "Anna"
          - "Speaker 2"
        recording: "/tmp/möte.caf"
        tags: [transcript]
        ---

        <!-- Copied from Transcribe. Edit the transcript in Transcribe; changes here are replaced. -->

        ## Summary

        - Kort.

        ## Transcript

        **Anna** [00:00:00]
        Hej.

        **Speaker 2** [00:01:05]
        Tjena!

        **Anna** [00:01:10]
        Ja.

        """#)
}

@Test func aNoteLeavesOutWhatItDoesNotKnow() {
    let saved = Transcript.Saved(title: "Möte", language: "Swedish")
    #expect(Transcript.note(saved, date: noteDate, duration: nil) == """
        ---
        title: "Möte"
        date: 2026-11-07
        language: "Swedish"
        speakers: []
        tags: [transcript]
        ---

        <!-- Copied from Transcribe. Edit the transcript in Transcribe; changes here are replaced. -->

        ## Transcript

        """)
    #expect(Transcript.note(saved, date: noteDate, duration: .nan) == Transcript.note(saved, date: noteDate, duration: nil))
}

@Test func starredTurnsReadBack() {
    let turns = [Turn(speaker: "Anna", start: 0, text: "Hej.", starred: true), Turn(speaker: "Bo", start: 5, text: "Ja."),
                 Turn(speaker: "Anna", start: 3725, text: "Vi gör så.", starred: true)]
    let md = Transcript.markdown(title: "Möte", language: "Swedish", turns: turns, summary: "- Kort.")
    #expect(md.contains("**Anna** [00:00:00] ★\nHej.\n"))
    #expect(md.contains("**Bo** [00:00:05]\nJa.\n"))
    #expect(Transcript.parse(markdown: md).turns == turns)
}

@Test func highlightsQuoteEachStarredTurnWithNameAndTime() {
    let turns = [Turn(speaker: "Anna", start: 65, text: "Första raden.\n\nAndra stycket.", starred: true),
                 Turn(speaker: "Bo", start: 70, text: "Ja."), Turn(speaker: "Bo", start: 3725, text: "Vi gör så.", starred: true)]
    let quotes = "> Första raden.\n>\n> Andra stycket.\n> — Anna, 1:05\n\n> Vi gör så.\n> — Bo, 1:02:05"
    #expect(Transcript.highlights(turns) == quotes)
    let md = Transcript.markdown(title: "Möte", language: "Swedish", turns: turns, summary: "- Kort.")
    #expect(md.contains("\n## Summary\n\n- Kort.\n\n## Highlights\n\n\(quotes)\n\n## Transcript\n"))
    // Rebuilt from the stars, so its quotes never become turns or summary.
    #expect(Transcript.parse(markdown: md) == Transcript.Saved(title: "Möte", language: "Swedish", summary: "- Kort.", turns: turns))
    #expect(Transcript.highlights([Turn(speaker: "Bo", start: 0, text: "Ja.")]).isEmpty)
}

@Test func anOldFileWithoutStarsReadsAsBefore() {
    let md = "# Möte\n\n- Language: Swedish\n- Speakers: Anna\n\n## Transcript\n\n**Anna** [00:00:01]\nHej. ★\n"
    #expect(Transcript.parse(markdown: md).turns == [Turn(speaker: "Anna", start: 1, text: "Hej. ★")])
}

@Test func aJoinedTurnIsStarredIfAnyPartWas() {
    let turns = [Turn(speaker: "Speaker 1", start: 0, text: "Hej."), Turn(speaker: "Speaker 3", start: 2, text: "Ja.", starred: true),
                 Turn(speaker: "Speaker 2", start: 4, text: "Okej.", starred: true)]
    #expect(Transcript.named(turns, names: ["Speaker 1": "Anna", "Speaker 3": "Anna"]) == [
        Turn(speaker: "Anna", start: 0, text: "Hej. Ja.", starred: true),
        Turn(speaker: "Speaker 2", start: 4, text: "Okej.", starred: true),
    ])
}

/// A title typed in the library's row (`S-7-rename`): what is kept, and when nothing is saved.
@Test func aRenameKeepsTheTypedTitleTrimmedAndRefusesAnEmptyOrSameOne() {
    #expect(Transcript.renamed("  Lansering, beslut \n", from: "Lansering, avstämning") == "Lansering, beslut")
    #expect(Transcript.renamed("lansering, avstämning", from: "Lansering, avstämning") == "lansering, avstämning")
    #expect(Transcript.renamed("", from: "Lansering") == nil)
    #expect(Transcript.renamed(" \n\t", from: "Lansering") == nil)
    #expect(Transcript.renamed("Lansering ", from: "Lansering") == nil)
    // One line: a heading cannot hold a line break.
    #expect(Transcript.renamed("Möte\nmed kund", from: "Möte") == "Möte med kund")
}

// An anonymized copy says so in its own file: agents tell a copy by more than its name, which anyone can give a file.
@Test func anAnonymizedCopySaysSoInItsFileAndReadsBack() {
    var saved = Transcript.Saved(title: "Möte", language: "Swedish", turns: [Turn(speaker: "Person A", start: 0, text: "Hej.")])
    #expect(!Transcript.markdown(saved).contains("Anonymized"))
    #expect(!Transcript.parse(markdown: Transcript.markdown(saved)).anonymized)
    saved.anonymized = true
    #expect(Transcript.markdown(saved).contains("\n- Anonymized: yes\n"))
    #expect(Transcript.parse(markdown: Transcript.markdown(saved)) == saved)
}

@Test func aSummaryWithItsOwnHeadingsReadsBackWhole() {
    let summary = "Vi bestämde budgeten.\n\n## Beslut\n\n- Budgeten är satt.\n\\## Redan med snedstreck"
    let md = Transcript.markdown(title: "Möte", language: "Swedish", turns: [Turn(speaker: "Anna", start: 0, text: "Hej.")], summary: summary)
    let saved = Transcript.parse(markdown: md)
    #expect(saved.summary == summary)
    #expect(saved.turns.map(\.text) == ["Hej."])
}

@Test func aTurnHeadWithAnHourTooLargeDoesNotCrash() {
    let md = "# Möte\n\n## Transcript\n\n**Anna** [99999999999999999:00:00]\nHej.\n"
    #expect(Transcript.parse(markdown: md).turns.map(\.text) == ["Hej."])
}
