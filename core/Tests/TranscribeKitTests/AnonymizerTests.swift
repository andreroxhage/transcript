import Foundation
import Testing
@testable import TranscribeKit

// Invented: a five-line adviser dialogue. Fyrbo and the roles are not people.
let probeDialogue = """
Rådgivare: Hej och välkommen till Fyrbo, jag heter Johan Lindqvist.
Kund: Tack. Jag ringer om min mamma Marias försäkring.
Rådgivare: Då behöver jag prata med Maria själv, eller med hennes ombud Peter.
Kund: Peter är min bror. Sara Holm på kontoret sa att Peters fullmakt räcker.
Rådgivare: Det stämmer, Holm skickade den igår. Hälsa Inger också.
"""

let probeAnonymized = """
Rådgivare: Hej och välkommen till Fyrbo, jag heter Person A.
Kund: Tack. Jag ringer om min mamma Person B:s försäkring.
Rådgivare: Då behöver jag prata med Person B själv, eller med hennes ombud Person C.
Kund: Person C är min bror. Person D på kontoret sa att Person C:s fullmakt räcker.
Rådgivare: Det stämmer, Person D skickade den igår. Hälsa Person E också.
"""

@Test func applyReplacesWholeNamesLongestFirstWithTheGenitive() {
    let people = [
        Person(label: "Person A", forms: ["Johan Lindqvist"]),
        Person(label: "Person B", forms: ["Maria"]),
        Person(label: "Person C", forms: ["Peter"]),
        Person(label: "Person D", forms: ["Holm", "Sara Holm", "Sara"]),
        Person(label: "Person E", forms: ["Inger"]),
    ]
    #expect(Anonymizer.apply(people, to: probeDialogue) == probeAnonymized)
}

@Test func aNameInsideALongerWordStays() {
    let people = [Person(label: "Person A", forms: ["Peter"]), Person(label: "Person B", forms: ["Ström"])]
    #expect(Anonymizer.apply(people, to: "Peter Petersson, Peters bil, peter, Åström och Ström.")
            == "Person A Petersson, Person A:s bil, peter, Åström och Person B.")
    #expect(Anonymizer.count("Peter", in: "Peter Petersson, Peters bil, peter.") == 2)
    #expect(Anonymizer.count("", in: "Peter") == 0)
    // A blank form (an owner's empty "Add Name…" row) replaces nothing.
    #expect(Anonymizer.apply([Person(label: "Person A", forms: ["", " "])], to: "Hej , då .") == "Hej , då .")
    #expect(Anonymizer.count(" ", in: "Hej , då .") == 0)
}

@Test func countsEachReplacementOnceUnderTheFormThatMatches() {
    // The review sheet's counts: "Sara" inside "Sara Holm" is not counted again, a genitive counts for its form.
    #expect(Anonymizer.counts(["Sara", "Holm", "Sara Holm"], in: "Sara Holm ringde. Sara och Holms kollega, Saras bil, Sarah.")
            == ["Sara Holm": 1, "Sara": 2, "Holm": 1])
    #expect(Anonymizer.counts(["", "Inger"], in: "Ingen här.") == [:])
}

@Test func namesWithÅÄÖAreWholeWords() {
    let people = [Person(label: "Person A", forms: ["Åsa Öberg", "Åsa"]), Person(label: "Person B", forms: ["Mäkelä"])]
    #expect(Anonymizer.apply(people, to: "Åsa Öbergs mapp. Åsas och Mäkeläs. Åsaström, Mäkeläinen.")
            == "Person A:s mapp. Person A:s och Person B:s. Åsaström, Mäkeläinen.")
    #expect(Anonymizer.count("Åsa", in: "Åsa, Åsas, Åsaström") == 2)
}

@Test(arguments: [
    ("850312-1234", "[personnummer]"), ("19850312-1234", "[personnummer]"), ("850312+1234", "[personnummer]"),
    ("8503121234", "[personnummer]"), ("198503121234", "[personnummer]"), ("050312-1234", "[personnummer]"),
    ("070-123 45 67", "[telefon]"), ("+46 70 123 45 67", "[telefon]"), ("08-123 456 78", "[telefon]"),
    ("850312 1234", "[personnummer]"), ("19850312 1234", "[personnummer]"), ("850312–1234", "[personnummer]"), ("850312\u{2011}1234", "[personnummer]"),
    ("+46 (0)70 123 45 67", "[telefon]"), ("+46(0)701234567", "[telefon]"), ("0046 70 123 45 67", "[telefon]"), ("070/123 45 67", "[telefon]"),
    ("070.123.45.67", "[telefon]"), ("08.123.456.78", "[telefon]"), ("0301/123 45", "[telefon]"), ("(070) 123 45 67", "[telefon]"), ("070–123 45 67", "[telefon]"),
    ("0701234567", "[telefon]"), ("sara.holm@exempel.se", "[e-post]"),
])
func identifyingNumbersBecomeTokens(number: String, token: String) {
    // The person comes after the numbers: an address can contain a name.
    let people = [Person(label: "Person A", forms: ["Sara"])]
    #expect(Anonymizer.apply(people, to: "Sara har \(number), sa hon.") == "Person A har \(token), sa hon.")
    #expect(Anonymizer.numbers(in: "Nummer: \(number).") == [token: 1])
}

@Test(arguments: [
    "Klockan 10:30 år 2026 betalade hon 1 500 kronor, den 2026-11-06.",
    "Den 2026.11.06, 2026/02/03, 06.11.2026, 06/11/2026, 06-11-2026, 06.11.26 och 06/11/26.", "Klockan 09.15.00, 05:04:03 och 08.15.",
    "Version 10.0.1, 0.5, 0.1234567, 10.0.100.200, 192.168.0.100 och 1.050.000.000 kronor.", "Det kostade 500000 2025 och 1 500 000 kronor.",
    // A file name can have two dates and their times.
    "2026-02-03 2026-02-03 möte", "2026-02-03 14.30.00 2026-11-05 09.15.00", "2026-02 2026-03 2026-04", "05:04 2026-11-25", "2026/02/03 2026.02.03",
])
func timesYearsAmountsAndDatesStay(text: String) {
    #expect(Anonymizer.apply([], to: text) == text)
    #expect(Anonymizer.numbers(in: text).isEmpty)
}

@Test func aNumberNextToADateOrATimeIsWhole() {
    #expect(Anonymizer.apply([], to: "2026-02-03 070-123 45 67, 05:04 070.123.45.67, 06/11/2026 08-123 45 67/070-123 45 67 850312 1234")
            == "2026-02-03 [telefon], 05:04 [telefon], 06/11/2026 [telefon]/[telefon] [personnummer]")
}

