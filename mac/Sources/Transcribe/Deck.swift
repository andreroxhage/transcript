// grid: boards
import SwiftUI
import TranscribeKit

/// The start and recording screens (boards `S-1-start`, `S-2-recording`): the display, sized by SPEC.md "Window sizes". The microphone
/// beside it stands over both pages (`MicrophoneStand`), so it can rise when Record swaps them.
struct Deck: View {
    @Environment(AppModel.self) private var model
    /// Nil: ready to record.
    let started: Date?
    /// The first call-audio recording, before the owner answers the macOS prompt (`S-2-waiting-for-permission`).
    var waiting = false

    var body: some View {
        GeometryReader { proxy in
            let stage = StageSize(width: proxy.size.width, height: proxy.size.height)
            Group {
                if let dropping = model.dropping, started == nil, !waiting {
                    DropDisplay(dropping: dropping)
                } else {
                    RecorderDisplay(started: started, waiting: waiting, width: stage.display, numberTop: stage.small ? 96 : 150)
                }
            }
                .frame(width: stage.display, height: stage.displayHeight)
                .padding([.leading, .top], 20)
        }
        // The plate, not the old screens' desk.
        .background(Instrument.plate)
    }
}

/// The microphone beside the display, 0.74 k large, its base 19 above the key row (`.mic` on `S-1-start` and `S-10-*-start`). Recording,
/// it stands up; its strip shows while call audio is on.
struct MicrophoneStand: View {
    @Environment(AppModel.self) private var model
    @AppStorage(CallAudio.key) private var computerAudio = true

    var body: some View {
        GeometryReader { proxy in
            let stage = StageSize(width: proxy.size.width, height: proxy.size.height)
            // To three places, as the boards write it (`scale(0.974)`): the exact one stands the base 0.3 pt lower on `S-10-large-start`.
            let scale = (740 * stage.scale).rounded() / 1000
            let recording = model.recordingStarted != nil
            MicrophonePicture(on: recording, scale: scale,
                              origin: CGPoint(x: stage.besideMiddle - MicrophonePicture.anchor.x * scale, y: stage.height - 19 - MicrophonePicture.anchor.y * scale),
                              since: model.recordingStarted, call: recording ? model.recordingComputerAudio : computerAudio)
        }
        .allowsHitTesting(false)
    }
}

/// What the display says while a drag hovers over the window (boards `S-3-drop-*`): in a blue ring, that one file opens; or why it does not.
/// The dragged file and the pointer are the system's.
private struct DropDisplay: View {
    let dropping: Dropping

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Typeset(dropping == .file ? "Drop to open" : dropping == .several ? "One file at a time" : "Not audio or video", .dropTitle, Instrument.gi)
                .lineLimit(1)
                // No board for a Small window: there the longest title shrinks to the display's width.
                .minimumScaleFactor(0.6)
                .padding(.leading, -4) // grid: ok the board's `.f4-d`
                .accessibilityAddTraits(.isHeader)
            if dropping == .wrongType {
                Typeset("Drop M4A, MP3, WAV, AIFF, CAF, MP4, MOV or M4V.", .bodyDigits, Instrument.gd)
            }
        }
        .padding(.top, 84) // grid: ok the board's title
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opening(.display)
        .overlay {
            if dropping == .file { DropRing().fill(Instrument.gb, style: FillStyle(eoFill: true)).accessibilityHidden(true) }
        }
        .clipped()
    }
}

