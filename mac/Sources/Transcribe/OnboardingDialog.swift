// grid: boards
import AVFoundation
import SwiftUI
import TranscribeKit

/// The first launch's steps over the start page (S48's `S-11-*` boards), one at a time in one dialog.
struct OnboardingDialog: View {
    @Environment(AppModel.self) private var model
    let step: OnboardingStep
    @AppStorage("language") private var language = "sv"
    @AppStorage("whisperModel") private var whisperModel = "kb-whisper-large"
    @AppStorage("ollamaModel") private var ollamaModel = "gemma4:12b"

    /// The welcome's width; every other step is 560 (S48 G1).
    static func width(_ step: OnboardingStep) -> CGFloat { step == .welcome ? 520 : 560 }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) { // grid: ok the board's `.ob` gap
            if let header = Onboarding.header(step, in: model.onboardingSteps) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Typeset(title, .panelTitle, Instrument.ink).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Typeset(header, .bodyDigits, Instrument.ink2)
                }
            }
            content
        }
        // The board's 18 above the keys, where the dialog has 14.
        .padding(.bottom, 4) // grid: ok the board's `.ob` gap
    }

    /// The dialog's name, as VoiceOver says it.
    static func name(_ step: OnboardingStep) -> String { step == .welcome ? "Welcome to \(AppInfo.name)" : title(step) }

    private var title: String { Self.title(step) }

    private static func title(_ step: OnboardingStep) -> String {
        switch step {
        case .welcome: AppInfo.name
        case .model: "Speech model"
        case .recording: "Recording"
        case .files: "Where files go"
        case .summaries: "Summaries"
        case .firstTranscript: "Your first transcript"
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: welcome
        case .model: speechModel
        case .recording:
            VStack(spacing: 0) {
                PermissionRow(glyph: .microphone, name: "Microphone", note: "Your voice and the room.", allowed: model.permissions?.microphone,
                              settings: "Privacy_Microphone")
                PermissionRow(glyph: .callAudio, name: "Call audio", note: "What this Mac plays, such as the other people in a call.",
                              allowed: model.permissions?.callAudio, settings: "Privacy_AudioCapture")
            }
            .padding(.bottom, 1)
            .overlay(alignment: .bottom) { Instrument.line.frame(height: 1) }
            DownloadLine(endOfOnboarding: false)
        case .files:
            Typeset("New recordings and their transcripts are saved here.", .lead, Instrument.ink2)
            ProjectRows()
            Button { model.addProject() } label: { KeyLabel("Add Project", icon: .plus, iconSize: 16) }
                .buttonStyle(.key(.small))
            DownloadLine(endOfOnboarding: false)
        case .summaries:
            if model.summaries == .noModel {
                Typeset("Ollama is on this Mac. Summaries need its model \(ollamaModel).", .lead, Instrument.ink2)
            } else {
                // The board measures the line without its link, and the link on its own.
                Text("Summaries use Ollama, a free app that runs on this Mac. Get it at \(Text("ollama.com").foregroundStyle(Instrument.blue)).")
                    .typeset("Summaries use Ollama, a free app that runs on this Mac. Get it at .", .lead, Instrument.ink2)
                    .overlay(alignment: .trailing) {
                        HStack(spacing: 0) {
                            Button { NSWorkspace.shared.open(URL(string: "https://ollama.com")!) } label: {
                                Typeset("ollama.com", .lead, Instrument.blue).opacity(0)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("ollama.com")
                            Text(".").font(TypeStyle.lead.font).hidden()
                        }
                    }
            }
            Typeset("Transcripts work without it.", .lead, Instrument.ink2)
            DownloadLine(endOfOnboarding: false)
        case .firstTranscript:
            FirstTranscript()
            DownloadLine(endOfOnboarding: true)
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 22) { // grid: ok the board's 18 + 4 between the hero and the list
            VStack(spacing: 0) {
                AppIconTile()
                    .padding(.top, -18) // grid: ok the board's `.appicon` margin
                    .padding(.bottom, -8) // grid: ok the board's `.appicon` margin
                    .accessibilityHidden(true)
                Typeset(title, .title, Instrument.ink).accessibilityAddTraits(.isHeader)
                Typeset("Offline transcription for Mac", .lead, Instrument.ink2).padding(.top, 2) // grid: ok the board's lead
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4) // grid: ok the board's `.ob-hero`
            VStack(alignment: .leading, spacing: 10) { // grid: ok the board's `.ob-list` gap
                point(.microphone, "Record a meeting or open an audio file.")
                point(.document, "Get the transcript: who said what, and a summary.")
                point(.laptop, "Everything stays on this Mac.")
            }
            .padding(.bottom, 2) // grid: ok the board's `.ob-list`
        }
    }

    private func point(_ glyph: Glyph, _ text: String) -> some View {
        HStack(spacing: 12) {
            GlyphImage(glyph).foregroundStyle(Instrument.ink2).frame(width: 20).accessibilityHidden(true)
            Typeset(text, .lead, Instrument.ink)
        }
    }

    private var speechModel: some View {
        VStack(alignment: .leading, spacing: 18) { // grid: ok the board's `.ob` gap
            Typeset("Turns speech into text, here on this Mac.", .lead, Instrument.ink2)
            VStack(alignment: .leading, spacing: 12) { // grid: ok the board's `.ob-set` gap
                line("Language") {
                    KeyPicker("Language", selection: $language, options: Language.codes.map { .init(Language.title($0), $0) }, size: .small, fill: .leading)
                        // As the start page's settings: KB-Whisper for Swedish, the general model for the rest (S40-D3).
                        .onChange(of: language) { whisperModel = TranscriptionSettings.usualModel(language: language) }
                }
                line("Model") {
                    // Only "Download" downloads (S48 G2).
                    KeyPicker("Model", selection: $whisperModel, options: model.modelOptions(chosen: whisperModel), size: .small, fill: .leading)
                }
                if let needs = WhisperModel.named(whisperModel)?.needs(on: model.thisMac, installed: !model.isMissing(whisperModel)) {
                    Typeset(needs, .bodyDigits, Instrument.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func line(_ name: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 12) {
            Typeset(name, .body, Instrument.ink2).accessibilityHidden(true)
            Spacer(minLength: 0)
            control().frame(width: 300) // grid: ok the board's pop-up
        }
    }

    /// "Download 3.1 GB": the chosen model's size, as its key says it.
    static func downloadName(_ name: String) -> String {
        WhisperModel.named(name).map { String(format: "Download %.1f GB", Double($0.bytes) / 1_000_000_000) } ?? "Download"
    }

    /// Not Now goes on; the ink key does the step, then goes on. Escape and a click outside end onboarding (S44-D6).
    /// `chosen` and `summaryModel` come from the caller's `@AppStorage`, so the keys follow a pick made on the step.
    static func keys(_ step: OnboardingStep, model: AppModel, chosen: String, summaryModel: String) -> [DialogKey] {
        let next = { model.nextOnboardingStep() }
        let notNow = DialogKey("Not Now", action: next)
        switch step {
        case .welcome, .files:
            return [.init("Continue", .ink, action: next)]
        case .model:
            guard model.isMissing(chosen) else { return [.init("Continue", .ink, action: next)] }
            return [notNow, .init(downloadName(chosen), .ink) { model.fetchModel(chosen); next() }]
        case .recording:
            guard model.permissions == nil else { return [.init("Continue", .ink, action: next)] }
            // macOS asks for the microphone, then for call audio (S48 G7); the rows then say what it answered.
            return [notNow, .init("Allow", .ink) { Task { await model.askPermissions() } }]
        case .summaries:
            guard model.summaries == .noModel else { return [.init("Continue", .ink, action: next)] }
            return [notNow, .init("Download \(summaryModel)", .ink) { model.pullSummaryModel(summaryModel); next() }]
        case .firstTranscript:
            return [.init("Close") { model.endOnboarding() }]
        }
    }
}

/// A permission, and once macOS has answered, its lamp and word; a no adds the way to System Settings (S48 G7).
private struct PermissionRow: View {
    let glyph: Glyph
    let name: String
    let note: String
    let allowed: Bool?
    /// The Privacy & Security pane's anchor.
    let settings: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            GlyphImage(glyph).foregroundStyle(Instrument.ink2).frame(width: 20).padding(.top, 1).accessibilityHidden(true) // grid: ok the board's `.ob-g`
            VStack(alignment: .leading, spacing: 2) {
                Typeset(name, .label, Instrument.ink)
                Typeset(note, .body, Instrument.ink2).fixedSize(horizontal: false, vertical: true)
                if allowed == false {
                    Button("Open Privacy & Security") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(settings)")!)
                    }
                    .buttonStyle(.plain)
                    .typeset("Open Privacy & Security", .body, Instrument.blue)
                    .accessibilityLabel("Open Privacy & Security for \(name)") // both rows can show it
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let allowed {
                HStack(spacing: 6) {
                    Lamp(on: allowed)
                    Typeset(allowed ? "Allowed" : "Not allowed", .key, Instrument.ink)
                }
                .padding(.top, 1) // grid: ok the board's `.ob-st`
            }
        }
        .padding(.vertical, 12)
        .padding(.top, 1)
        .overlay(alignment: .top) { Instrument.line.frame(height: 1) }
    }
}

/// Where files go (S56-G7): each project's folder, with its own Choose Folder….
private struct ProjectRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ProjectStore.shared.projects.list) { project in
                HStack(spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        GlyphImage(.folder).foregroundStyle(Instrument.ink2).frame(width: 20).padding(.top, 1).accessibilityHidden(true) // grid: ok the board's `.ob-g`
                        VStack(alignment: .leading, spacing: 2) {
                            Typeset(project.name, .label, Instrument.ink)
                            Typeset(Projects.shown(project.folder), .body, Instrument.ink2).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The board's `.ob-row>.key`: in the row's middle.
                    Button { model.chooseFolder(for: project.id, inSettings: false) } label: { KeyLabel("Choose Folder…") }
                        .buttonStyle(.key(.small))
                        .accessibilityLabel("Choose Folder for \(project.name)")
                }
                .padding(.vertical, 12)
                .padding(.top, 1)
                .overlay(alignment: .top) { Instrument.line.frame(height: 1) }
            }
        }
        .padding(.bottom, 1)
        .overlay(alignment: .bottom) { Instrument.line.frame(height: 1) }
    }
}

