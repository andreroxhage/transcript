// grid: boards
import SwiftUI
import TranscribeKit

/// The sheet of every kind (board H-foundation). Snapshot state "foundation".
/// APP_SNAPSHOT_STEP with APP_SNAPSHOT_AT: the step of `tool.sh frame` that has just been done.
struct FoundationSheet: View {
    static let size = CGSize(width: 1440, height: 1840)
    private static let step = ProcessInfo.processInfo.environment["APP_SNAPSHOT_STEP"]
    @State private var language = "KB-Whisper Large"
    @State private var model = "KB-Whisper Large (Swedish)"
    @State private var callAudio = step != "toggleCall"
    @State private var starred = false
    @State private var starred3 = true
    @State private var starredOnly = false
    @State private var speakers = true
    @State private var alva = true
    @State private var stockholm = false
    @State private var focused = true
    @State private var spoken = "Swedish"
    @State private var count = "Detect"
    @State private var empty = ""
    @State private var name = "Alva"
    @State private var position = 9.0

    var body: some View {
        ZStack(alignment: .topLeading) {
            Typeset("H · Rounded key, squircles", .title, Instrument.ink)
                .accessibilityAddTraits(.isHeader)
                .place(72, 56)
            Typeset("What you press stands up from the plate. What you fill in, read or watch is cut in. Every corner is one continuous curve.",
                    .sheetNote, Instrument.ink2)
                .place(72, 100)
            Typeset("Light from above", .note, Instrument.ink2)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .place(0, 100, 1368, 16)
            section(144, "Enlarged", "Main key")
            enlarged
            mainKeys
            section(435, "Key", "Small key and symbol key")
            keys
            smallKeys
            section(604, "On and off", "One of several")
            latches
            choices
            section(773, "Check", "Field")
            checks
            fields
            section(934, "Ruler", "Library row")
            rulers
            rows
            section(1155, "Display", "Paper")
            display
            paper
            section(1506, "On top: Settings", "On top: pop-up menu")
            settings
            menu
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Instrument.plate)
    }

    private var enlarged: some View {
        Group {
            cell(72, 213, "At rest", 347.39, forced: moving("+active:.zoom .key")) {
                Button {} label: { KeyLabel("Share") }.buttonStyle(.key(.small.enlarged(3.4)))
            }
            cell(304.97, 213, "Held", 347.39, forced: .pressed) { Button {} label: { KeyLabel("Share") }.buttonStyle(.key(.small.enlarged(3.4))) }
            cell(537.94, 213, "Square", 347.39) {
                Button {} label: { KeyLabel("Play, enlarged", icon: .play, iconSize: 11) }.buttonStyle(.key(.small.enlarged(3.4), square: true))
            }
        }
    }

    private var mainKeys: some View {
        Group {
            let record = Button {} label: { KeyLabel("Record", icon: .record, iconSize: 14) }.buttonStyle(.key(.large, .coral))
            let transcribe = Button {} label: { KeyLabel("Transcribe") }.buttonStyle(.key(.large, .ink))
            cell(748, 213, "Record", 281, forced: moving("+active:.key.l")) { record }
            cell(898.91, 213, "Held", 281, forced: .pressed) { record }
            cell(1049.81, 213, "Stop", 281) {
                Button {} label: { KeyLabel("Stop Recording", icon: .stop, iconSize: 14) }.buttonStyle(.key(.large, .coral))
            }
            cell(748, 319, "Transcribe", 387) { transcribe }
            cell(900.27, 319, "Held", 387, forced: .pressed) { transcribe }
            cell(1052.53, 319, "Focused", 387, forced: .focus) { transcribe }
            cell(1204.8, 319, "Working", 387) { Button {} label: { KeyLabel("Transcribing…") }.buttonStyle(.key(.large)).disabled(true) }
        }
    }

    private var keys: some View {
        Group {
            let share = Button {} label: { KeyLabel("Share", icon: .share) }.buttonStyle(.key())
            cell(72, 504, "Rest", 556, forced: moving("+active:.cells .key:not(.l)")) { share }
            cell(189.81, 504, "Hover", 556, forced: .hover) { share }
            cell(307.63, 504, "Pressed", 556, forced: .pressed) { share }
            cell(425.44, 504, "Focused", 556, forced: .focus) { share }
            cell(543.25, 504, "Disabled", 556) { share.disabled(true) }
        }
    }

    private var smallKeys: some View {
        Group {
            cell(748, 513, "Copy", 556, forced: moving("+active:.cells .key.s")) { Button {} label: { KeyLabel("Copy", icon: .copy) }.buttonStyle(.key(.small)) }
            cell(854.05, 513, "Edit", 556) { Button {} label: { KeyLabel("Edit…") }.buttonStyle(.key(.small)) }
            cell(939.11, 504, "Play", 556) { Button {} label: { KeyLabel("Play", icon: .play) }.buttonStyle(.key(square: true)) }
            cell(999.11, 513, "Small", 556) { Button {} label: { KeyLabel("Play Alva", icon: .play, iconSize: 11) }.buttonStyle(.key(.small, square: true)) }
            cell(1053.89, 504, "Joined", 556) {
                HStack(spacing: 2) {
                    Button {} label: { KeyLabel("MacBook Pro Microphone", icon: .microphone) }.buttonStyle(.key(joined: .trailing))
                    Button {} label: { KeyLabel("Test") }.buttonStyle(.key(joined: .leading))
                }
            }
        }
    }

    private var latches: some View {
        Group {
            cell(72, 673, "Off", 725) { Toggle(isOn: $starred) { KeyLabel("Starred") }.toggleStyle(.latch()) }
            cell(202.19, 673, "On", 725) { Toggle(isOn: $starred3) { KeyLabel("Starred 3") }.toggleStyle(.latch()) }
            cell(344.11, 673, "Try it", 725, forced: moving("toggleCall") ?? moving("toggleCall|toggleCall")) {
                Toggle(isOn: $callAudio) { KeyLabel("Record call audio: \(callAudio ? "On" : "Off")") }.toggleStyle(.latch())
            }
            cell(559.63, 673, "Focused", 725, forced: .focus) { Toggle(isOn: $speakers) { KeyLabel("Speakers") }.toggleStyle(.latch()) }
        }
    }

    private var checks: some View {
        Group {
            cell(72, 844.5, "On", 882) { Toggle(isOn: $alva) { Typeset("Replace Alva", .body, Instrument.ink) } }
            cell(203.59, 844.5, "Off", 882) { Toggle(isOn: $stockholm) { Typeset("Replace Stockholm", .body, Instrument.ink) } }
            cell(373.64, 844.5, "Focused", 882, forced: .focus) { Toggle("Focused", isOn: $focused).labelsHidden().accessibilityLabel("Focused") }
        }
        .toggleStyle(.check)
    }

