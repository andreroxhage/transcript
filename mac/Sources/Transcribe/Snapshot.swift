import AppKit
import AVFoundation
import IOKit.pwr_mgt
import SwiftUI
import TranscribeKit

/// Screenshot mode for agents.
///   APP_SNAPSHOT=/tmp/shots ~/Applications/Transcript.app/Contents/MacOS/Transcript
/// writes <state>-light.png and <state>-dark.png for the start page and a sample
/// transcript, and settings-<tab>-light.png and -dark.png, then quits.
/// Each PNG gets a <state>-<mode>-layout.json with the grid probes (tools/check-layout.swift). tokens.json: tools/tokens.py.
/// The "paper" state is the design system's parts gallery (PaperGallery, below); "states" shows every kind of control
/// in every state (StatesGallery).
/// APP_SNAPSHOT_PAGES=S-1-start,S-4-transcript limits the states. Add "settings" to include Settings.
/// APP_SNAPSHOT_SIZE=900x600 sets the window's content size (default 1280x760) and names the shots <state>-900x600-<mode>.png.
/// "foundation", "kinds", "menus", "layers", "proof" and "drawings" are sheets in a window of their own, behind the desktop and as large as their board.
/// APP_SNAPSHOT_AT=35 draws every move 35 ms in (`\.frozenAt`) and names the shots <state>-35ms-<mode>.png.
/// APP_SNAPSHOT_STEP=<a tool.sh step> is what moves then on "foundation" and "kinds" (Boards.swift).
/// APP_SNAPSHOT_WALK=1 puts a sheet in an ordinary window and leaves it open, for tools/walk.swift.
/// The library is Microphone.snapshotLibrary, emptied for each state, never the owner's.
/// The vocabulary and notes folder are samples passed with -vocabulary and -notesFolder (tools/snap.sh does), never the owner's.
enum Snapshot {
    static let states = ["find-in-transcript", "find-no-results", "find-long-meeting", "learn-from-edits", "suggested-fixes", "suggested-fixes-finding", "suggested-fixes-empty", "suggested-fixes-skipped", "anonymize", "anonymize-finding", "anonymize-check", "anonymize-error", "anonymize-saved", "anonymized", "library", "library-search", "paper", "states", "foundation", "kinds", "menus", "layers", "proof", "drawings"] + boardLibraries.keys.sorted() + settingsBoards.keys.sorted()
        + OnboardingWindow.snapshotStates
    /// The Settings boards (`S-9-*`) and their tab. `settings-call-audio-off`: General with call audio off, for its warning.
    /// `settings-ai-conflict`: the Connect App sheet with another tool's server named transcript in Grok Build's settings.
    /// `settings-vocabulary-projects`: Vocabulary with several projects, for its project key.
    static let settingsBoards: [String: SettingsTab] = [
        "S-9-settings-general": .general, "S-9-settings-vocabulary": .vocabulary, "settings-call-audio-off": .general,
        "settings-vocabulary-projects": .vocabulary,
        "S-12-settings-projects": .projects, "S-12-settings-projects-one": .projects, "S-12-folder-change": .projects,
        "S-13-settings-ai": .ai, "S-13-settings-ai-connected": .ai, "S-13-settings-ai-no-apps": .ai, "S-13-settings-ai-connect-app": .ai,
        "settings-ai-conflict": .ai,
    ]

    /// The boards' made-up projects (`S-12-*`); every other state has the one a new user has. Paths in this Mac's home, shown with "~".
    static func showProjects(_ state: String, in model: AppModel) {
        let home = NSHomeDirectory()
        let mine = Project(name: Projects.defaultName, folder: home + "/Library/Application Support/Transcript/Recordings",
                           notes: .init(enabled: true, folder: home + "/Meetings"))
        // `S-13-settings-ai*`: one project for each choice of what agents read.
        let ai = state.hasPrefix("S-13-settings-ai")
        let nordlykt = Project(name: "Nordlykt", folder: home + "/Projekt/Nordlykt/Inspelningar",
                               notes: .init(enabled: true, folder: home + "/Projekt/Nordlykt", anonymizedOnly: true),
                               agents: .init(enabled: ai, anonymizedOnly: true))
        let study = Project(name: "Interview study", folder: home + "/Projekt/Intervjustudie", agents: .init(enabled: ai, anonymizedOnly: false))
        let ekverken = Project(name: "Ekverken", folder: "/Volumes/Projekt SSD/Ekverken")
        let list: [Project] = switch state {
        case "S-12-settings-projects", "S-12-folder-change", "settings-vocabulary-projects": [nordlykt, study, ekverken, mine]
        case _ where state.hasPrefix("S-13-settings-ai"): [nordlykt, study, ekverken, mine]
        case "S-12-folder-missing": [ekverken, nordlykt, mine]
        case _ where state.hasPrefix("S-12-") && state != "S-12-settings-projects-one": [nordlykt, study, mine]
        default: [mine]
        }
        var made = Projects(list[0])
        for project in list.dropFirst() { _ = try? made.add(name: project.name, folder: project.folder, notes: project.notes) }
        for project in list.dropFirst() {
            if let id = made.list.first(where: { $0.name == project.name })?.id { made.setReach(id, to: project.agents.reach) }
        }
        // snap.sh's sample terms (or the state's own) are the current made-up project's: never the owner's list.
        made.setVocabulary(made.currentID, to: ProjectStore.arguedVocabulary)
        ProjectStore.shared.show(made, gone: Set(made.list.filter { $0.name == "Ekverken" }.map(\.id)))
        let current = ProjectStore.shared.current
        model.folderChange = state == "S-12-folder-change"
            ? FolderChange(project: current.id, folder: URL(filePath: home + "/Projekt/Nordlykt 2027"), count: 12, from: current.folder, inSettings: true)
            : nil
        dragging = state == "S-12-drag-to-project" ? model.library.first : nil
        model.draggingRow = dragging
        dropTarget = state == "S-12-drag-to-project" ? made.list.first { $0.name == "Interview study" }?.id : nil
        movingAt = state == "S-12-move-to-project" ? CGPoint(x: 300, y: 332) : nil
        showLinks(state)
    }
    /// `*-connected` and `*-connect-app`: both Claude clients and Grok Build connected; `*-no-apps`: no AI app on this Mac, the sheet
    /// open; else none connected. Never the owner's configs.
    static func showLinks(_ state: String) {
        let connected = state.hasSuffix("-connected") || state.hasSuffix("-connect-app"), none = state.hasSuffix("-no-apps")
        ClaudeLinks.shared.show(connected: connected, claudeFound: !none)
        let conflict = state == "settings-ai-conflict"
        ConnectApps.shared.show(connected: connected, none: none, conflict: conflict, open: state == "S-13-settings-ai-connect-app" || none || conflict)
    }
    /// The boards' made-up library (`S-7-*`), instead of the folder's: its groups, how far each item got, and rows drawn in the state
    /// the pointer, the keyboard or a window in the background would give them.
    struct Library {
        enum Look { case hover, chosen, keyboard, menuOpen, background, rename }
        var groups: [LibraryGroups.Group<LibraryItem>] = []
        var stages: [String: LibraryStage] = [:]
        var looks: [String: Look] = [:]
        /// Scrolled to its end, as `S-7-long-library-the-end`.
        var atEnd = false
        /// Searched for, the field focused (`S-7-search`).
        var query: String?
        /// The row menu of the `.menuOpen` row open, its corner at this place in the window, this line lit (`S-7-row-menu`).
        var menuAt: CGPoint?
        var menuLit: Int?
        /// In the model's library, not in the sidebar: the board's open transcript.
        var unlisted: [LibraryItem] = []