/// Step 6: the three ways to a first transcript (S48 G4). Each ends onboarding first.
private struct FirstTranscript: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Each column as wide as its key, as the board's grid gives them.
        HStack(alignment: .top, spacing: 12) {
            way("Try a Sample", icon: .sample, tone: .ink, note: "A made-up meeting, 30 s") { Task { await model.trySample() } }
            way("Record", icon: .record, tint: Instrument.lamp, note: "A meeting or a call") { Task { await model.toggleRecording() } }
            way("Transcribe File…", icon: .addFile, iconSize: 16, note: "Audio or video") { model.openPanel() }
        }
    }

    private func way(_ name: String, icon: Glyph, iconSize: CGFloat = 14, tone: KeyTone = .plain, tint: Color? = nil, note: String,
                     action: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Button {
                model.endOnboarding()
                action()
            } label: { KeyLabel(name, icon: icon, iconSize: iconSize, tint: tint) }
                .buttonStyle(.key(.large, tone))
                .accessibilityHint(note)
            Typeset(note, .note, Instrument.ink2).accessibilityHidden(true)
        }
        .fixedSize()
    }
}

/// The speech model's download at the foot of steps 3 to 5 (S48 G3): running, ready, stopped, or on the last step none yet.
private struct DownloadLine: View {
    @Environment(AppModel.self) private var model
    @AppStorage("whisperModel") private var whisperModel = "kb-whisper-large"
    let endOfOnboarding: Bool