    private var choices: some View {
        Group {
            cell(748, 673, "Language", 716) { languages("Language") }
            cell(998.31, 673, "Speakers", 716) {
                Choice("Speakers", selection: $count, options: ["Detect", "2", "3", "4", "5"].map { .init($0, $0) }, look: .joined)
            }
        }
    }

    private func languages(_ name: String) -> some View {
        Choice(name, selection: $spoken, options: ["Swedish", "English", "Detect"].map { .init($0, $0) }, look: .joined)
    }

    private var fields: some View {
        Group {
            cell(748, 842, "Empty", 886, wide: 106) { Field("Name of speaker 2", text: $empty, prompt: "Speaker 2") }
            cell(868, 842, "Filled", 886, wide: 106) { Field("Name of speaker 1", text: $name) }
            cell(988, 842, "Focused", 886, wide: 106, forced: .focus) { Field("Name, focused", text: $name) }
            cell(1108, 842, "Not installed", 886, wide: 106) { Field("Model name", text: $name, problem: "Not installed") }
            cell(1228, 842, "Disabled", 886, wide: 106) { Field("Name, disabled", text: $name).disabled(true) }
        }
    }

    private var rulers: some View {
        Group {
            SeekRuler("Position", value: $position, length: 44) { "\(Self.clock($0)) of \(Self.clock(44))" }
                .environment(\.forcedState, moving("+active:.ruler input"))
                .place(72, 1003, 481)
            Typeset(Self.clock(position), .bodyDigits, Instrument.ink2).place(571, 1014)
            ProgressRuler("Progress", value: 0.62).place(72, 1053, 481)
            Typeset("62 %", .bodyDigits, Instrument.ink2).place(571, 1064)
            // Only this sheet has a strip of its own; the screens draw a speaker's lane (S15).
            Canvas { context, size in
                for x in stride(from: 0, to: size.width, by: 5) {
                    let tick = CGRect(x: x, y: 3, width: 1.5, height: 8), part = tick.intersection(CGRect(x: 0, y: 0, width: 0.44 * size.width, height: size.height)) // grid: ok the board's ticks
                    context.fill(Path(tick), with: .color(Instrument.track))
                    if !part.isNull { context.fill(Path(part), with: .color(Instrument.one)) }
                }
            }
            .accessibilityHidden(true)
            .place(72, 1108, 120, 14)
            Typeset("Talks 44 %", .note, Instrument.ink2).place(206, 1107)
        }
    }