/// The board's `.f4-ring`, 4 pt inside the display's edge, in CSS's own curves: on this bright line SwiftUI's continuous corner shows.
nonisolated private struct DropRing: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Self.squircle(rect, turn: 30)
        path.addPath(Self.squircle(rect.insetBy(dx: 4, dy: 4), turn: 26))
        return path
    }

    /// The boards' `shape()`: each corner a curve from `turn` before it to `turn` after it, its handles 0.178 of that from the corner.
    private static func squircle(_ r: CGRect, turn t: CGFloat) -> Path {
        let k = t * 0.178
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY + t))
        path.addCurve(to: CGPoint(x: r.minX + t, y: r.minY), control1: CGPoint(x: r.minX, y: r.minY + k), control2: CGPoint(x: r.minX + k, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - t, y: r.minY))
        path.addCurve(to: CGPoint(x: r.maxX, y: r.minY + t), control1: CGPoint(x: r.maxX - k, y: r.minY), control2: CGPoint(x: r.maxX, y: r.minY + k))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - t))
        path.addCurve(to: CGPoint(x: r.maxX - t, y: r.maxY), control1: CGPoint(x: r.maxX, y: r.maxY - k), control2: CGPoint(x: r.maxX - k, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX + t, y: r.maxY))
        path.addCurve(to: CGPoint(x: r.minX, y: r.maxY - t), control1: CGPoint(x: r.minX + k, y: r.maxY), control2: CGPoint(x: r.minX, y: r.maxY - k))
        path.closeSubpath()
        return path
    }
}

/// Status and its lamp, the settings, the time, and under it "Everything stays on this Mac." or where the sound comes from.
private struct RecorderDisplay: View {
    @Environment(AppModel.self) private var model
    let started: Date?
    let waiting: Bool
    let width: CGFloat
    let numberTop: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    lamp(started == nil ? Instrument.gt : Instrument.gc)
                    // Waiting, the board's status says nothing: the title does.
                    let store = ProjectStore.shared
                    if started == nil, !waiting, store.unavailable {
                        Typeset("Can’t save to \(store.current.name)", .bodyDigits, Instrument.gd)
                    } else if started == nil, !waiting {
                        Typeset((model.onboarding == nil ? model.downloadWord : nil) ?? "Ready", .bodyDigits, Instrument.gd)
                    } else if started != nil {
                        Typeset("Recording", .label, Instrument.gc)
                        // Where it goes, once there is more than one place (S56).
                        if store.projects.list.count > 1 { Typeset("· \(store.current.name)", .bodyDigits, Instrument.gd) }
                    }
                }
                Spacer(minLength: 0)
                SettingsLine()
            }
            .frame(height: 18)
            if let started {
                // Read each second; the first can read as silence while the microphone starts.
                TimelineView(.periodic(from: started, by: 1)) { context in
                    if Snapshot.voice == nil ? context.date.timeIntervalSince(started) >= 1 && Microphone.isSilent(Microphone.shared.level) : Snapshot.silent {
                        MicrophoneSilence(style: .note, color: Instrument.gc)
                            .padding(.top, 54) // grid: ok the board's place, 78 from the display's top
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                if let started {
                    // Ticks with the recording's own second, and reads the levels anew for VoiceOver.
                    TimelineView(.periodic(from: started, by: 1)) { context in
                        VStack(alignment: .leading, spacing: 6) {
                            number(Format.clock(Snapshot.recorded ?? context.date.timeIntervalSince(started)), Instrument.gi)
                            sources
                        }
                    }
                    .accessibilityAddTraits(.updatesFrequently)
                } else if waiting {
                    Typeset("Waiting for permission", .displayTitle, Instrument.gi)
                        .accessibilityAddTraits(.isHeader)
                    Typeset("Choose Allow in the macOS prompt.", .bodyDigits, Instrument.gd)
                        .padding(.top, -2) // grid: ok the board's 4 under the title
                } else {
                    let store = ProjectStore.shared
                    number("0:00", Instrument.idle)
                    Typeset(store.unavailable ? Failure.projectGone(store.current.name).recoverySuggestion ?? "" : "Everything stays on this Mac.",
                            .bodyDigits, Instrument.gd)
                }
            }
            .padding(.top, (waiting ? numberTop + 40 : numberTop) - 24) // grid: ok the board's title, 190 from the display's top
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .bottom) {
            if let started { waves(since: started) }
        }
        .opening(.display)
        // The board's display is `overflow: hidden`: that cuts off its own lip under the bottom edge too.
        .clipped()
    }

    /// The board's `.wv`: 260 high along the bottom, its lower corners the display's.
    private func waves(since started: Date) -> some View {
        LiveWaves(start: started, call: model.recordingComputerAudio)
            .frame(height: 260) // grid: ok the board's wave
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 19.6, bottomTrailingRadius: 19.6, style: .continuous)) // grid: ok R 30
    }

    private func lamp(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
    }

    private func number(_ time: String, _ color: Color) -> some View {
        Typeset(time, .number(display: width), color)
            .lineLimit(1)
            .padding(.leading, numberTop == 150 ? -9 : -6)
    }

    /// The microphone, and the call when it is recorded too, each with its wave's color.
    private var sources: some View {
        let microphone = Microphone.shared.deviceName
        // The board's call is in an inline `sc-if`: with it the row is a line of 21, the microphone centered in it and the call 3 lower.
        let call = model.recordingComputerAudio
        return HStack(alignment: .top, spacing: 16) {
            HStack(spacing: 8) {
                lamp(Instrument.gc)
                Typeset(microphone.isEmpty ? "Microphone" : microphone, .bodyDigits, Instrument.gd)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(microphone)
            }
            .frame(height: call ? 21 : nil) // grid: ok the board's line
            .accessibilityElement(children: .combine)
            .accessibilityValue(Microphone.shared.level.map { "\(Int($0)) decibels" } ?? "")
            if call {
                HStack(spacing: 8) {
                    lamp(Instrument.gb)
                    Typeset("Call audio", .bodyDigits, Instrument.gd).fixedSize()
                }
                .padding(.top, 3) // grid: ok the board's line
                .accessibilityElement(children: .combine)
                .accessibilityValue(Microphone.shared.computerLevel.map { "\(Int($0)) decibels" } ?? "")
            }
        }
    }
}

