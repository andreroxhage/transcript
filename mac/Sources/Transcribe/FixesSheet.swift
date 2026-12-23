import SwiftUI
import TranscribeKit

/// Suggested fixes (#168): each with the words heard, the term, and where it is. Nothing is written until Accept; the ones left
/// unchecked are rejected. The Instrument's kinds in its own dialog (ADR 0001); no board draws it, so it keeps the 4 pt grid.
struct FixesSheet: View {
    @Environment(AppModel.self) private var model

    /// The dialog's keys, from the left: Return accepts the checked fixes, Escape leaves them all for later.
    static func keys(_ model: AppModel, undoManager: UndoManager?) -> [DialogKey] {
        let fixes = model.suggested, accepted = fixes.filter { !model.rejectedFixes.contains($0.heard) }
        guard !fixes.isEmpty else { return [DialogKey("Close", .cancel)] }
        let reject = DialogKey("Reject All", accepted.isEmpty ? .ink : .plain) { model.acceptFixes([], undoManager: undoManager) }
        guard !accepted.isEmpty else { return [.cancel(), reject] }
        return [reject, .cancel(), DialogKey(accepted.count == fixes.count && fixes.count > 1 ? "Accept All" : "Accept", .ink) {
            model.acceptFixes(accepted, undoManager: undoManager)
        }]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Typeset("Suggested Fixes", .bodyTitle, Instrument.ink)
                .accessibilityAddTraits(.isHeader)
                .gridProbe("title", area: "fixes")
            Typeset("Only to terms from your vocabulary and context. Nothing changes until you accept.", .body, Instrument.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .gridProbe("lead", area: "fixes")
            switch model.currentFixes {
            case .finding:
                HStack(spacing: Space.sm) {
                    Lamp(on: false)
                    Typeset(FixesNote.looking, .body, Instrument.ink2)
                }
                .accessibilityElement(children: .combine)
                .gridProbe("state", area: "fixes")
            case .skipped(let failure):
                VStack(alignment: .leading, spacing: Space.xs) {
                    Typeset(failure.failureReason ?? failure.errorDescription ?? "", .body, Instrument.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let fix = failure.recoverySuggestion { CodeWords(text: fix) }
                }
                .textSelection(.enabled)
                .gridProbe("state", area: "fixes")
            default:
                if model.suggested.isEmpty {
                    Typeset("No suggested fixes.", .body, Instrument.ink2).gridProbe("state", area: "fixes")
                } else {
                    list(model.suggested).gridProbe("list", area: "fixes")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gridArea("fixes", inset: 0)
        .noInitialFocus()
        // The fixes are the transcript's that was open.
        .onChange(of: model.markdownURL) { model.reviewingFixes = false }
    }

    private func list(_ fixes: [SuggestedFix]) -> some View {
        let texts = model.turns.map(\.text)
        return ScrollView {
            Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
                GridRow {
                    // Empty cells of fixed size: a flexible one would get a share of the spare width.
                    Color.clear.frame(width: 0, height: 0)
                    Typeset("Heard", .group, Instrument.ink2)
                    Typeset("Fix", .group, Instrument.ink2)
                    Typeset("Where", .group, Instrument.ink2)
                }
                Instrument.separator.frame(height: 1).gridCellUnsizedAxes(.horizontal)
                ForEach(fixes, id: \.heard) { fix in
                    let on = !model.rejectedFixes.contains(fix.heard)
                    GridRow {
                        Toggle(isOn: Binding(get: { on }, set: { model.setFix(fix, accepted: $0) })) { Text(verbatim: "") }
                            .toggleStyle(.check)
                            .labelsHidden()
                            .accessibilityLabel("Accept \(fix.term) for \(fix.heard)")
                            .help("Write “\(fix.term)” where the transcript says “\(fix.heard)”")
                        Typeset(fix.heard, .body, Instrument.ink2)
                        Typeset(fix.term, .body, on ? Instrument.ink : Instrument.ink2)
                        Typeset(place(SuggestedFixes.places(fix, in: texts)), .bodyDigits, Instrument.ink2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Instrument.separator.frame(height: 1).gridCellUnsizedAxes(.horizontal)
                }
            }
            .textSelection(.enabled)
        }
        .fitsContent(max: 440)
    }

    /// "Anna 4:12", and how many turns more: "Anna 4:12 and 2 more".
    private func place(_ places: [Int]) -> String {
        guard let first = places.first, model.turns.indices.contains(first) else { return "No longer in the transcript" }
        let turn = model.turns[first]
        let here = "\(model.displayName(turn.speaker)) \(Format.clock(turn.start))"
        return places.count == 1 ? here : "\(here) and \(places.count - 1) more"
    }
}