    private static func clock(_ seconds: Double) -> String { String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60) }

    private var rows: some View {
        Group {
            cell(748, 1003, "Rest", 1065, wide: 190) { row() }
            cell(952, 1003, "Hover", 1065, wide: 190, forced: .hover) { row() }
            cell(1156, 1003, "Selected", 1065, wide: 190) { row(chosen: true) }
        }
        .environment(\.appearsActive, true)
    }

    private func row(chosen: Bool = false) -> some View {
        LibraryCard(icon: .transcript, title: "Intervju 3", detail: "10:30 · 52 min", status: " · Anonymized", chosen: chosen) {}
    }

    private var display: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(Instrument.gc).accessibilityHidden(true).place(24, 27, 8, 8)
            Typeset("Recording", .label, Instrument.gc).place(40, 22)
            Typeset("12:34", .sheetNumber, Instrument.gi).place(19, 48)
            Typeset("MacBook Pro Microphone", .bodyDigits, Instrument.gd).place(24, 148)
            let second = SampleVoice.second
            WavesView(mic: SampleVoice.loudness(at: second, from: 0, to: 6), call: SampleVoice.loudness(at: second, from: 4.2, to: 9.6), time: second, gap: 4)
                .place(0, 140, 620, 110)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opening(.display)
        .place(72, 1224, 620, 250)
    }

    private var paper: some View {
        ZStack(alignment: .topLeading) {
            Typeset("Transcript", .label, Instrument.ink2).accessibilityAddTraits(.isHeader).place(32, 34.5)
            Toggle(isOn: $starredOnly) { KeyLabel("Starred") }.toggleStyle(.latch(.small)).place(489.81, 28)
            turn(77, "Alva", Instrument.one, "0:00", "Hej allihop och välkomna till veckomötet. Vi har två punkter i dag.")
            turn(127, "Speaker 2", Instrument.two, "0:07", "Tack Alva. Jag kan börja med budgeten. Den är nästan klar.", now: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opening(.paper)
        .place(748, 1224, 620, 250)
    }

    @ViewBuilder private func turn(_ y: CGFloat, _ who: String, _ ink: Color, _ time: String, _ said: String, now: Bool = false) -> some View {
        Typeset(who, .label, ink).place(32, y)
        Button {} label: { Typeset(time, .time, Instrument.blue) }.buttonStyle(.printedLink).place(32, y + 19.75)
        Typeset(said, .said, Instrument.ink)
            .padding(.horizontal, 5) // grid: ok the board's inset
            .background { if now { RoundedRectangle(cornerRadius: 7, style: .circular).fill(Instrument.hi) } } // grid: ok the board's corner
            .place(124, y)
    }

    private var settings: some View {
        ZStack(alignment: .topLeading) {
            Typeset("Language", .body, Instrument.ink2).place(20, 26.5)
            languages("Language in Settings").place(193.69, 20)
            Typeset("Model", .body, Instrument.ink2).place(20, 71.5)
            KeyPicker("Model", selection: $model, options: ["KB-Whisper Large (Swedish)", "Whisper Large v3"].map { .init($0, $0) }, size: .small)
                .place(192.09, 65)
            Typeset("Vocabulary", .body, Instrument.ink2).place(20, 116.5)
            Typeset("3 terms", .body, Instrument.ink).place(302.41, 116.5)
            Button {} label: { KeyLabel("Edit…") }.buttonStyle(.key(.small)).accessibilityLabel("Edit… Vocabulary").place(358.94, 110)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .slab(.over)
        .place(72, 1575, 440, 166)
    }

    @ViewBuilder private var menu: some View {
        KeyPicker("Model in the menu", selection: $language, options: ["KB-Whisper Large", "Whisper Large v3", "KB-Whisper Small"].map { .init($0, $0) })
            .environment(\.forcedState, .pressed)
            .place(748, 1575)
        MenuBody(lines: [.init("KB-Whisper Large", checked: true), .init("Whisper Large v3", checked: false), .init("KB-Whisper Small", checked: false)], lit: 1, width: 236)
        .place(942.3, 1575)
    }

    private func moving(_ step: String) -> ForcedState? { step == Self.step ? .moving : nil }

    /// A kind in one state, and the word under it.
    @ViewBuilder private func cell(_ x: CGFloat, _ y: CGFloat, _ caption: String, _ captionY: CGFloat, wide: CGFloat? = nil, forced: ForcedState? = nil,
                                   @ViewBuilder _ control: () -> some View) -> some View {
        control().environment(\.forcedState, forced).place(x, y, wide)
        Typeset(caption, .note, Instrument.ink2).place(x, captionY)
    }

    @ViewBuilder private func section(_ y: CGFloat, _ left: String, _ right: String) -> some View {
        Instrument.line.place(72, y, 1296, 1)
        Instrument.lip.place(72, y + 1, 1296, 1)
        Typeset(left, .emptyTitle, Instrument.ink).accessibilityAddTraits(.isHeader).place(72, y + 31)
        Typeset(right, .emptyTitle, Instrument.ink).accessibilityAddTraits(.isHeader).place(748, y + 31)
    }
}

/// The kinds whose screen boards are newer than H-foundation (board P-kinds, made of the screen boards' own markup). Snapshot state "kinds".
struct KindsSheet: View {
    static let size = CGSize(width: 1280, height: 980)
    private static let step = ProcessInfo.processInfo.environment["APP_SNAPSHOT_STEP"]
    @State private var who = "Detect"
    @State private var tab = "General"
    @State private var person = "Maria Svensson"
    @State private var language = "Swedish"
    @State private var model = "KB-Whisper Large (Swedish)"
    @State private var search = ""
    @State private var found = "Offert"
    @State private var position = 22.0
    @State private var off = false
    @State private var on = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            display
            choices
            fields
            rulers
            printed
            rows
            bodies
            edges
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Instrument.plate)
        .environment(\.appearsActive, true)
    }

    private var display: some View {
        ZStack(alignment: .topLeading) {
            ProgressRuler("Progress", value: 0.62).place(28, 34, 680)
            ZStack(alignment: .topLeading) {
                Typeset("Language", .body, Instrument.ink2).place(16, 16)
                KeyPicker("Language", selection: $language, options: ["Swedish", "English"].map { .init($0, $0) }, fill: .leading).place(16, 42, 394)
                Typeset("Model", .body, Instrument.ink2).place(430, 16)
                KeyPicker("Model", selection: $model, options: ["KB-Whisper Large (Swedish)", "Whisper Large v3 Turbo"].map { .init($0, $0) }, fill: .leading).place(430, 42, 266)
                Typeset("Speakers", .body, Instrument.ink2).place(16, 100)
                speakers("Speakers", moving("+active:.f4-r .f4-off")).place(16, 126, 394)
                Typeset("Vocabulary", .body, Instrument.ink2).place(430, 100)
                Typeset("3 terms", .body, Instrument.ink).place(430, 137)
                Button {} label: { KeyLabel("Edit…") }.buttonStyle(.key(.small)).accessibilityLabel("Edit Vocabulary").place(634.94, 130.5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .slab(.panel)
            .place(12, 100, 712, 188)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opening(.display)
        .place(24, 24, 736, 300)
    }

    private func speakers(_ name: String, _ forced: ForcedState?) -> some View {
        Choice(name, selection: $who, options: (["Detect"] + (1 ... 8).map(String.init)).map { .init($0, $0) }, look: .track(first: 72))
            .environment(\.forcedState, forced)
    }

    private var choices: some View {
        Group {
            tabs("Settings", nil).place(784, 24)
            tabs("Settings, focused", .focus).place(784, 84)
            tabs("Settings, hover", .hover).place(784, 144)
            tabs("Settings, pressed", .pressed).place(784, 204)
            people("Whose name is it?", nil).place(784, 266)
            people("Whose name is it? Focused", .focus).place(784, 313)
            speakers("Speakers, hover", .hover).place(784, 360, 394)
            speakers("Speakers, pressed", .pressed).place(784, 412, 394)
            speakers("Speakers, focused", .focus).place(784, 464, 394)
        }
    }

    private func tabs(_ name: String, _ forced: ForcedState?) -> some View {
        Choice(name, selection: $tab, options: [.init("General", "General", icon: .settings), .init("Vocabulary", "Vocabulary", icon: .vocabulary)], look: .tabs)
            .environment(\.forcedState, forced)
    }

    private func people(_ name: String, _ forced: ForcedState?) -> some View {
        Choice(name, selection: $person, options: ["Maria Svensson", "Lars Svensson", "Neither"].map { .init($0, $0) }, look: .joined)
            .environment(\.forcedState, forced)
    }

    private var fields: some View {
        Group {
            Field("Search transcripts", text: $search, prompt: "Search transcripts", icon: .search).place(24, 348, 214)
            Field("Search, hover", text: $search, prompt: "Search transcripts", icon: .search).environment(\.forcedState, .hover).place(24, 392, 214)
            Field("Search, focused", text: $found, prompt: "Search transcripts", icon: .search).environment(\.forcedState, .focus).place(24, 436, 214)
            Field("Search, waiting", text: $search, prompt: "Search transcripts", icon: .search).disabled(true).place(24, 480, 214)
        }
    }

    private var rulers: some View {
        Group {
            ruler("Position", moving("+active:.ruler input")).place(262, 348, 300)
            ruler("Position, focused", .focus).place(262, 400, 300)
            ruler("Position, held", .pressed).place(262, 452, 300)
        }
    }

    private func ruler(_ name: String, _ forced: ForcedState?) -> some View {
        SeekRuler(name, value: $position, length: 44) { "\(Int($0)) of 44 seconds" }.environment(\.forcedState, forced)
    }

    private var printed: some View {
        Group {
            copy("Copy", nil).place(586, 348)
            copy("Copy, hover", .hover).place(686, 348)
            copy("Copy, focused", .focus).place(586, 392)
            Group {
                Toggle(isOn: $off) { KeyLabel("Starred") }.place(586, 436)
                Toggle(isOn: $on) { KeyLabel("Starred") }.place(686, 436)
                Toggle(isOn: $off) { KeyLabel("Starred") }.environment(\.forcedState, .hover).place(586, 480)
                Toggle(isOn: $on) { KeyLabel("Starred") }.environment(\.forcedState, .focus).place(686, 480)
            }
            .toggleStyle(.printed)
            time(nil).place(262, 506)
            time(.hover).place(322, 506)
            time(.focus).place(382, 506)
            Button {} label: { Typeset("Show All", .body, Instrument.blue) }.buttonStyle(.printedLink).place(442, 505)
            star($off, nil).place(24, 528)
            star($off, .hover).place(60, 528)
            star($on, nil).place(96, 528)
            star($off, .focus).place(132, 528)
        }
    }

    private func copy(_ name: String, _ forced: ForcedState?) -> some View {
        Button {} label: { KeyLabel("Copy", icon: .copy) }.buttonStyle(.printed()).accessibilityLabel(name).environment(\.forcedState, forced)
    }

    private func time(_ forced: ForcedState?) -> some View {
        Button {} label: { Typeset("0:07", .time, Instrument.blue) }.buttonStyle(.printedLink).environment(\.forcedState, forced)
    }

    private func star(_ on: Binding<Bool>, _ forced: ForcedState?) -> some View {
        Toggle("Star Turn", isOn: on).toggleStyle(.star(shown: true)).accessibilityLabel("Star Turn").environment(\.forcedState, forced)
    }

    private var rows: some View {
        Group {
            row().place(24, 576)
            row().environment(\.forcedState, .hover).place(24, 632)
            row().environment(\.forcedState, .pressed).place(24, 688)
            row(chosen: true).place(24, 744)
            row(chosen: true).environment(\.forcedState, .focus).place(24, 800)
            row(menuOpen: true).place(262, 576)
            row(chosen: true).environment(\.appearsActive, false).place(262, 632)
            LibraryCard(icon: .recording, title: "Recording 14.30", detail: "", status: "Recording", live: true) {}.disabled(true).place(262, 688, 214)
            long(chosen: false).disabled(true).place(262, 744, 214)
            long(chosen: true).place(262, 800, 214)
        }
    }

    private func row(_ title: String = "Planering Q4", chosen: Bool = false, menuOpen: Bool = false, width: CGFloat = 214) -> some View {
        LibraryCard(icon: .transcript, title: title, detail: "14:30 · 44 min", status: " · Transcribed", chosen: chosen, menuOpen: menuOpen) {}.frame(width: width)
    }

    private func long(chosen: Bool) -> some View {
        LibraryCard(icon: .waveform, title: "Intervju med kommunikationsavdelningen", detail: "Yesterday · 1 h 12 min", status: " · Anonymized", chosen: chosen) {}
    }

    private var bodies: some View {
        Group {
            ZStack(alignment: .topLeading) {
                Typeset("Speakers", .bodyTitle, Instrument.ink).accessibilityAddTraits(.isHeader).place(18, 18)
                Groove().place(0, 53, 320)
                Typeset("0:44", .body, Instrument.ink).place(18, 74.5)
                Button {} label: { KeyLabel("Transcribe Again…") }.buttonStyle(.key(.small)).place(161.03, 68)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .slab(.machine)
            .place(500, 576, 320, 125)
            ZStack(alignment: .topLeading) {
                Typeset("Move to Trash?", .panelTitle, Instrument.ink).accessibilityAddTraits(.isHeader).place(24, 24)
                Typeset("The recording and its transcript move to the Trash.", .body, Instrument.ink).place(24, 64)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .slab(.alert)
            .place(500, 748, 380, 113)
        }
    }

    private var edges: some View {
        Group {
            ZStack(alignment: .topLeading) {
                Typeset("Hej allihop", .said, Instrument.ink)
                    .place(24, 40)
                    .frame(width: 150, height: 240, alignment: .topLeading) // grid: ok a part of the board
                    .paper()
                    .place(196, 0)
                PaperCast().place(346, 0, nil, 240)
                PlateEdge(shades: Instrument.bedShade).place(196, 240, 168, 80)
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        ForEach(["Planering Q4", "Veckomöte", "Intervju 3", "Kundintervju", "Offert"], id: \.self) { row($0, width: 180) }
                    }
                    .place(8, 15)
                    ListLabel("Today")
                }
                .frame(width: 196, height: 240, alignment: .topLeading)
                .fadesOut()
                .frame(height: 320, alignment: .top)
                .background(alignment: .bottom) { PlateEdge(shades: Instrument.footShade).frame(height: 80) }
                .background { PlateEdge(shades: Instrument.sideShade, lip: false) }
            }
            .frame(width: 364, height: 320, alignment: .topLeading)
            .clipped()
            .place(892, 576)
            ListEdge().place(500, 916, 320)
            Typeset("Names", .body, Instrument.ink).place(540, 926)
        }
    }

    private func moving(_ step: String) -> ForcedState? { step == Self.step ? .moving : nil }
}

/// The own menus, sheets and alerts (board P-menus, made of the screen boards' own markup). Snapshot state "menus".
struct MenusSheet: View {
    static let size = CGSize(width: 1120, height: 800)
    @State private var open = true
    @State private var language = "Swedish"
    @State private var model = "KB-Whisper Large (Swedish)"
    @State private var who = "Detect"

    var body: some View {
        ZStack(alignment: .topLeading) {
            MenuBody(lines: [.init("Alva"), .init("Speaker 2"), .separator, .init("New Speaker")], lit: 0).place(40, 40)
            MenuBody(lines: Self.share).place(270, 40)
            MenuBody(lines: [.init("Show in Finder"), .separator, .init("Move to Trash")], lit: 2).place(500, 40)
            MenuBody(lines: [.init("Maria Svensson", detail: "Person A"), .init("Lars", detail: "Person B")], lit: 1, width: 236).place(730, 40)
            presented.place(40, 320, 480, 240)
            dialog("Move to Trash?", keys: [.cancel(), .init("Move to Trash", .ink)]).place(560, 320)
            DialogBody(width: 360, keys: [.init("OK", .ink)]) {
                AlertWords(title: "whisper-cli is missing", message: "Download the app again, or install it with `brew\u{00A0}install\u{00A0}whisper.cpp`.")
            }
            .place(40, 590)
            DialogBody(width: 360, keys: [.init("OK", .ink)]) {
                AlertWords(title: "The recording is silent",
                           message: "Test the microphone (File > Test Microphone…) and check that \(AppInfo.name) is on in System Settings > Privacy & Security > Microphone.")
            }
            .place(440, 590)
            settings.place(700, 160)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Instrument.plate)
        .environment(\.appearsActive, true)
    }

    static let share: [MenuLine] = [.init("Copy Transcript"), .init("Copy Highlights", off: true), .init("Copy Summary"), .separator,
                                    .init("Share…"), .init("Save a Copy…"), .init("Anonymize…"), .init("Show in Finder")]

    /// A real one, on its scrim.
    private var presented: some View {
        Color.clear
            .ownAlert("\(AppInfo.name) can’t read the audio in “Intervju 14 november.m4a”", isOpen: $open, "Convert it to M4A or WAV, then try again.")
            .overlaysHere()
    }

    private func dialog(_ title: String, keys: [DialogKey]) -> some View {
        DialogBody(width: 380, keys: keys) {
            VStack(alignment: .leading, spacing: 4) {
                Typeset(title, .panelTitle, Instrument.ink).accessibilityAddTraits(.isHeader)
                Typeset("The recording and its transcript move to the Trash.", .lead, Instrument.ink2)
            }
        }
    }

    private var settings: some View {
        DialogBody(kind: .over, width: 380, keys: []) {
            line("Language") { KeyPicker("Language", selection: $language, options: [.init("Swedish", "Swedish")], size: .small) }
            line("Model") { KeyPicker("Model", selection: $model, options: [.init("KB-Whisper Large (Swedish)", "KB-Whisper Large (Swedish)")], size: .small) }
        }
    }

    private func line(_ name: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack {
            Typeset(name, .body, Instrument.ink2)
            Spacer()
            control()
        }
    }
}

/// What tools/walk.swift opens, reads and closes by keyboard: a menu, a dialog and an alert over a page of kinds. Snapshot state "layers".
/// Also onboarding's kinds (V5), which no 1:1 sheet has yet: the choice of several and the mini key.
struct LayersSheet: View {
    static let size = CGSize(width: 720, height: 600)
    @State private var menu = false
    @State private var dialog = false
    @State private var alert = false
    @State private var inner = false
    @State private var text = ""
    @State private var name = ""
    @State private var who = "Detect"
    @State private var model = "Large"
    @State private var position = 22.0
    @State private var starred = false
    @State private var spoken: Set<String> = ["sv", "en"]
    /// What was done, for the walk.
    @State private var did: [String] = []

    var body: some View {
        page
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Instrument.plate)
            .ownDialog("Add Speaker", isOpen: $dialog, width: 380, keys: [.cancel { did.append("Cancel") }, .init("Add", .ink) { did.append("Add") }]) { adding }
            .ownAlert("Move to Trash?", isOpen: $alert, "The recording moves to the Trash.",
                      keys: [.cancel { did.append("Keep") }, .init("Move to Trash", .ink) { did.append("Trash") }])
            .overlaysHere()
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Button { did.append("Before") } label: { KeyLabel("Before") }.buttonStyle(.key())
                Button { menu = true } label: { KeyLabel("Share", icon: .share) }.buttonStyle(.key())
                    .ownMenu("Share Transcript", isOpen: $menu, lines, at: MenuPlace(opener: .bottomLeading, menu: .topLeading, x: 0, y: 8))
                Button { dialog = true } label: { KeyLabel("Add Speaker…") }.buttonStyle(.key()).opens($dialog)
                Button { alert = true } label: { KeyLabel("Trash…") }.buttonStyle(.key()).opens($alert)
            }
            Field("Behind", text: $text, prompt: "Behind")
            Choice("Speakers", selection: $who, options: ["Detect", "1", "2"].map { .init($0, $0) }, look: .track(first: 72)).frame(width: 240)
            KeyPicker("Model", selection: $model, options: [.init("Large", "Large")])
            SeekRuler("Position", value: $position, length: 44) { "\(Int($0)) of 44 seconds" }.frame(width: 300)
            Toggle(isOn: $starred) { KeyLabel("Starred") }.toggleStyle(.latch())
            HStack(alignment: .top, spacing: 24) {
                Choices("Languages in your meetings", selection: $spoken, options: [
                    .init("Swedish", "sv"), .init("English", "en"), .init("Norwegian", "no"), .init("Danish", "da"), .init("Finnish", "fi"),
                    .init("German", "de"), .init("Other", "other"),
                ])
                .frame(width: 360, alignment: .leading)
                HStack(spacing: 2) {
                    Typeset("KB-Whisper Large", .label, Instrument.ink)
                    Button { did.append("About") } label: { Typeset("i", .group, Instrument.ink2) }
                        .buttonStyle(.key(.mini, square: true))
                        .accessibilityLabel("About KB-Whisper Large")
                }
            }
            Typeset("Done: " + did.joined(separator: " "), .body, Instrument.ink)
        }
        .padding(40)
    }

    private var lines: [MenuLine] {
        MenusSheet.share.map { line in
            MenuLine(line.name, off: line.off) {
                did.append(line.name)
                if line.name == "Anonymize…" { dialog = true }
            }
        }
    }

    @ViewBuilder private var adding: some View {
        Typeset("Add Speaker", .panelTitle, Instrument.ink).accessibilityAddTraits(.isHeader)
        Field("Name of the speaker", text: $name, prompt: "Speaker")
        Button { inner = true } label: { KeyLabel("More…") }.buttonStyle(.key(.small)).opens($inner)
            .ownAlert("More", isOpen: $inner, "An alert over a dialog.", keys: [.init("OK", .ink) { did.append("OK") }])
    }
}