@Test func numbersAreCountedPerToken() {
    let text = "Ring 070-123 45 67 eller 08-123 456 78, mejla a@b.se, pnr 850312-1234."
    #expect(Anonymizer.numbers(in: text).filter { $0.value > 0 } == ["[telefon]": 2, "[e-post]": 1, "[personnummer]": 1])
}

@Test func anonymizeReplacesNamesEverywhereAndDropsTheRecording() {
    let saved = Transcript.Saved(
        title: "Möte med Sara Holm", language: "Swedish", recording: "/tmp/sara.caf",
        summary: "- Sara ringer Peter 070-123 45 67.",
        turns: [Turn(speaker: "Sara Holm", start: 0, text: "Hej Peter."), Turn(speaker: "Speaker 2", start: 4, text: "Hej Sara!")])
    let people = [Person(label: "Person A", forms: ["Sara Holm", "Sara"]), Person(label: "Person B", forms: ["Peter"])]
    #expect(Anonymizer.anonymize(saved, people: people) == Transcript.Saved(
        title: "Möte med Person A", language: "Swedish", recording: nil,
        summary: "- Person A ringer Person B [telefon].",
        turns: [Turn(speaker: "Person A", start: 0, text: "Hej Person B."), Turn(speaker: "Speaker 2", start: 4, text: "Hej Person A!")],
        anonymized: true))
}

@Test func aLabelNeverMakesAHeadingOrATurnHeader() {
    // Uncleaned, these labels would turn the first line into a heading and the second into a turn header.
    let saved = Transcript.Saved(title: "Möte", language: "Swedish",
                                 turns: [Turn(speaker: "Sara", start: 0, text: "Sara\nBo [00:00:01]"), Turn(speaker: "Bo", start: 5, text: "Ja.")])
    let people = [Person(label: "## [Kund]", forms: ["Sara"]), Person(label: "**Säljare** ", forms: ["Bo"])]
    let anonymized = Anonymizer.anonymize(saved, people: people)
    #expect(anonymized.turns == [Turn(speaker: "Kund", start: 0, text: "Kund\nSäljare [00:00:01]"), Turn(speaker: "Säljare", start: 5, text: "Ja.")])
    let md = Transcript.markdown(title: anonymized.title, language: anonymized.language, turns: anonymized.turns, summary: anonymized.summary)
    #expect(Transcript.parse(markdown: md).turns == anonymized.turns)
}

// How gemma4:12b answers: a ```json fence, all three kinds, one form repeated.
let probeAnswer = """
```json
{"people": [["Johan Lindqvist", "Johan Lindqvist"], ["Maria", "Marias"], ["Peter", "Peters"], ["Sara Holm", "Holm"], ["Inger"]],
 "companies": [["Fyrbo"]], "places": []}
```
"""

private func answer(people: String = "[]", companies: String = "[]", places: String = "[]") -> String {
    #"{"people": \#(people), "companies": \#(companies), "places": \#(places)}"#
}

@Test func readsAFencedAndAnUnfencedAnswer() {
    let groups = [["Johan Lindqvist"], ["Maria", "Marias"], ["Peter", "Peters"], ["Sara Holm", "Holm"], ["Inger"]]
    #expect(Anonymizer.groups(answer: probeAnswer) == [.person: groups, .company: [["Fyrbo"]], .place: []])
    let places = answer(people: #"[["Maria", "Marias"]]"#, places: #"[["Lund"]]"#)
    #expect(Anonymizer.groups(answer: "Här är listan: \(places) Hoppas det hjälper.")
            == [.person: [["Maria", "Marias"]], .company: [], .place: [["Lund"]]])
}

@Test(arguments: [
    #"{"people": [], "companies": [], "places": []}"#,
    "```json\n{\"people\": [], \"companies\": [], \"places\": []}\n```",
    #"Ingen nämns vid namn: {"places": [], "people": [[]], "companies": []} Säg till om du vill ha mer."#,
    // An unknown key with nothing in it names nobody.
    #"{"people": [], "companies": [], "places": [], "notes": []}"#,
])
func anEmptyAnswerIsNoNames(answer: String) {
    #expect(Anonymizer.groups(answer: answer) == [.person: [], .company: [], .place: []])
}

@Test func readsAnAnswerWithRepeatsEmptiesStringsAndObjects() {
    let people = #"[["Sara", "", "Sara"], ["Sara", "Sara"], "Inger", [], {"name": "Johan Lindqvist", "forms": ["Johan", "Lindqvist"]}, {"name": "Peter"}, {"name": "Elin", "forms": "Berg"}]"#
    #expect(Anonymizer.groups(answer: answer(people: people, companies: #"["Nordpil"]"#))
            == [.person: [["Sara"], ["Inger"], ["Johan Lindqvist", "Johan", "Lindqvist"], ["Peter"], ["Elin", "Berg"]],
                .company: [["Nordpil"]], .place: []])
}

@Test(arguments: [
    "", "Inga namn.", "[]", #"[["Sara"]]"#, "{\"people\": 3}",
    // Cut off, also in the middle of an object or after a whole one.
    #"{"people": [["Sara Holm", "Sara"], ["Pet"#, #"{"people": [["Sara Holm"]], "companies": ["#,
    #"{"people": [{"name": "Sara"}, {"name": "Pet"#, #"{"people": [["Sara"]], "companies": [], "places": [["Lund"]]"#,
    #"{"people": [], "companies": [], "places": []} {"people": [["Pet"#,
    // Two answers, or a bracket in the text round the answer.
    #"{"people": [], "companies": [], "places": []} eller {"people": [["Sara"]], "companies": [], "places": []}"#,
    #"[1] {"people": [], "companies": [], "places": []}"#, #"{"people": [], "companies": [], "places": []} (se [1])"#,
    #"{} {"people": [], "companies": [], "places": []}"#, #"[{"people": [], "companies": [], "places": []}]"#,
    // A missing, unreadable or repeated kind.
    "{}", #"{"people": [["Sara"]], "companies": []}"#, #"{"companies": [], "places": []}"#, #"{"people": []}"#,
    #"{"people": null, "companies": [], "places": []}"#, #"{"people": [["Sara"]], "companies": "Nordpil", "places": []}"#,
    #"{"people": [["Sara"]], "people": [], "companies": [], "places": []}"#,
    #"{"People": [["Sara"]], "companies": [], "places": []}"#,
    // The answer inside another object, or an unknown key with content.
    #"{"answer": {"people": [], "companies": [], "places": []}}"#,
    #"{"people": [], "companies": [], "places": [], "roles": [["Peter"]]}"#,
    #"{"people": [], "companies": [], "places": [], "note": "Peter"}"#,
    // An entry with no usable string may be a name that was not read, in any kind.
    #"{"people": [3], "companies": [], "places": []}"#, #"{"people": [[3]], "companies": [], "places": []}"#,
    #"{"people": [null], "companies": [], "places": []}"#, #"{"people": [""], "companies": [], "places": []}"#,
    #"{"people": [["Sara"], {"person": "Peter"}], "companies": [], "places": []}"#,
    #"{"people": [["Sara", ["Peter"]]], "companies": [], "places": []}"#,
    #"{"people": [], "companies": [], "places": [{"foo": 1}]}"#,
    // An object with another key, neither, or a key twice: one of them can hold a name.
    #"{"people": [{"name": "Sara Holm", "aliases": ["Sasse"]}], "companies": [], "places": []}"#,
    #"{"people": [{"full_name": "Sara Holm", "forms": ["Sasse"]}], "companies": [], "places": []}"#,
    #"{"people": [["Bo"], {}], "companies": [], "places": []}"#,
    #"{"people": [{"name": "Sara Holm", "name": "Sasse"}], "companies": [], "places": []}"#,
    #"{"people": [{"name": "Sara", "forms": ["Sasse"], "f\u006frms": ["Holm"]}], "companies": [], "places": []}"#,
    #"{"people": [["Sara"]], "pe\u006fple": [], "companies": [], "places": []}"#,
])
func aBadAnswerIsNotReadable(answer: String) {
    #expect(Anonymizer.groups(answer: answer) == nil)
}