/// A file before its transcript (boards `S-3-file-ready`, `S-3-file-from-finder`, `S-10-*-file-ready`): its title, length and the time
/// the run takes on the display, and the settings for the run on the panel lying in it. While it runs (`S-3-transcribing`,
/// `S-10-small-transcribing`): the phase, the percent and its ruler, and the settings printed.
struct FileDeck: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { proxy in
            let stage = StageSize(width: proxy.size.width, height: proxy.size.height)
            Group {
                // A drop opens another file in this one's place.
                if let dropping = model.dropping, !model.transcribing {
                    DropDisplay(dropping: dropping)
                } else {
                    FileDisplay(width: stage.display, small: stage.small)
                }
            }
                .frame(width: stage.display, height: stage.displayHeight)
                .padding([.leading, .top], 20)
        }
        .background(Instrument.plate)
    }
}

private struct FileDisplay: View {
    @Environment(AppModel.self) private var model
    let width: CGFloat
    let small: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let phase = model.transcribing ? model.phase ?? .starting : nil
        ZStack(alignment: .topLeading) {
            HStack(spacing: 8) {
                if phase == nil, model.noSpeech {
                    GlyphImage(.warning).foregroundStyle(Instrument.gi).accessibilityHidden(true)
                    Typeset("No speech found", .body, Instrument.gi)
                } else {
                    Circle().fill(Instrument.gt).frame(width: 8, height: 8).accessibilityHidden(true)
                    Typeset(phase?.word ?? (waits ? model.downloadWord : nil) ?? "Ready to transcribe", .bodyDigits, Instrument.gd)
                }
            }
            .frame(height: 18)
            Typeset(model.title, .displayTitle, Instrument.gi)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(model.title)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, (small ? 56 : 88) - 24) // grid: ok SPEC.md "Window sizes": the title
            VStack(alignment: .leading, spacing: 6) {
                // Running, the percent once whisper tells it; until then the file's length, unlit.
                if let percent = phase?.fraction.map({ Int(($0 * 100).rounded()) }) {
                    Typeset("\(percent) %", .number(display: width), Instrument.gi)
                        .lineLimit(1)
                        .padding(.leading, small ? -6 : -9)
                } else {
                    Typeset(Format.clock(model.duration ?? 0), .number(display: width), phase == nil ? Instrument.gi : Instrument.idle)
                        .lineLimit(1)
                        .padding(.leading, small ? -6 : -9)
                        .accessibilityLabel(Format.length(model.duration ?? 0))
                }
                Typeset(line, .bodyDigits, Instrument.gd)
                if let phase {
                    ProgressRuler("Progress", value: phase.fraction)
                        .padding(.top, 12) // grid: ok the board's 18 under the estimate
                }
            }
            .padding(.top, (small ? 96 : 150) - 24) // grid: ok SPEC.md "Window sizes": the number
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            // Transcribe prints the choices at once; Cancel brings the panel back up.
            if phase == nil {
                FileSettings(small: small)
                    .padding(12) // grid: ok the board's panel in the display
                    // One layer that fades, as CSS's opacity: SwiftUI fades each layer, and a key's cap showed through its wall.
                    .compositingGroup()
                    .arriving(.panelIn, y: 22, fades: true, on: model.fileComesIn)
                    .transition(.identity)
            } else {
                PrintedSettings(small: small)
                    .transition(.asymmetric(insertion: .opacity.animation(Move.printIn.animation(reduceMotion: reduceMotion)), removal: .identity))
            }
        }
        .opening(.display)
        .clipped()
    }

    /// The sample waits for the model's download (S48 G4).
    private var waits: Bool { model.waitingSample != nil && model.waitingSample == model.file }

    /// Where a file from elsewhere is ("M4A in Downloads"), and how long the run takes: a twelfth of the file, at least 10 s.

    private var line: String {
        if waits { return "Starts when the model is in" }
        if model.preparing { return "This replaces the transcript, the speaker names, the stars and the summary." }
        // While the alert says the file can't be read, no estimate (`S-3-file-unreadable`).
        let unreadable = model.file.map { model.error?.failureReason == Failure.unreadable($0).failureReason } ?? false
        let takes = unreadable ? nil : model.duration.map { "Takes about \(Format.length(max(10, $0 / 12)))" }
        guard let file = model.file, file.deletingLastPathComponent().resolvingSymlinksInPath() != AppModel.folder.resolvingSymlinksInPath() else {
            return takes ?? ""
        }
        let source = "\(file.pathExtension.uppercased()) in \(FileManager.default.displayName(atPath: file.deletingLastPathComponent().path))"
        return [source, takes].compactMap(\.self).joined(separator: " · ")
    }
}