    var body: some View {
        let entry = WhisperModel.named(model.download?.model ?? whisperModel)
        let title = entry?.shortTitle ?? whisperModel
        if let download = model.download, let entry {
            if let failure = download.failure {
                row {
                    Typeset("The download stopped: \(failure.prefix(1).lowercased() + failure.dropFirst())", .body, Instrument.ink)
                    Spacer(minLength: 8)
                    Button { model.fetchModel(download.model) } label: { KeyLabel("Try Again") }.buttonStyle(.key(.small))
                }
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Typeset("Downloading \(title)", .body, Instrument.ink2)
                        Spacer(minLength: 8)
                        Typeset(Onboarding.downloaded(download.done, of: entry.bytes, secondsLeft: model.downloadLeft), .body, Instrument.ink2)
                    }
                    // The board's `.tk` ends 6 pt above the 32 pt ruler and cuts the long ticks there.
                    ProgressRuler("Download", value: download.done).frame(height: 26, alignment: .top).clipped().padding(.bottom, 6) // grid: ok the board's `.ob-ruler`
                }
            }
        } else if endOfOnboarding {
            if !model.isMissing(whisperModel) {
                row {
                    Lamp(on: true)
                    Typeset("\(title) is ready", .body, Instrument.ink2)
                    Spacer(minLength: 0)
                }
            } else if entry != nil {
                row {
                    Typeset("No speech model yet", .body, Instrument.ink2)
                    Spacer(minLength: 8)
                    Button { model.fetchModel(whisperModel) } label: { KeyLabel(OnboardingDialog.downloadName(whisperModel)) }.buttonStyle(.key(.small))
                }
            }
        }
    }

    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8) { content() }.frame(minHeight: 28) // grid: ok the board's `.ob-dlr`
    }
}

/// The app icon as the board draws it: the icon's own layers on its fill, per mode. The app's image has only the light look.
private struct AppIconTile: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            ForEach(dark ? ["mic-dark", "lit", "top-dark"] : ["mic", "lit", "top"], id: \.self) { layer in
                if let url = Bundle.main.url(forResource: layer, withExtension: "svg", subdirectory: "IconLayers"), let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable()
                }
            }
        }
        .frame(width: 140, height: 140)
        .background(Instrument.iconFill)
        .frame(width: 112.65625, height: 112.65625) // grid: ok the board's `.appicon` tile
        .clipShape(.rect(cornerRadius: 25.29296875))
        .overlay(RoundedRectangle(cornerRadius: 25.29296875).stroke(Instrument.iconRim, lineWidth: 0.5).padding(-0.25))
        .shadow(color: Instrument.iconShadow, radius: 1.640625, y: 1.09375)
        .frame(width: 140, height: 140)
    }
}