        /// A row on 2026-11-26 (`ago` days before), at `time`, `length` seconds long.
        mutating func add(_ group: String, _ title: String, ago: Int = 0, _ time: String, _ length: TimeInterval?, _ stage: LibraryStage, _ look: Look? = nil,
                          said: String = "") {
            // Its own id on each board, so no row stands in for another board's between two snapshots.
            let id = "\(title) \(UUID().uuidString)", clock = time.split(separator: ":").compactMap { Int($0) }
            let date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 26 - ago, hour: clock[0], minute: clock[1]))!
            var item = LibraryItem(id: id, date: date, title: title, summarized: stage == .summarized)
            item.duration = length
            item.spoken = said
            item.spokenFolded = LibrarySearch.folded(said)
            item.searchText = item.spokenFolded
            if groups.last?.title == group { groups[groups.count - 1].items.append(item) } else { groups.append(.init(title: group, byDay: true, items: [item])) }
            stages[id] = stage
            looks[id] = look
        }

        init() {}

        /// Rows of `yyyy-MM-dd HH:mm <length>s|m <S|T|R> <title>` (Summarized, Transcribed, Recorded), grouped as the app groups them.
        init(rows: String, chosen: Int? = nil, atEnd: Bool = false) {
            var items: [LibraryItem] = []
            for (index, line) in rows.split(separator: "\n").enumerated() {
                let parts = line.split(separator: " ", maxSplits: 4).map(String.init)
                let date = Snapshot.rowDate.date(from: parts[0] + " " + parts[1])!
                let id = "\(parts[4]) \(UUID().uuidString)", stage: LibraryStage = ["S": .summarized, "T": .transcribed][parts[3]] ?? .recorded
                var item = LibraryItem(id: id, date: date, title: parts[4], summarized: stage == .summarized)
                item.duration = Double(parts[2].dropLast())! * (parts[2].hasSuffix("m") ? 60 : 1)
                items.append(item)
                stages[id] = stage
                if index == chosen { looks[id] = .chosen }
            }
            groups = LibraryGroups.group(items, date: \.date, now: Snapshot.boardDay, calendar: .current)
            self.atEnd = atEnd
        }
    }
    private static let rowDate = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm"
        return format
    }()
    /// The day the boards were drawn on, their "Today".
    static let boardDay = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 10, minute: 30))!
    /// `S-4-long-meeting-summary`'s summary (`tool.sh source S-4-long-meeting markup`).
    static let longSummary = """
        **Beslut**
        - Kvittot byggs först. Utkasten kommer i en andra omgång, sökningen till våren.
        - Knappen Pausa byter namn till Spara utkast redan i dag.
        - Tre mejl blir ett.
        - Lanseringen börjar i en region. Resten följer två veckor senare.

        **Att göra**
        - Kim byter knappens text i dag.
        - Alva frågar kundtjänst om mejltexten i morgon.
        - Noor ordnar två personer som använder skärmläsare.
        - Speaker 3 räknar på lagringen när kollegan är tillbaka den sjunde.

        **Öppna frågor**
        - Vilken region är först, om den minsta har för få användare?
        - Hur mycket ska samtalen minska för att vi ska gå vidare?
        """
    /// `S-4-long-meeting`'s made-up hour (`TURNS` in `tool.sh source S-4-long-meeting logic`): speaker, start, words.
    static let longMeeting = """
    0 0 Välkomna allihop. Vi har en timme och fyra punkter, så jag håller i klockan.
    3 9 Ska vi börja med intervjuerna? Allt annat hänger på dem.
    0 16 Ja, Noor tar dem först.
    2 30 Okej, då går vi vidare.
    4 54 Ja, precis.
    3 61 Jag är inte säker på att det räcker.
    2 99 Vi tittade på det förra veckan.
    3 103 Jag skriver upp det.
    1 110 Det låter rimligt.
    2 126 Ja, precis.
    0 130 Ja, precis.
    1 154 Jag är inte säker på att det räcker.
    3 158 Jag skriver upp det.
    2 174 Kan du säga mer om det?
    3 192 Alla ärenden ska få ett kvitto. Det är målet för hela våren.
    0 212 Okej, då går vi vidare.
    2 223 Det beror på vilken grupp vi menar.
    1 261 Vi tittade på det förra veckan.
    0 265 Jag skriver upp det.
    1 272 Ja, precis.
    0 310 Jag är inte säker på att det räcker.
    3 380 Kan du säga mer om det?
    4 450 Vi tittade på det förra veckan.
    0 461 Jag är inte säker på att det räcker.
    4 531 Vi tittade på det förra veckan.
    0 555 Jag skriver upp det.
    4 566 Vi tittade på det förra veckan.
    0 577 Vi tittade på det förra veckan.
    1 588 Ja, precis.
    0 592 Ja, precis.
    1 662 Det beror på vilken grupp vi menar.
    0 686 Okej, då går vi vidare.
    4 736 Vi har inte råd med två system samtidigt, så det gamla stängs i mars.
    4 756 Jag skriver upp det.
    2 767 Ja, precis.
    3 771 Det beror på vilken grupp vi menar.
    4 809 Vi tittade på det förra veckan.
    3 879 Det låter rimligt.
    1 903 Vi tittade på det förra veckan.
    0 973 Okej, då går vi vidare.
    1 984 Okej, då går vi vidare.
    3 988 Kan du säga mer om det?
    1 1026 Vi tittade på det förra veckan.
    4 1042 Jag är inte säker på att det räcker.
    1 1058 Jag skriver upp det.
    0 1062 Kan du säga mer om det?
    1 1066 Det beror på vilken grupp vi menar.
    3 1104 Det låter rimligt.
    1 1120 Det beror på vilken grupp vi menar.
    2 1158 Ja, precis.
    3 1182 Det låter rimligt.
    2 1186 Det låter rimligt.
    1 1202 Okej, då går vi vidare.
    2 1209 Vi tittade på det förra veckan.
    1 1279 Det låter rimligt.
    3 1286 Det beror på vilken grupp vi menar.
    4 1293 Okej, då går vi vidare.
    3 1297 Okej, då går vi vidare.
    4 1304 Kan du säga mer om det?
    1 1315 Vi tittade på det förra veckan.
    0 1331 Det beror på vilken grupp vi menar.
    4 1355 Okej, då går vi vidare.
    1 1393 Jag skriver upp det.
    0 1450 Noor, kan du ta hela bakgrunden? Jag tror inte alla har sett underlaget.
    1 1458 Ja. Jag tar det från början, så blir det lite långt. Vi började i augusti med åtta intervjuer, och alla åtta använde verktyget minst en gång i veckan. Det vi ville veta var varför så många ändå går tillbaka till mejlen när det blir bråttom.
    1 1512 Det första vi såg var att ingen litar på att ett ärende har kommit fram. De skickar in det, och sedan ringer de för att kolla. Sex av åtta gjorde så. En av dem har till och med en egen lista på papper, bara för att hålla reda på vad som är skickat.
    1 1576 Det andra är sökningen. Den hittar rätt, men den visar för mycket. Man får fyrtio träffar och de tre första ser likadana ut. Då öppnar man alla tre, och då har det gått två minuter.
    1 1625 Det tredje är det jag själv blev mest förvånad över. Nästan ingen visste att man kan spara ett utkast. Knappen finns, men den heter Pausa, och det tolkar de som att ärendet stoppas hos oss. Så de skriver färdigt allt på en gång, eller i ett annat program.
    1 1688 Sedan gjorde vi en enkel skiss där kvittot syns direkt efter att man har skickat. Vi visade den för fyra av de åtta. Tre slutade prata om att ringa.
    1 1731 Så mitt förslag är att vi börjar med kvittot. Det är minst arbete och det tar bort flest samtal.
    3 1752 Hur många samtal är det i dag?
    1 1757 Ungefär trettio om dagen.
    4 1766 Det är mer än jag trodde. Vad kostar ett samtal?
    1 1774 Tolv minuter i snitt, med allt runt omkring.
    4 1783 Då betalar det sig på en månad.
    3 1797 Vi tittade på det förra veckan.
    1 1804 Det beror på vilken grupp vi menar.
    4 1815 Vi tittade på det förra veckan.
    0 1831 Vi tittade på det förra veckan.
    3 1858 Då är det alltså kvittot först, sedan utkasten. Sökningen får vänta till våren.
    0 1868 Ja. Har vi folk till det?
    2 1873 Kvittot klarar vi i teamet. Utkasten behöver någon som kan lagringen, och den personen är borta till den sjunde.
    1 1886 Utkasten kan komma i en andra omgång. Det viktiga är att knappen byter namn redan nu, för det kostar ingenting.
    4 1899 Jag kan byta texten i dag. Vad ska det stå?
    1 1904 Spara utkast.
    0 1907 Bra. Då skriver vi in det som ett beslut.
    3 1913 En sak till om kvittot. Det måste gå att hitta igen, annars ringer de ändå nästa dag.
    2 1924 Det hamnar under Mina ärenden, med datum.
    4 1930 Ska det gå ut ett mejl också?
    1 1934 Ja, men bara ett. I dag får de tre.
    0 1941 Vem äger mejlen?
    2 1944 Det gör vi, men texten kommer från kundtjänst.
    0 1951 Då frågar jag dem i morgon.
    3 1962 Säg att vi vill ha texten före den tolfte.
    0 1970 Det gör jag.
    1 1974 En fråga om kvittot. Ska det gå att skriva ut?
    2 1983 Ja, det finns redan på den gamla sidan.
    0 1997 Det beror på vilken grupp vi menar.
    2 2035 Jag är inte säker på att det räcker.
    4 2073 Kan du säga mer om det?
    3 2097 Kan du säga mer om det?
    4 2108 Okej, då går vi vidare.
    2 2119 Det beror på vilken grupp vi menar.
    3 2123 Det beror på vilken grupp vi menar.
    0 2139 Ja, precis.
    1 2177 Jag skriver upp det.
    2 2181 Ja, precis.
    1 2205 Vi tittade på det förra veckan.
    2 2221 Jag skriver upp det.
    0 2237 Okej, då går vi vidare.
    2 2275 Ja, precis.
    0 2282 Jag är inte säker på att det räcker.
    1 2298 Okej, då går vi vidare.
    0 2322 Jag skriver upp det.
    3 2326 Det beror på vilken grupp vi menar.
    2 2350 Jag är inte säker på att det räcker.
    1 2366 Jag är inte säker på att det räcker.
    2 2404 Vi tittade på det förra veckan.
    4 2420 Kan du säga mer om det?
    2 2424 Okej, då går vi vidare.
    1 2440 Vi tittade på det förra veckan.
    2 2456 Det beror på vilken grupp vi menar.
    0 2472 Det beror på vilken grupp vi menar.
    2 2542 Jag skriver upp det.
    4 2566 Vi tittade på det förra veckan.
    2 2577 Kan du säga mer om det?
    3 2581 Ja, precis.
    0 2585 Jag skriver upp det.
    2 2609 Ja, precis.
    0 2647 Det beror på vilken grupp vi menar.
    3 2717 Vi tittade på det förra veckan.
    0 2755 Vi tittade på det förra veckan.
    1 2793 Jag är inte säker på att det räcker.
    3 2809 Jag är inte säker på att det räcker.
    4 2813 Jag skriver upp det.
    4 2830 Vi har fyrtio timmar kvar i budgeten till årsskiftet. Räcker det till både kvittot och mejlen?
    2 2841 Kvittot är ungefär femton timmar. Mejlen beror på hur många mallar vi slår ihop.
    0 2853 Säg tre till en.
    2 2856 Då är det tio till. Men jag vill ha en dag för test med skärmläsare, den glömmer vi alltid.
    1 2869 Jag kan ordna två personer som använder skärmläsare varje dag. De var med i våras också.
    3 2881 Perfekt. Då landar vi på drygt trettio, och det finns lite luft.
    4 2890 Jag lägger in det så. Vi ser hur det går efter två veckor.
    0 2899 Nästa punkt är lanseringen. Sam, hur ligger vi till?
    3 2907 Datumet håller. Det enda som är öppet är om vi ska börja med en region eller med alla på en gång.
    1 2921 En region. Då hinner vi se om samtalen minskar.
    0 2929 Jag håller med.
    3 2932 Då tar vi den minsta först.
    4 2940 Den minsta har bara tolv användare.
    3 2946 Då tar vi den näst minsta.
    0 2953 Bra, då är det bestämt.
    1 2967 Jag är inte säker på att det räcker.
    4 3005 Okej, då går vi vidare.
    0 3029 Det låter rimligt.
    4 3099 Jag skriver upp det.
    0 3103 Okej, då går vi vidare.
    3 3107 Det beror på vilken grupp vi menar.
    1 3114 Jag skriver upp det.
    1 3121 Om samtalen inte minskar med en tredjedel har vi gissat fel, och då backar vi.
    2 3130 Vi tittade på det förra veckan.
    3 3134 Jag är inte säker på att det räcker.
    2 3150 Ja, precis.
    1 3220 Vi tittade på det förra veckan.
    0 3227 Jag skriver upp det.
    3 3234 Ja, precis.
    0 3272 Jag är inte säker på att det räcker.
    3 3283 Det låter rimligt.
    2 3294 Okej, då går vi vidare.
    1 3364 Jag skriver upp det.
    3 3371 Kan du säga mer om det?
    0 3375 Vi tittade på det förra veckan.
    1 3391 Kan du säga mer om det?
    3 3398 Okej, då går vi vidare.
    1 3409 Okej, då går vi vidare.
    2 3420 Vi tittade på det förra veckan.
    4 3431 Det beror på vilken grupp vi menar.
    3 3435 Det beror på vilken grupp vi menar.
    0 3439 Ja, precis.
    3 3477 Jag är inte säker på att det räcker.
    1 3481 Vi tittade på det förra veckan.
    0 3498 Beslut: en region först, och sedan resten två veckor senare.
    3 3551 Jag skriver upp det.
    2 3567 Det beror på vilken grupp vi menar.
    1 3591 Vi tittade på det förra veckan.
    2 3602 Okej, då går vi vidare.
    1 3618 Det låter rimligt.
    3 3634 Det låter rimligt.
    2 3641 Jag är inte säker på att det räcker.
    4 3657 Jag skriver upp det.
    0 3727 Ja, precis.
    3 3797 Det låter rimligt.
    """
    /// `S-7-long-library`'s rows (`tool.sh source S-7-long-library markup`).
    static let longLibrary = """
    2026-11-26 10:12 44s S Veckomöte
    2026-11-26 09:15 12m R Recording at 09:15
    2026-11-25 14:02 31m T Lansering, avstämning
    2026-11-25 10:30 52m S Intervju 3
    2026-11-23 15:00 48m S Budget 2027
    2026-11-23 10:00 41m S Veckomöte
    2026-11-23 08:30 52m T Retrospektiv
    2026-11-20 12:00 18m S Veckomöte
    2026-11-18 12:00 31m S Intervju 7
    2026-11-16 12:00 44m T Offertgenomgång
    2026-11-14 12:00 57m S Avstämning med ekonomi
    2026-11-12 12:00 30m R Projektstart
    2026-11-10 12:00 43m S Kundintervju
    2026-11-08 12:00 56m S Lansering
    2026-10-28 12:00 25m S Kundintervju
    2026-10-26 12:00 38m T Lansering
    2026-10-24 12:00 51m S Intervju 6
    2026-10-22 12:00 24m R Budget 2027
    2026-10-20 12:00 37m S Styrgrupp
    2026-10-18 12:00 50m S Planering Q4
    2026-10-16 12:00 23m T Retrospektiv
    2026-10-14 12:00 36m S Veckomöte
    2026-10-12 12:00 49m R Intervju 7
    2026-10-10 12:00 22m S Offertgenomgång
    2026-10-08 12:00 35m S Avstämning med ekonomi
    2026-10-06 12:00 48m T Projektstart
    2026-09-28 12:00 32m T Planering Q4
    2026-09-26 12:00 45m S Retrospektiv
    2026-09-24 12:00 18m R Veckomöte
    2026-09-22 12:00 31m S Intervju 7
    2026-09-20 12:00 44m S Offertgenomgång
    2026-09-18 12:00 57m T Avstämning med ekonomi
    2026-09-16 12:00 30m S Projektstart
    2026-09-14 12:00 43m R Kundintervju
    2026-09-12 12:00 56m S Lansering
    2026-09-10 12:00 29m S Intervju 6
    2026-09-08 12:00 42m T Budget 2027
    2026-09-06 12:00 55m S Styrgrupp
    2026-06-28 12:00 39m S Avstämning med ekonomi
    2026-06-26 12:00 52m R Projektstart
    2026-06-24 12:00 25m S Kundintervju
    2026-06-22 12:00 38m S Lansering
    2026-06-20 12:00 51m T Intervju 6
    2026-06-18 12:00 24m S Budget 2027
    2026-06-16 12:00 37m R Styrgrupp
    2026-06-14 12:00 50m S Planering Q4
    2026-06-12 12:00 23m S Retrospektiv
    2026-06-10 12:00 36m T Veckomöte
    2025-12-28 12:00 46m R Budget 2027
    2025-12-26 12:00 19m S Styrgrupp
    2025-12-24 12:00 32m S Planering Q4
    2025-12-22 12:00 45m T Retrospektiv
    2025-12-20 12:00 18m S Veckomöte
    2025-12-18 12:00 31m R Intervju 7
    2025-12-16 12:00 44m S Offertgenomgång
    2025-12-14 12:00 57m S Avstämning med ekonomi
    2025-12-12 12:00 30m T Projektstart
    2025-11-28 12:00 20m S Lansering
    2025-11-26 12:00 33m T Intervju 6
    2025-11-24 12:00 46m S Budget 2027
    2025-11-22 12:00 19m R Styrgrupp
    2025-11-20 12:00 32m S Planering Q4
    2025-11-18 12:00 45m S Retrospektiv
    2025-11-16 12:00 18m T Veckomöte
    2025-11-14 12:00 31m S Intervju 7
    2025-11-12 12:00 44m R Offertgenomgång
    2025-11-10 12:00 57m S Avstämning med ekonomi
    2025-11-08 12:00 30m S Projektstart
    """
    /// A thousand made-up rows, one every 9 hours back from the board's day, to scroll (`APP_SNAPSHOT_SCROLL`).
    static let thousandRows = (0..<1000).map { index in
        let date = boardDay.addingTimeInterval(-Double(index) * 9 * 3600)
        let line = longLibrary.split(separator: "\n")[index % 68].split(separator: " ", maxSplits: 2)[2]
        return rowDate.string(from: date) + " " + line
    }.joined(separator: "\n")
    static var library: Library?
    /// A board of the open transcript: `S-4-*`, the summary's `S-5-*`, and the reading boards of the other window sizes.
    static func reads(_ state: String) -> Bool { state.hasPrefix("S-4-") || ["S-10-small-transcript", "S-10-large-transcript", "S-10-small-speakers", "S-10-small-long-meeting",
                                                                                     "S-10-large-long-meeting", "S-5-no-summary",
                                                                                     "S-5-summarizing", "S-5-summary-failed", "summary-no-ollama", "summary-no-model", "summary-ollama-stopped", "learn-from-edits",
                                                                                     "suggested-fixes", "suggested-fixes-finding", "suggested-fixes-empty", "suggested-fixes-skipped",
                                                                                     "find-in-transcript", "find-no-results", "find-long-meeting"].contains(state) }
    /// `AT=… STEP=togglePanel board.sh S-4-transcript`: Speakers has just been pressed and the machine hides.
    static let togglesSpeakers = ProcessInfo.processInfo.environment["APP_SNAPSHOT_STEP"] == "togglePanel"
    /// The line an own menu lights when it opens in a snapshot.
    /// The line lit in the first menu open; a second one (Move to Project's) lights its first line.
    static func menuLit(menu: String) -> Int? { menu == "Move to Project" && movingAt != nil ? 0 : library?.menuLit }
    /// A board's open menu: "Share", "Project", or "Speaker <turn>" (`S-4-share-menu`, `S-12-switcher`, `S-4-speaker-menu`).
    static let opensMenu = NotificationCenter.default.publisher(for: .init("SnapshotOpensMenu"))
    /// The project key's menu is open (`S-12-switcher`).
    private static var projectOpen = false
    /// The boards' libraries, by board (`tool.sh source <board> markup`).
    static let boardLibraries: [String: Library] = {
        let min = 60.0, hour = 3600.0
        var every = Library(), states = Library(), long = Library(), search = Library(), none = Library()
        every.add("Today", "Recording at 10:12", "10:12", nil, .recording)
        every.add("Today", "Recording at 09:40", "09:40", nil, .waiting)
        every.add("Today", "Recording at 09:05", "09:05", nil, .transcribing(42))
        every.add("Today", "Uppföljning", "08:30", 26 * min, .summarizing)
        every.add("Today", "Recording at 08:05", "08:05", 12 * min, .recorded)
        every.add("Yesterday", "Planering Q4", ago: 1, "14:30", 44 * min, .transcribed)
        every.add("Yesterday", "Kundintervju", ago: 1, "10:18", 52 * min, .anonymized)
        every.add("Yesterday", "Kundintervju", ago: 1, "10:15", 52 * min, .summarized)
        every.add("Yesterday", "Recording at 07:50", ago: 1, "07:50", 2 * min, .notTranscribed)
        // The board breaks its last name after "the" (WebKit); SwiftUI would balance the two lines.
        for (group, look) in [("Rest", nil), ("Hover", .hover), ("Chosen", .chosen), ("Chosen, with the keyboard", .keyboard),
                              ("Menu open", .menuOpen), ("Chosen, window in the\nbackground", .background)] as [(String, Library.Look?)] {
            states.add(group, "Planering Q4", "14:30", 44 * min, .transcribed, look)
        }
        long.add("Today", "Kvartalsavstämning med ledningsgruppen om budget 2027, del 2", "10:12", hour + 20 * min, .summarized, .chosen)
        long.add("Today", "Recording at 09:15", "09:15", 12 * min, .recorded)
        long.add("Yesterday", "Kvartalsavstämning med ledningsgruppen om budget 2027, del 1", ago: 1, "14:02", 2 * hour + 5 * min, .transcribed, .hover)
        long.add("Yesterday", "Användningstest av betalningsflödet, deltagare 12", ago: 1, "10:30", hour + 4 * min, .anonymized)
        long.add("Yesterday", "Användningstest av betalningsflödet, deltagare 11", ago: 1, "09:00", hour + 4 * min, .summarized)
        long.add("Monday 23 November", "Möte", ago: 3, "15:00", 8, .transcribed)
        /// The seven rows of the start and reading screens' boards, one of them in a look.
        /// `recording`: the first is the recording of `S-7-a-part-is-missing`; `running`, it is transcribed, and its row has no length.
        /// `first`: the stage of the first row, the open transcript (`S-5-*`); summarizing, it has no length.
        @MainActor func seven(_ look: Library.Look?, at row: Int, recording: Bool = false, running: LibraryStage? = nil,
                              first: LibraryStage = .summarized, title: String = "Veckomöte", length: TimeInterval = 44) -> Library {
            var seven = Library()
            for (index, (group, title, ago, time, length, stage)) in [
                recording ? ("Today", "Recording at 10:12", 0, "10:12", running == nil ? 12 * min : nil, running ?? .recorded)
                    : ("Today", title, 0, "10:12", first == .summarizing ? nil : length, first),
                ("Today", "Recording at 09:15", 0, "09:15", 12 * min, .recorded),
                ("Yesterday", "Lansering, avstämning", 1, "14:02", 31 * min, .transcribed), ("Yesterday", "Intervju 3", 1, "13:20", 52 * min, .anonymized),
                ("Yesterday", "Intervju 3", 1, "10:30", 52 * min, .summarized), ("Monday 23 November", "Budget 2027", 3, "15:00", 48 * min, .summarized),
                ("Monday 23 November", "Veckomöte", 3, "10:00", 41 * min, .summarized),
            ].enumerated() {
                seven.add(group, title, ago: ago, time, length, stage, index == row ? look : nil)
            }
            return seven
        }
        let background = seven(.background, at: 0)
        // `S-11-sample-waiting`: the sample, waiting for the model (S48 G4).
        var sample = Library()
        sample.add("Today", "Exempelmöte", "10:12", 30, .waiting, .chosen)
        // Opened by the pointer: no line lit.
        var shared = seven(.chosen, at: 0)
        shared.menuLit = -1
        var menu = seven(.menuOpen, at: 1)
        // `S-12-move-to-project`: the same row's menu, Move to Project lit, its own menu beside it (`movingAt`).
        var moving = seven(.menuOpen, at: 1)
        (moving.menuAt, moving.menuLit) = (CGPoint(x: 120, y: 302), 1)
        // The board's place for the menu in the window: where the pointer was.
        (menu.menuAt, menu.menuLit) = (CGPoint(x: 120, y: 250), 3)
        // `S-7-search`: three rows hold "Offert", in the title or in what was said; the others do not.
        search.add("Today", "Veckomöte", "10:12", 44 * min, .summarized, said: "Vi går igenom veckan och budgeten.")
        search.add("Yesterday", "Offertgenomgång", ago: 1, "14:30", 31 * min, .summarized,
                   said: "Hej. Vi skickar offerten på fredag, sedan återkommer kunden med synpunkter.")
        search.add("Yesterday", "Lansering, avstämning", ago: 1, "14:02", 31 * min, .transcribed,
                   said: "Vi tar beslutet på fredag, om offerten är klar före lanseringen.")
        search.add("Monday 23 November", "Budget 2027", ago: 3, "15:00", 48 * min, .summarized, said: "Siffrorna kommer från marknadsavdelningen.")
        search.add("Friday 20 November", "Kundmöte", ago: 6, "09:00", 55 * min, .summarized,
                   said: "Bra.\nKunden vill ha en ny offert i december. Sedan semester.")
        search.query = "Offert"
        none.add("Today", "Veckomöte", "10:12", 44 * min, .summarized, said: "Vi går igenom veckan och budgeten.")
        none.add("Yesterday", "Lansering, avstämning", ago: 1, "14:02", 31 * min, .transcribed, said: "Lanseringen flyttas till mars.")
        none.query = "Offert"
        return ["S-7-search": search, "S-7-no-results": none, "S-7-every-kind-of-row": every, "S-7-row-states": states, "S-7-long-titles": long,
                "S-7-window-in-the-background": background,
                "S-1-start": seven(nil, at: 0), "start-english-mac": seven(nil, at: 0),
                "S-1-settings": seven(nil, at: 0),
                "S-1-first-run": Library(), "S-11-sample-waiting": sample,
                "S-12-start-project": seven(nil, at: 0), "S-12-switcher": seven(nil, at: 0), "S-12-drag-to-project": seven(nil, at: 0),
                "S-12-recording-project": seven(nil, at: 0, recording: true, running: .recording), "S-12-move-to-project": moving,
                "S-12-folder-missing": Library(), "S-11-start-downloading": Library(),
                "S-10-small-start": seven(nil, at: 0), "S-10-large-start": seven(nil, at: 0),
                "S-1-microphone-off": seven(nil, at: 0), "S-1-microphone-restricted": seven(nil, at: 0), "S-1-no-microphone": seven(nil, at: 0),
                "S-1-lid-closed": seven(nil, at: 0), "S-1-call-audio-off": seven(nil, at: 0), "S-1-disk-full": seven(nil, at: 0),
                "S-1-no-sound": seven(nil, at: 0), "S-10-small-microphone-off": seven(nil, at: 0),
                "S-7-lid-is-closed": seven(nil, at: 0), "call-audio-denied": seven(nil, at: 0), "S-2-recording": seven(nil, at: 0, recording: true, running: .recording),
                "S-1-test-microphone": seven(nil, at: 0), "S-1-silent-microphone": seven(nil, at: 0), "S-2-waiting-for-permission": seven(nil, at: 0),
                "S-2-silent": seven(nil, at: 0, recording: true, running: .recording),
                "S-2-microphone-only": seven(nil, at: 0, recording: true, running: .recording), "S-10-small-recording": seven(nil, at: 0, recording: true, running: .recording),
                "S-10-large-recording": seven(nil, at: 0, recording: true, running: .recording), "S-7-a-part-is-missing": seven(.chosen, at: 0, recording: true),
                "S-3-file-ready": seven(.chosen, at: 0, recording: true), "S-10-small-file-ready": seven(.chosen, at: 0, recording: true),
                "S-10-large-file-ready": seven(.chosen, at: 0, recording: true), "S-3-file-settings": seven(.chosen, at: 0, recording: true),
                "S-3-another-language": seven(.chosen, at: 0, recording: true), "S-3-file-from-finder": seven(.chosen, at: 0, recording: true),
                "S-3-playing-the-file": seven(.chosen, at: 0, recording: true), "S-3-file-unreadable": seven(.chosen, at: 0, recording: true),
                "S-3-model-missing": seven(.chosen, at: 0, recording: true), "S-3-no-speech-found": seven(.chosen, at: 0, recording: true),
                "S-3-silent-recording": seven(.chosen, at: 0, recording: true), "model-downloading": seven(.chosen, at: 0, recording: true),
                "model-download-failed": seven(.chosen, at: 0, recording: true),
                "model-does-not-fit": seven(.chosen, at: 0, recording: true),
                "S-3-drop-a-file": seven(nil, at: 0), "S-3-drop-several-files": seven(nil, at: 0), "S-3-drop-wrong-file": seven(nil, at: 0),
                "S-3-transcribing": seven(.chosen, at: 0, recording: true, running: .transcribing(62)),
                "S-10-small-transcribing": seven(.chosen, at: 0, recording: true, running: .transcribing(62)),
                // #167: the context field empty and filled on a file ready, locked while it runs, and over a recording.
                "context-empty": seven(.chosen, at: 0, recording: true), "context-filled": seven(.chosen, at: 0, recording: true),
                "context-locked": seven(.chosen, at: 0, recording: true, running: .transcribing(62)),
                "context-recording": seven(nil, at: 0, recording: true, running: .recording),
                "S-7-keyboard-in-the-list": seven(.keyboard, at: 0), "S-7-rename": seven(.rename, at: 2), "S-7-row-menu": menu,
                "S-7-long-library": Library(rows: longLibrary, chosen: 0), "S-7-long-library-the-end": Library(rows: longLibrary, chosen: 0, atEnd: true),
                "library-1000": Library(rows: thousandRows),
                "S-4-transcript": seven(.chosen, at: 0), "S-4-starred-only": seven(.chosen, at: 0), "S-4-no-starred-turns": seven(.chosen, at: 0),
                "S-4-editing-a-turn": seven(.chosen, at: 0), "S-4-speaker-menu": seven(.chosen, at: 0), "S-4-share-menu": shared,
                "S-4-five-speakers": seven(.chosen, at: 0), "S-4-eight-speakers": seven(.chosen, at: 0), "S-4-speakers-hidden": seven(.chosen, at: 0),
                "S-10-small-transcript": seven(.chosen, at: 0), "S-10-large-transcript": seven(.chosen, at: 0), "S-10-small-speakers": seven(.chosen, at: 0),
                "S-5-no-summary": seven(.chosen, at: 0, first: .transcribed), "S-5-summarizing": seven(.chosen, at: 0, first: .summarizing),
                "S-5-summary-failed": seven(.chosen, at: 0, first: .transcribed),
                "summary-no-ollama": seven(.chosen, at: 0, first: .transcribed), "summary-no-model": seven(.chosen, at: 0, first: .transcribed),
                "summary-ollama-stopped": seven(.chosen, at: 0, first: .transcribed),
                "S-4-long-meeting": seven(.chosen, at: 0, title: "Produktråd", length: 3852),
                "S-4-long-meeting-scrolled-away": seven(.chosen, at: 0, title: "Produktråd", length: 3852),
                "S-4-long-meeting-long-turn": seven(.chosen, at: 0, title: "Produktråd", length: 3852),
                "S-4-long-meeting-summary": seven(.chosen, at: 0, title: "Produktråd", length: 3852),
                "S-4-long-meeting-starred": seven(.chosen, at: 0, title: "Produktråd", length: 3852),
                "S-10-small-long-meeting": seven(.chosen, at: 0, title: "Produktråd", length: 3852),
                "S-10-large-long-meeting": seven(.chosen, at: 0, title: "Produktråd", length: 3852)]
    }()
    /// The board's made-up playback, not the player's (the sample is shorter): `S-3-playing-the-file` plays at 2:28, and
    /// `AT=… STEP=f4Play board.sh S-3-file-ready` has just pressed Play. True if it plays, or holds a board's time (`S-4-*`).
    @discardableResult
    private static func play(_ state: String, in model: AppModel) -> Bool {
        // The reading boards stand at 0:15, not playing; the meetings of five and eight at 0:45 and 0:57.
        if reads(state) {
            model.currentTime = ["S-4-five-speakers": 45, "S-4-eight-speakers": 57, "S-4-long-meeting": 1907, "S-4-long-meeting-scrolled-away": 1909,
                                 "S-4-long-meeting-long-turn": 1640, "S-4-long-meeting-summary": 0, "S-4-long-meeting-starred": 1909,
                                 "S-10-small-long-meeting": 1907, "S-10-large-long-meeting": 1907, "find-long-meeting": 0][state] ?? 15
            // The long meeting plays, but not at its top; scrolled away, the owner's page starts at the boards' `lm`.
            // Opened from a library result: not played yet.
            model.playing = state.contains("long-meeting") && !["S-4-long-meeting-summary", "find-long-meeting"].contains(state)
            model.follow = Follow(away: ["S-4-long-meeting-scrolled-away": 135, "S-4-long-meeting-long-turn": 65][state], top: state == "S-4-long-meeting-summary")
            return true
        }
        let pressed = state == "S-3-file-ready" && ProcessInfo.processInfo.environment["APP_SNAPSHOT_STEP"] == "f4Play"
        guard state == "S-3-playing-the-file" || pressed else { return false }
        (model.currentTime, model.playing) = (pressed ? 0 : 148, true)
        return true
    }

    /// The people the Anonymize sheet shows instead of asking the local model.
    static var people: [Person]?
    /// The failed search it shows, and the copy it shows at the check.
    static var searchError: Failure?
    static var anonymizedCopy: AnonymizedCopy?
    /// The search's step it shows while finding, and where it shows the copy went.
    static var searchProgress: Anonymizer.Progress?
    static var savedCopy: AppModel.SavedCopy?
    /// The sample recording: tools/make-test-audio.sh's test meeting.
    static let audio = URL(fileURLWithPath: "/tmp/Transcribe-test/veckomote.m4a")
    /// How often Record and Stop pressed in snapshot mode (`APP_SNAPSHOT_CLICKS`).
    static var presses = 0
    /// Snapshot mode opens no microphone: the drawings show the boards' voices instead. Nil outside snapshot mode.
    static let voice: [Double]? = ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil ? nil : []
    /// Where focus was before a state opened the settings or Test Microphone dialog, to give back when it closes.
    private static weak var focusBeforeSettings: NSResponder?
    /// How long the recording on the display has run, when it stands still.
    static var recorded: TimeInterval?
    /// The board `S-12-drag-to-project`: a row held over the projects, and the one it is over.
    static var dragging: LibraryItem?
    static var dropTarget: UUID?
    /// The board `S-12-move-to-project`: where Move to Project's menu stands, in the window.
    static var movingAt: CGPoint?
    /// The microphone hears nothing (`S-1-silent-microphone`, `S-2-silent`). Observed: the test dialog stays open from one state to the next.
    static var silent: Bool {
        get { Flags.shared.silent }
        set { Flags.shared.silent = newValue }
    }
    /// The chosen model's file is gone (`S-3-model-missing`).
    static var modelMissing: Bool {
        get { Flags.shared.modelMissing }
        set { Flags.shared.modelMissing = newValue }
    }
    /// The file's disc has no dots: a silent file (`S-3-no-speech-found`, `S-3-silent-recording`).
    static var quiet: Bool {
        get { Flags.shared.quiet }
        set { Flags.shared.quiet = newValue }
    }
    @Observable final class Flags {
        static let shared = Flags()
        var silent = false
        var modelMissing = false
        var quiet = false
    }
    /// `S-1-test-microphone`'s meters as `Meter`'s columns: the board's fixed dots, fitted (each within 0.08 pt).
    static let meterVoice: [Double] = [3, 3, 3, 7.1, 6.9, 3, 3, 3, 0, 3, 7.1, 14.6, 23.3, 31.8, 35, 36.5, 34.6, 31.4, 28.1, 26.5, 27.1, 30, 34.6, 39.1, 41.9,
                                       41.8, 38.2, 31.6, 23.1, 14.6, 7.8, 3, 3, 6.9, 11.9, 17.1, 21.2, 23, 22.2, 19.6, 16.6, 14.7, 15, 18.5, 24.6, 32.3, 39.8,
                                       45, 47.9, 46.6, 41.8, 34.9, 27.6, 21.5, 17.9, 17.2, 18.8, 21.6, 22.3, 21.1, 17.9, 13.2, 8.1, 3, 3, 0, 3, 3, 3, 3, 3]
    static let meterCall: [Double] = [0, 0, 0, 3, 3, 6.8, 9.5, 11.7, 12.9, 13.3, 12.9, 12.5, 12.5, 13.6, 14.9, 16.7, 18.3, 19, 18.3, 15, 12.3, 8, 3, 3, 0,
                                      3, 3, 7, 10, 12.3, 13.3, 12.9, 11.7, 10, 9.7, 10, 12, 15, 18.4, 21.6, 23.5, 23.6, 22, 18.7, 14.7, 10, 7.8, 6.3, 6.3,
                                      7.5, 9.1, 10, 10, 10, 8.3, 3, 3, 3, 3, 3, 7, 9.5, 11.2, 11.7, 10, 9.2, 7.1, 3, 3, 3, 0]
    /// The drawings stand at the boards' second, unless `APP_SNAPSHOT_FEED` plays a file into them (`feed`).
    static let feeding = voice != nil && ProcessInfo.processInfo.environment["APP_SNAPSHOT_FEED"] != nil
    static let still = voice != nil && !feeding
    /// The drawings' frames while feeding: 24 a second each.
    static var frames = 0
    /// A snapshot shows no hover of the pointer that happens to lie over its window; the walk may.
    static let followsPointer = voice == nil || ProcessInfo.processInfo.environment["APP_SNAPSHOT_WALK"] != nil
    /// `APP_SNAPSHOT_FEED=<audio>`: the recording's drawings follow that file (left the microphone, right the call) for 60 s at its own
    /// pace, looped, and the run prints how much of one core it took: SPEC.md "Speed" without opening a microphone.
    private static func feed(_ path: String) async {
        guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let data = buffer.floatChannelData else { return print("SNAPSHOT feed: cannot read \(path)") }
        let right = min(1, Int(buffer.format.channelCount) - 1), length = Int(buffer.frameLength)
        let chunk = Int(file.processingFormat.sampleRate * Loudness.step)
        var at = 0
        // dBFS of the chunk's mean power, as the meter gives it.
        func power(_ channel: Int) -> Float {
            let sum = (at..<min(length, at + chunk)).reduce(Float(0)) { $0 + data[channel][$1] * data[channel][$1] }
            return 10 * log10(max(sum / Float(chunk), 1e-16))
        }
        Microphone.shared.listen {
            defer { at = at + 2 * chunk > length ? 0 : at + chunk }
            return (power(0), power(right))
        }
        func cpu() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        frames = 0
        let start = cpu(), visible = NSApp.occlusionState.contains(.visible)
        print("SNAPSHOT feed: 60 s from \(path), process \(ProcessInfo.processInfo.processIdentifier)")
        fflush(stdout)
        try? await Task.sleep(for: .seconds(60))
        Microphone.shared.stopListening()
        print(String(format: "SNAPSHOT feed: %.1f %% of one core over 60 s, %.1f drawing frames a second (window visible: %@)", (cpu() - start) / 60 * 100,
                     Double(frames) / 60, "\(visible && NSApp.occlusionState.contains(.visible))"))
        fflush(stdout)
    }

    /// With `APP_SNAPSHOT_FEED` on a transcript state (`S-4-…`): its time goes on as the player's would, a step each 0.2 s for 60 s,
    /// looped, and the run prints how much of one core it took: SPEC.md "Speed" for playing, without opening an audio device.
    private static func playing(_ model: AppModel) async {
        func cpu() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        let start = cpu(), length = model.duration ?? 44
        model.playing = true
        for _ in 0..<300 {
            try? await Task.sleep(for: .seconds(0.2))
            model.currentTime = (model.currentTime + 0.2).truncatingRemainder(dividingBy: length)
        }
        model.playing = false
        print(String(format: "SNAPSHOT playing: %.1f %% of one core over 60 s", (cpu() - start) / 60 * 100))
        fflush(stdout)
    }

    /// `APP_SNAPSHOT_FOLLOW=1` on `S-4-long-meeting`: a scripted run never fights a scroll. Two minutes of playback in steps: the page
    /// follows, and its own scrolls never count as the owner's. Then the owner scrolls by the wheel and the clip view: following stops,
    /// and the page stays where the owner put it while the time goes on. Prints one line.
    private static func follows(_ model: AppModel, in window: NSWindow?) async {
        func paper() -> NSScrollView? {
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            return all(window?.contentView ?? NSView()).compactMap { $0 as? NSScrollView }
                .filter { $0.convert($0.bounds, to: nil).contains(NSPoint(x: 500, y: 300)) }
                .max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
        }
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        var problems: [String] = [], turns = 0
        guard let view = paper() else { return print("SNAPSHOT follow: no paper") }
        let start = view.contentView.bounds.origin.y
        for _ in 0..<120 {
            let before = model.currentTurn
            model.currentTime += 1
            await wait(50)
            if model.currentTurn != before { turns += 1 }
            if model.follow.away != nil { problems.append("the page's own scroll at \(Format.clock(model.currentTime)) counted as the owner's"); break }
        }
        if view.contentView.bounds.origin.y == start { problems.append("the page did not follow") }
        // A wheel turned over the paper, as the window server sends it (top left origin).
        func wheel(_ view: NSScrollView) {
            let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 300, wheel2: 0, wheel3: 0)!
            let point = view.window!.convertPoint(toScreen: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
            event.location = CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
            let inWindow = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            view.window?.contentView?.hitTest(view.window!.contentView!.convert(inWindow, from: nil))?.scrollWheel(with: NSEvent(cgEvent: event)!)
        }
        let scrolls: [(String, (NSScrollView) -> Void)] = [
            ("wheel", wheel),
            // Page keys in a turn, the scroller and VoiceOver move AppKit's clip view.
            ("clip view", { $0.contentView.scroll(to: NSPoint(x: 0, y: $0.contentView.bounds.minY - 400)); $0.reflectScrolledClipView($0.contentView) }),
        ]
        for (name, scroll) in scrolls {
            model.showPlayingTurn()
            await wait(300)
            let following = view.contentView.bounds.origin.y
            scroll(view)
            await wait(300)
            let held = view.contentView.bounds.origin.y
            if held == following { problems.append("\(name): the page did not scroll"); continue }
            if model.follow.away == nil { problems.append("\(name): still following") }
            for _ in 0..<60 {
                model.currentTime += 1
                await wait(30)
            }
            if abs(view.contentView.bounds.origin.y - held) > 0.5 { problems.append("\(name): the page moved while the owner was away") }
        }
        print("SNAPSHOT follow: \(turns) turns followed, " + (problems.isEmpty ? "ok" : "FAIL: " + problems.joined(separator: "; ")))
        fflush(stdout)
    }

    /// `APP_SNAPSHOT_SPEED=1 APP_SNAPSHOT_PAGES=S-4-long-meeting`: SPEC.md "Speed" for a three-hour meeting of 600 made-up turns, in a
    /// window behind the desktop that never takes the focus. Prints the time from opening to a drawn window and to the next frame, the
    /// frames while the page follows the playback (a new turn at each of the player's steps) and in a long scroll, and the time each key typed in a turn takes.
    private static func speed(_ model: AppModel, in window: NSWindow?) async {
        guard let window, let view = window.contentView else { return print("SPEED no window") }
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func drawn(_ start: CFTimeInterval) -> Double {
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            return (CACurrentMediaTime() - start) * 1000
        }
        let lines = longMeeting.split(separator: "\n").map { $0.split(separator: " ", maxSplits: 2) }
        var turns = (0..<600).map { index in
            let part = lines[index % lines.count]
            return Turn(speaker: "Speaker \(Int(part[0])! + 1)", start: Double(index * 18), text: String(part[2]))
        }
        for index in stride(from: 14, to: 600, by: 40) { turns[index].starred = true }
        let saved = AppModel.folder.appending(path: "Tre timmar.md")
        try? Transcript.markdown(title: "Tre timmar", language: "Swedish", recording: FileManager.default.fileExists(atPath: audio.path) ? audio.path : nil,
                                 turns: turns, summary: longSummary).write(to: saved, atomically: true, encoding: .utf8)
        model.close()
        await wait(500)
        let start = CACurrentMediaTime()
        model.open(saved)
        model.duration = 10800
        let open = drawn(start)
        if ProcessInfo.processInfo.environment["APP_SNAPSHOT_SPEED"] == "naming" {
            await wait(1000)
            return await naming(model, in: window, turns: turns, drawn: drawn)
        }
        _ = await ScrollTimer { _ in false }.run(quiet: true)
        let frame = (CACurrentMediaTime() - start) * 1000
        await wait(1000)
        // The noise floor: ten seconds of nothing.
        let still = await ScrollTimer(speed: 0).run(name: "SPEED still")
        // Playing from 1:00:00 in the player's steps (0.2 s), each step a new turn: the page aims 50 times.
        (model.currentTime, model.playing, model.follow) = (3600, true, Follow())
        await wait(500)
        var steps = 0, step = CACurrentMediaTime()
        let follow = await ScrollTimer { _ in
            guard CACurrentMediaTime() - step >= 0.2 else { return true }
            (step, steps) = (CACurrentMediaTime(), steps + 1)
            model.currentTime += 18
            return steps < 50
        }.run(name: "SPEED follow")
        model.playing = false
        await wait(500)
        let scroll = await ScrollTimer(speed: 3000).run(name: "SPEED long scroll")
        // A turn on the page, typed into at 10 keys a second.
        model.currentTime = 7200
        model.showPlayingTurn()
        await wait(800)
        focusTurn(model.currentTurn ?? 0, of: model)
        guard let field = window.firstResponder as? NSTextView else { return print("SPEED no turn to type in") }
        var keys: [Double] = []
        for key in "Vi tar det på fredag i stället, om alla kan." {
            let start = CACurrentMediaTime()
            field.insertText(String(key), replacementRange: field.selectedRange())
            keys.append(drawn(start))
            await wait(100)
        }
        window.makeFirstResponder(nil)
        let sorted = keys.sorted(), worst = sorted.last ?? 0
        print(String(format: "SPEED open 600 turns: drawn in %.0f ms, next frame at %.0f ms (limit 400)", open, frame))
        print(String(format: "SPEED typing %d keys: median %.2f ms, worst %.2f ms (limit 16)", keys.count, sorted[sorted.count / 2], worst))
        let ok = still == 0 && frame <= 400 && follow == 0 && scroll == 0 && worst < 16
        print("SPEED " + (ok ? "ok" : "FAIL") + ": 600 turns open within 400 ms, no dropped frames following or scrolling, keys under 16 ms")
        fflush(stdout)
    }

    /// `APP_SNAPSHOT_SPEED=naming`: the first speaker's name typed three times at 10 keys a second (long enough to profile), each key
    /// timed to a drawn window, then Return; the saved file read back, and again after another name and leaving the field; and the speaker disc of these turns built here, on the main thread (#77).
    private static func naming(_ model: AppModel, in window: NSWindow, turns: [Turn], drawn: (CFTimeInterval) -> Double) async {
        func field(in view: NSView) -> NSTextField? {
            (view as? NSTextField).flatMap { $0.isEditable && $0.stringValue == "Speaker 1" ? $0 : nil }
                ?? view.subviews.lazy.compactMap { field(in: $0) }.first
        }
        guard let name = window.contentView.flatMap(field(in:)), window.makeFirstResponder(name),
              let editor = window.firstResponder as? NSTextView else { return print("SPEED no name field") }
        print("SPEED naming typing"); fflush(stdout)
        var keys: [Double] = []
        for _ in 0..<3 {
            editor.selectAll(nil)
            for key in "Annika Lindqvist" {
                let start = CACurrentMediaTime()
                editor.insertText(String(key), replacementRange: editor.selectedRange())
                keys.append(drawn(start))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        let start = CACurrentMediaTime()
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        let commit = drawn(start)
        let file = model.markdownURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        // The file, and every one of the speaker's turns on the page.
        let saved = file.contains("Annika Lindqvist") && !model.namedTurns.contains { $0.speaker == "Speaker 1" }
            && model.namedTurns.contains { $0.speaker == "Annika Lindqvist" }
        // Leaving the field commits too: a second name, then nothing has the focus (as Quit does), read back at once.
        var left = false
        if window.makeFirstResponder(name), let editor = window.firstResponder as? NSTextView {
            editor.selectAll(nil)
            editor.insertText("Bo Ek", replacementRange: editor.selectedRange())
            _ = drawn(CACurrentMediaTime())
            window.makeFirstResponder(nil)
            _ = drawn(CACurrentMediaTime())
            left = model.markdownURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.contains("**Bo Ek**") ?? false
        }
        let speakers = model.speakers, built = CACurrentMediaTime()
        let dots = SpeakerDisc(turns: turns.map { (start: $0.start, speaker: speakers.firstIndex(of: $0.speaker) ?? 0) }, length: 10800)
            .speakers.joined().count
        let disc = (CACurrentMediaTime() - built) * 1000
        let sorted = keys.sorted(), worst = sorted.last ?? 0
        print(String(format: "SPEED naming %d keys: median %.2f ms, worst %.2f ms (limit 16)", keys.count, sorted[sorted.count / 2], worst))
        print(String(format: "SPEED naming commit: %.2f ms, saved: %@; leaving the field saved: %@", commit, saved ? "yes" : "no", left ? "yes" : "no"))
        // TranscriptDisc builds it in a detached task when the turns, speakers, length or file change: never per name key.
        print(String(format: "SPEED disc build: %.2f ms for %d dots here on the main thread (in the app: off it, when the turns change)", disc, dots))
        print("SPEED naming " + (worst < 16 && saved && left ? "ok" : "FAIL"))
        fflush(stdout)
    }

    /// A run for its shots: every window stands behind the desktop, never active or key, and nothing shows on the owner's screens
    /// (`capture`). The walk needs a window AX can see, and the timing runs time real frames: they keep the real window.
    static let offscreen: Bool = {
        let env = ProcessInfo.processInfo.environment
        return env["APP_SNAPSHOT"] != nil && ["WALK", "SPEED", "FOLLOW", "SCROLL", "TYPE", "CLICKS", "FEED"].allSatisfy { env["APP_SNAPSHOT_" + $0] == nil }
    }()

    /// Before the first window: every window that orders in stands behind the desktop and lets clicks through, and draws at 2x in
    /// a Retina display's colors whatever display it is on, for the shots drawn without one (`capture`).
    static func drawOffscreen() {
        let two: @convention(block) (AnyObject) -> CGFloat = { _ in 2 }
        class_replaceMethod(NSWindow.self, #selector(getter: NSWindow.backingScaleFactor), imp_implementationWithBlock(two), "d@:")
        let order = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.order(_:relativeTo:)))!
        typealias Order = @convention(c) (NSWindow, Selector, NSWindow.OrderingMode, Int) -> Void
        let original = unsafeBitCast(method_getImplementation(order), to: Order.self)
        let clear: @convention(block) (NSWindow, NSWindow.OrderingMode, Int) -> Void = { window, mode, other in
            window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            window.ignoresMouseEvents = true
            // The colors of a Retina display, as the boards were shot, not those of whatever display the window is on.
            window.colorSpace = .displayP3
            original(window, #selector(NSWindow.order(_:relativeTo:)), mode, other)
        }
        method_setImplementation(order, imp_implementationWithBlock(clear))
    }

    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // The owner's vocabulary holds client names, and the sample anonymize would write notes into their vault.
        // Arguments are read for this run only and never saved.
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        guard arguments["vocabulary"] != nil, arguments["notesFolder"] != nil else {
            print("SNAPSHOT needs a sample vocabulary and notes folder: run tools/snap.sh, or add -vocabulary \"Nordlykt\" -notesFolder /tmp/notes")
            NSApp.terminate(nil)
            return
        }
        if env["APP_SNAPSHOT_WALK"] != nil {
            // Keyboard navigation as if it were on in System Settings, in this process only: AppKit's answer, and SwiftUI's own view behind each
            // control that only then takes focus. The walk says if a Tab does not reach them.
            let on = imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool)
            class_replaceMethod(NSApplication.self, #selector(getter: NSApplication.isFullKeyboardAccessEnabled), on, "B@:")
            for answer in [#selector(getter: NSView.canBecomeKeyView), #selector(getter: NSResponder.acceptsFirstResponder)] {
                class_replaceMethod(NSClassFromString("SwiftUI.KeyViewProxy"), answer, on, "B@:")
            }
        }
        if env["APP_SNAPSHOT_CONTRAST"] != nil {
            // Increase Contrast as if it were on in System Settings, in this process only (SPEC.md "Access"): never the owner's setting.
            let on = imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool)
            class_replaceMethod(NSWorkspace.self, #selector(getter: NSWorkspace.accessibilityDisplayShouldIncreaseContrast), on, "B@:")
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        let size = env["APP_SNAPSHOT_SIZE"]?.split(separator: "x").compactMap { Double($0) }
        let tag = (env["APP_SNAPSHOT_SIZE"].map { "-\($0)" } ?? "") + (env["APP_SNAPSHOT_AT"].map { "-\($0)ms" } ?? "")
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            Instrument.writeTokens(to: "\(dir)/tokens.json")
            // The owner's last window size must not decide the shots or the layout check, and must not change for them.
            if let main = mainWindow {
                main.setFrameAutosaveName("")
                // AppKit fits a window to its screen, and a board can be larger. This run quits after its shots.
                let whole: @convention(block) (NSWindow, NSRect, NSScreen?) -> NSRect = { _, frame, _ in frame }
                method_setImplementation(class_getInstanceMethod(NSWindow.self, #selector(NSWindow.constrainFrameRect(_:to:)))!, imp_implementationWithBlock(whole))
                // The speed run's window stays behind the desktop: it never takes the owner's focus or covers their windows.
                if env["APP_SNAPSHOT_SPEED"] != nil {
                    main.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 1)
                    main.ignoresMouseEvents = true
                }
                main.setContentSize(size?.count == 2 ? NSSize(width: size![0], height: size![1]) : NSSize(width: 1280, height: 760))
                // The boards are 2x: with a 1x main display beside a Retina one, on the Retina one.
                if let sharp = sharpest, sharp != main.screen {
                    main.setFrameOrigin(NSPoint(x: sharp.visibleFrame.minX, y: sharp.visibleFrame.maxY - main.frame.height))
                }
            }
            try? await Task.sleep(for: .seconds(1.5))
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                for state in states where only?.contains(state) ?? true {
                    if let sheet = sheet(state) {
                        if env["APP_SNAPSHOT_WALK"] != nil {
                            sheet.orderBack(nil)
                            if state == "layers" {
                                // Command and a number: the focus to that key of the first row.
                                NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                                    guard event.modifierFlags.contains(.command), let number = Int(event.charactersIgnoringModifiers ?? "") else { return event }
                                    let keys = sheet.contentView?.subviews.filter { NSStringFromClass(type(of: $0)).contains("KeyViewProxy") } ?? []
                                    let row = keys.sorted { $0.frame.minX < $1.frame.minX }.filter { $0.frame.minY < 60 }
                                    if row.indices.contains(number) { sheet.makeFirstResponder(row[number]) }
                                    return nil
                                }
                                NSApp.activate()
                                sheet.makeKeyAndOrderFront(nil)
                            }
                            print("SNAPSHOT walk \(ProcessInfo.processInfo.processIdentifier)")
                            fflush(stdout)
                            return
                        }
                        sheet.orderFront(nil)
                        try? await Task.sleep(for: .seconds(0.5))
                        capture(to: "\(dir)/\(state)\(tag)-\(mode).png", window: sheet, probes: state)
                        sheet.orderOut(nil)
                        continue
                    }
                    if let tab = settingsBoards[state] {
                        let main = mainWindow
                        let before = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
                        var arguments = before
                        arguments[CallAudio.key] = state.hasPrefix("S-")
                        // The boards' made-up model, folder and terms, for these shots only: put back after them.
                        (arguments["ollamaModel"], arguments["notesFolder"]) = ("gemma4:12b", "\(dir)/Meetings")
                        arguments["vocabulary"] = "Granplattformen\nKB-Whisper\nNordlykt"
                        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
                        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
                        defer {
                            UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
                            UserDefaults.standard.setVolatileDomain(before, forName: UserDefaults.argumentDomain)
                        }
                        showProjects(state, in: model)
                        model.settingsTab = tab
                        openSettings()
                        try? await Task.sleep(for: .seconds(0.8))
                        guard let settings = NSApp.windows.first(where: { $0.isVisible && $0 !== main && !$0.isSheet }) else { continue }
                        if !offscreen { NSApp.activate(); settings.makeKeyAndOrderFront(nil) }
                        try? await Task.sleep(for: .seconds(0.3))
                        // With the screen locked no window becomes key, so `noInitialFocus` never clears the field AppKit picks on a reopen.
                        settings.makeFirstResponder(nil)
                        if env["APP_SNAPSHOT_WALK"] != nil {
                            // Left open for tools/walk.swift, which ends the app: leaving here would put the board's settings back first.
                            print("SNAPSHOT walk \(ProcessInfo.processInfo.processIdentifier)")
                            fflush(stdout)
                            try? await Task.sleep(for: .seconds(3600))
                        }
                        capture(to: "\(dir)/\(state)\(tag)-\(mode).png", window: settings, probes: "settings")
                        settings.close()
                        continue
                    }
                    if let step = Onboarding.Step.allCases.first(where: { OnboardingWindow.view(of: $0).snapshotStates.contains(state) }) {
                        // Onboarding's own window (ADR 0004), opened by the main window as Get Model… opens it.
                        onboarding(step, in: model)
                        OnboardingWindow.view(of: step).snapshot(state, in: model)
                        try? await Task.sleep(for: .seconds(1.2))
                        guard let window = OnboardingWindow.window, window.isVisible else { print("SNAPSHOT no onboarding window for \(state)"); continue }
                        if env["APP_SNAPSHOT_WALK"] != nil {
                            print("SNAPSHOT walk \(ProcessInfo.processInfo.processIdentifier)")
                            fflush(stdout)
                            return
                        }
                        capture(to: "\(dir)/\(state)\(tag)-\(mode).png", window: window, probes: "onboarding")
                        model.onboarding = nil
                        try? await Task.sleep(for: .seconds(0.6))
                        continue
                    }
                    if model.anonymizing {
                        // Closed first, or the next state would keep this sheet with its step.
                        model.anonymizing = false
                        try? await Task.sleep(for: .seconds(0.5))
                    }
                    let window = mainWindow
                    if model.editingSettings || model.testingMicrophone {
                        // Closed first: the dialog gives focus to the search field as it goes, and the next state would show its ring.
                        (model.editingSettings, model.testingMicrophone) = (false, false)
                        try? await Task.sleep(for: .seconds(0.5))
                        window?.makeFirstResponder(focusBeforeSettings)
                    }
                    if reads(state), window?.firstResponder is NSTextView {
                        // A turn still edited from the state before ends first, or its row keeps that turn's lines.
                        window?.makeFirstResponder(nil)
                        try? await Task.sleep(for: .seconds(0.3))
                    }
                    let focus = window?.firstResponder
                    show(state, in: model)
                    if model.editingSettings || model.testingMicrophone { focusBeforeSettings = focus }
                    try? await Task.sleep(for: .seconds(0.8))
                    if let path = env["APP_SNAPSHOT_FEED"], mode == "light", model.recordingStarted != nil { await feed(path) }
                    if env["APP_SNAPSHOT_FEED"] != nil, mode == "light", reads(state) { await playing(model) }
                    if env["APP_SNAPSHOT_FOLLOW"] != nil, mode == "light", state == "S-4-long-meeting" { await follows(model, in: window) }
                    if env["APP_SNAPSHOT_SPEED"] != nil {
                        if mode == "light", state == "S-4-long-meeting" { await speed(model, in: window) }
                        continue
                    }
                    if env["APP_SNAPSHOT_CLICKS"] != nil, mode == "light", state == "S-1-start" { await doubleClicks(model) }
                    if let speed = env["APP_SNAPSHOT_SCROLL"].flatMap(Double.init), state == "library-1000" { await ScrollTimer(speed: speed).run() }
                    if let word = env["APP_SNAPSHOT_TYPE"], state == "library-1000" { await typeTimes(word, in: model) }
                    if play(state, in: model) {
                        // Again: the new player may have reported its 0:00 since.
                        try? await Task.sleep(for: .seconds(0.5))
                    }
                    if state == "S-12-switcher" || projectOpen {
                        // The project key's menu (`S-12-switcher`), closed again in the state after it.
                        projectOpen = state == "S-12-switcher"
                        NotificationCenter.default.post(name: .init("SnapshotOpensMenu"), object: projectOpen ? "Project" : nil)
                        try? await Task.sleep(for: .seconds(0.5))
                    }
                    if reads(state) {
                        // The menu of the state before closes, and its focus goes nowhere; then the board's menu opens.
                        NotificationCenter.default.post(name: .init("SnapshotOpensMenu"), object: nil)
                        try? await Task.sleep(for: .seconds(0.3))
                        window?.makeFirstResponder(nil)
                        // A field that had the focus draws its words at rest only on the next update (its probe would be empty).
                        // On a busy Mac (board.sh's full run) the closing menu can hand the focus back later, to the title: the page must
                        // stay at rest for the whole pause.
                        var still = 0
                        for _ in 0..<40 where still < 3 {
                            if window?.firstResponder is NSTextView {
                                window?.makeFirstResponder(nil)
                                still = 0
                            } else {
                                still += 1
                            }
                            try? await Task.sleep(for: .seconds(0.1))
                        }
                        if let menu = ["S-4-share-menu": "Share", "S-4-speaker-menu": "Speaker 1"][state] {
                            NotificationCenter.default.post(name: .init("SnapshotOpensMenu"), object: menu)
                            try? await Task.sleep(for: .seconds(0.5))
                        }
                    }
                    if state == "S-4-editing-a-turn" {
                        focusTurn(1, of: model)
                        // Typed, not saved yet: the machine still shows the turn's first words as they were.
                        if let field = window?.firstResponder as? NSTextView {
                            field.insertText("\nJag har pratat med Nora om det.\nHon skickar dem i morgon bitti.", replacementRange: field.selectedRange())
                        }
                        try? await Task.sleep(for: .seconds(0.3))
                    }
                    if env["APP_SNAPSHOT_WALK"] != nil {
                        // The window and its menu bar stay as this state left them, for `walk.swift menubar`.
                        print("SNAPSHOT walk \(ProcessInfo.processInfo.processIdentifier)")
                        fflush(stdout)
                        return
                    }
                    capture(to: "\(dir)/\(state)\(tag)-\(mode).png", window: NSApp.windows.first { $0.isSheet && $0.isVisible })
                }
            }
            if only == nil || only?.contains("settings") == true {
                let main = mainWindow
                // The plain tabs, whatever state ran last.
                ClaudeLinks.shared.show(connected: false, claudeFound: true)
                ConnectApps.shared.show(connected: false)
                openSettings()
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in SettingsTab.allCases {
                        model.settingsTab = tab
                        try? await Task.sleep(for: .seconds(0.8))
                        let settings = NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet }
                        capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png", window: settings)
                    }
                }
            }
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever. Clear what asks for one first, or it comes back.
            model.anonymizing = false
            try? await Task.sleep(for: .seconds(0.3))
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    /// `APP_SNAPSHOT_CLICKS=1`, state S-1-start: double-clicks Record, then Stop Recording, with mouse events through the app's event
    /// loop (`NSApp.currentEvent`, which the guard reads, is only set there), and prints how often each pressed (SPEC.md "Guards": `once`).
    private static func doubleClicks(_ model: AppModel) async {
        guard let window = mainWindow, let height = window.contentView?.frame.height else { return }
        func doubleClick(_ text: String) async -> Int {
            let before = presses
            guard let key = GridProbes.shared.texts.values.first(where: { $0.text == text && $0.window == "" && $0.width > 0 }) else { return -1 }
            let point = NSPoint(x: key.x + key.width / 2, y: height - key.y - key.height / 2)
            for count in 1...2 {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    NSApp.postEvent(.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)!, atStart: false)
                }
                // Well within a double-click (0.5 s by default), and late enough for the next key to be there and nearly faded in.
                try? await Task.sleep(for: .milliseconds(count == 1 ? 250 : 800))
            }
            return presses - before
        }
        let record = await doubleClick("Record")
        let recording = model.recordingStarted != nil
        let stop = await doubleClick("Stop Recording")
        print("SNAPSHOT clicks: double-click Record pressed \(record) (recording: \(recording)), double-click Stop Recording pressed \(stop)",
              "(after Stop: \(model.file != nil ? "the file's screen" : "the start page"))")
        fflush(stdout)
    }

    /// Made up, like every name in snapshot mode.
    static let sampleContext = "Veckomöte med Alva Lindqvist och Malte från Nordlykt om budgeten för Granplattformen"

    /// snap.sh's made-up terms, kept before a state changes them.
    private static let sampleVocabulary = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["vocabulary"]

    /// What keeps Record from starting on the S58 boards; every other state can record.
    private static func recordFacts(_ state: String) -> RecordGate.Facts {
        var facts = RecordGate.fine
        switch state {
        case "S-1-microphone-off", "S-10-small-microphone-off": facts.microphone = .denied
        case "S-1-microphone-restricted": facts.microphone = .restricted
        case "S-1-no-microphone": facts.inputs = 0
        case "S-1-lid-closed": facts.builtInWithLidClosed = true
        case "S-1-call-audio-off": (facts.callAudioOn, facts.callAudio) = (true, false)
        case "S-1-disk-full": facts.freeBytes = 120_000_000
        default: break
        }
        return facts
    }

    /// The main window: the first that can be main, not a sheet and not onboarding's.
    private static var mainWindow: NSWindow? { NSApp.windows.first { $0.canBecomeMain && !$0.isSheet && $0 !== OnboardingWindow.window } }

    /// A new user's run on `step`, on a new user's Mac: Swedish spoken, no speech model, macOS not asked, Ollama without its model,
    /// one project. Each step's `snapshot(_:in:)` then sets its board's state (OnboardingWindow.swift).
    private static func onboarding(_ step: Onboarding.Step, in model: AppModel) {
        model.close()
        (model.error, model.download, model.downloadLeft) = (nil, nil, nil)
        modelMissing = true
        model.thisMac = ThisMac(memory: 64 << 30, appleSilicon: true, freeDisk: 500_000_000_000)
        (model.spokenLanguages, model.speechModelByHand) = (SpokenLanguages(["sv"]), nil)
        (model.askingPermissions, model.recordingNotNow) = (false, false)
        var facts = RecordGate.fine
        (facts.microphone, facts.callAudio) = (.notAsked, nil)
        model.recordFacts = facts
        (model.summaries, model.summaryDownload) = (.noModel, nil)
        showProjects("", in: model)
        model.onboarding = AppModel.OnboardingRun(steps: Onboarding.steps(summariesReady: false), step: step)
    }

    /// Sample data a person could make in the app: a short Swedish meeting with two speakers, one named.
    /// The sample audio is the test meeting from tools/make-test-audio.sh when it exists.
    private static func show(_ state: String, in model: AppModel) {
        // `AT=… STEP='fresh|record|stop' board.sh S-1-start`: Stop has just opened the recording's file.
        if state == "S-1-start", ProcessInfo.processInfo.environment["APP_SNAPSHOT_STEP"]?.hasSuffix("stop") == true {
            show("S-3-file-ready", in: model)
            model.fileComesIn = true
            return
        }
        model.close()
        model.error = nil
        model.busy = false
        model.transcribing = false
        model.summarizingURL = nil
        model.phase = nil
        // The boards' 12:34, however long the run takes to its picture.
        let recording = ["S-2-recording", "S-2-microphone-only", "S-2-silent", "S-10-small-recording", "S-10-large-recording", "S-12-recording-project", "context-recording"].contains(state)
        recorded = recording && still ? 754 : nil
        silent = ["S-1-silent-microphone", "S-2-silent"].contains(state)
        modelMissing = ["S-3-model-missing", "S-11-sample-waiting"].contains(state)
        quiet = ["S-3-no-speech-found", "S-3-silent-recording"].contains(state)
        // A drag hovers over the start page; the dragged file itself is the system's.
        model.dropping = ["S-3-drop-a-file": .file, "S-3-drop-several-files": .several, "S-3-drop-wrong-file": .wrongType][state]
        model.recordingStarted = recording ? Date.now.addingTimeInterval(-754) : nil
        model.recordingComputerAudio = recording && !["S-2-microphone-only", "S-2-silent"].contains(state)
        model.waitingForPermission = state == "S-2-waiting-for-permission"
        model.testingMicrophone = ["S-1-test-microphone", "S-1-silent-microphone"].contains(state)
        model.editingSettings = state == "S-1-settings"
        model.editingContext = state == "context-recording"
        if model.editingContext { model.context = sampleContext }
        model.recordFacts = recordFacts(state)
        model.heardNoSound = state == "S-1-no-sound"
        model.waitingSample = nil
        model.anonymizing = false
        model.arrived = false
        model.showingPaper = state == "paper"
        model.showingStates = state == "states"
        Snapshot.library = boardLibraries[state]
        model.search = Snapshot.library?.query ?? (state == "library-search" ? "Offert" : "")
        model.shownSearch = model.search
        // The boards record call audio; the argument domain holds snap.sh's switch, which wins over every other.
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments[CallAudio.key] = state.hasPrefix("S-") || state == "call-audio-denied"
        // `S-3-another-language`: English, its usual model and three speakers; snap.sh pins the rest to Swedish.
        let english = state == "S-3-another-language"
        (arguments["language"], arguments["whisperModel"]) = english ? ("en", "whisper-large-v3-turbo") : ("sv", "kb-whisper-large")
        // S47-D5: a new user on a Mac set to English starts where App.swift registers it.
        if state == "start-english-mac" { (arguments["language"], arguments["whisperModel"]) = TranscriptionSettings.defaults(preferredLanguages: ["en-US"]) }
        arguments["vocabulary"] = sampleVocabulary
        // S43-D8: Whisper Large v3, made-up: 42 % downloaded, stopped there (S47-D3), or chosen on a Mac with 4 GB. Every other state has a large made-up Mac.
        if state.hasPrefix("model-") { arguments["whisperModel"] = "whisper-large-v3" }
        model.download = switch state {
        case "model-downloading": ("whisper-large-v3", 0.42, nil)
        case "model-download-failed": ("whisper-large-v3", 0.42, "The network connection was lost.")
        case "S-11-start-downloading", "S-11-sample-waiting": ("kb-whisper-large", 0.42, nil)
        default: nil
        }
        model.downloadLeft = model.download == nil ? nil : 240
        model.thisMac = ThisMac(memory: (state == "model-does-not-fit" ? 4 : 64) << 30, appleSilicon: true, freeDisk: 500_000_000_000)
        model.speakerCount = english ? 3 : 0
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        // `AT=… STEP='fresh|record' board.sh`: Record has just been pressed on the board's start.
        if ProcessInfo.processInfo.environment["APP_SNAPSHOT_STEP"]?.hasSuffix("record") == true, state.hasSuffix("-start") {
            model.recordingStarted = .now
            model.recordingComputerAudio = true
        }
        // The board records while it lists every kind of row, so the list is locked.
        if state == "S-7-every-kind-of-row" { model.recordingStarted = .now }
        // Every state starts with an empty library of its own (Microphone.folder); never remove the owner's.
        if AppModel.folder == Microphone.snapshotLibrary { try? FileManager.default.removeItem(at: AppModel.folder) }
        defer {
            model.refreshLibrary()
            showProjects(state, in: model)
        }
        switch state {
        case "S-7-lid-is-closed":
            model.error = .lidClosed
        case "call-audio-denied":
            model.error = .callAudioRefused
        case "S-7-a-part-is-missing", "S-3-file-ready", "S-10-small-file-ready", "S-10-large-file-ready",
             "S-3-file-settings", "S-3-another-language", "S-3-file-from-finder", "S-3-playing-the-file",
             "S-3-transcribing", "S-10-small-transcribing", "context-empty", "context-filled", "context-locked",
             "S-3-file-unreadable", "S-3-model-missing", "S-3-no-speech-found", "S-3-silent-recording", "model-downloading", "model-download-failed", "model-does-not-fit",
             "S-11-sample-waiting":
            // A board's file is a recording in the library, or one opened from Downloads; its length the boards' 12:34.
            if AppModel.folder == Microphone.snapshotLibrary {
                let finder = ["S-3-file-from-finder", "S-3-file-unreadable"].contains(state)
                let folder = finder ? AppModel.folder.appending(path: "Downloads") : AppModel.folder
                let file = folder.appending(path: state == "S-3-file-from-finder" ? "Intervju 14 november, kundresan från första kontakt till avtal.m4a"
                                                  : finder ? "Intervju 14 november.m4a" : state == "S-11-sample-waiting" ? "Exempelmöte.m4a" : "Recording at 10:12.m4a")
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: audio, to: file)
                model.open(file)
                model.duration = state == "S-11-sample-waiting" ? 30 : 754
                if state == "S-11-sample-waiting" { model.waitingSample = file }
                play(state, in: model)
                if state == "S-3-file-unreadable" { model.error = .unreadable(file) }
            }
            if state == "S-7-a-part-is-missing" { model.error = .whisperMissing }
            if state == "S-3-silent-recording" { model.error = .silent }
            model.turns = []
            model.noSpeech = state == "S-3-no-speech-found"
            // The boards' made-up run: 62 %.
            if ["context-filled", "context-locked"].contains(state) { model.context = sampleContext }
            if ["S-3-transcribing", "S-10-small-transcribing", "context-locked"].contains(state) {
                model.busy = true
                model.transcribing = true
                model.phase = .transcribing(62)
            }
            // `AT=… STEP='fresh|open' board.sh S-3-transcribing`: the run has just given its transcript, which arrives.
            if state == "S-3-transcribing", ProcessInfo.processInfo.environment["APP_SNAPSHOT_STEP"]?.hasSuffix("open") == true {
                (model.busy, model.transcribing, model.phase) = (false, false, nil)
                model.turns = [Turn(speaker: "Alva", start: 0, text: "Hej allihop och välkomna till veckomötet. Vi har två punkter i dag: budgeten och lanseringen i mars."),
                               Turn(speaker: "Speaker 2", start: 11, text: "Tack Alva. Jag kan börja med budgeten. Den är nästan klar, men vi saknar siffrorna från marknadsavdelningen."),
                               Turn(speaker: "Alva", start: 24, text: "Okej. När tror du att du kan skicka den till styrelsen?"),
                               Turn(speaker: "Speaker 2", start: 32, text: "Senast på fredag, om jag får siffrorna i morgon.")]
                model.title = "Veckomöte"
                model.showingSpeakers = true
                model.arrived = true
            }
        case "S-4-transcript", "S-4-starred-only", "S-4-no-starred-turns", "S-4-editing-a-turn", "learn-from-edits", "suggested-fixes", "suggested-fixes-finding", "suggested-fixes-empty", "suggested-fixes-skipped", "S-4-speaker-menu", "S-4-share-menu",
             "S-4-five-speakers", "S-4-eight-speakers", "S-4-speakers-hidden", "S-10-small-transcript", "S-10-large-transcript", "S-10-small-speakers",
             "S-5-no-summary", "S-5-summarizing", "S-5-summary-failed", "summary-no-ollama", "summary-no-model", "summary-ollama-stopped", "S-4-long-meeting", "S-4-long-meeting-scrolled-away",
             "S-4-long-meeting-long-turn", "S-4-long-meeting-summary", "S-4-long-meeting-starred", "S-10-small-long-meeting", "S-10-large-long-meeting",
             "find-in-transcript", "find-no-results", "find-long-meeting":
            // The boards' meeting (`TURNS` in `tool.sh source S-4-transcript logic`), 44 s long, stopped at 0:15, saved and opened again.
            var turns = [
                Turn(speaker: "Speaker 1", start: 0, text: "Hej allihop och välkomna till veckomötet. Vi har två punkter i dag: budgeten och lanseringen i mars."),
                Turn(speaker: "Speaker 2", start: 11, text: "Tack Alva. Jag kan börja med budgeten. Den är nästan klar, men vi saknar siffrorna från marknadsavdelningen."),
                Turn(speaker: "Speaker 1", start: 24, text: "Okej. När tror du att du kan skicka den till styrelsen?"),
                Turn(speaker: "Speaker 2", start: 32, text: "Senast på fredag, om jag får siffrorna i morgon."),
            ]
            // `S-4-five-speakers` and `-eight-speakers`: their own meeting, 96 s (`TURNS` there); the eight's has three more people.
            let many = ["S-4-five-speakers": 5, "S-4-eight-speakers": 8][state]
            if let many {
                let said = [(1, 0, "Hej allihop och välkomna till veckomötet. Vi har två punkter i dag: budgeten och lanseringen i mars."),
                            (2, 11, "Tack Alva. Jag kan börja med budgeten. Den är nästan klar, men vi saknar siffrorna från marknadsavdelningen."),
                            (3, 24, "Dem kan ni få på torsdag."), (1, 29, "Okej. När kan den gå till styrelsen?"), (2, 35, "Senast på fredag."),
                            (4, 40, "Då tar jag lanseringen. Sidan är klar, men vi väntar på bilderna."),
                            (5, 52, "Bilderna kommer i morgon. Två av dem behöver beskäras."), (many == 8 ? 6 : 3, 63, "Kan vi visa sidan för några kunder först?"),
                            (many == 8 ? 7 : 4, 70, "Ja, vi har fyra bokade samtal nästa vecka."), (many == 8 ? 8 : 5, 79, "Jag kan vara med på två av dem."),
                            (1, 86, "Bra. Då hörs vi på fredag.")]
                turns = said.map { Turn(speaker: "Speaker \($0.0)", start: Double($0.1), text: $0.2) }
            }
            if state == "S-4-starred-only" { (turns[1].starred, turns[3].starred) = (true, true) }
            // A made-up name, misheard twice; the owner writes it right in the first turn below.
            if state == "learn-from-edits" {
                turns[0].text = "Hej allihop och välkomna till veckomötet. Vi har två punkter i dag: budgeten och tall mora i mars."
                turns[3].text = "Senast på fredag, om jag får siffrorna från tall mora i morgon."
            }
            // #168: made-up terms misheard; the local model's pairs, as the guard kept them.
            if state == "suggested-fixes" {
                turns[0].text = "Hej allihop och välkomna till veckomötet. Vi har två punkter i dag: budgeten och nordlyckt i mars."
                turns[1].text = "Tack Alva. Jag kan börja med budgeten. Den är nästan klar, men vi saknar siffrorna från gran plattformen."
                turns[3].text = "Senast på fredag, om nordlyckt får siffrorna i morgon."
            }
            let long = state.contains("long-meeting"), title = long ? "Produktråd" : "Veckomöte"
            if long {
                turns = longMeeting.split(separator: "\n").map { line in
                    let part = line.split(separator: " ", maxSplits: 2)
                    return Turn(speaker: "Speaker \(Int(part[0])! + 1)", start: Double(part[1])!, text: String(part[2]))
                }
                for index in [14, 32, 69, 85, 157, 179] { turns[index].starred = true }
            }
            let summary = long ? Self.longSummary
                : "- Budgeten är nästan klar men väntar på siffror från marknadsavdelningen.\n- Speaker 2 skickar budgeten till styrelsen senast fredag."
            let saved = AppModel.folder.appending(path: "\(title).md")
            try? FileManager.default.createDirectory(at: AppModel.folder, withIntermediateDirectories: true)
            try? Transcript.markdown(title: title, language: "Swedish",
                                     recording: FileManager.default.fileExists(atPath: audio.path) ? audio.path : nil, turns: turns,
                                     summary: state.hasPrefix("S-5-") ? "" : summary)
                .write(to: saved, atomically: true, encoding: .utf8)
            model.open(saved)
            // In the library, so Share… and Show in Finder act on it (`S-4-share-menu`); the sidebar shows the board's rows.
            var row = LibraryItem(id: title)
            row.markdown = saved
            library?.unlisted = [row]
            model.refreshLibrary()
            model.names = long ? ["Speaker 1": "Alva", "Speaker 2": "Noor", "Speaker 4": "Sam", "Speaker 5": "Kim"]
                : ["Speaker 1": "Alva", "Speaker 3": "Noor", "Speaker 5": "Sam", "Speaker 6": "Kim", "Speaker 8": "Robin"]
            model.duration = long ? 3852 : many == nil ? 44 : 96
            play(state, in: model)
            model.starredOnly = ["S-4-starred-only", "S-4-no-starred-turns", "S-4-long-meeting-starred"].contains(state)
            model.showingSpeakers = !["S-4-speakers-hidden", "S-10-small-transcript", "S-10-small-long-meeting"].contains(state) && !togglesSpeakers
            if state == "S-5-summarizing" { model.summarizingURL = model.markdownURL }
            if state == "learn-from-edits" {
                model.edit(at: 0, from: turns[0].text, to: turns[0].text.replacingOccurrences(of: "tall mora i mars", with: "Tallmora i mars"),
                           undoManager: nil)
            }
            if let url = model.markdownURL {
                switch state {
                case "suggested-fixes":
                    model.fixes[url] = .found([SuggestedFix(heard: "nordlyckt", term: "Nordlykt", turns: [0, 3]),
                                               SuggestedFix(heard: "gran plattformen", term: "Granplattformen", turns: [1])])
                case "suggested-fixes-finding": model.fixes[url] = .finding(0)
                case "suggested-fixes-empty": model.fixes[url] = .found([])
                case "suggested-fixes-skipped": model.fixes[url] = .skipped(Failure.ollamaStopped(app: true))
                // Every other state shows none, whichever state came before it in this run.
                default: model.fixes[url] = nil
                }
            }
            model.reviewingFixes = ["suggested-fixes", "suggested-fixes-finding", "suggested-fixes-empty"].contains(state)
            // S47-D4: the three reasons a summary cannot be written, each with its fix.
            model.summaryError = ["S-5-summary-failed": Failure.ollamaStopped(app: false), "summary-no-ollama": Failure.ollamaMissing,
                                  "summary-no-model": Failure.summaryModelMissing("gemma4:12b"),
                                  "summary-ollama-stopped": Failure.ollamaStopped(app: true)][state]
            // Find in Transcript: two matches, the second current; none; and a long meeting opened from a library result, at its match.
            switch state {
            case "find-in-transcript":
                model.startFind()
                model.findText = "budgeten"
                model.findStep(1)
            case "find-no-results":
                model.startFind()
                model.findText = "offert"
            case "find-long-meeting": model.find("budgeten")
            default: break
            }
        case "anonymize", "anonymize-finding", "anonymize-check", "anonymize-error", "anonymize-saved", "anonymized":
            // An invented adviser call in the library: five people, a company and a place (not replaced), a genitive and two numbers.
            let turns = [
                Turn(speaker: "Johan", start: 0, text: "Hej och välkommen till Fyrbo, jag heter Johan Lindqvist."),
                Turn(speaker: "Speaker 2", start: 5, text: "Tack. Jag ringer om min mamma Marias försäkring. Mitt personnummer är 850312-1234."),
                Turn(speaker: "Johan", start: 14, text: "Då behöver jag prata med Maria själv, eller med hennes ombud Peter."),
                Turn(speaker: "Speaker 2", start: 21, text: "Peter är min bror. Sara Holm på kontoret i Örebro sa att Peters fullmakt räcker. Han nås på 070-123 45 67."),
                Turn(speaker: "Johan", start: 32, text: "Det stämmer, Holm skickade den i går. Hälsa Inger också."),
            ]
            let summary = "- Kunden ringer om sin mamma Marias försäkring hos Fyrbo.\n- Sara Holm har godkänt Peters fullmakt.\n\n**Åtgärder**\n- Johan Lindqvist skickar underlagen till Inger."
            let original = AppModel.folder.appending(path: "Försäkringssamtal.md")
            try? FileManager.default.createDirectory(at: AppModel.folder, withIntermediateDirectories: true)
            try? Transcript.markdown(title: "Försäkringssamtal", language: "Swedish", turns: turns, summary: summary)
                .write(to: original, atomically: true, encoding: .utf8)
            model.open(original)
            // As the local model groups them; the sheet shows Inger and Örebro kept, Fyrbo replaced as by default.
            let people = Anonymizer.labeled([
                Person(forms: ["Johan Lindqvist", "Johan"]), Person(forms: ["Maria"]), Person(forms: ["Peter"]),
                Person(forms: ["Sara Holm", "Holm"]), Person(forms: ["Inger"], included: state == "anonymized"),
                Person(forms: ["Fyrbo"], kind: .company), Person(forms: ["Örebro"], included: false, kind: .place),
            ], in: model.detectionText)
            let copy = model.prepare(people)
            Snapshot.anonymizedCopy = state == "anonymize-check" ? copy : nil
            Snapshot.searchError = state == "anonymize-error" ? Failure.ollamaStopped(app: false) : nil
            // After a failed search, the speakers.
            Snapshot.people = state == "anonymize-error" ? Anonymizer.labeled(model.knownPeople, in: model.detectionText)
                            : state == "anonymize-finding" ? nil : people
            // A long call's second part of three.
            Snapshot.searchProgress = state == "anonymize-finding" ? .init(done: 1, parts: 3) : nil
            Snapshot.savedCopy = nil
            if state == "anonymize-saved", let copy, model.write(copy) {
                // The copy and the note written to the sample notes folder.
                Snapshot.savedCopy = model.savedCopy
                model.select(model.savedCopy?.id)
            }
            if state != "anonymized" {
                model.anonymizing = true
            } else if let copy {
                _ = model.write(copy)
                model.open(AppModel.folder.appending(path: "Försäkringssamtal (anonymized).md"))
            }
        case "library", "library-search":
            // One invented item in each stage, over two days, under a live recording; the summarized one is selected.
            let folder = AppModel.folder
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let recorded = folder.appending(path: "Projektstart.m4a"), live = folder.appending(path: "Recording 2026-11-08 16.56.00.m4a")
            for url in [recorded, live] where (try? FileManager.default.copyItem(at: audio, to: url)) == nil {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            let turns = [Turn(speaker: "Speaker 1", start: 0, text: "Välkomna. Vi går igenom planen för kvartalet."),
                         Turn(speaker: "Speaker 2", start: 6, text: "Tack. Jag börjar med tidplanen.")]
            let path = FileManager.default.fileExists(atPath: audio.path) ? audio.path : nil
            for (name, summary) in [("Planering Q4", ""), ("Kundintervju", "- Kunden vill ha en enklare tidplan."),
                                    ("Kundintervju (anonymized)", "- Kunden vill ha en enklare tidplan.")] {
                try? Transcript.markdown(title: name.replacingOccurrences(of: AppModel.anonymizedSuffix, with: ""),
                                         language: "Swedish", recording: path, turns: turns, summary: summary)
                    .write(to: folder.appending(path: "\(name).md"), atomically: true, encoding: .utf8)
            }
            let today = Calendar.current.startOfDay(for: .now)
            for (name, hours) in [("Recording 2026-11-08 16.56.00.m4a", 16 + 56.0 / 60), ("Projektstart.m4a", 10.25), ("Planering Q4.md", -9.5),
                                  ("Kundintervju.md", -13.75), ("Kundintervju (anonymized).md", -13.7)] {
                try? FileManager.default.setAttributes([.creationDate: today.addingTimeInterval(hours * 3600)],
                                                       ofItemAtPath: folder.appending(path: name).path)
            }
            if state == "library" {
                // As the library lists it: the temporary folder's URL resolves through /private.
                model.refreshLibrary()
                model.recordingURL = model.library.first { $0.id == live.deletingPathExtension().lastPathComponent }?.audio
                model.recordingStarted = Date.now.addingTimeInterval(-44)
            }
            model.selection = "Kundintervju"
        default:
            break
        }
    }

    private static var sharpest: NSScreen? { NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) }

    /// A board that is not a screen of the app: its own window behind the desktop picture, so that a board taller than the
    /// screen fits, nobody sees it, and the app's window neither moves nor grows.
    private static func sheet(_ state: String) -> NSWindow? {
        let view: AnyView, size: CGSize
        switch state {
        case "foundation": (view, size) = (AnyView(FoundationSheet()), FoundationSheet.size)
        case "kinds": (view, size) = (AnyView(KindsSheet()), KindsSheet.size)
        case "menus": (view, size) = (AnyView(MenusSheet()), MenusSheet.size)
        case "layers": (view, size) = (AnyView(LayersSheet()), LayersSheet.size)
        case "proof": (view, size) = (AnyView(ProofSheet()), ProofSheet.size)
        case "drawings": (view, size) = (AnyView(DrawingsSheet()), DrawingsSheet.size)
        default: return nil
        }
        let window = NSWindow(contentRect: NSRect(origin: sharpest.map { NSPoint(x: $0.frame.minX, y: $0.frame.maxY - size.height) } ?? .zero, size: size), styleMask: state == "layers" ? [.titled, .closable] : .borderless, backing: .buffered, defer: false)
        // Accessibility sees no window behind the desktop.
        if ProcessInfo.processInfo.environment["APP_SNAPSHOT_WALK"] == nil {
            window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            window.ignoresMouseEvents = true
        }
        window.title = state
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.probeWindow(state).themed())
        return window
    }

    /// Puts the cursor in a turn's text, as a click would. The field is found by the turn's text.
    private static func focusTurn(_ index: Int, of model: AppModel) {
        guard let window = mainWindow,
              model.turns.indices.contains(index) else { return }
        let field = window.contentView.flatMap { InPlaceField.field(showing: model.turns[index].text, in: $0) }
        window.makeFirstResponder(field)
        field?.moveToEndOfDocument(nil)
    }

    /// APP_SNAPSHOT_SCROLL=<points a second>, state library-1000: scrolls the library to its end, a step each frame of the display,
    /// and prints the time between frames: a frame later than 1.5 frames is dropped. 0: ten seconds standing still, the baseline.
    /// While `typeTimes` runs: how long the list took to show each search's results, once typing paused.
    private static var listTimes: [Double]?

    /// The list has its new results: lay out and draw the window now and keep the time (`APP_SNAPSHOT_TYPE`).
    static func listDrawn() {
        guard listTimes != nil, let window = mainWindow else { return }
        let start = CACurrentMediaTime()
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        listTimes?.append((CACurrentMediaTime() - start) * 1000)
    }

    /// Types `word` into the search of a thousand 45-minute meetings (about 40 kB of made-up words each; "o" is in every one, "offert"
    /// in every hundredth), 10 keys a second, three times. Prints how long each key takes from the change to a laid out and drawn
    /// window (the field), and how long the list takes to show the results once typing pauses.
    @MainActor static func typeTimes(_ word: String, in model: AppModel) async {
        let words = ["och", "vi", "har", "budgeten", "lanseringen", "marknadsavdelningen", "styrelsen.", "fredag,", "siffrorna", "kunden", "möte", "är"]
        model.library = model.library.enumerated().map { index, item in
            var item = item
            item.spoken = (0..<5500).map { _ in words.randomElement()! }.joined(separator: " ") + (index % 100 == 0 ? " Vi skickar offerten på fredag." : "")
            item.spokenFolded = LibrarySearch.folded(item.spoken)
            item.searchText = item.spokenFolded
            return item
        }
        guard let window = mainWindow else { return }
        var keys: [Double] = []
        listTimes = []
        for _ in 0..<3 {
            for count in 1...word.count {
                let start = CACurrentMediaTime()
                model.search = String(word.prefix(count))
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                keys.append((CACurrentMediaTime() - start) * 1000)
                try? await Task.sleep(for: .milliseconds(100))
            }
            try? await Task.sleep(for: .milliseconds(400))
            model.search = ""
            try? await Task.sleep(for: .milliseconds(400))
        }
        let list = listTimes ?? []
        listTimes = nil
        func line(_ times: [Double]) -> String {
            let sorted = times.sorted()
            return String(format: "median %.2f ms, worst %.2f ms (%@)", sorted[sorted.count / 2], sorted.last!, times.map { String(format: "%.1f", $0) }.joined(separator: " "))
        }
        print("TYPE \(keys.count) keys of \"\(word)\", the field: \(line(keys)); the list after a pause, \(list.count) times: \(line(list))")
        fflush(stdout)
    }

    @MainActor final class ScrollTimer: NSObject {
        private var times: [CFTimeInterval] = [], frame = 0.0, done: CheckedContinuation<Void, Never>?
        private weak var scroller: NSScrollView?
        private let speed: Double
        /// Instead of the scroll: what a frame does, until it returns false.
        private let step: ((Double) -> Bool)?

        init(speed: Double) { (self.speed, step) = (speed, nil) }
        init(step: @escaping (Double) -> Bool) { (speed, self.step) = (0, step) }

        /// The frames dropped.
        @discardableResult
        func run(name: String = "SCROLL", quiet: Bool = false) async -> Int {
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            let window = mainWindow
            scroller = window?.contentView.map(all)?.compactMap { $0 as? NSScrollView }.max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
            guard let view = scroller else { print("SCROLL no scroll view"); return -1 }
            let link = view.displayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            await withCheckedContinuation { done = $0 }
            link.invalidate()
            let gaps = zip(times.dropFirst(), times).map { ($0 - $1) * 1000 }.sorted()
            let dropped = gaps.filter { $0 > frame * 1500 }.count
            guard let worst = gaps.last, !quiet else { return dropped }
            print(String(format: "%@ %d frames of %.1f ms, %d dropped, %d over 25 ms (a 60 Hz frame dropped), median %.2f ms, 99th %.2f ms, worst %.2f ms, to %.0f pt", name,
                         gaps.count, frame * 1000, dropped, gaps.filter { $0 > 25 }.count, gaps[gaps.count / 2], gaps[gaps.count * 99 / 100], worst,
                         view.contentView.bounds.minY))
            fflush(stdout)
            return dropped
        }

        @objc private func tick(_ link: CADisplayLink) {
            guard let view = scroller else { return }
            frame = link.targetTimestamp - link.timestamp
            times.append(link.timestamp)
            if let step {
                if !step(frame) || times.count > 20_000 { done?.resume(); done = nil }
                return
            }
            let end = (view.documentView?.frame.height ?? 0) - view.contentView.bounds.height
            let y = min(end, view.contentView.bounds.minY + speed * frame)
            view.contentView.scroll(to: NSPoint(x: 0, y: y))
            view.reflectScrolledClipView(view.contentView)
            if y >= end || times.count > (speed == 0 ? 1200 : 20_000) { done?.resume(); done = nil }
        }
    }

    private static func capture(to path: String, window: NSWindow? = nil, probes: String = "") {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? mainWindow else {
            print("SNAPSHOT no window")
            return
        }
        // A walk's or timing run's window is active, like a window someone is using. A sheet of kinds has none of the system's.
        if !offscreen, probes.isEmpty {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size, name: probes)
        try? FileManager.default.removeItem(atPath: path)
        if let sharp = sharpest, sharp.backingScaleFactor >= 2 {
            // The window server's own pixels, on a Retina display, behind the desktop: as the boards were shot. The other way sets AppKit's
            // text fields heavier. Needs Screen Recording permission for the app that started this one (your terminal, or Claude).
            if window.screen != sharp {
                window.setFrameOrigin(NSPoint(x: sharp.visibleFrame.minX, y: sharp.visibleFrame.maxY - window.frame.height))
                RunLoop.main.run(until: .now + 0.5)
            }
            // The first capture of a run sometimes misses the window. Try three times.
            for _ in 1...3 {
                let shot = Process()
                shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
                try? shot.run()
                shot.waitUntilExit()
                if FileManager.default.fileExists(atPath: path) { return print("SNAPSHOT \(path)") }
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
        // No Retina display (a 1x one, the lid closed), or no permission: the window draws itself at 2x off screen (`drawOffscreen`).
        // shortcut: AppKit's text fields come out heavier here, so boards with a field fail without a Retina display; upgrade when AppKit lets a drawn field turn font smoothing off.
        // The frame view too, for its corners.
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("SNAPSHOT \(path) (drawn: no Retina display or no Screen Recording permission, AppKit's text fields are set heavier)")
    }
}

/// What is left of Manuscript Soft (DESIGN.md) for the screens not yet rebuilt: the type ramp and the colors. Snapshot state "paper" shows it over the whole window.
struct PaperGallery: View {
    private static let tokens: [(String, Color)] = [
        ("desk", Paper.desk), ("sheet", Paper.sheet), ("rule", Paper.rule), ("ink", Paper.ink), ("ink2", Paper.ink2),
        ("edge", Paper.edge), ("edgeSoft", Paper.edgeSoft),
        ("bluePencil", Paper.bluePencil), ("primary", Paper.primary), ("onPrimary", Paper.onPrimary),
        ("pressWash", Paper.pressWash), ("primaryHover", Paper.primaryHover),
        ("switchOn", Paper.switchOn),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.section) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Manuscript Soft")
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                Text("The parts of the screens not yet rebuilt: warm paper and ink.")
                    .font(.system(size: 14))
                    .foregroundStyle(Paper.ink2)
            }
            .gridProbe("header", area: "paper")
            HStack(alignment: .top, spacing: Space.section) {
                type.frame(width: 312, alignment: .leading)
                    .gridProbe("type", area: "paper", edge: nil)
                colors
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .gridProbe("colors", area: "paper", edge: nil)
            }
            .padding(.bottom, Space.section)
        }
        .padding([.top, .horizontal], Space.section + Space.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Paper.ink)
        .background(Paper.desk)
        .gridArea("paper", inset: Space.section + Space.sm)
    }

    // MARK: Type

    private var type: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            label("Type")
            specimen("Recording timer · Rounded 88 medium, tabular") {
                Text("12:34").font(.system(size: 88, weight: .medium, design: .rounded).monospacedDigit())
            }
            specimen("Labels · Rounded 13 semibold, ink 2") { label("Summary") }
            specimen("Metadata · SF Pro 13, ink 2") {
                Text("44 s · Swedish · 2 speakers").font(.system(size: 13)).foregroundStyle(Paper.ink2)
            }
        }
    }

    private func specimen(_ caption: String, @ViewBuilder _ sample: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            sample()
            Text(caption)
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Paper.ink2)
        }
    }

    // MARK: Color

    private var colors: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            label("Color")
            Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                ForEach(0..<(Self.tokens.count + 1) / 2, id: \.self) { row in
                    GridRow {
                        ForEach([row * 2, row * 2 + 1].filter { $0 < Self.tokens.count }, id: \.self) { index in
                            let (name, color) = Self.tokens[index]
                            HStack(spacing: Space.sm) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(color)
                                    .frame(width: 20, height: 20)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(Paper.ink.opacity(0.12), lineWidth: 1)
                                    }
                                Text(name).font(.system(size: 12, weight: .medium, design: .rounded))
                            }
                        }
                    }
                }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(Paper.ink2)
    }
}