/// What tools/board.sh --selftest checks itself with (board P-proof). Snapshot state "proof".
struct ProofSheet: View {
    static let size = CGSize(width: 640, height: 420)
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Typeset("Veckomöte, Åsa", .title, Instrument.ink)
                .place(24, 20)
            Typeset("What you press stands up from the plate. What you fill in, read or watch is cut in.", .sheetNote, Instrument.ink2)
                .place(24, 64)
            Typeset("Record call audio: On", .key, Instrument.ink)
                .place(24, 92)
            Typeset("Hej allihop och välkomna till veckomötet. Vi har två punkter i dag: budgeten och lanseringen i mars.", .said, Instrument.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .place(24, 122, 300, 72)
            Typeset("0:07 · Talks 44 %", .time, Instrument.blue)
                .place(24, 206)
            Typeset("Share", .key, Instrument.disabledInk)
                .place(24, 232)
            Typeset("12:34", .sheetNumber, Instrument.ink)
                .place(24, 270)
            Instrument.line.place(24, 390, 592, 1)
            Instrument.lamp.place(364, 104, 56, 56)
            Rectangle().fill(Instrument.face).place(444, 104, 56, 56)
            cap(radius: 11.8).place(364, 180, 94, 36)
            cap(radius: 15.7).place(482, 180, 134, 50)
            RoundedRectangle(cornerRadius: 14.4, style: .continuous).strokeBorder(Instrument.blue, lineWidth: Instrument.ringWidth).place(482, 250, 134, 58) // grid: ok the board's 22 / 1.528
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Instrument.plate)
    }

    private func cap(radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Instrument.face)
            .strokeBorder(Instrument.rim, lineWidth: Instrument.rimWidth[scheme])
    }
}