@Test func aNameThatLooksLikeAKeyIsRead() {
    #expect(Anonymizer.groups(answer: answer(people: #"[["\"name\": x", "people"], {"name": "\u0301 \"", "forms": ["name"]}]"#))
            == [.person: [["\"name\": x", "people"], ["\u{301} \"", "name"]], .company: [], .place: []])
}

// Saved files and the prompt hold these. The sheet's headings (`title`) may be reworded, these may not.
@Test func theStoredNameOfAKindNeverChanges() {
    #expect(Kind.allCases.map(\.stored) == ["People", "Companies", "Places"])
}

@Test func mergesTwoChunksIntoOnePersonPerSharedForm() {
    // A named speaker seeds the list. A surname alone joins the one person with a full name that has it.
    let seed = [Person(label: "Rådgivaren", forms: ["Johan Lindqvist"])]
    let first = Anonymizer.merge(seed, [["Sara Holm", "Sara"], ["Peter"], ["Jojje"], ["Holm"]])
    #expect(first == seed + [Person(forms: ["Sara Holm", "Sara", "Holm"]), Person(forms: ["Peter"]), Person(forms: ["Jojje"])])
    // "Jojje" and "Johan Lindqvist" link two people into the first; "Peters" is Peter's genitive.
    let second = Anonymizer.merge(first, [["Jojje", "Johan Lindqvist"], ["Peter", "Peters"], ["Inger"]])
    #expect(second == [
        Person(label: "Rådgivaren", forms: ["Johan Lindqvist", "Jojje"]),
        Person(forms: ["Sara Holm", "Sara", "Holm"]),
        Person(forms: ["Peter"]),
        Person(forms: ["Inger"]),
    ])
    // A genitive with no base form is the only form there is.
    #expect(Anonymizer.merge([], [["Marias"]]) == [Person(forms: ["Marias"])])
}

// Task 1 probe: the model keeps a surname or a genitive in a group of its own.
@Test func aLoneSurnameOrGenitiveJoinsTheOnlyFullNameWithIt() {
    #expect(Anonymizer.merge(Anonymizer.merge([], [["Maria", "Marias", "Maria Svensson"]]), [["Svensson"]])
            == [Person(forms: ["Maria", "Maria Svensson", "Svensson"])])
    #expect(Anonymizer.merge(Anonymizer.merge([], [["Åsa Öberg", "Åsa"]]), [["Öbergs"]])
            == [Person(forms: ["Åsa Öberg", "Åsa", "Öbergs"])])
    // Two Svenssons: nobody can tell which one.
    let two = Anonymizer.merge([], [["Maria Svensson"], ["Lars Svensson"]])
    #expect(Anonymizer.merge(two, [["Svensson"]]) == two + [Person(forms: ["Svensson"])])
}

@Test func partsOfAFullNameSaidAloneBecomeForms() {
    let text = "Elin Håkansson ringde. Sedan kom Elins mejl. Håkansson svarade."
    let people = Anonymizer.labeled(Anonymizer.merge([], [["Elin Håkansson"]]), in: text)
    #expect(people == [Person(label: "Person A", forms: ["Elin Håkansson", "Elin", "Håkansson"])])
    #expect(Anonymizer.apply(people, to: text) == "Person A ringde. Sedan kom Person A:s mejl. Person A svarade.")
    // A genitive found alone goes once its base form is known.
    #expect(Anonymizer.labeled([Person(forms: ["Åsa Öberg", "Öbergs"])], in: "Åsa Öberg och Öbergs bil.")
            == [Person(label: "Person A", forms: ["Åsa Öberg", "Öberg"])])
}

@Test func aGenitiveFoundAloneAlsoCoversTheNameSaidAlone() {
    let text = "Hon jobbar i Marias team. Bra. Maria har tittat på det."
    let people = Anonymizer.labeled([Person(forms: ["Marias"])], in: text)
    #expect(people == [Person(label: "Person A", forms: ["Maria"])])
    #expect(Anonymizer.apply(people, to: text) == "Hon jobbar i Person A:s team. Bra. Person A har tittat på det.")
    // "Han" is the pronoun, not the base of Hans.
    #expect(Anonymizer.labeled([Person(forms: ["Hans"])], in: "Hans kom. Han sa ja.") == [Person(label: "Person A", forms: ["Hans"])])
}

@Test func aSharedOrLowercasePartStaysOutOfTheForms() {
    let text = "Maria Svensson och Lars Svensson. Svensson ringde Ulla von Essen, von Essens bil."
    let people = [Person(forms: ["Maria Svensson"]), Person(forms: ["Lars Svensson"]), Person(forms: ["Ulla von Essen"])]
    #expect(Anonymizer.labeled(people, in: text).map(\.forms) == [["Maria Svensson"], ["Lars Svensson"], ["Ulla von Essen", "Essen"]])
}

