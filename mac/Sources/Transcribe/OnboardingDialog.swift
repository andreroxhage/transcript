import AVFoundation
import SwiftUI
import TranscribeKit

/// The first launch's steps, in order (S44-D4): the language comes before the model, because picking a language sets its usual model.
enum OnboardingStep: Int, CaseIterable {
    case microphone, callAudio, language, model

    var next: OnboardingStep? { .init(rawValue: rawValue + 1) }
}

/// Onboarding's dialog over the start page, one step at a time. No board draws it: Test Microphone's kinds.
struct OnboardingDialog: View {
    @Environment(AppModel.self) private var model
    let step: OnboardingStep
    @AppStorage(CallAudio.key) private var callAudio = true
    @AppStorage("language") private var language = "sv"
    @AppStorage("whisperModel") private var whisperModel = "kb-whisper-large"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Typeset(title, .panelTitle, Instrument.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Typeset("\(step.rawValue + 1) of \(OnboardingStep.allCases.count)", .body, Instrument.ink2)
            }
            if let line {
                Typeset(line, .lead, Instrument.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
            control
        }
    }

    private var title: String {
        switch step {
        case .microphone: "Microphone"
        case .callAudio: "Call Audio"
        case .language: "Language"
        case .model: "Model"
        }
    }

    private var line: String? {
        switch step {
        case .microphone: "\(AppInfo.name) records with your microphone. Everything stays on this Mac."
        // Settings' own notes.
        case .callAudio: callAudio ? "Also records what the Mac plays, such as the other people in a call."
                                   : "Off: only your microphone is recorded. The other people in a call are lost."
        case .language, .model: nil
        }
    }

    @ViewBuilder private var control: some View {
        switch step {
        case .microphone: EmptyView()
        case .callAudio:
            SettingsRow("Record call audio") { SettingsLatch(isOn: $callAudio, name: "Record call audio") }.padding(.top, 8)
        case .language:
            KeyPicker("Language", selection: $language, options: Language.codes.map { .init(Language.title($0), $0) }, fill: .leading)
                // As the start page's settings: KB-Whisper for Swedish, the general model for the rest (S40-D3).
                .onChange(of: language) { whisperModel = TranscriptionSettings.usualModel(language: language) }
                .padding(.top, 16)
        case .model:
            // Only a pick downloads, as in the start page's settings (S43).
            KeyPicker("Model", selection: Binding { whisperModel } set: { whisperModel = $0; model.fetchModel($0) },
                      options: model.modelOptions(chosen: whisperModel), fill: .leading)
                .padding(.top, 16)
            if let needs = WhisperModel.named(whisperModel)?.needs(on: model.thisMac, installed: model.installedModels.contains(whisperModel)) {
                Typeset(needs, .bodyDigits, Instrument.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            }
        }
    }

    /// Skip goes on; the ink key does the step, then goes on. Each runs after the dialog has closed (and ended onboarding), so each
    /// opens the next step again. A permission prompt shows meanwhile, and the next step only once macOS has answered (S44-D5).
    static func keys(_ step: OnboardingStep, callAudio: Bool, model: AppModel) -> [DialogKey] {
        let next = { model.onboarding = step.next }
        let skip = DialogKey("Skip", action: next)
        switch step {
        case .microphone:
            return [skip, .init("Allow Microphone", .ink) { Task { _ = await AVCaptureDevice.requestAccess(for: .audio); next() } }]
        case .callAudio:
            return [skip, callAudio ? .init("Allow Call Audio", .ink) { Task { await ComputerAudio.ask(); next() } } : .init("Continue", .ink, action: next)]
        case .language:
            return [skip, .init("Continue", .ink, action: next)]
        case .model:
            // The last step: Done ends it, as Escape does; a Skip beside it would do the same.
            return [.init("Done", .ink)]
        }
    }
}