/// The drawings (board P-drawings, made of the boards' own code and markup): waves, grille, call strip, file discs, speaker discs, lanes and a
/// long meeting's ruler, each at the boards' second. Snapshot state "drawings".
struct DrawingsSheet: View {
    static let size = CGSize(width: 1280, height: 1524)
    private static let second = SampleVoice.second, later = SampleVoice.second + 3

    var body: some View {
        ZStack(alignment: .topLeading) {
            display(736, 300) { waves(736, at: Self.second) }.place(24, 24, 736, 300)
            display(472, 300) { waves(472, at: Self.later) }.place(784, 24, 472, 300)
            display(480, 258) {
                GrilleView(past: []).place(24, 20)
                GrilleView(past: Self.past(Grille.step, Grille.reach, 0, 6)).place(262, 20)
            }
            .place(24, 348, 480, 258)
            display(308, 110) {
                CallStripView(past: []).place(24, 20)
                CallStripView(past: Self.past(CallStrip.step, CallStrip.count, 4.2, 9.6)).place(24, 60)
            }
            .place(528, 348, 308, 110)
            display(308, 128) {
                LaneView(turns: Self.meeting, length: 44, speaker: 0, label: "When Alva speaks").place(24, 20, 200, 10)
                LaneView(turns: Self.meeting, length: 44, speaker: 1, label: "When Speaker 2 speaks").place(24, 40, 200, 10)
                LaneView(turns: Self.long, length: 3852, speaker: 0, label: "When Alva speaks, long").place(24, 64, 120, 18)
                LaneView(turns: Self.long, length: 3852, speaker: 3, label: "When Sam speaks, long").place(164, 64, 120, 18)
            }
            .place(528, 478, 308, 128)
            MinuteTicks(length: 3852, played: 0.6).place(860, 348, 396)
            FileDiscView(disc: Self.file, done: 1, turn: .zero, label: "Recording, 0:00 of 12:00").place(24, 630, 560, 560)
            FileDiscView(disc: Self.file, done: 0.62, turn: .degrees(0.62 * 360), label: "How far the transcription is, 62 %").place(608, 630, 560, 560)
            SpeakerDiscView(disc: SpeakerDisc(turns: Self.meeting, length: 44), turn: .zero, label: "Recording, 0:00 of 0:44").place(24, 1214, 286, 286)
            SpeakerDiscView(disc: SpeakerDisc(turns: Self.eight, length: 96), turn: .zero, label: "Recording, 0:00 of 1:36").place(334, 1214, 286, 286)
            SpeakerDiscView(disc: SpeakerDisc(turns: Self.long, length: 3852), turn: .zero, label: "Recording, 0:00 of 1:04:12").place(644, 1214, 286, 286)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Instrument.plate)
    }