@Test func theProbeDialogueGetsOneLabelPerPerson() throws {
    let groups = try #require(Anonymizer.groups(answer: probeAnswer))
    let found = Kind.allCases.reduce([]) { Anonymizer.merge($0, groups[$1] ?? [], kind: $1) }
    let people = Anonymizer.labeled(found, in: probeDialogue)
    #expect(people == [
        Person(label: "Person A", forms: ["Johan Lindqvist"]),
        Person(label: "Person B", forms: ["Maria"]),
        Person(label: "Person C", forms: ["Peter"]),
        Person(label: "Person D", forms: ["Sara Holm", "Holm"]),
        Person(label: "Person E", forms: ["Inger"]),
        Person(label: "Company A", forms: ["Fyrbo"], kind: .company),
    ])
    // Companies are replaced by default (S55).
    #expect(Anonymizer.apply(people, to: probeDialogue) == probeAnonymized.replacing("Fyrbo", with: "Company A"))
    #expect(!leftoverWords(Anonymizer.apply(people, to: probeDialogue), people).contains("Fyrbo"))
}

@Test func labelsFollowFirstAppearanceAndSkipTheOnesSet() {
    let people = [Person(forms: ["Bertil"]), Person(label: "Person A", forms: ["Eva"]), Person(forms: ["Bo"]),
                  Person(label: "Kunden", forms: ["Ann"]), Person(forms: ["Peter"])]
    #expect(Anonymizer.labeled(people, in: "Ann ringde Bo, sen Petersson, sen Peters fru och Eva.") == [
        Person(label: "Kunden", forms: ["Ann"]),
        Person(label: "Person B", forms: ["Bo"]),
        Person(label: "Person C", forms: ["Peter"]),
        Person(label: "Person A", forms: ["Eva"]),
        Person(label: "Person D", forms: ["Bertil"]),  // never said: last
    ])
}

@Test func labelsGoOnAfterZ() {
    let people = (1...28).map { Person(forms: ["N\($0)"]) }
    let labels = Anonymizer.labeled(people, in: (1...28).map { "N\($0)" }.joined(separator: " ")).map(\.label)
    #expect(labels[0] == "Person A" && labels[25] == "Person Z" && labels[26] == "Person AA" && labels[27] == "Person AB")
}

@Test func leftoversListAMissedNameAndTheCompany() {
    let found = Anonymizer.merge([], [["Johan Lindqvist"], ["Maria", "Marias"], ["Peter", "Peters"], ["Sara Holm", "Holm"]])
    let people = Anonymizer.labeled(found, in: probeDialogue) + [Person(label: "Person F", forms: ["Rådgivare", "Kund"], included: false)]
    // "Hälsa" may be a name: it only opens a sentence. Mid-sentence words are likelier names, so they come first.
    #expect(leftoverWords(Anonymizer.apply(people, to: probeDialogue), people) == ["Fyrbo", "Inger", "Hälsa"])
}

@Test func leftoversGiveEachSpellingOnceWithItsCountAndFirstPlace() {
    let text = "🎙 Speaker 1: Hej Nora, sa Bo.\nSpeaker 2: Nora och BO ringde Bo."
    // UTF-16 offsets: the microphone is two.
    #expect(Anonymizer.leftovers(in: text, people: []) == [
        Leftover(word: "Nora", count: 2, first: 18), Leftover(word: "Bo", count: 2, first: 27), Leftover(word: "BO", count: 1, first: 51),
    ])
}

@Test func leftoversShowASentenceFirstWordThatIsNeverLowercase() {
    let people = [Person(label: "**Kunden**", forms: ["Sara"]), Person(label: "Person B", forms: ["Inger Berg"], included: false)]
    let text = Anonymizer.apply(people, to: "Fyrbo ringde Sara. Hej! Va? Svar: Ja, sa Sara till Inger och Bergs Bo.\nNej Bo. Norrbys svar.")
    #expect(leftoverWords(text, people) == ["Bo", "Fyrbo", "Norrbys"])
    #expect(leftoverWords("Budgeten är klar. Nora har budgeten.\nNora: Lena går. Björn såg en björn.") == ["Nora", "Lena"])
    // "Vi" opens a sentence, but a capital in mid-sentence is a name.
    #expect(leftoverWords("Vi ringde. Det var Vi Tran.") == ["Vi", "Tran"])
}

@Test func leftoversOpenASentenceAtABulletAHeadingOrAQuote() {
    let summary = "- Budgeten är klar.\n**Åtgärder**\n- Person A skickar den till Nora.\n– Hej, sa han. \"Visst\", sa hon.\n- Lena ringer. \"Kaj\" sa ja."
    #expect(leftoverWords(summary, [Person(label: "Person A", forms: ["Alva"])]) == ["Nora", "Budgeten", "Lena", "Kaj"])
}

@Test func leftoversSkipCommonOpenersAndTheWordsTheAppWrites() {
    let openers = "Ja. Nej. Och. Men. Det. Jag. Vi. Hej. Tack. Okej. So. And. The. Yes. OK"
    #expect(leftoverWords("Speaker 1: \(openers)\nPerson A: \(openers)", [Person(label: "Person A", forms: ["Alva"])]) == [])
    #expect(leftoverWords("Recording 2026-11-25 14.30.00\n- Speaker 2 ringer Speaker 1.\nSpeaker 1: hej") == [])
    #expect(leftoverWords("# Möte\n- Speakers: Speaker 1\n## Summary\n\n- Klart.\n\n## Highlights\n\n> hej\n\n## Transcript\n\n**Speaker 1** [00:00:01]\nhej") == ["Möte", "Klart"])
}

@Test func leftoversShowEveryFormInAnyCaseAndThePartsOfAName() {
    let people = [Person(label: "Person A", forms: ["Alva Norrby", "Alva"]), Person(label: "Person B", forms: ["Nora"]),
                  Person(label: "Person C", forms: ["Björn", "Bo"]), Person(label: "Person D", forms: ["Eva von Essen", "Eva"])]
    let text = Anonymizer.apply(people, to: """
    Speaker 1: Nora, nora, NORA, noras och Noras. En björn bo, noran.
    Alva Norrby. Norrby sa norrby, Norrbys och norrbys. alva von essen och essens.
    """)
    #expect(Anonymizer.leftovers(in: text, people: people).map { "\($0.word) \($0.count)" }
            == ["NORA 1", "Norrby 1", "Norrbys 1", "nora 1", "noras 1", "björn 1", "bo 1", "norrby 1", "norrbys 1", "alva 1", "essen 1", "essens 1"])
}

@Test func leftoversShowAFormBeforeItSkipsAnOpenerOrALowercaseWord() {
    let people = [Person(label: "Person A", forms: ["Bo Tack"])]
    #expect(leftoverWords("Tack. Bo vill bo här, tack.", people) == ["Tack", "Bo", "bo", "tack"])
}