/// The settings' two columns, on the display before and while it runs.
private func settingsColumns(small: Bool) -> [GridItem] {
    small ? [GridItem(.flexible(), spacing: 16, alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)] // grid: ok the board's columns
        : [GridItem(.flexible(), spacing: 20, alignment: .topLeading), GridItem(.fixed(266), alignment: .topLeading)] // grid: ok the board's columns
}

/// The running transcription's settings, printed on the display (`.f4-f`), under a line. Small: 13 pt, cut at the column's end.
private struct PrintedSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage("language") private var language = "sv"
    @AppStorage("whisperModel") private var whisperModel = "kb-whisper-large"
    @AppStorage("vocabulary") private var vocabulary = ""
    let small: Bool

    var body: some View {
        let terms = Vocabulary.terms(from: vocabulary).count
        LazyVGrid(columns: settingsColumns(small: small), spacing: small ? 10 : 18) { // grid: ok the board's rows
            cell("Language", Language.title(language))
            cell("Model", Format.model(whisperModel))
            cell("Speakers", model.speakerCount == 0 ? "Detect" : "\(model.speakerCount)")
            cell("Vocabulary", Format.terms(terms))
        }
        .overlay(alignment: .top) {
            Instrument.glassLine.frame(height: 1).offset(y: small ? -16 : -24) // grid: ok the board's line over the choices
        }
        .padding(.horizontal, 28) // grid: ok the board's `.f4-f`
        .padding(.bottom, small ? 22 : 33) // grid: ok the board's `.f4-f`
    }

    private func cell(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Typeset(name, .body, Instrument.gd)
            Typeset(value, small ? .printedSmallWindow : .printed, Instrument.gi)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The panel with the next run's settings (`.f4-p`): Language, Model, Speakers and the vocabulary's count. The same settings as the start
/// page's dialog. Small: two equal columns, Speakers as a pop-up.
private struct FileSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @AppStorage("language") private var language = "sv"
    @AppStorage("whisperModel") private var whisperModel = "kb-whisper-large"
    @AppStorage("vocabulary") private var vocabulary = ""
    let small: Bool

    var body: some View {
        @Bindable var model = model
        let terms = Vocabulary.terms(from: vocabulary).count
        // Small: the board's pop-ups set their words on a 36 pt line.
        let pop = small ? { var size = KeySize.regular; size.type = .keySmallWindow; return size }() : .regular
        let note = model.note(whisperModel)
        let warns = switch note { case nil, .downloading?: false; default: true }
        VStack(alignment: .leading, spacing: 16) { // grid: ok the board's `.f4-w`
            LazyVGrid(columns: settingsColumns(small: small), spacing: small ? 14 : 18) { // grid: ok the board's rows
                cell("Language") {
                    KeyPicker("Language", selection: $language, options: Language.codes.map { .init(Language.title($0), $0) }, size: pop, fill: .leading)
                        // So what runs is what the settings say: KB-Whisper for Swedish, the general model for the rest (S40-D3).
                        .onChange(of: language) { whisperModel = TranscriptionSettings.usualModel(language: language) }
                }
                cell("Model") {
                    KeyPicker("Model", selection: Binding { whisperModel } set: { whisperModel = $0; model.fetchModel($0) }, options: model.modelOptions(chosen: whisperModel), size: pop, icon: warns ? .warning : nil,
                              fill: .leading)
                }
                cell("Speakers") {
                    let options = [(name: "Detect", value: 0)] + (1...8).map { (name: "\($0)", value: $0) }
                    if small {
                        KeyPicker("Speakers", selection: $model.speakerCount, options: options.map { .init($0.name, $0.value) }, size: pop, fill: .leading)
                    } else {
                        Choice("Speakers", selection: $model.speakerCount, options: options.map { .init($0.name, $0.value) }, look: .track(first: 72))
                    }
                }
                cell("Vocabulary") {
                    HStack(spacing: 0) {
                        Typeset(Format.terms(terms), .body, Instrument.ink)
                        Spacer(minLength: 8)
                        Button {
                            model.settingsTab = .vocabulary
                            openSettings()
                        } label: { KeyLabel("Edit…") }
                            .buttonStyle(.key(.small))
                            .accessibilityLabel("Edit Vocabulary")
                    }
                    .frame(height: 40) // grid: ok the board's `.f4-v`
                }
            }
            // Shown before Transcribe, which waits for the model (`S-3-model-missing`).
            // A waiting sample's display says it already while the download runs (S48 G4); a stopped one shows here with its fix.
            if let note, model.waitingSample != model.file || model.downloadWord == nil { ModelWarning(model: whisperModel, note: note) }
        }
        .padding([.horizontal, .top], 16) // grid: ok the board's `.f4-p`
        .padding(.bottom, 22) // grid: ok the board's `.f4-p`, its wall in it
        .slab(.panel)
        .accessibilityLabel("Transcription settings")
        // A model put in its folder from Finder shows when the owner comes back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshModels()
        }
    }

    private func cell(_ name: String, @ViewBuilder control: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // The control carries the same name for VoiceOver.
            Typeset(name, .body, Instrument.ink2).accessibilityHidden(true)
            control()
        }
    }
}

