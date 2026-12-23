import SwiftUI
import TranscribeKit

/// Review before writing: the people the local model found, each with a label, every form and how often it is
/// replaced, and a switch to keep a name. Then the words that may still be names. Nothing is written until Anonymize there,
/// or here when the search is done and no word is left to check. Last, where the copy and its note went.
struct AnonymizeSheet: View {
    @Environment(AppModel.self) private var model
    @State private var people: [Person]
    @State private var finding: Bool
    /// The search's step, and when it started: the clock beside it shows that it goes on through a long part.
    @State private var progress: Anonymizer.Progress?
    @State private var started = Date.now
    /// Written: the copy's library item, and its note.
    @State private var saved: AppModel.SavedCopy?
    /// Why the search failed: the text was not searched.
    @State private var searchError: Failure?
    /// Counts the searches; a new one starts over.
    @State private var search = 0
    /// Why the copy was not saved.
    @State private var writeError: Failure?
    @State private var text = ""
    /// Replacements per form. Counted when the forms change, not per keystroke: an hour has about 50 KB of text.
    @State private var counts: [String: Int] = [:]
    /// Identity numbers, phone numbers and e-mail addresses, by the token that replaces them.
    @State private var numbers: [String: Int] = [:]
    @State private var adding = false
    @State private var name = ""
    @State private var nameFocus = 0
    /// The copy to check, not saved yet.
    @State private var copy: AnonymizedCopy?
    /// A second click must not press the Anonymize that takes the first one's place: the words have not been read.
    @State private var checkShown = Date.distantPast
    /// The label field being edited, by its person's forms.
    @FocusState private var editingLabel: [String]?

