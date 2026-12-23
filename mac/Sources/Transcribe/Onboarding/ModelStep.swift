// grid: boards
import AppKit
import SwiftUI
import TranscribeKit

/// Step 2b, Speech model (`V5-model*`): the languages again, the three models with the one the languages recommend chosen, what
/// stands in the way under them, and the display. Download starts the download and goes on (decision 2); the step shows the download
/// only when it opens while one runs or has stopped (Get Model…, a launch with no model). The model step alone has no dots.
struct ModelStep: OnboardingStepView {
    static let snapshotStates = ["V5-model", "V5-model-downloading", "V5-model-low-memory", "V5-model-no-disk", "V5-model-on-this-mac",
                                 "V5-model-other-languages", "V5-model-stopped"]

    @Environment(AppModel.self) private var model
    private let about = ModelAbout.shared
    /// The rows' heights, so a row's popover stands beside it.
    @State private var heights: [String: CGFloat] = [:]

    var body: some View {
        let choice = model.speechModelChoice
        let open = choice.rows.firstIndex { $0.model.name == about.name }
        ZStack(alignment: .topLeading) {
            StepHead(title: "Get the speech model", line: "It turns speech into text on this Mac.")
            StepTwo.Languages()
            // From 2a, the languages and the display stay; the list and what is under it come in.
            ModelList(choice: choice, heights: $heights).offset(x: StepTwo.left, y: StepTwo.listTop)
                .arriving(Move.textIn.travelOnly, y: 8)
                .arriving(.textIn, fades: true)
            Below(choice: choice, listBottom: top(of: choice.rows.count, in: choice) + 1)
                .arriving(Move.textIn.travelOnly, y: 8)
                .arriving(.textIn, fades: true)
            GrilleVoices(voices: GrilleVoices.speech(written: written(choice)), label: "A voice becomes lines of text")
                .offset(x: StepTwo.display.x, y: StepTwo.display.y)
        }
        .frame(width: 960, height: 600, alignment: .topLeading)
        // "About <model>": the app's own popover over the step, beside the row's "i" key; Escape and a click outside close it.
        .ownDialog("About \(open.map { choice.rows[$0].model.shortTitle } ?? "")",
                   isOpen: Binding(get: { open != nil }, set: { if !$0 { about.name = nil } }), width: 236,
                   at: .tip(.topLeading, EdgeInsets(top: open.map { top(of: $0, in: choice) - 17 } ?? 0, leading: 408, bottom: 0, trailing: 0))) {
            if let open { AboutModel(model: choice.rows[open].model) }
        }
        .onDisappear { about.name = nil }
    }

    /// The row's top: the well's, its 5 inside, and 4 between rows.
    private func top(of index: Int, in choice: SpeechModelChoice) -> CGFloat {
        StepTwo.listTop + 5 + choice.rows.prefix(index).reduce(0) { $0 + (heights[$1.model.name] ?? 54) + 4 }
    }

    /// How far the display's lines of text are lit: as far as the download got, none for a model that cannot come.
    private func written(_ choice: SpeechModelChoice) -> Double? {
        guard choice.chosenFits else { return nil }
        guard let download = model.download, download.model == choice.chosen.name else { return 1 }
        return download.done
    }

    /// "More speech models on Hugging Face", also in the Window menu while the step shows (App.swift).
    static let moreModels = URL(string: "https://huggingface.co/ggerganov/whisper.cpp")!

    static func snapshot(_ state: String, in model: AppModel) {
        model.spokenLanguages = SpokenLanguages(state == "V5-model-other-languages" ? ["en", "de"] : ["sv", "en"])
        let onThisMac = state == "V5-model-on-this-mac"
        model.installedModels = onThisMac ? ["kb-whisper-large"] : []
        Snapshot.modelMissing = !onThisMac
        switch state {
        case "V5-model-low-memory": model.thisMac = ThisMac(memory: 4 << 30, appleSilicon: true, freeDisk: 500_000_000_000)
        case "V5-model-no-disk": model.thisMac = ThisMac(memory: 64 << 30, appleSilicon: true, freeDisk: 2_900_000_000)
        case "V5-model-downloading": (model.download, model.downloadLeft) = (("kb-whisper-large", 0.52, nil), 180)
        case "V5-model-stopped": model.download = ("kb-whisper-large", 0.4, "The Internet connection appears to be offline.")
        default: break
        }
        ModelAbout.shared.name = state == "V5-model" ? "kb-whisper-large" : nil
    }
}

/// The model whose "About" popover is open: the step's own, so snapshot mode can open it.
@Observable final class ModelAbout {
    static let shared = ModelAbout()
    var name: String?
}

/// The three models in a cut-in well, 340 wide: the chosen one filled and standing up, as a choice's chosen key. Each row has its
/// "i" key (`KeySize.mini`), which opens what the model is.
private struct ModelList: View {
    @Environment(AppModel.self) private var model
    let choice: SpeechModelChoice
    @Binding var heights: [String: CGFloat]

    var body: some View {
        VStack(spacing: 4) {
            ForEach(choice.rows, id: \.model.name) { row in
                ModelRow(row: row, chosen: row.model == choice.chosen) { model.chooseSpeechModel(row.model.name) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[row.model.name] = $0 }
            }
        }
        .padding(5)
        .frame(width: StepTwo.column)
        .background { CutIn() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Speech model")
    }
}

private struct ModelRow: View {
    let row: SpeechModelChoice.Row
    let chosen: Bool
    let choose: () -> Void
    private let about = ModelAbout.shared