/// Why the chosen model cannot transcribe yet, and the way on (`.f4-w`): its download and Cancel, a failed download and Try Again, a model
/// too large for this Mac, or the model that is gone and its folder in Finder.
private struct ModelWarning: View {
    @Environment(AppModel.self) private var app
    let model: String
    let note: AppModel.ModelNote

    var body: some View {
        let title = Format.model(model)
        HStack(alignment: .top, spacing: 8) { // grid: ok the board's `.f4-w`
            switch note {
            case .downloading(let done):
                Typeset("Downloading \(title)… \(Int(done * 100)) %", .bodyDigits, Instrument.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { app.cancelDownload() } label: { KeyLabel("Cancel") }
                    .buttonStyle(.key(.small))
                    .accessibilityLabel("Cancel Download")
            case .failed(let reason):
                warning("\(title) did not download. \(reason)")
                Button { app.fetchModel(model) } label: { KeyLabel("Try Again") }
                    .buttonStyle(.key(.small))
                    .accessibilityLabel("Try Again, download \(title)")
            case .doesNotFit(let reason):
                warning(Failure.doesNotFit(title, reason).recoverySuggestion ?? "")
            case .missing:
                let failure = Failure.modelMissing(model)
                warning("\(failure.failureReason ?? ""). \(failure.recoverySuggestion ?? "")")
                Button {
                    try? FileManager.default.createDirectory(at: Engine.modelsDir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(Engine.modelsDir)
                } label: { KeyLabel("Show in Finder") }
                    .buttonStyle(.key(.small))
                    .accessibilityLabel("Show in Finder, Whisper models")
            }
        }
        .foregroundStyle(Instrument.warn)
    }

    @ViewBuilder
    private func warning(_ text: String) -> some View {
        GlyphImage(.warning)
            .padding(.top, 1) // grid: ok the board's `.f4-w svg`
            .accessibilityHidden(true)
        CodeWords(text: text, style: .body, color: Instrument.warn, code: Instrument.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The file's disc beside the display, 0.47 k large, in its well with its ticks, and the arm on its base (`.deck .plat` on
/// `S-3-file-ready` and `S-10-*-file-ready`), drawn in the board's own numbers and scaled. The file's loudness is read off the main
/// thread when it opens; its dots grow in when it arrives. A picture, never pressed.
struct FileStand: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var disc = Self.silent
    // Snapshots show the boards' made-up voice, grown.
    @State private var grown = Snapshot.voice == nil ? 0.0 : 1

    var body: some View {
        GeometryReader { proxy in
            let stage = StageSize(width: proxy.size.width, height: proxy.size.height)
            // To three places, as the boards write it (`scale(0.359)`).
            let scale = (470 * stage.scale).rounded() / 1000
            let (x, y) = (stage.besideMiddle - 742 * scale, stage.discMiddle - 340 * scale)
            // Ticks and arm are placed in their drawing, as a view's place is rounded to the pixel and its picture scaled.
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    context.translateBy(x: x, y: y)
                    context.scaleBy(x: scale, y: scale)
                    Self.ticks(context)
                }
                // Snapshots: the boards' voice, or a silent file's disc, at once as the states follow each other; a new id, as
                // the dots are drawn again only when they grow.
                TurningDisc(disc: Snapshot.voice == nil ? disc : Snapshot.quiet ? Self.silent : DrawingsSheet.file, grown: grown)
                    .id(Snapshot.quiet)
                    .frame(width: 560, height: 560)
                    .scaleEffect(scale, anchor: .topLeading)
                    .offset(x: x + 462 * scale, y: y + 60 * scale)
                Canvas { context, _ in
                    context.translateBy(x: x, y: y)
                    context.scaleBy(x: scale, y: scale)
                    Self.base(context, scheme: scheme)
                }
                .accessibilityHidden(true)
                FileArm(scale: scale, pivot: CGPoint(x: x + 964 * scale, y: y + 118 * scale))
            }
        }
        .allowsHitTesting(false)
        .task(id: model.file) { await load() }
    }

    /// 60 ticks round the well, one every 6°, a long one every 30°, from the arm's 45° up right: the board's 624 units in 582.
    private static func ticks(_ context: GraphicsContext) {
        var context = context
        context.translateBy(x: 451, y: 49)
        context.scaleBy(x: 582 / 624, y: 582 / 624)
        for i in 0..<60 {
            let angle = Angle.degrees(-45 + 6 * Double(i)).radians
            var tick = Path()
            tick.move(to: CGPoint(x: 312 + 305 * cos(angle), y: 312 + 305 * sin(angle)))
            tick.addLine(to: CGPoint(x: 312 + 312 * cos(angle), y: 312 + 312 * sin(angle)))
            context.stroke(tick, with: .color(Instrument.tick), lineWidth: i % 5 == 0 ? 1.6 : 0.8)
        }
    }

    /// The arm's base.
    private static func base(_ context: GraphicsContext, scheme: ColorScheme) {
        let base = CGRect(x: 934, y: 88, width: 60, height: 60), round = Corners(all: 30 / 0.7)
        context.outside(Instrument.armBaseShade[scheme]) { Path(ellipseIn: base.insetBy(dx: -$0, dy: -$0)) }
        context.fill(Path(ellipseIn: base), with: Layers(Instrument.armBase), in: base)
        context.drawLayer { context in
            context.clip(to: Path(ellipseIn: base))
            context.insets(Instrument.armBaseShade[scheme], in: base, corners: round)
        }
        context.fill(Path(ellipseIn: base.insetBy(dx: 20.4, dy: 20.4)), with: .color(Instrument.hole))
    }

    private func load() async {
        guard Snapshot.voice == nil else { return }
        guard let file = model.file else { return }
        (disc, grown) = (Self.silent, 0)
        guard let loudness = try? await FileLoudness.read(file) else { return }
        let made = await Task.detached(priority: .userInitiated) {
            FileDisc(size: 542, outer: loudness.outer(at:), inner: loudness.inner(at:))
        }.value
        guard !Task.isCancelled else { return }
        disc = made
        withAnimation(Move.discGrow.animation(reduceMotion: reduceMotion)) { grown = 1 }
    }

    /// Before the loudness is read: the well and the label, no dots.
    private static let silent = FileDisc(size: 542, outer: { _ in 0 }, inner: { _ in 0 })
}

/// The disc turned to where the file plays, one turn for the whole file (`f4Turn`), following the player's time.
private struct TurningDisc: View {
    let disc: FileDisc
    let grown: Double
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Running, the disc turns as far as the run is, its dots lit up to there (`discTurn`).
        let running = model.transcribing ? model.phase ?? .starting : nil
        let done = running.map { $0.fraction ?? 0 } ?? 1
        let turn = Angle.degrees(360 * (running == nil ? model.currentTime / max(1, model.duration ?? 0) : done))
        FileDiscView(disc: disc, done: done, grown: grown, turn: turn, label: running == nil ? "Recording, \(Transcript.clock(model.currentTime)) of \(Transcript.clock(model.duration ?? 0))"
                         : "How far the transcription is, \(Int((done * 100).rounded())) %")
            .animation(Move.follow.animation(reduceMotion: reduceMotion), value: turn)
    }
}

/// The arm on its base: beside the disc at 225°, on it at 135° while the file plays or stands somewhere in it, its line lit then.
/// Drawn once each way and turned as a layer; its shade falls down whichever way it points.
private struct FileArm: View {
    let scale: CGFloat
    let pivot: CGPoint
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.frozenAt) private var frozenAt