@Test func leftoversSkipTheWordsOfALabelOrAKeptName() {
    let people = [Person(label: "Rådgivaren Berg", forms: ["Nora Ek"]), Person(label: "Person B", forms: ["Inger Holm"], included: false),
                  Person(label: "Person C", forms: ["Alva Lind"])]
    #expect(leftoverWords("Berg och Bergs. Holm och Holms, Inger, inger.", people) == [])
    // A name the owner replaces is never hidden by a label or by a name the owner keeps.
    #expect(leftoverWords("Berg och Bergs. Holm och Holms.", people + [Person(label: "Person D", forms: ["Nora Berg"])]) == ["Berg", "Bergs"])
    #expect(leftoverWords("Holm och Holms, Inger.", people + [Person(label: "Person D", forms: ["Alva Holm"])]) == ["Holm", "Holms"])
    let noras = Anonymizer.labeled([Person(forms: ["Nora Ek"], included: false), Person(forms: ["Nora Lind"])], in: "Nora Ek. Nora Lind. Då sa Nora hej.")
    #expect(leftoverWords(Anonymizer.apply(noras, to: "Då sa Nora hej."), noras) == ["Nora"])
    // A label the owner typed with another person's name.
    let eva = [Person(label: "Björns chef", forms: ["Eva"]), Person(label: "Person B", forms: ["Björn"])]
    #expect(leftoverWords(Anonymizer.apply(eva, to: "Då ringde Eva och Björn."), eva) == ["Björns"])
    // The label of a kept name is not in the copy.
    #expect(leftoverWords("Då ringde Kerstin.", [Person(label: "Kerstin", forms: ["Eva"], included: false)]) == ["Kerstin"])
}

@Test func leftoversNeverListAnAutomaticLabel() {
    // Also when a name has its words: "Person" is a surname, "A" an initial. The name alone still shows.
    let people = [Person(label: "Person A", forms: ["Eva Person"]), Person(label: "Person B", forms: ["A"]),
                  Person(label: "Place A", forms: ["Place"], kind: .place)]
    #expect(leftoverWords("Person A: Hej Person B, sa Person A:s chef i Place A.", people) == [])
    #expect(Anonymizer.leftovers(in: "Person A: Ja, Person B. Person ringde, sa person a.", people: people).map { "\($0.word) \($0.count)" }
            == ["Person 1", "person 1", "a 1"])
}

@Test(arguments: [
    // A form that is only the genitive also covers the name ("Noras"), but "Han" is the pronoun, not the base of Hans.
    ("Noras", "Ja, nora.", ["nora"]),
    ("Hans", "Ja, han och hans.", ["hans"]),
    // A letter of a name with initials is a plain word ("i"), a name of only letters is not.
    ("Eva I. Norrby", "Ja, i norrby.", ["norrby"]),
    ("J-P", "Ja, j-p.", ["j", "p"]),
    // Whisper can write a whole name in lowercase.
    ("alva norrby", "Ja, norrby.", ["norrby"]),
    // A file name can number a name.
    ("Nora", "intervju_nora2 och noras2", ["nora2", "noras2"]),
    ("Bo R2", "r2 och r2_3", ["r2"]),
    ("S", "ja 14 och s14", ["s14"]),
    // Letter and mark apart, as some file names are.
    ("Björn", "Ja, bjo\u{308}rn.", ["björn"]),
    ("", "Ja, hej.", []),
])
func leftoversReadAFormAsItIsWritten(form: String, text: String, words: [String]) {
    #expect(leftoverWords(text, [Person(label: "Person A", forms: [form])]) == words)
}

@Test(arguments: [1, 120])
func leftoversReadAnHourInUnder100Milliseconds(turns: Int) {
    let first = ["Alva", "Nora", "Björn", "Åsa", "Kaj", "Lena"], last = ["Norrby", "Öberg", "Lindqvist", "Holm", "Essen"]
    let people = first.flatMap { first in last.map { [first + " " + $0, first, first + " von " + $0] } }
        .enumerated().map { Person(label: Anonymizer.label($0.offset), forms: $0.element) }
    let filler = ["så", "budgeten", "är", "klar", "för", "kvartalet", "och", "marknadsavdelningen", "ska", "skicka", "underlagen", "Fyrbo"]
    let words = (0..<9_000).map { word in
        word % 40 == 7 ? first[word % 6].lowercased() : word % 9 == 0 ? "Klart\(word).": filler[word % filler.count]
    }
    let size = words.count / turns
    let text = (0..<turns).map { "Speaker \($0 % 4 + 1): " + words[$0 * size..<($0 + 1) * size].joined(separator: " ") }.joined(separator: "\n")
    #expect(people.count == 30 && text.utf8.count > 60_000)
    var found: [Leftover] = []
    let time = ContinuousClock().measure { found = Anonymizer.leftovers(in: text, people: people) }
    // 100 ms on a Mac; GitHub's shared runners for public repos take about 130.
    #expect(time < .milliseconds(ProcessInfo.processInfo.environment["CI"] == nil ? 100 : 300))
    #expect(found.first { $0.word == "nora" }?.count == 75 && found.contains { $0.word == "Fyrbo" })
}

private func leftoverWords(_ text: String, _ people: [Person] = []) -> [String] {
    Anonymizer.leftovers(in: text, people: people).map(\.word)
}

/// Check These Words: the owner's list, without the ordinary words.
private func wordsToCheck(_ text: String) -> [String] {
    Anonymizer.wordsToCheck(in: text, people: []).map(\.word)
}

@Test func thePromptListsWhatIsFoundSoFarPerKind() {
    let intro = """
    List every person, company and place mentioned by name in this transcript. Put all forms of one person's name in one list \
    (full name, first name, surname, genitive such as "Peters"), and all forms of one company or place in one list, each form exactly as written in the text. \
    Organizations and authorities count as companies; towns, streets and areas count as places. \
    Do not list roles or the "Speaker 1" labels. Answer with only a JSON object of arrays of arrays of strings, \
    for example {"people": [["Sara Holm", "Sara", "Holm"], ["Peter", "Peters"]], "companies": [["Ekverken", "Ekverkens"]], "places": [["Lund"]]}. \
    Give a kind [] if none is named.
    """
    #expect(Anonymizer.prompt(text: "Kund: Hej Åsa.", known: []) == intro + "\n\nTranscript:\nKund: Hej Åsa.")
    let known = [Person(label: "Person A", forms: ["Sara Holm", "Sara"]), Person(forms: ["Åsa/Bo"]),
                 Person(forms: ["Lund"], included: false, kind: .place), Person(forms: ["Nordpil"], included: false, kind: .company)]
    #expect(Anonymizer.prompt(text: "Kund: Hej.", known: Array(known.prefix(2)))
            == intro + "\n\nPeople found so far, keep their grouping: [[\"Sara Holm\",\"Sara\"],[\"Åsa/Bo\"]]\n\nTranscript:\nKund: Hej.")
    #expect(Anonymizer.prompt(text: "Kund: Hej.", known: known) == intro
            + "\n\nPeople found so far, keep their grouping: [[\"Sara Holm\",\"Sara\"],[\"Åsa/Bo\"]]"
            + "\nCompanies found so far, keep their grouping: [[\"Nordpil\"]]"
            + "\nPlaces found so far, keep their grouping: [[\"Lund\"]]\n\nTranscript:\nKund: Hej.")
}