/// Every kind of control (DESIGN.md "Components and states") in rest, hover, pressed, on, focus and disabled, drawn
/// by the real styles with `\.forcedState`. System kinds draw their own hover, press and focus, which a snapshot
/// cannot show. Snapshot state "states" shows it over the whole window.
struct StatesGallery: View {
    private enum Column: String, CaseIterable { case rest = "Rest", hover = "Hover", pressed = "Pressed", on = "Selected or on", focus = "Focus", disabled = "Disabled" }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.section) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Components and states")
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                Text("One style per kind of control. Ink on paper; blue pencil only for links.")
                    .font(.system(size: 14))
                    .foregroundStyle(Paper.ink2)
            }
            .gridProbe("header", area: "states")
            table
                .gridProbe("table", area: "states", edge: nil)
        }
        .padding([.top, .horizontal], Space.section + Space.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Paper.ink)
        .background(Paper.desk)
        .gridArea("states", inset: Space.section + Space.sm)
    }

    private var table: some View {
        Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
            GridRow {
                caption("Kind")
                ForEach(Column.allCases, id: \.self) { caption($0.rawValue) }
            }
            row("Primary") { Button("Done") {}.buttonStyle(.primary) }
            row("Secondary", system: true) { Button("Edit…") {}.secondaryButton() }
            row("Link") {
                Button("0:07") {}.buttonStyle(.textLink).font(.system(size: 11, design: .rounded).monospacedDigit())
            }
            row("Checkbox", on: AnyView(checkbox(true))) { checkbox(false) }
            row("Field, boxed", hover: false, pressed: false) {
                TextField("Name", text: .constant("Alva")).paperField().frame(width: 96)
            }
            row("Switch", system: true, on: AnyView(toggle(true))) { toggle(false) }
            row("Slider", system: true) { Slider(value: .constant(0.4)).controlSize(.small).frame(width: 96) }
        }
    }

    /// One kind across the columns. `system`: the system draws hover, press and focus. Nil `on`: the kind has none.
    private func row(_ kind: String, system: Bool = false, hover: Bool = true, pressed: Bool = true,
                     on: AnyView? = nil, @ViewBuilder _ control: () -> some View) -> some View {
        GridRow {
            Text(kind).font(.system(size: 13, weight: .medium, design: .rounded))
            control()
            cell(system, hover ? AnyView(control().environment(\.forcedState, .hover)) : nil)
            cell(system, pressed ? AnyView(control().environment(\.forcedState, .pressed)) : nil)
            cell(false, on)
            cell(system, AnyView(control().environment(\.forcedState, .focus)))
            control().disabled(true)
        }
        .frame(minHeight: Space.section - Space.xs)
    }

    /// "System" where the system draws the state; empty where the kind has none.
    @ViewBuilder
    private func cell(_ system: Bool, _ view: AnyView?) -> some View {
        if system { caption("System") } else if let view { view } else { Color.clear.frame(width: 0, height: 0) }
    }

    private func checkbox(_ on: Bool) -> some View {
        Toggle("Replace", isOn: .constant(on)).toggleStyle(.paperCheckbox)
    }

    private func toggle(_ on: Bool) -> some View {
        Toggle("Record call audio", isOn: .constant(on)).labelsHidden().paperSwitch()
    }


    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(Paper.ink2)
    }
}
