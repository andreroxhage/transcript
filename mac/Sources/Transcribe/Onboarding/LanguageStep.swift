// grid: boards
import SwiftUI
import TranscribeKit

/// Step 2a, Languages (`V5-language*`): the language keys pick the spoken languages, saved as they change (decision 3), and the
/// display shows a voice for each. Continue is off while none is on (the bar's keys).
struct LanguageStep: OnboardingStepView {
    static let snapshotStates = ["V5-language", "V5-language-many", "V5-language-none", "V5-language-other"]

    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack(alignment: .topLeading) {
            StepHead(title: "Which languages are spoken?", line: "We pick the speech model from your answer.")
            StepTwo.Languages()
            GrilleVoices(voices: GrilleVoices.voices(model.spokenLanguages), label: model.spokenLanguages.voicesLabel)
                .offset(x: StepTwo.display.x, y: StepTwo.display.y)
        }
    }

    static func snapshot(_ state: String, in model: AppModel) {
        let codes: [String] = switch state {
        case "V5-language-many": ["sv", "en", "no", "da", "fi", "de"]
        case "V5-language-none": []
        case "V5-language-other": ["other"]
        default: ["sv", "en"]
        }
        model.spokenLanguages = SpokenLanguages(codes)
    }
}