    var body: some View {
        let name = row.model.shortTitle
        HStack(spacing: 10) {
            Button(action: choose) {
                VStack(alignment: .leading, spacing: 0) {
                    Typeset(name, .label, Instrument.ink)
                    Typeset(row.line, .body, Instrument.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityValue(row.line)
            .accessibilityAddTraits(chosen ? [.isSelected] : [])
            // Option C of `V5-info-options`: the Instrument's key at 24, its letter at 600 12 pt in `ink2`.
            Button { about.name = about.name == row.model.name ? nil : row.model.name } label: { Typeset("i", TypeStyle.Onboarding.infoLetter, Instrument.ink2) }
                .buttonStyle(.key(.mini, square: true))
                // Its cap's middle on the row's, as the board's flex centres it; its wall hangs under.
                .alignmentGuide(VerticalAlignment.center) { _ in 12 }
                .opens(Binding(get: { about.name == row.model.name }, set: { about.name = $0 ? row.model.name : nil }))
                .accessibilityLabel("About \(name)")
        }
        .padding(EdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 10))
        .background { if chosen { ChosenRow() } }
    }
}

/// The chosen row: a key's face, its light along the top, its rim, standing on a wall of 3; no shadow under it.
private struct ChosenRow: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Canvas { context, canvas in
            // The canvas reaches 1 pt out, for the rim, and 3 pt lower, for the wall.
            let box = CGRect(x: 1, y: 1, width: canvas.width - 2, height: canvas.height - 4), corners = Corners(all: 12 / 0.7)
            // The board's order: the rim under the wall, so the wall hides it at the bottom.
            var rim = corners.roundPath(in: box.insetBy(dx: -0.5, dy: -0.5))
            rim.addPath(corners.roundPath(in: box))
            context.fill(rim, with: .color(Instrument.Onboarding.keyRim), style: FillStyle(eoFill: true))
            context.fill(corners.roundPath(in: box.offsetBy(dx: 0, dy: 3)), with: .color(Instrument.Onboarding.keyWall))
            context.drawLayer { context in
                context.clip(to: corners.roundPath(in: box))
                context.fill(Path(box), with: .style(Instrument.face))
                context.insets(Instrument.Onboarding.rowBevel[scheme], in: box, corners: corners)
                if contrast == .increased { context.insets([.inset(0, 0, 0, Instrument.rimDownWidth, Instrument.edge)], in: box, corners: corners) }
            }
        }
        .padding(EdgeInsets(top: -1, leading: -1, bottom: -3, trailing: -1))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Under the list, in the link's place: the download, the download that stopped, what stands in the chosen model's way, that it is
/// ready, or the link. It follows the list's foot, so a row that wraps never touches it; the boards' list ends at 442.
private struct Below: View {
    @Environment(AppModel.self) private var model
    let choice: SpeechModelChoice
    let listBottom: CGFloat

    var body: some View {
        if let download = model.download, download.model == choice.chosen.name {
            if let failure = download.failure {
                HStack(spacing: 8) {
                    Typeset(Onboarding.downloadStopped(failure), .body, Instrument.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    let cap = KeySize.small.cap
                    Button { model.fetchModel(download.model) } label: { KeyLabel("Try Again") }
                        .buttonStyle(.key(.small))
                        // Its cap's middle on the line's, as the board's flex centres it; its wall hangs under.
                        .alignmentGuide(VerticalAlignment.center) { _ in cap / 2 }
                }
                .frame(width: StepTwo.column)
                .frame(minHeight: 28)
                .offset(x: StepTwo.left, y: listBottom + 12)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Typeset("Downloading \(choice.chosen.shortTitle)", .body, Instrument.ink2)
                        Spacer(minLength: 8)
                        Typeset(Onboarding.downloaded(download.done, of: choice.chosen.bytes, secondsLeft: model.downloadLeft), .bodyDigits, Instrument.ink2)
                    }
                    // The board's ruler is 26 high, its long ticks 4 from the top: ours stand 6 lower in their 40.
                    ProgressRuler("Download", value: download.done, running: true).offset(y: -6).frame(height: 26, alignment: .top).clipped()
                }
                .frame(width: StepTwo.column)
                .offset(x: StepTwo.left, y: listBottom + 10)
            }
        } else if let note = choice.note {
            if model.installedModels.contains(choice.chosen.name) {
                HStack(spacing: 8) {
                    Lamp(on: true, color: Instrument.ready)
                    Typeset(note, .body, Instrument.ink2)
                }
                .frame(height: 28)
                .offset(x: StepTwo.left, y: listBottom + 21)
            } else {
                // The fix in ink; that it runs slowly, quieter.
                Typeset(note, .body, choice.chosenFits ? Instrument.ink2 : Instrument.ink)
                    .frame(width: StepTwo.column, alignment: .leading)
                    .offset(x: StepTwo.left, y: listBottom + 16)
            }
        } else {
            Button { NSWorkspace.shared.open(ModelStep.moreModels) } label: {
                Typeset("More speech models on Hugging Face", .body, Instrument.blue)
            }
            .buttonStyle(.printedLink)
            // The board's link has CSS's normal line, 13 pt in 15.3 at 474: its words stand 0.8 pt higher in our 18 (measured). It
            // stands well clear of the list, so a row that wraps pushes it down only as far as it must, above the bar.
            .offset(x: StepTwo.left, y: max(473.2, listBottom + 12))
        }
    }
}

/// What the "About <model>" dialog says: the model's name and what it is.
private struct AboutModel: View {
    let model: WhisperModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Typeset(model.shortTitle, .label, Instrument.ink).accessibilityAddTraits(.isHeader)
            Typeset(model.about, .body, Instrument.ink).fixedSize(horizontal: false, vertical: true)
        }
    }
}