    /// With `found`, shows those people and never asks the model; with `copy`, at the check; with `progress` or `saved`, as snapshots show them.
    init(found: [Person]? = nil, searchError: Failure? = nil, copy: AnonymizedCopy? = nil, progress: Anonymizer.Progress? = nil,
         saved: AppModel.SavedCopy? = nil) {
        _people = State(initialValue: found ?? [])
        _finding = State(initialValue: found == nil)
        _searchError = State(initialValue: searchError)
        _copy = State(initialValue: copy)
        _progress = State(initialValue: progress)
        _saved = State(initialValue: saved)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            if let saved { done(saved) } else if let copy { check(copy) } else { review }
        }
        .foregroundStyle(Paper.ink)
        // The dialog's own insets are around it.
        .frame(width: 600 - 2 * Space.margin)
        .noInitialFocus()
        .task(id: search) {
            text = model.detectionText
            numbers = Anonymizer.numbers(in: text)
            counts = Anonymizer.counts(people.flatMap(\.forms), in: text)
            guard finding, Snapshot.voice == nil else { return }
            do {
                // After a failed search, the names the owner added and the labels they edited.
                people = try await model.findPeople(known: people.isEmpty ? model.knownPeople : people) { progress = $0 }
            } catch {
                guard !Task.isCancelled else { return }
                searchError = Failure.of(error, problem: "The search for names failed")
                if people.isEmpty { people = Anonymizer.labeled(model.knownPeople, in: text) }
                AccessibilityNotification.Announcement(searchError?.errorDescription ?? "").post()
            }
            finding = false
        }
        // The people and the words are the transcript's that was open. Once saved, the copy opens under the sheet.
        .onChange(of: model.markdownURL) { if saved == nil { close() } }
        .onChange(of: people.map(\.forms)) { counts = Anonymizer.counts(people.flatMap(\.forms), in: text) }
        .ownDialog("Add Name", isOpen: $adding, width: 360, keys: [.cancel(), .init("Add", .ink) {
            let name = name.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { people = Anonymizer.labeled(Anonymizer.merge(people, [[name]]), in: text) }
        }]) {
            AlertWords(title: "Add Name", message: "As written in the transcript.")
            Field("Name", text: $name, prompt: "Name", focusRequest: nameFocus)
                // After the dialog has taken the focus for itself, as the system's alert gives it to its field.
                .task { nameFocus += 1 }
        }
    }

    private func close() { model.anonymizing = false }

    @ViewBuilder
    private var review: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Anonymize Transcript").font(.system(size: 20, weight: .semibold, design: .rounded))
            Text("Nothing leaves this Mac.")
                .foregroundStyle(Paper.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        if finding {
            searching
        } else {
            if let searchError {
                problem(searchError)
                Button("Try Again", action: searchAgain)
                    .buttonStyle(.primary)
                    .keyboardShortcut(editingLabel == nil ? .defaultAction : nil)
            } else if let writeError {
                problem(writeError)
            } else if people.isEmpty {
                Text("No names found.").foregroundStyle(Paper.ink2)
            }
            if !people.isEmpty || !numbers.isEmpty { list }
        }
        HStack(spacing: Space.md) {
            Button("Add Name…") {
                name = ""
                adding = true
            }
            .secondaryButton()
            .disabled(finding)
            Spacer()
            Button("Cancel") { close() }
                .keyboardShortcut(.cancelAction)
                .secondaryButton()
            Group {
                if searchError == nil {
                    Button("Anonymize", action: prepare)
                        .buttonStyle(.primary)
                        // The window gives Return to its default button before the field sees it; Return in a label keeps the label.
                        .keyboardShortcut(editingLabel == nil ? .defaultAction : nil)
                } else {
                    Button("Use Speakers Only", action: prepare)
                        .secondaryButton()
                }
            }
            .disabled(finding || people.contains { Anonymizer.clean($0.label).isEmpty }
                      || (!people.contains(where: \.included) && numbers.isEmpty))
        }
        .fontDesign(.rounded)
    }

    /// The Instrument's progress line, as onboarding's download has it: what the search does, how long, and how far.
    private var searching: some View {
        let step = progress ?? .init(done: 0, parts: 1)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                // The ruler says it to VoiceOver, with how far.
                Typeset(step.status, .body, Instrument.ink2).accessibilityHidden(true)
                Spacer(minLength: Space.sm)
                TimelineView(.periodic(from: started, by: 1)) { time in
                    Typeset(Transcript.clock(time.date.timeIntervalSince(started)), .bodyDigits, Instrument.ink2)
                }
                .accessibilityHidden(true)
            }
            ProgressRuler(step.status, value: step.fraction).frame(height: 26, alignment: .top).clipped() // grid: ok as onboarding's `.ob-ruler`
        }
    }

    private func searchAgain() {
        finding = true
        (progress, started) = (nil, .now)
        searchError = nil
        search += 1
    }

    private func prepare() {
        writeError = nil
        // The transcript changed while the sheet was open: that text was not searched, so nothing may be written from it.
        guard model.detectionText == text else { return searchAgain() }
        guard let copy = model.prepare(people.map { Person(label: Anonymizer.clean($0.label), forms: $0.forms, included: $0.included, kind: $0.kind) })
        else { return close() }
        if searchError == nil, copy.leftovers.isEmpty { return write(copy) }
        self.copy = copy
        checkShown = .now
    }

    private func write(_ copy: AnonymizedCopy) {
        if model.write(copy) {
            saved = model.savedCopy
            // Its row in the library is chosen, so the window shows where it went.
            model.select(saved?.id)
            // A note that was not written: shown here like a failed save, since the sheet covers the window's alert.
            writeError = model.error
            model.error = nil
            AccessibilityNotification.Announcement(["Anonymized copy saved and opened", writeError?.errorDescription].compactMap(\.self).joined(separator: ". ")).post()
            return
        }
        // Here, not in the window's alert: the sheet covers the window.
        writeError = model.error
        model.error = nil
        AccessibilityNotification.Announcement(writeError?.errorDescription ?? "").post()
    }

    private func problem(_ failure: Failure) -> some View {
        Label {
            FailureText(failure: failure)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
                    GridRow {
                        // Empty cells of fixed size: a flexible one would get a share of the spare width.
                        Color.clear.frame(width: 0, height: 0)
                        Text("Label")
                        Text("Name and forms")
                        Text("Found").gridColumnAlignment(.trailing)
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Paper.ink2)
                    rule(Paper.edgeSoft)
                    let hasKinds = people.contains { $0.kind != .person }
                    ForEach(Kind.allCases, id: \.self) { kind in
                        if hasKinds, people.contains(where: { $0.kind == kind }) {
                            GridRow {
                                Color.clear.frame(width: 0, height: 0)
                                Text(kind.title)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Paper.ink2)
                                    .accessibilityAddTraits(.isHeader)
                            }
                        }
                        ForEach($people, id: \.forms) { $person in
                            if person.kind == kind {
                                let name = person.forms.first ?? person.label
                                GridRow {
                                    Toggle("Replace \(name)", isOn: $person.included)
                                        .toggleStyle(.paperCheckbox)
                                        .labelsHidden()
                                        .accessibilityLabel("Replace \(name)")
                                        .help("Replace this name")
                                    TextField("Label", text: $person.label)
                                        .focused($editingLabel, equals: person.forms)
                                        .foregroundStyle(person.included ? Paper.ink : Paper.ink2)
                                        .paperField()
                                        .frame(width: 136)
                                        .accessibilityLabel("Label for \(name)")
                                        .help("Give two people the same label to merge them")
                                    Text(forms(person))
                                        .foregroundStyle(person.included ? Paper.ink : Paper.ink2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    count(person.forms.reduce(0) { $0 + counts[$1, default: 0] })
                                }
                                rule(Paper.rule)
                            }
                        }
                    }
                    if !numbers.isEmpty {
                        GridRow(alignment: .top) {
                            Color.clear.frame(width: 0, height: 0)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("Also replaced:")
                                    .foregroundStyle(Paper.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(numbers.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
                                    .monospacedDigit()
                            }
                            .gridCellColumns(2)
                            count(numbers.values.reduce(0, +))
                        }
                        rule(Paper.rule)
                    }
                }
            }
            .fitsContent(max: 440)
        }
    }

    /// A hairline across the whole table.
    private func rule(_ color: Color) -> some View {
        Hairline(color: color).gridCellUnsizedAxes(.horizontal)
    }

    private func count(_ number: Int) -> some View {
        Text("\(number)").font(.system(size: 12, design: .rounded).monospacedDigit())
    }

    @ViewBuilder
    private func check(_ copy: AnonymizedCopy) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Check these words")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .accessibilityAddTraits(.isHeader)
            Text("Not saved yet.").foregroundStyle(Paper.ink2)
        }
        if let writeError { problem(writeError) }
        if searchError != nil { problem(Failure("The text was not searched for names", fix: "Go back and press Try Again.")) }
        if !copy.leftovers.isEmpty {
            ScrollView {
                Text(copy.leftovers.map { "\($0.word) \($0.count)" }.joined(separator: ", "))
                    .monospacedDigit()
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fitsContent(max: 240)
        }
        HStack(spacing: Space.md) {
            Spacer()
            Button("Cancel") { close() }
                .keyboardShortcut(.cancelAction)
                .secondaryButton()
            Button("Back") {
                self.copy = nil
                writeError = nil
            }
            .secondaryButton()
            Button("Anonymize") {
                guard Date.now.timeIntervalSince(checkShown) > NSEvent.doubleClickInterval else { return }
                write(copy)
            }
            .buttonStyle(.primary)
            .keyboardShortcut(.defaultAction)
        }
        .fontDesign(.rounded)
    }

    /// Where the files went: the copy, open and chosen in the library, and its note; each in Finder from here.
    @ViewBuilder
    private func done(_ saved: AppModel.SavedCopy) -> some View {
        Text("Anonymized copy saved")
            .font(.system(size: 20, weight: .semibold, design: .rounded))
            .accessibilityAddTraits(.isHeader)
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.md, verticalSpacing: Space.md) {
            GridRow {
                Text("Library").foregroundStyle(Paper.ink2)
                // Its file's name: the row's title is the original's.
                Text(saved.id)
                    .lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Show Copy in Finder") { if let item = model.library.first(where: { $0.id == saved.id }) { model.showInFinder(item) } }
                    .secondaryButton()
            }
            if let note = saved.note {
                let folder = note.deletingLastPathComponent()
                GridRow {
                    Text("Notes folder").foregroundStyle(Paper.ink2)
                    // The folder's name only; its path is in the tooltip, as in Settings, and Show Note in Finder opens it.
                    Text(folder.lastPathComponent)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(Projects.shown(folder.path))
                    Button("Show Note in Finder") { NSWorkspace.shared.activateFileViewerSelecting([note]) }
                        .secondaryButton()
                }
            }
        }
        .textSelection(.enabled)
        if let writeError { problem(writeError) }
        HStack(spacing: Space.md) {
            Spacer()
            Button("Done") { close() }
                .buttonStyle(.primary)
                .keyboardShortcut(.defaultAction)
        }
        .fontDesign(.rounded)
    }

    /// "Sara Holm 2, Holm 1": each form with how often it is replaced. On Anonymize Again, "New" marks a person
    /// the saved mapping does not have.
    private func forms(_ person: Person) -> AttributedString {
        var out = person.forms.enumerated().reduce(into: AttributedString()) { out, item in
            if item.offset > 0 { out += AttributedString(", ") }
            var count = AttributedString(" \(counts[item.element, default: 0])")
            count.foregroundColor = Paper.ink2
            out += AttributedString(item.element) + count
        }
        if !model.people.isEmpty, !model.people.contains(where: { !Set($0.forms).isDisjoint(with: person.forms) }) {
            var new = AttributedString("  New")
            new.foregroundColor = Paper.ink
            out += new
        }
        return out
    }
}