    private func display(_ width: CGFloat, _ height: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        ZStack(alignment: .topLeading) { content() }
            .frame(width: width, height: height, alignment: .topLeading)
            .opening(.display)
    }

    private func waves(_ width: CGFloat, at time: Double) -> some View {
        WavesView(mic: SampleVoice.loudness(at: time, from: 0, to: 6), call: SampleVoice.loudness(at: time, from: 4.2, to: 9.6), time: time)
            .place(0, 40, width, 260)
    }

    /// The made-up voice as a history keeps it: [v] is v steps before the later second.
    private static func past(_ step: Double, _ count: Int, _ from: Double, _ to: Double) -> [Double] {
        (0..<count).map { SampleVoice.loudness(at: later - Double($0) * step, from: from, to: to) }
    }

    /// The file's voice on the boards (`paint` in S-1-start): 130 of its units a turn, with their ripple. Also the file's disc in snapshots.
    static let file = FileDisc(size: 542, outer: { f in
        max(SampleVoice.loudness(at: f * 130, from: 0, to: 6), 0.8 * SampleVoice.loudness(at: f * 130 * 1.31, from: 5, to: 9)) * SampleVoice.ripple(f)
    }, inner: { f in
        max(SampleVoice.loudness(at: f * 130, from: 4.2, to: 9.6), 0.7 * SampleVoice.loudness(at: f * 130 * 1.17, from: 1, to: 4)) * SampleVoice.ripple(f)
    })

    /// The boards' TURNS: S-4-transcript, S-4-eight-speakers, S-4-long-meeting.
    private static let meeting: [(start: Double, speaker: Int)] = [(0, 0), (11, 1), (24, 0), (32, 1)]
    private static let eight: [(start: Double, speaker: Int)] = [(0, 0), (11, 1), (24, 2), (29, 0), (35, 1), (40, 3), (52, 4), (63, 5), (70, 6), (79, 7), (86, 0)]
    private static let long: [(start: Double, speaker: Int)] = {
        let pairs: [Int] = [
        0, 0, 9, 3, 16, 0, 30, 2, 54, 4, 61, 3, 99, 2, 103, 3, 110, 1, 126, 2, 130, 0, 154, 1, 158, 3, 174, 2, 192, 3, 212, 0, 223, 2, 261, 1, 265, 0, 272, 1,
        310, 0, 380, 3, 450, 4, 461, 0, 531, 4, 555, 0, 566, 4, 577, 0, 588, 1, 592, 0, 662, 1, 686, 0, 736, 4, 756, 4, 767, 2, 771, 3, 809, 4, 879, 3, 903,
        1, 973, 0, 984, 1, 988, 3, 1026, 1, 1042, 4, 1058, 1, 1062, 0, 1066, 1, 1104, 3, 1120, 1, 1158, 2, 1182, 3, 1186, 2, 1202, 1, 1209, 2, 1279, 1, 1286,
        3, 1293, 4, 1297, 3, 1304, 4, 1315, 1, 1331, 0, 1355, 4, 1393, 1, 1450, 0, 1458, 1, 1512, 1, 1576, 1, 1625, 1, 1688, 1, 1731, 1, 1752, 3, 1757, 1,
        1766, 4, 1774, 1, 1783, 4, 1797, 3, 1804, 1, 1815, 4, 1831, 0, 1858, 3, 1868, 0, 1873, 2, 1886, 1, 1899, 4, 1904, 1, 1907, 0, 1913, 3, 1924, 2, 1930,
        4, 1934, 1, 1941, 0, 1944, 2, 1951, 0, 1962, 3, 1970, 0, 1974, 1, 1983, 2, 1997, 0, 2035, 2, 2073, 4, 2097, 3, 2108, 4, 2119, 2, 2123, 3, 2139, 0,
        2177, 1, 2181, 2, 2205, 1, 2221, 2, 2237, 0, 2275, 2, 2282, 0, 2298, 1, 2322, 0, 2326, 3, 2350, 2, 2366, 1, 2404, 2, 2420, 4, 2424, 2, 2440, 1, 2456,
        2, 2472, 0, 2542, 2, 2566, 4, 2577, 2, 2581, 3, 2585, 0, 2609, 2, 2647, 0, 2717, 3, 2755, 0, 2793, 1, 2809, 3, 2813, 4, 2830, 4, 2841, 2, 2853, 0,
        2856, 2, 2869, 1, 2881, 3, 2890, 4, 2899, 0, 2907, 3, 2921, 1, 2929, 0, 2932, 3, 2940, 4, 2946, 3, 2953, 0, 2967, 1, 3005, 4, 3029, 0, 3099, 4, 3103,
        0, 3107, 3, 3114, 1, 3121, 1, 3130, 2, 3134, 3, 3150, 2, 3220, 1, 3227, 0, 3234, 3, 3272, 0, 3283, 3, 3294, 2, 3364, 1, 3371, 3, 3375, 0, 3391, 1,
        3398, 3, 3409, 1, 3420, 2, 3431, 4, 3435, 3, 3439, 0, 3477, 3, 3481, 1, 3498, 0, 3551, 3, 3567, 2, 3591, 1, 3602, 2, 3618, 1, 3634, 3, 3641, 2, 3657,
        4, 3727, 0, 3797, 3
        ]
        return stride(from: 0, to: pairs.count, by: 2).map { (Double(pairs[$0]), pairs[$0 + 1]) }
    }()
}