@Test func companiesAndPlacesAreListedOnAndJoinOnlyTheirOwnKind() {
    let seed = [Person(label: "Person A", forms: ["Alva Lund", "Alva"])]
    var found = Anonymizer.merge(seed, [["Nordpils"], ["Nordpil", "Nordpil AB"]], kind: .company)
    found = Anonymizer.merge(found, [["Lund"], ["Norra Kliniken"], ["Kliniken"]], kind: .place)
    #expect(found == seed + [
        // The model keeps the genitive in a group of its own.
        Person(forms: ["Nordpil", "Nordpil AB"], kind: .company),
        // The surname rule is for people: "Lund" is not Alva, "Kliniken" not the hospital.
        Person(forms: ["Lund"], kind: .place),
        Person(forms: ["Norra Kliniken"], kind: .place),
        Person(forms: ["Kliniken"], kind: .place),
    ])
    // A surname alone does not join a company that has it, and go off with it.
    let company = [Person(forms: ["Lindqvist Bygg"], included: false, kind: .company)]
    #expect(Anonymizer.merge(company, [["Lindqvist"]]) == company + [Person(forms: ["Lindqvist"])])
    // One the owner turned off keeps its forms and stays off.
    var off = found
    off[1].included = false
    #expect(Anonymizer.merge(off, [["Nordpil", "Nordpil Norden"]], kind: .company)[1]
            == Person(forms: ["Nordpil", "Nordpil AB", "Nordpil Norden"], included: false, kind: .company))
    let two = [Person(forms: ["Nordpil"], included: false, kind: .company), Person(forms: ["NP"], included: true, kind: .company)]
    #expect(Anonymizer.merge(two, [["NP", "Nordpil"]], kind: .company) == [Person(forms: ["Nordpil", "NP"], included: true, kind: .company)])
}

@Test func onlyAPersonGetsThePartsOfAName() {
    let people = [Person(forms: ["Norra Kliniken"], included: false, kind: .place), Person(forms: ["Johan Lindqvist"]),
                  Person(forms: ["Lindqvist Bygg"], included: true, kind: .company)]
    let text = "Kliniken ringde. Norra Kliniken. Johan Lindqvist och Lindqvist på Lindqvist Bygg."
    let labeled = Anonymizer.labeled(people, in: text)
    // A company with the surname does not stop it from being Johan's.
    #expect(labeled == [Person(label: "Person A", forms: ["Johan Lindqvist", "Lindqvist"]),
                        Person(label: "Company A", forms: ["Lindqvist Bygg"], kind: .company),
                        Person(label: "Place A", forms: ["Norra Kliniken"], included: false, kind: .place)])
    #expect(Anonymizer.apply(labeled, to: text) == "Kliniken ringde. Norra Kliniken. Person A och Person A på Company A.")
}

@Test func aFormFoundAsAPersonAndACompanyOrPlaceIsThePerson() {
    func labeled(_ people: [Person]) -> [Person] { Anonymizer.labeled(people, in: "Björn Wikander, Wikanders bil, Lund, Nordpil.") }
    let wikander = Person(label: "Person A", forms: ["Björn Wikander", "Wikander"])
    // The genitive too, and a surname the text has alone.
    #expect(labeled([Person(forms: ["Wikanders"], included: false, kind: .company), Person(forms: ["Björn Wikander"])]) == [wikander])
    #expect(labeled([Person(forms: ["Lund"]), Person(forms: ["Lund", "Lunds stad"], included: true, kind: .place)])
            == [Person(label: "Person A", forms: ["Lund"]), Person(label: "Place A", forms: ["Lunds stad"], kind: .place)])
    // Between a company and a place the company wins.
    #expect(labeled([Person(forms: ["Nordpil"], included: false, kind: .place), Person(forms: ["Nordpil"], included: false, kind: .company)])
            == [Person(label: "Company A", forms: ["Nordpil"], included: false, kind: .company)])
    // Not when that would turn off what the owner turned on.
    let kept = [Person(label: "Person A", forms: ["Nordpil"], included: false), Person(label: "Company A", forms: ["Nordpil"], kind: .company)]
    #expect(labeled(kept) == kept)
}

@Test func eachKindHasItsOwnLabelsAndOrder() {
    let people = [Person(forms: ["Lund"], kind: .place), Person(forms: ["Bo"]), Person(forms: ["Nordpil"], kind: .company),
                  Person(label: "Company B", forms: ["Fyrbo"], kind: .company), Person(forms: ["Malmö"], kind: .place),
                  Person(forms: ["Ica"], kind: .company), Person(forms: ["Ann"]), Person(forms: ["Oslo"], kind: .place)]
    #expect(Anonymizer.labeled(people, in: "Lund Nordpil Malmö Ann Bo Ica Fyrbo.").map(\.label)
            == ["Person A", "Person B", "Company A", "Company C", "Company B", "Place A", "Place B", "Place C"])
    let many = (1...28).map { Person(forms: ["N\($0)"], included: false, kind: .company) }
    let labels = Anonymizer.labeled(many, in: (1...28).map { "N\($0)" }.joined(separator: " ")).map(\.label)
    #expect(labels[25] == "Company Z" && labels[26] == "Company AA")
}

@Test func leftoversShowACompanyOrPlaceThatStays() {
    let people = [Person(label: "Person A", forms: ["Sara"]), Person(label: "Vintergården", forms: ["Vintergården"], included: false, kind: .company),
                  Person(label: "Company B", forms: ["Nordpil"], included: false, kind: .company),
                  Person(label: "Place A", forms: ["Södertälje"], included: false, kind: .place),
                  Person(label: "Person B", forms: ["Inger Holm"], included: false)]
    // Also in lowercase and opening a sentence, where a plain word would not show. A kept person's words do not.
    let text = Anonymizer.apply(people, to: "Södertälje är södertälje. Vintergården ringde Nordpils Sara och Inger, sa vintergården.")
    #expect(leftoverWords(text, people) == ["Södertälje", "södertälje", "Vintergården", "Nordpils", "vintergården"])
}