    var body: some View {
        // On the disc while it runs, plays, or stands somewhere in the file.
        let on = model.transcribing || model.playing || model.currentTime > 0
        // Snapshots stop the swing `frozenAt` ms after Play.
        let swung = on ? frozenAt.map { MotionCurve.travel.progress(at: $0, duration: Move.arm.ms) } ?? 1 : 0
        let drop = Instrument.deckArmDrop[scheme][0]
        ArmPicture(on: on, scale: scale)
            .equatable()
            .frame(width: 320 * scale, height: 320 * scale) // grid: ok the arm's reach, both ways
            .rotationEffect(.degrees(225 - 90 * swung))
            .animation(frozenAt == nil ? Move.arm.animation(reduceMotion: reduceMotion) : nil, value: on)
            .shadow(color: drop.color, radius: drop.radius * scale, x: drop.x * scale, y: drop.y * scale)
            .position(pivot)
            .accessibilityHidden(true)
    }
}

/// The arm itself, pointing right from its pivot. Equatable: drawn again only when it lights, not as the time goes on.
private struct ArmPicture: View, Equatable {
    let on: Bool
    let scale: CGFloat
    @Environment(\.colorScheme) private var scheme

    nonisolated static func == (a: Self, b: Self) -> Bool { a.on == b.on && a.scale == b.scale }

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            let box = CGRect(x: 0, y: -14, width: 150, height: 28), arm = Path(roundedRect: box, cornerRadius: 14)
            context.fill(arm, with: Layers(Instrument.deckArm), in: box)
            context.drawLayer { context in
                context.clip(to: arm)
                context.insets(Instrument.armShade[scheme], in: box, corners: Corners(all: 14 / 0.7))
            }
            context.fill(Path(roundedRect: CGRect(x: 40, y: -2, width: 96, height: 4), cornerRadius: 1), with: .color(on ? Instrument.lamp : Instrument.track))
            context.fill(Path(roundedRect: CGRect(x: 11, y: -3, width: 6, height: 6), cornerRadius: 2), with: .color(Instrument.hole))
        }
    }
}