private extension View {
    /// The board's own place, in points from the sheet's top left.
    func place(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat? = nil, _ height: CGFloat? = nil) -> some View {
        frame(width: width, height: height).offset(x: x, y: y) // grid: ok a board is not on the 4 pt grid
    }
}

/// Every token as mac/tools/tokens.py reads it: what SwiftUI resolves, light and dark, in the words it makes of the boards' CSS.
extension Instrument {
    private static var colors: [String: Color] {
        [
            "plate": plate, "ink": ink, "ink2": ink2, "quiet": quiet, "sheet": sheet, "blue": blue, "hi": hi, "one": one,
            "two": two, "s": s, "lip": lip, "line": line, "edge": edge, "lampOff": lampOff, "lamp": lamp, "ready": ready, "haze": haze, "tick": tick,
            "tickLip": tickLip, "track": track, "onInk": onInk, "onCo": onCo, "veil": veil, "gi": gi, "gd": gd, "gc": gc,
            "gb": gb, "gt": gt, "pe": pe, "ps": ps, "lip2": lip2, "dl": dl, "perf": perf, "hole": hole, "holeLip": holeLip,
            "warn": warn, "mh": mh, "ml": ml, "y1": y1, "y2": y2, "y3": y3, "y4": y4, "disabledInk": disabledInk,
            "disabledEdge": disabledEdge, "idle": idle, "hover": hover, "hoverTrack": hoverTrack, "pressRow": pressRow,
            "pressTab": pressTab, "codeFill": codeFill, "separator": separator, "scrim": scrim, "wellFill": wellFill,
            "glassLine": glassLine, "trayFill": trayFill, "grooveLine": grooveLine, "discPin": discPin, "discMinute": discMinute,
            "labelLine": labelLine, "grilleRim": grilleRim, "grilleHole": grilleHole, "stripOff": stripOff, "laneOff": laneOff,
            "discRead": discRead, "micWell": micWell, "micLampOff": micLampOff, "micScrewSlot": micScrewSlot, "micCable": micCable,
            "micCableLight": micCableLight, "micCableShade": micCableShade, "pairPill": pairPill, "pairNotch": pairNotch,
            "ticketPaper": ticketPaper, "ticketMark": ticketMark
        ].merging([("c", c), ("g", g), ("k", k)].flatMap { name, inks in inks.enumerated().map { ("\(name)\($0)", $1) } }) { $1 }
    }
    private static var paints: [String: Paint] {
        [
            "face": face, "faceHover": faceHover, "faceDown": faceDown, "wall": wall, "rim": rim, "rimDown": rimDown,
            "inkFace": inkFace, "inkHover": inkHover, "inkDown": inkDown, "inkWall": inkWall, "inkRim": inkRim, "coFace": coFace,
            "coHover": coHover, "coDown": coDown, "coWall": coWall, "coRim": coRim, "overFace": overFace, "bodyFace": bodyFace,
            "glass": glass, "slot": slot, "disc": disc, "discInk": discInk, "discSheen": discSheen, "kraft": kraft, "mc": mc,
            "mt": mt, "openRim": openRim, "groove": groove, "settingsGroove": settingsGroove, "cast": cast, "arm": arm,
            "deckArm": deckArm, "armBase": armBase, "micPlug": micPlug, "micRing": micRing, "micKnobCap": micKnobCap, "micScrew": micScrew,
            "pairDisc": pairDisc, "ticketTop": ticketTop
        ]
    }
    private static var shadows: [String: Shades] {
        [
            "bevel": bevel, "bevelDown": bevelDown, "ground": ground, "groundSunk": groundSunk, "inkBevel": inkBevel,
            "inkBevelDown": inkBevelDown, "coBevel": coBevel, "coBevelDown": coBevelDown, "lbk": lbk, "fieldInset": fieldInset,
            "editInset": editInset, "openInset": openInset, "glassInset": glassInset, "overBevel": overBevel,
            "bodyBevel": bodyBevel, "groundOver": groundOver, "groundBody": groundBody, "groundPanel": groundPanel,
            "wellShade": wellShade, "discShade": discShade, "armShade": armShade, "armDrop": armDrop, "deckArmDrop": deckArmDrop,
            "armBaseShade": armBaseShade, "paperShade": paperShade, "bedShade": bedShade, "sideShade": sideShade,
            "footShade": footShade, "trayShade": trayShade, "tipShade": tipShade, "micDrop": micDrop, "micHeadShade": micHeadShade,
            "micMeshShade": micMeshShade, "micSheenShade": micSheenShade, "micBandShade": micBandShade, "micLampShade": micLampShade,
            "micKnobShade": micKnobShade, "micKnobCapShade": micKnobCapShade, "micEdge": micEdge, "micNutShade": micNutShade,
            "micSlotShade": micSlotShade, "micScrewShade": micScrewShade, "pairPhoneShade": pairPhoneShade, "pairGlassShade": pairGlassShade,
            "pairMacShade": pairMacShade, "pairScreenShade": pairScreenShade, "pairPageShade": pairPageShade, "pairDiscShade": pairDiscShade,
            "pairKeyboardShade": pairKeyboardShade, "ticketSlotShade": ticketSlotShade, "ticketShade": ticketShade
        ]
    }
    private static var layers: [String: Layers] {
        ["micMesh": micMesh, "micSheen": micSheen, "micBarrel": micBarrel, "micKnob": micKnob, "micNut": micNut, "pairKeyboard": pairKeyboard]
    }
    private static var moves: [String: Move] {
        [
            "keyDown": .keyDown, "keyUp": .keyUp, "lamp": .lamp, "rise": .rise, "arm": .arm, "drawingIn": .drawingIn, "discGrow": .discGrow,
            "panelIn": .panelIn, "printIn": .printIn, "follow": .follow, "paperIn": .paperIn, "textIn": .textIn, "machineIn": .machineIn,
            "speakers": .speakers, "spin": .spin, "dashes": .dashes,
        ]
    }
    private static var styles: [String: TypeStyle] {
        [
            "title": .title, "titleTape": .titleTape, "displayTitle": .displayTitle, "panelTitle": .panelTitle, "bodyTitle": .bodyTitle,
            "bodyTitleCount": .bodyTitleCount, "emptyTitle": .emptyTitle, "number(736)": .number(display: 736),
            "number(480)": .number(display: 480), "number(875)": .number(display: 875), "sheetNumber": .sheetNumber, "dropTitle": .dropTitle,
            "machineNumber": .machineNumber, "key": .key, "keyDigits": .keyDigits, "keyLarge": .keyLarge,
            "keyOn": .keyOn, "keySmallWindow": .keySmallWindow, "menuTape": .menuTape, "printed": .printed,
            "printedSmallWindow": .printedSmallWindow, "time": .time, "share": .share, "label": .label,
            "group": .group, "new": .new, "tape": .tape, "tapeKept": .tapeKept,
            "tapeKey": .tapeKey, "fileKind": .fileKind, "fileCount": .fileCount, "body": .body, "bodyDigits": .bodyDigits, "lead": .lead,
            "said": .said, "recording": .recording, "summary": .summary, "note": .note, "sheetNote": .sheetNote,
            "caption": .caption, "fileName": .fileName, "code": .code, "row": .row, "rowChosen": .rowChosen, "rowFound": .rowFound,
            "rowDetail": .rowDetail, "rowDetailFound": .rowDetailFound, "minute": .minute,
        ]
    }