@Test func leftoversShowAnIncludedCompanyInAnotherCase() {
    let people = [Person(label: "Company A", forms: ["Nordpil"], kind: .company), Person(label: "Place A", forms: ["Lund"], kind: .place)]
    let text = Anonymizer.apply(people, to: "Vi ringde Nordpil, sa han. NORDPIL svarade i lund, nordpils svar.")
    #expect(text.hasPrefix("Vi ringde Company A"))
    #expect(leftoverWords(text, people) == ["NORDPIL", "lund", "nordpils"])
}

@Test func chunksSplitAtLineEndsAndLongLinesAtSpaces() {
    #expect(Anonymizer.chunks("A: ett två\nB: tre\n\nA: fyra fem sex", words: 5) == ["A: ett två\nB: tre", "A: fyra fem sex"])
    #expect(Anonymizer.chunks("A: ett två tre fyra fem\nB: ja", words: 2) == ["A: ett", "två tre", "fyra fem", "B: ja"])
    #expect(Anonymizer.chunks(" \n\n", words: 5) == [])
}

// The shareable file, the way the app writes it: the saved original read back, anonymized, written without the recording.
@Test func theAnonymizedFileHasNoNameFromTheMappingAndNoRecording() {
    let people = [Person(label: "Person A", forms: ["Sara Holm", "Sara", "Holm"]), Person(label: "Kunden", forms: ["Maria"]),
                  Person(label: "Person C", forms: ["Peter"], included: false)]
    let original = Transcript.markdown(
        title: "Möte med Sara Holm", language: "Swedish", recording: "/Users/x/Recordings/Maria 2026-11-07.caf",
        turns: [Turn(speaker: "Sara Holm", start: 0, text: "Hej Maria, ring sara@exempel.se eller 070-123 45 67."),
                Turn(speaker: "Speaker 2", start: 6, text: "Tack Sara. Holms kollega Peter hälsar.")],
        summary: "- Sara hjälper Maria.\n- Marias ärende går till Peter.", people: people)
    let anonymous = Anonymizer.anonymize(Transcript.parse(markdown: original), people: people)
    let md = Transcript.markdown(title: anonymous.title, language: anonymous.language, recording: nil,
                                 turns: anonymous.turns, summary: anonymous.summary)
    for form in people.filter(\.included).flatMap(\.forms) { #expect(!md.contains(form), "\(form) is left") }
    #expect(!md.contains("- Recording:") && !md.contains("Recordings") && !md.contains("## Anonymization"))
    #expect(md.contains("Peter") && md.contains("Kunden:s ärende") && md.contains("[e-post]"))
    let saved = Transcript.parse(markdown: md)
    #expect(saved.title == "Möte med Person A")
    #expect(saved.turns.map(\.speaker) == ["Person A", "Speaker 2"])
    #expect(saved.people.isEmpty)
}

// Task S24-5: what the app writes for a copy, in the library and in the notes folder. A file name gives its title decomposed ("o" and dots).
@Test func theCopyAndItsNoteHaveNoneOfTheNames() {
    let names = ["Björn Wikander", "Björn", "Wikander", "Nora Ekström", "Nora", "Ekström", "Ekverken"]
    let people = [Person(label: "Person A", forms: ["Björn Wikander", "Björn", "Wikander"]), Person(label: "Person B", forms: ["Nora Ekström", "Nora", "Ekström"]),
                  Person(label: "Company A", forms: ["Ekverken"], kind: .company)]
    let original = Transcript.markdown(
        title: "Samtal med Björn Wikander".decomposedStringWithCanonicalMapping, language: "Swedish",
        recording: "/Users/x/Björn Wikander/Nora Ekström.caf", notesCopy: "2026-11-25 Samtal med Björn Wikander.md",
        turns: [Turn(speaker: "Nora Ekström", start: 0, text: "Hej Björn, hur är det på Ekverken?", starred: true),
                Turn(speaker: "Björn", start: 6, text: "Bra. Noras mejl nora.ekstrom@exempel.se kom fram. /Wikander", starred: true),
                Turn(speaker: "Speaker 3", start: 9, text: "Björns och Ekströms möte är klart.")],
        summary: "- Nora ringer Björn Wikander om Ekverkens avtal.\n\n**Wikander**\n- Ekström följer upp.", people: people)
    let copy = Anonymizer.anonymize(Transcript.parse(markdown: original), people: people)
    let fileName = Transcript.noteFileName(date: .now, title: copy.title)
    for text in [Transcript.markdown(copy), Transcript.note(copy, date: .now, duration: 60), fileName] {
        for name in names { #expect(!text.lowercased().contains(name.lowercased()), "\(name) is left in \(text)") }
    }
    #expect(fileName.hasSuffix(" Samtal med Person A.md"))
    #expect(Transcript.markdown(copy).contains("## Highlights") && !Transcript.markdown(copy).contains("- Recording:"))
}

// A file name is decomposed, the model's and the owner's forms are not, or the other way round.
@Test func aNameIsFoundHoweverItsLettersAreStored() {
    let text = "Björn ringer Åsa.", decomposed = text.decomposedStringWithCanonicalMapping
    for form in ["Björn", "Björn".decomposedStringWithCanonicalMapping] {
        for text in [text, decomposed] {
            #expect(Anonymizer.apply([Person(label: "Person A", forms: [form])], to: text) == "Person A ringer Åsa.")
            #expect(Anonymizer.counts([form], in: Anonymizer.text(of: .init(summary: text))) == ["Björn": 1])
        }
    }
    let saved = Transcript.Saved(title: "Samtal", turns: [Turn(speaker: "Nora", start: 0, text: "Hej.")])
    #expect(Anonymizer.text(of: saved, fileName: "Möte") == "Möte\nSamtal\n\nNora: Hej.")
    #expect(Array(Anonymizer.text(of: saved, fileName: "Möte".decomposedStringWithCanonicalMapping).utf16.prefix(4)) == Array("Möte".utf16))
}

// Try Again after a failed search: the model links two the owner had apart, and one has the owner's own label.
@Test func peopleWhoBecomeOneKeepTheOwnersLabelAndEveryForm() {
    let people = [Person(label: "Person A", forms: ["Nora"]), Person(label: "Chefen", forms: ["Ekström"]), Person(label: "Person B", forms: ["Björn"])]
    #expect(Anonymizer.merge(people, [["Nora Ekström", "Nora", "Ekström"]]) == [
        Person(label: "Chefen", forms: ["Nora", "Ekström", "Nora Ekström"]), Person(label: "Person B", forms: ["Björn"])])
    #expect(Anonymizer.merge([people[1], Person(label: "Person A", forms: ["Nora"])], [["Nora Ekström", "Nora"]]) == [
        Person(label: "Chefen", forms: ["Nora", "Nora Ekström", "Ekström"])])
    // Two labels of the same sort: the first, as before.
    #expect(Anonymizer.merge([people[0], people[2]], [["Nora", "Björn"]]).map(\.label) == ["Person A"])
    #expect(Anonymizer.merge([people[1], Person(label: "Kunden", forms: ["Nora"])], [["Nora", "Ekström"]]).map(\.label) == ["Chefen"])
}

