import Foundation
import Testing
@testable import TranscribeKit

// S55: one test per leak pattern S54 found in real transcripts. Every name here is invented.

@Test func aNewCompanyOrPlaceIsReplacedByDefault() {  // #150
    var found = Anonymizer.merge([], [["Ekverken", "Ekverkens"]], kind: .company)
    found = Anonymizer.merge(found, [["Västerås"]], kind: .place)
    #expect(found.allSatisfy { $0.included })
    let people = Anonymizer.labeled(found, in: "Ekverken i Västerås.")
    #expect(Anonymizer.apply(people, to: "Ekverkens kontor i Västerås.") == "Company A:s kontor i Place A.")
}

@Test func aLowercaseFormAlsoReplacesTheCapitalizedName() {  // #151
    let people = [Person(label: "Person A", forms: ["karin"]), Person(label: "Person B", forms: ["elof berg"]),
                  Person(label: "Person C", forms: ["Björn"])]
    #expect(Anonymizer.apply(people, to: "karin: Tack, Karin. Karins och Elof Bergs svar.") == "Person A: Tack, Person A. Person A:s och Person B:s svar.")
    // Not case-blind: a first name that is a common word stays in lowercase.
    #expect(Anonymizer.apply(people, to: "Björn såg en björn.") == "Person C såg en björn.")
    #expect(Anonymizer.counts(["karin"], in: "karin. Tack, Karin.") == ["karin": 2])
}

@Test func checkTheseWordsListsLikelyNamesFirst() {  // #154
    let text = "Budget: vi ses hos Hultgren på tisdag. Projektet går bra, sa Ojala. Mötet med Mattsson blev kort."
    #expect(Anonymizer.leftovers(in: text, people: []).prefix(3).map(\.word) == ["Hultgren", "Ojala", "Mattsson"])
}

@Test func theSecondPassAsksAboutEachLeftoverWordWithItsLine() {  // #154
    let text = "Kund: Jag möter Hultgren på tisdag.\nRådgivare: Bra. Sara ringer Ojala sen."
    let people = [Person(label: "Person A", forms: ["Sara"])]
    let prompt = Anonymizer.checkPrompt(in: text, people: people)
    #expect(prompt?.contains("Hultgren: Kund: Jag möter Hultgren på tisdag.") == true)
    #expect(prompt?.contains("Ojala: Rådgivare: Bra. Person A ringer Ojala sen.") == true)
    // Known names are not asked about, and not sent.
    #expect(prompt?.contains("Sara") == false)
    #expect(Anonymizer.checkPrompt(in: "Hej Sara.", people: people) == nil)
    // The answer has the detection's shape and merges the same way.
    let groups = Anonymizer.groups(answer: #"{"people": [["Hultgren"], ["Ojala"]], "companies": [], "places": []}"#)!
    let all = Anonymizer.labeled(Anonymizer.merge(people, groups[.person]!), in: text)
    #expect(Anonymizer.apply(all, to: text) == "Kund: Jag möter Person B på tisdag.\nRådgivare: Bra. Person A ringer Person C sen.")
}

@Test func detectionIsTheSameEveryRun() {  // #154
    #expect(Anonymizer.modelOptions["temperature"] == 0)
    #expect(Anonymizer.modelOptions["seed"] != nil)
}

@Test func anotherSpellingOfAFoundNameJoinsIt() {  // #152
    let people = [Person(label: "Person A", forms: ["Elof"]), Person(label: "Company A", forms: ["Ekverken"], kind: .company)]
    let text = "Elof ringde. Sen sa Eloff att Ekvärken och Ekverk har avtal. Elsa kom."
    let found = Anonymizer.withLookalikes(people, in: text)
    #expect(found[0].forms == ["Elof", "Eloff"])
    #expect(found[1].forms == ["Ekverken", "Ekvärken", "Ekverk"])
    // Close to two names: nobody can tell whose it is.
    let two = [Person(label: "Person A", forms: ["Karin"]), Person(label: "Person B", forms: ["Karen"])]
    #expect(Anonymizer.withLookalikes(two, in: "Karin och Karen. Sen kom Karan.") == two)
}

@Test func aCompanyInsideACompoundWordIsReplaced() {  // #153
    let on = [Person(label: "Company A", forms: ["Ekverken"], kind: .company), Person(label: "Place A", forms: ["Lund"], kind: .place),
              Person(label: "Person A", forms: ["Sara"])]
    #expect(Anonymizer.apply(on, to: "Ekverkenkunder på Lundkontoret, Ekverkens data. Sarasvati och Sara.")
            == "Company A-kunder på Place A-kontoret, Company A:s data. Sarasvati och Person A.")
    var off = on
    off[0].included = false
    #expect(Anonymizer.apply(off, to: "Ekverkenkunder.") == "Ekverkenkunder.")
}