    static func writeTokens(to path: String) {
        var out: [String: [String: String]] = [:]
        for scheme in [ColorScheme.light, .dark] {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            func words(_ color: Color) -> String {
                let ink = color.resolve(in: environment)
                return ink.opacity == 0 ? "0 0 0 0" : ([ink.red, ink.green, ink.blue].map { number((Double($0) * 255).rounded()) } + [number(Double(ink.opacity))]).joined(separator: " ")
            }
            func words(_ stops: [Gradient.Stop]) -> String { stops.map { " | \(words($0.color)) at \(number($0.location))" }.joined() }
            func words(_ fill: Paint.Fill) -> String {
                switch fill {
                case .flat(let color): words(color)
                case .line(let angle, let stops): "line \(number(angle))" + words(stops)
                case .round(let stops): "round" + words(stops)
                case .turn(let from, let stops): "cone \(number(from))" + words(stops)
                }
            }
            func words(_ paint: Paint) -> String { words(scheme == .dark ? paint.dark : paint.light) }
            func words(_ layers: Layers) -> String {
                (scheme == .dark ? layers.dark : layers.light).map { layer in
                    switch layer {
                    case .paint(let fill): words(fill)
                    case .ellipse(let size, let relative, let at, let stops):
                        "ellipse " + [size.width, size.height].map { number($0) + (relative ? "" : "px") }.joined(separator: " ")
                            + " at \(number(at.x)) \(number(at.y))" + words(stops)
                    case .stripes(let period, let stops): "stripes 90 \(number(period))" + words(stops)
                    case .spokes(let period, let stops): "spokes \(number(period))" + words(stops)
                    }
                }
                .joined(separator: " + ")
            }
            func words(_ shades: Shades) -> String {
                shades[scheme].map { "\($0.kind) " + [$0.x, $0.y, $0.blur, $0.spread].map { number($0) }.joined(separator: " ") + " " + words($0.color) }
                    .joined(separator: ", ")
            }
            var tokens = colors.mapValues { words($0) }
            tokens.merge(paints.mapValues { words($0) }) { $1 }
            tokens.merge(shadows.mapValues { words($0) }) { $1 }
            tokens.merge(layers.mapValues { words($0) }) { $1 }
            tokens.merge(["rimWidth": rimWidth[scheme], "rimDownWidth": rimDownWidth, "badWidth": badWidth, "ringWidth": ringWidth,
                          "ringKey": ringKey, "ringField": ringField].mapValues { number($0) }) { $1 }
            tokens.merge(["ui": word(ui), "rd": word(rd)]) { $1 }
            out[scheme == .dark ? "dark" : "light"] = tokens
        }
        out["moves"] = moves.mapValues { move in
            let (x1, y1, x2, y2) = move.curve.controls
            return [move.ms, move.delay, x1, y1, x2, y2].map { number($0) }.joined(separator: " ") + (move.loops ? " loops" : "")
                + (move.animation(reduceMotion: true) == nil ? " at once" : " stays")
        }
        out["moves"]?["frame"] = number(Move.frame)
        out["keys"] = ["regular": KeySize.regular, "large": .large, "small": .small, "check": .check]
            .mapValues { [$0.cap, $0.travel, $0.corner, $0.inset].map { number($0) }.joined(separator: " ") }
        out["types"] = styles.mapValues {
            "\(number($0.size))/\(number($0.line)) \($0.weight) \($0.mono ? "mono" : word(ui)) \(number($0.tracking))"
                + ($0.tabular ? " tabular" : "")
        }
        try? JSONEncoder().encode(out).write(to: URL(fileURLWithPath: path))
    }

    private static func word(_ design: NSFontDescriptor.SystemDesign) -> String {
        design == .default ? "default" : design.rawValue
    }
    private static func number(_ value: Double) -> String { String(format: "%g", (value * 10000).rounded() / 10000 + 0) }
}