@Test func theModelReadsTheTitleSummaryAndTurnsAndKnowsTheNamedSpeakers() {
    let saved = Transcript.parse(markdown: Transcript.markdown(
        title: "Samtal", language: "Swedish",
        turns: [Turn(speaker: "Johan", start: 0, text: "Hej Sara."), Turn(speaker: "Speaker 2", start: 3, text: "Hej."),
                Turn(speaker: "Johan", start: 5, text: "Bra.")],
        summary: "- Johan ringer Sara.", people: [Person(label: "Kunden", forms: ["Sara"])]))
    #expect(Anonymizer.text(of: saved) == "Samtal\n- Johan ringer Sara.\nJohan: Hej Sara.\nSpeaker 2: Hej.\nJohan: Bra.")
    #expect(Anonymizer.known(in: saved) == [Person(label: "Kunden", forms: ["Sara"]), Person(forms: ["Johan"])])
}

@Test func aLabelLosesWhatWouldMakeAHeadingOrATurnHeader() {
    #expect(Anonymizer.clean("  ## [Kunden]* ") == "Kunden")
    #expect(Anonymizer.clean("**").isEmpty)
    #expect(Anonymizer.clean("Kunden\nBo\r\nEk\n") == "Kunden Bo Ek")
}

@Test func anAnonymizedTranscriptKeepsTheStarsAndQuotesTheLabel() {
    let saved = Transcript.Saved(title: "Möte", language: "Swedish",
                                 turns: [Turn(speaker: "Sara", start: 65, text: "Peter ringer.", starred: true), Turn(speaker: "Bo", start: 70, text: "Ja.")])
    let anonymized = Anonymizer.anonymize(saved, people: [Person(label: "Person A", forms: ["Sara"]), Person(label: "Person B", forms: ["Peter"])])
    #expect(anonymized.turns.map(\.starred) == [true, false])
    #expect(Transcript.highlights(anonymized.turns) == "> Person B ringer.\n> — Person A, 1:05")
}

@Test func aSurnameTheOwnerKeepsStaysKeptWhenItsFullNameIsFound() {
    let kept = Person(label: "Person B", forms: ["Holm"], included: false)
    let merged = Anonymizer.merge([kept], [["Sara Holm"]])
    #expect(merged.contains(kept))
    #expect(merged.contains(Person(forms: ["Sara Holm"])))
}

// An English meeting (the sample "Kickoff with Marlowe Bank"): sentence words, the pronoun, weekdays and acronyms are no names.
@Test func leftoversSkipOrdinaryEnglishWordsButKeepTheNames() {
    let text = """
        # Kickoff with Marlowe Bank

        **Action Items**
        - Send the ID by Thursday.

        Currently we have three items. Mostly it is the onboarding. Most of it is done. Could you send the ID by Thursday? \
        Perfect. Sounds good, I will do it. Items for next week: the contract. Priya said the budget is fine, and the CEO agreed. \
        Okay, Jonas will call Hedda on Monday. Grace thinks it works.
        """
    let words = wordsToCheck(text)
    for ordinary in ["Kickoff", "Action", "Items", "ID", "Thursday", "Currently", "Mostly", "Most", "Could", "Perfect", "Sounds", "I",
                     "CEO", "Okay", "Monday"] {
        #expect(!words.contains(ordinary), "\(ordinary) is no name")
    }
    for name in ["Marlowe", "Priya", "Jonas", "Hedda", "Grace"] {
        #expect(words.contains(name), "\(name) is a name")
    }
}

// The second look asks the local model about every word left, ordinary or not: only the owner's list leaves ordinary words out (#190).
@Test func theSecondLookAsksAboutANameThatOnlyOpensSentences() {
    let text = "Summer opened the call. Currently the budget is fine. Summer will send it on Thursday."
    let prompt = Anonymizer.checkPrompt(in: text, people: []) ?? ""
    #expect(prompt.contains("\nSummer: "))
    #expect(leftoverWords(text).contains("Summer"))
    #expect(!wordsToCheck(text).contains("Currently"))
}

// Names that are also English words, and company acronyms, stay when the text writes them as names.
@Test func leftoversKeepNamesThatAreAlsoWords() {
    let text = """
        Summer opened the call. Mark said the plan works, and we asked Summer about the budget. Rose will send it. \
        SEB and IKEA joined. Hope agreed with Bill. Thanks, see you on Thursday.
        """
    let words = wordsToCheck(text)
    for name in ["Summer", "Mark", "Rose", "SEB", "IKEA", "Hope", "Bill"] {
        #expect(words.contains(name), "\(name) is a name")
    }
    #expect(!words.contains("Thursday"))
}

// The tagger looks only at the guesses: an English hour stays fast.
@Test func leftoversReadAnEnglishHourInUnder100Milliseconds() {
    let openers = ["Currently", "Mostly", "Could", "Perfect", "Sounds", "Items", "Kickoff", "Okay", "Thanks", "Maybe"]
    let names = ["Priya", "Jonas", "Hedda", "Grace", "Marlowe"]
    let text = (0..<900).map { n in
        "Speaker \(n % 4 + 1): \(openers[n % openers.count]) we send the contract to \(names[n % names.count]) by Thursday, I think."
    }.joined(separator: "\n")
    #expect(text.utf8.count > 60_000)
    // The tagger loads its English model on first use, once per run of the app: that load is not what this measures (#190's CI run).
    _ = Anonymizer.wordsToCheck(in: "Currently Priya will send it. Could Jonas call?", people: [])
    var found: [Leftover] = []
    let time = ContinuousClock().measure { found = Anonymizer.wordsToCheck(in: text, people: []) }
    #expect(time < .milliseconds(ProcessInfo.processInfo.environment["CI"] == nil ? 100 : 300))
    #expect(Set(found.map(\.word)) == Set(names))
}
