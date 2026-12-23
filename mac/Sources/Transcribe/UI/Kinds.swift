// grid: boards
import SwiftUI
import TranscribeKit

/// The Instrument's other kinds (docs/design/instrument/SPEC.md "Kinds"; keys are in Keys.swift). Real controls underneath, the boards' look.
///   Choice("Speakers", selection: $who, options: [.init("Detect", 0)], look: .track(first: 72))
///   Choices("Languages in your meetings", selection: $spoken, options: [.init("Swedish", "sv"), .init("English", "en")])
///   Field("Name of speaker 1", text: $name, prompt: "Speaker 1")
///   SeekRuler("Position", value: $at, length: 44) { "\(clock($0)) of 0:44" }
///   ProgressRuler("Progress", value: 0.62)
///   VStack { … }.opening(.display)        .opening(.paper)        .slab(.machine)        .paper()
///   Button { … } label: { KeyLabel("Copy", icon: .copy) }.buttonStyle(.printed())
///   Button { … } label: { Typeset("0:07", .time, Instrument.blue) }.buttonStyle(.printedLink)
///   Toggle("Star Turn", isOn: $star).toggleStyle(.star(shown: hovering))
///   LibraryCard(…)

// MARK: - What every flat control shares

/// Hover, press and keyboard focus of a control that does not stand up.
private struct Touched { let hover, pressed, focus, enabled: Bool }

private struct Touch<Content: View>: View {
    var pressed = false
    @ViewBuilder let content: (Touched) -> Content
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.keyFocused) private var focused
    @Environment(\.forcedState) private var forced

    var body: some View {
        let down = enabled && (pressed || forced == .pressed || forced == .moving)
        content(Touched(hover: enabled && (hovering || forced == .hover || down && forced != .moving), pressed: down, focus: focused || forced == .focus, enabled: enabled))
            .contentShape(Rectangle())
            .modifier(FollowsPointer(hovering: $hovering, pressed: pressed))
    }
}

extension View {
    /// CSS's outline: the focus ring of what does not stand up. `radius`: the control's own.
    func outline(_ shown: Bool, radius: CGFloat, offset: CGFloat) -> some View {
        overlay {
            if shown {
                let out = offset + Instrument.ringWidth
                RoundedRectangle(cornerRadius: radius + out, style: .circular)
                    .strokeBorder(Instrument.blue, lineWidth: Instrument.ringWidth)
                    .padding(-out)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

private extension View {
    /// The same as `keyLook` for a button's words, in a color.
    func words(_ type: TypeStyle, _ ink: Color, gap: CGFloat = 8) -> some View {
        environment(\.keyLook, KeyLook(type: type, gap: gap, ink: ink))
    }
}

extension EnvironmentValues {
    /// Inside a display, where the ruler has the display's colors.
    @Entry var onDisplay = false
}

// MARK: - Choice of one

/// One of several: the chosen one is filled and stands up, the others are words in a cut-in track, or keys beside it. Radio buttons, or the
/// tabs of Settings, under one tab stop; the arrow keys choose.
struct Choice<Value: Hashable>: View {
    enum Look: Equatable {
        /// Small words in a track; the first is so wide, the others share the rest.
        case track(first: CGFloat)
        /// Settings.
        case tabs
        /// Small keys that stand together.
        case joined

        /// The chosen one answers the pointer, though it stays.
        fileprivate var pressesChosen: Bool { self != .tabs && self != .joined }
    }

    struct Option {
        let name: String, value: Value, icon: Glyph?
        /// In a track: so wide, where the board gives each its own width.
        let width: CGFloat?
        init(_ name: String, _ value: Value, icon: Glyph? = nil, width: CGFloat? = nil) {
            (self.name, self.value, self.icon, self.width) = (name, value, icon, width)
        }
    }

    private let name: String
    @Binding private var selection: Value
    private let options: [Option]
    private let look: Look
    @State private var focused = false
    @State private var places: [Int: CGRect] = [:]
    @Environment(\.isEnabled) private var enabled
    @Environment(\.forcedState) private var forced

    /// `name`: what it chooses, for VoiceOver.
    init(_ name: String, selection: Binding<Value>, options: [Option], look: Look) {
        (self.name, _selection, self.options, self.look) = (name, selection, options, look)
    }

    var body: some View {
        track
            .coordinateSpace(.named("choice"))
            // SwiftUI has no radio button of its own look: what VoiceOver and the keyboard meet lies over it.
            .accessibilityElement(children: .ignore)
            .accessibilityHidden(true)
            .overlay {
                Radios(name: name, options: options.map(\.name), chosen: options.firstIndex { $0.value == selection }, tabs: look == .tabs,
                       enabled: enabled, places: places, focused: $focused) { selection = options[$0].value }
            }
    }

    @ViewBuilder private var track: some View {
        switch look {
        case .track: row(1).padding(.horizontal, 4).frame(height: 40).background { Opening(.track, corner: 20, round: 14) }
        case .tabs: row(2).padding(.horizontal, 5).frame(height: 46).fixedSize().background { Opening(.track, corner: 23, round: 21) } // grid: ok the board's tabs
        case .joined: row(2)
        }
    }

    private func row(_ gap: CGFloat) -> some View {
        HStack(spacing: gap) { // grid: ok the boards' gaps
            ForEach(options.indices, id: \.self) { index in
                let option = options[index], chosen = option.value == selection
                // With none chosen, the first has the focus.
                let ring = (focused || forced == .focus) && (chosen || index == 0 && !options.contains { $0.value == selection })
                Button { selection = option.value } label: { KeyLabel(option.name, icon: option.icon) }
                    .buttonStyle(KeyStyle(face: Face(look: look, chosen: chosen, first: index == 0, last: index == options.count - 1, ring: ring, width: option.width)))
                    .allowsHitTesting(!chosen || look.pressesChosen)
                    .focusable(false)
                    // A snapshot moves the first word that is not chosen, as the boards' step does.
                    .environment(\.forcedState, forced == .focus || chosen && !look.pressesChosen || forced == .moving && index != options.firstIndex { $0.value != selection } ? nil : forced)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("choice")) } action: { places[index] = $0 }
            }
        }
    }

    private struct Face: ButtonStyle {
        let look: Look
        let chosen, first, last, ring: Bool
        let width: CGFloat?
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func makeBody(configuration: Configuration) -> some View { key(configuration).environment(\.keyFocused, ring) }

        @ViewBuilder private func key(_ configuration: Configuration) -> some View {
            switch look {
            case .track(let width):
                Group {
                    if chosen {
                        KeyFace(size: KeySize(cap: 28, travel: 3, corner: 14, inset: 0, gap: 8, type: .keyOn), tone: .ink, fill: .center, chosen: true)
                            .makeBody(configuration: configuration)
                            // The cap stands up out of its wall where it is chosen, and goes down it where it was (`keyUp`).
                            .transition(AnyTransition.opacity.combined(with: .offset(y: 3)).animation(Move.keyUp.animation(reduceMotion: reduceMotion))) // grid: ok a key's travel
                    } else {
                        Word(configuration: configuration)
                    }
                }
                .frame(width: self.width ?? (first ? width : nil))
            case .tabs:
                if chosen {
                    KeyFace(size: KeySize(cap: 33, travel: 3, corner: 17, inset: 16, gap: 8, type: .label), tone: .ink, fill: .center, chosen: true)
                        .makeBody(configuration: configuration)
                        .frame(minWidth: 128)
                } else {
                    Tab(configuration: configuration)
                }
            case .joined:
                KeyFace(size: .small, tone: chosen ? .ink : .plain, joined: first ? .trailing : last ? .leading : [.leading, .trailing], chosen: chosen)
                    .makeBody(configuration: configuration)
            }
        }
    }

    /// A word in a track. Pressed, it goes down like a key.
    private struct Word: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.forcedState) private var forced
        @Environment(\.frozenAt) private var frozenAt
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            Touch(pressed: configuration.isPressed) { touch in
                let move = touch.pressed ? Move.keyDown : .keyUp
                configuration.label
                    .words(.keyDigits, touch.enabled ? touch.hover ? Instrument.ink : Instrument.ink2 : Instrument.disabledInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .animation(move.animation(reduceMotion: reduceMotion)) {
                        $0.offset(y: move.travel(3, down: touch.pressed, frozenAt: forced == .moving ? frozenAt : nil)) // grid: ok a key's travel
                    }
                    .padding(.bottom, 3) // grid: ok a key's travel
                    .background { if touch.hover { RoundedRectangle(cornerRadius: 12, style: .circular).fill(Instrument.hoverTrack) } }
            }
        }
    }

    private struct Tab: View {
        let configuration: ButtonStyleConfiguration

        var body: some View {
            Touch(pressed: configuration.isPressed) { touch in
                configuration.label
                    .words(.key, touch.enabled ? touch.hover ? Instrument.ink : Instrument.ink2 : Instrument.disabledInk, gap: 7)
                    .padding(.horizontal, 16)
                    .frame(minWidth: 128, minHeight: 36)
                    .background { if touch.hover { RoundedRectangle(cornerRadius: 17, style: .circular).fill(touch.pressed ? Instrument.pressTab : Instrument.hover) } } // grid: ok the board's corner
            }
        }
    }
}

/// A choice of one as AppKit knows it: radio buttons or tabs, of which the chosen one is the tab stop. Drawn by what lies under them, where
/// clicks go.
private struct Radios: NSViewRepresentable {
    let name: String, options: [String], chosen: Int?, tabs: Bool, enabled: Bool, places: [Int: CGRect]
    @Binding var focused: Bool
    let choose: (Int) -> Void

    func makeNSView(context: Context) -> Group { Group() }

    func updateNSView(_ group: Group, context: Context) { group.update(self) }

    final class Group: NSView {
        private var items: [Item] = []

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func update(_ choice: Radios) {
            setAccessibilityElement(true)
            setAccessibilityRole(choice.tabs ? .tabGroup : .radioGroup)
            setAccessibilityLabel(choice.name)
            let had = hasFocus
            while items.count > choice.options.count {
                let gone = items.removeLast()
                gone.choice = nil
                gone.removeFromSuperview()
            }
            while items.count < choice.options.count {
                items.append(Item())
                addSubview(items.last!)
            }
            for (index, item) in items.enumerated() { item.update(choice, index) }
            // A click chose another one, or it was turned off: focus goes with the choice, or away. Not while SwiftUI updates.
            DispatchQueue.main.async { [self] in
                guard hasFocus || had && window?.firstResponder === window else { return }
                if !choice.enabled || items.isEmpty {
                    window?.makeFirstResponder(nil)
                    choice.focused = false
                } else if let index = choice.chosen ?? (hasFocus ? nil : 0), items.indices.contains(index), window?.firstResponder !== items[index] {
                    window?.makeFirstResponder(items[index])
                }
            }
        }

        private var hasFocus: Bool { items.contains { $0 === window?.firstResponder } }

        fileprivate func choose(_ index: Int) -> Bool {
            guard let choice = items[index].choice, choice.enabled else { return false }
            choice.choose(index)
            if hasFocus { window?.makeFirstResponder(items[index]) }
            return true
        }
    }

    final class Item: NSView {
        fileprivate var choice: Radios?
        private var index = 0

        func update(_ choice: Radios, _ index: Int) {
            (self.choice, self.index) = (choice, index)
            frame = choice.places[index] ?? .zero
            focusRingType = .none
            setAccessibilityElement(true)
            setAccessibilityRole(.radioButton)
            setAccessibilitySubrole(choice.tabs ? .tabButtonSubrole : nil)
            setAccessibilityLabel(choice.options[index])
            setAccessibilityValue(index == choice.chosen ? 1 : 0)
            setAccessibilitySelected(index == choice.chosen)
            setAccessibilityEnabled(choice.enabled)
        }

        override var acceptsFirstResponder: Bool { choice?.enabled == true }
        override var canBecomeKeyView: Bool { super.canBecomeKeyView && NSApp.isFullKeyboardAccessEnabled && index == choice?.chosen ?? 0 }

        override func becomeFirstResponder() -> Bool {
            choice?.focused = true
            return true
        }

        override func resignFirstResponder() -> Bool {
            choice?.focused = false
            return true
        }

        override func keyDown(with event: NSEvent) {
            switch event.specialKey {
            case .leftArrow, .upArrow: step(-1)
            case .rightArrow, .downArrow: step(1)
            case nil where event.charactersIgnoringModifiers == " ": choose(index)
            default: super.keyDown(with: event)
            }
        }

        override func accessibilityPerformPress() -> Bool { choose(index) }

        private func step(_ by: Int) {
            guard let choice else { return }
            choose(((choice.chosen ?? -by) + by + choice.options.count) % choice.options.count)
        }

        @discardableResult private func choose(_ index: Int) -> Bool { (superview as? Group)?.choose(index) ?? false }
    }
}

// MARK: - Choice of several

/// Any of several: small keys under their group's label, plain when off and ink when on. On, a key stands up as the chosen one of a choice
/// does: never coral and no lamp, for nothing here is live (a latch's lamp is). Each key is a toggle button and a tab stop of its own, and
/// Space toggles it; VoiceOver meets them in a group named as the label. They wrap into rows as wide as their place.
struct Choices<Value: Hashable>: View {
    private let name: String
    @Binding private var selection: Set<Value>
    private let options: [Choice<Value>.Option]

    /// `name`: the group's label, shown above the keys and read by VoiceOver.
    init(_ name: String, selection: Binding<Set<Value>>, options: [Choice<Value>.Option]) {
        (self.name, _selection, self.options) = (name, selection, options)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { // grid: ok the legend's margin
            Typeset(name, .note, Instrument.ink2).accessibilityHidden(true)
            // The boards' gap is 10 between caps; a key's wall, 3 under its cap, hangs in it.
            Rows(columnGap: 8, rowGap: 10 - KeySize.choices.travel) {
                ForEach(options, id: \.value) { option in
                    let on = selection.contains(option.value)
                    Button {
                        if on { selection.remove(option.value) } else { selection.insert(option.value) }
                    } label: { KeyLabel(option.name, icon: option.icon) }
                        .buttonStyle(.key(.choices, on ? .ink : .plain))
                        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }

    /// Left to right, a new row where the next would not fit, as CSS's `flex-wrap`.
    private struct Rows: Layout {
        let columnGap, rowGap: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let places = place(subviews, in: proposal.width ?? .infinity)
            return CGSize(width: places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for (subview, frame) in zip(subviews, place(subviews, in: bounds.width)) {
                subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
            }
        }

        private func place(_ subviews: Subviews, in width: CGFloat) -> [CGRect] {
            var out: [CGRect] = [], at = CGPoint.zero, tallest: CGFloat = 0
            for subview in subviews {
                let size = subview.sizeThatFits(.unspecified)
                if at.x > 0, at.x + size.width > width { (at.x, at.y, tallest) = (0, at.y + tallest + rowGap, 0) }
                out.append(CGRect(origin: at, size: size))
                (at.x, tallest) = (at.x + size.width + columnGap, max(tallest, size.height))
            }
            return out
        }
    }
}

// MARK: - Field

/// What is written in a cut-in box. `problem`: what is wrong with it, for VoiceOver; its edge is heavy then. A change of `focusRequest`
/// gives it focus (a menu command's). `onCommit`: Return, or the focus leaving it.
struct Field: View {
    private let name: String
    private let focusRequest: Int
    @Binding private var text: String
    private let prompt: String
    private let problem: String?
    private let icon: Glyph?
    private let onCommit: (() -> Void)?
    @State private var hovering = false
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.forcedState) private var forced
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private static let corners = Corners(all: 16)

    init(_ name: String, text: Binding<String>, prompt: String = "", problem: String? = nil, icon: Glyph? = nil, focusRequest: Int = 0,
         onCommit: (() -> Void)? = nil) {
        (self.name, _text, self.prompt, self.problem, self.icon, self.focusRequest, self.onCommit) = (name, text, prompt, problem, icon, focusRequest, onCommit)
    }

    var body: some View {
        let ring = focused || forced == .focus
        // A search field waits, pale; another that is off is an empty edge.
        let off = !enabled && icon == nil
        // AppKit has its own color for a prompt and for a field that is off, so those two are drawn here.
        let drawn = text.isEmpty ? prompt : enabled ? nil : text
        TextField(name, text: $text, prompt: Text(verbatim: ""))
            .textFieldStyle(.plain)
            .focused($focused)
            .onSubmit { onCommit?() }
            .onChange(of: focused) { if !focused { onCommit?() } }
            .focusEffectDisabled()
            .frame(height: TypeStyle.body.line)
            .typeset(drawn == nil ? text : "", .body, enabled ? Instrument.ink : .clear)
            .overlay(alignment: .leading) {
                if let drawn {
                    Text(drawn).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .typeset(drawn, .body, off ? Instrument.disabledInk : text.isEmpty ? Instrument.ink2 : Instrument.ink)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(name)
            .accessibilityHint(problem ?? "")
            .padding(.leading, icon == nil ? 13 : 32)
            .padding(.trailing, 13) // grid: ok the board's inset
            .frame(height: 32)
            .overlay(alignment: .topLeading) {
                if let icon {
                    GlyphImage(icon, size: 14)
                        .foregroundStyle(Instrument.ink2)
                        .padding(.leading, 11).padding(.top, 9) // grid: ok the board's place
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background { if !off { well } }
            .overlay { if !ring { edge } }
            .overlay { if ring { FocusRing(corner: 16, out: Instrument.ringField) } }
            .opacity(enabled || off ? 1 : 0.6)
            .overlay { if !ring, contrast == .increased { edge } }
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            .onChange(of: focusRequest) { focused = true }
            .modifier(FollowsPointer(hovering: $hovering, pressed: false))
    }

    private var well: some View { Self.well(Self.corners, scheme) }

    /// The sunk sheet a field's words lie in.
    static func well(_ corners: Corners, _ scheme: ColorScheme) -> some View {
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size)
            context.clip(to: corners.path(in: box))
            context.fill(Path(box), with: .color(Instrument.sheet))
            context.insets(Instrument.fieldInset[scheme], in: box, corners: corners)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var edge: some View {
        Ring(corners: Self.corners, width: problem == nil ? 1 : Instrument.badWidth)
            .fill(!enabled && icon == nil ? contrast == .increased ? Instrument.edge : Instrument.disabledEdge : problem != nil ? Instrument.ink : enabled && (hovering || forced == .hover) ? Instrument.ink2 : Instrument.edge,
                  style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A command to copy (`.field.ag-cmd`): a field's well that only shows, in SF Mono. Its Copy key stands beside it. `.sunk`: the V5
/// boards' form, 28 high, in the onboarding well's own color and cut in, inset 10, cut at its end.
struct CommandField: View {
    enum Form { case field, sunk }

    let name: String
    let command: String
    var form = Form.field
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let sunk = form == .sunk, corners = Corners(all: sunk ? 14 : 16)
        Text(command)
            .lineLimit(1)
            // The path and `--mcp` at the end matter as much as the start; the V5 boards cut the end, and the tip has it whole.
            .truncationMode(sunk ? .tail : .middle)
            .help(command)
            // As wide as the well's inside, as a field's words are (`textBox`).
            .frame(maxWidth: .infinity, alignment: .leading)
            .typeset(command, .code, Instrument.ink)
            .textSelection(.enabled)
            .padding(.horizontal, sunk ? 10 : 13) // grid: ok the boards' insets
            .frame(height: sunk ? 28 : 32)
            .background {
                if sunk {
                    Canvas { context, size in
                        let box = CGRect(origin: .zero, size: size)
                        context.fill(corners.path(in: box.offsetBy(dx: 0, dy: 1)), with: .color(Instrument.Onboarding.cutLight))
                        context.drawLayer { context in
                            context.clip(to: corners.path(in: box))
                            context.fill(Path(box), with: .color(Instrument.Onboarding.well))
                            context.insets(Instrument.Onboarding.fieldCut[scheme], in: box, corners: corners)
                            if contrast == .increased { context.insets([.inset(0, 0, 0, 1, Instrument.edge)], in: box, corners: corners) }
                        }
                    }
                    .allowsHitTesting(false)
                } else {
                    Field.well(corners, scheme)
                }
            }
            .overlay { if !sunk { Ring(corners: corners, width: 1).fill(Instrument.edge, style: FillStyle(eoFill: true)).allowsHitTesting(false) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(command)
            .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Rulers

/// A ruler's ticks, the first part of them lit. `minutes`: a long meeting's, a tick a minute of so many seconds, with the tens in numbers.
struct Ticks: View {
    let lit: CGFloat
    var minutes: Double?
    /// The ruler's width, where the lit part may sweep (`ProgressRuler`): its edge then moves by a transform, which animates, not a frame.
    var fullWidth: CGFloat?
    @Environment(\.onDisplay) private var onDisplay

    var body: some View {
        // Both drawings are made once; as the time goes on only the lit one's mask moves.
        TickMarks(lit: false, onDisplay: onDisplay, minutes: minutes).equatable()
            .overlay(alignment: .leading) {
                TickMarks(lit: true, onDisplay: onDisplay, minutes: minutes).equatable().mask(alignment: .leading) {
                    if let fullWidth {
                        Rectangle().scaleEffect(x: fullWidth > 0 ? max(0, lit) / fullWidth : 0, anchor: .leading)
                    } else {
                        Rectangle().frame(width: max(0, lit))
                    }
                }
            }
            .overlay(alignment: .topLeading) { if let minutes { MinuteNumbers(length: minutes).equatable() } }
            .frame(height: 40)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The ticks, all lit or none. Equatable: drawn again only when the size or the place changes, not as the time goes on.
private struct TickMarks: View, Equatable {
    let lit: Bool
    let onDisplay: Bool
    let minutes: Double?

    nonisolated static func == (a: Self, b: Self) -> Bool { a.lit == b.lit && a.onDisplay == b.onDisplay && a.minutes == b.minutes }

    var body: some View {
        if let minutes {
            Canvas { context, box in
                // A point wider on each side: a tick at an end stands half outside.
                context.translateBy(x: 1, y: 0)
                for minute in Ruler.minutes(width: box.width - 2, length: minutes) {
                    let mark = CGRect(x: minute.x - 0.5, y: minute.long ? 10 : 15, width: 1, height: minute.long ? 18 : 9)
                    context.fill(Path(mark), with: .color(lit ? Instrument.ink : Instrument.tick))
                }
            }
            .padding(.horizontal, -1) // grid: ok room for a tick at an end
        } else {
            Canvas { context, size in
                let color = lit ? onDisplay ? Instrument.gi : Instrument.ink : onDisplay ? Instrument.gt : Instrument.tick
                for tick in Ruler.ticks(width: size.width) {
                    let mark = CGRect(x: tick.x, y: tick.long ? 10 : 15, width: 1, height: tick.long ? 20 : 10)
                    context.fill(Path(mark), with: .color(color))
                    if !lit, !onDisplay { context.fill(Path(mark.offsetBy(dx: 1, dy: 0)), with: .color(Instrument.tickLip)) }
                }
            }
        }
    }
}

/// A long meeting's ten minutes, under their ticks.
private struct MinuteNumbers: View, Equatable {
    let length: Double
    @State private var width: CGFloat = 0

    nonisolated static func == (a: Self, b: Self) -> Bool { a.length == b.length }

    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                ForEach(Ruler.minutes(width: width, length: length).filter { $0.number != nil }, id: \.x) { minute in
                    Typeset("\(minute.number!)", .minute, Instrument.ink2)
                        .fixedSize()
                        .frame(width: 40)
                        .offset(x: minute.x - 20, y: 36) // grid: ok under its tick, as on the board
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// How far something has come, 0…1; nil, not known yet: no tick lit (the board's `progLit3: 0px`).
struct ProgressRuler: View {
    private let name: String
    private let value: Double?
    private let running: Bool
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `running`: work that goes on by itself (a download), so a haze runs along the lit part (`RunningHaze`).
    init(_ name: String, value: Double?, running: Bool = false) { (self.name, self.value, self.running) = (name, value, running) }

    var body: some View {
        let lit = value.map { Ruler.lit($0, width: width) } ?? 0
        Ticks(lit: lit, fullWidth: width)
            // A new value sweeps the lit edge over the ticks, so they light one by one. Keyed on the value, not the lit width: the
            // first measure of the width (opening a screen) lights them at once.
            .animation(Move.follow.animation(reduceMotion: reduceMotion), value: value)
            .overlay(alignment: .leading) { if running, !reduceMotion, lit > 0 { RunningHaze(lit: lit) } }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .accessibilityRepresentation { ProgressView(name, value: value.map { min(1, max(0, $0)) }) }
    }
}

/// The board's `.ob-ruler .run`: a band of `Instrument.haze`, 40 pt wide, runs from before the ruler's start to its lit edge in
/// `Move.haze`, and again. Timed by the clock, so a new step's ruler goes on where the last one was. Snapshots stand it before the
/// start (out of sight) or at `\.frozenAt`.
private struct RunningHaze: View {
    let lit: CGFloat
    @Environment(\.frozenAt) private var frozenAt
    private static let band: CGFloat = 40

    var body: some View {
        TimelineView(.animation(paused: GridProbes.enabled)) { timeline in
            let ms = GridProbes.enabled ? frozenAt ?? 0 : timeline.date.timeIntervalSinceReferenceDate * 1000
            let phase = ms.truncatingRemainder(dividingBy: Move.haze.ms) / Move.haze.ms
            LinearGradient(colors: [.clear, Instrument.haze, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.band)
                .offset(x: -Self.band + (lit + Self.band) * phase)
        }
        .frame(width: lit, alignment: .leading)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A place in a recording, in seconds. Click anywhere, drag the cap, or use the arrow keys (1 s), Page Up and Down (10 s), Home and End.
/// A long meeting's (board `lm-rul` in `S-4-long-meeting`) has a tick a minute, its stars over it and the page's band under it.
struct SeekRuler: View {
    /// What a long meeting's ruler shows besides its minutes: the starred turns' starts, and the page as parts of the recording.
    struct Marks {
        var stars: [Double] = []
        var band: (from: Double, width: Double)?
    }

    private let name: String
    @Binding private var value: Double
    private let length: Double
    private let marks: Marks?
    private let spoken: (Double) -> String
    /// Where on the cap it is held.
    @State private var held: CGFloat?
    @GestureState private var dragging = false
    @FocusState private var focused: Bool
    @Environment(\.forcedState) private var forced
    @Environment(\.frozenAt) private var frozenAt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let size = KeySize(cap: 32, travel: 3, corner: 9, inset: 0, gap: 0, type: .key)
    /// How far the cap goes down while it is held.
    private static let travel: CGFloat = 2
    private static let keys: [KeyEquivalent: Ruler.Step] = [.leftArrow: .back, .downArrow: .back, .rightArrow: .forward, .upArrow: .forward,
                                                            .pageDown: .pageBack, .pageUp: .pageForward, .home: .start, .end: .end]

    /// `spoken`: a place in words, for VoiceOver.
    /// `marks`: a long meeting's ruler.
    init(_ name: String, value: Binding<Double>, length: Double, marks: Marks? = nil, spoken: @escaping (Double) -> String) {
        (self.name, _value, self.length, self.marks, self.spoken) = (name, value, length, marks, spoken)
    }

    var body: some View {
        GeometryReader { area in
            let width = area.size.width, at = length > 0 ? width * min(1, max(0, value / length)) : 0
            Ticks(lit: at, minutes: marks == nil ? nil : length)
                .overlay(alignment: .topLeading) { if let marks { stars(marks.stars, width: width).equatable() } }
                .overlay(alignment: .topLeading) {
                    if let band = marks?.band {
                        RoundedRectangle(cornerRadius: 2).fill(Instrument.ink)
                            .frame(width: max(8, band.width * width), height: 4)
                            .offset(x: band.from * width, y: 30) // grid: ok the board's `.lm-pg`
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .topLeading) { cap.offset(x: at - Ruler.cap / 2, y: 2) } // grid: ok the cap's place
                .overlay {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(drag(width: width, at: at))
                        .padding(.horizontal, -Ruler.cap / 2)
                        // The stars stand over the ruler, and a click on one lands on its turn.
                        .padding(.top, marks?.stars.isEmpty == false ? -6 : 0) // grid: ok the board's `.lm-st`
                }
        }
        .frame(height: 40)
        // Also when the drag is taken from it, which has no end.
        .onChange(of: dragging) { if !dragging { held = nil } }
        .accessibilityRepresentation {
            // No `step`: a Slider with steps makes one tick per second each time the time changes (10 800 in three hours).
            Slider(value: Binding { value } set: { value = min(length, $0) }, in: 0 ... max(1, length)) { Text(name) }
                .accessibilityValue(spoken(value))
                .accessibilityAdjustableAction { move($0 == .increment ? .forward : .back) }
                // It would take the ruler's clicks and drags, and after `focusable` it does so anyway.
                .allowsHitTesting(false)
        }
        .focusable(interactions: .activate)
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: Set(Self.keys.keys)) { press in
            move(Self.keys[press.key]!)
            return .handled
        }
    }

    /// 1:1 from where the cap is taken; a press beside it brings it there.
    private func drag(width: CGFloat, at: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { touch in
                let x = touch.location.x - Ruler.cap / 2
                let press = held == nil
                let hold = held ?? Ruler.hold(at: x, cap: at)
                held = hold
                var place = Ruler.value(at: x, held: hold, width: width, length: length)
                // A click beside the cap on a long meeting's star or minute lands on it; a drag goes on from there by the pointer.
                if press, hold == 0, let marks, width > 0 {
                    let star = Ruler.snap(place, to: marks.stars, within: 4.5 * length / width)
                    place = star != place ? star : Ruler.snap(place, to: Array(stride(from: 0, through: length, by: 60)), within: 1.5 * length / width)
                }
                if place != value { value = place }
            }
            .updating($dragging) { _, dragging, _ in dragging = true }
    }

    private func move(_ step: Ruler.Step) { value = Ruler.move(step, from: value, length: length) }

    private func stars(_ stars: [Double], width: CGFloat) -> RulerStars { RulerStars(places: length > 0 ? stars.map { $0 / length * width } : []) }

    private var cap: some View {
        let down = held != nil || forced == .pressed || forced == .moving
        return KeyCap(size: Self.size)
            .overlay { RoundedRectangle(cornerRadius: 1).fill(Instrument.lamp).frame(width: 2, height: 16) }
            .frame(width: Ruler.cap, height: Self.size.cap)
            .animation(Move.keyUp.animation(reduceMotion: reduceMotion)) {
                $0.offset(y: Move.keyUp.travel(Self.travel, down: down, frozenAt: forced == .moving ? frozenAt : nil)) // grid: ok the cap's travel
            }
            .padding(.bottom, Self.size.travel)
            .background { KeyWall(size: Self.size) }
            .outline(focused || forced == .focus, radius: 8, offset: 3)
            .allowsHitTesting(false)
    }
}

/// A long meeting's stars over its ruler, at their turns' places in points. Equatable: not drawn again as the time goes on.
private struct RulerStars: View, Equatable {
    let places: [CGFloat]

    nonisolated static func == (a: Self, b: Self) -> Bool { a.places == b.places }

    var body: some View {
        ForEach(places.indices, id: \.self) { index in
            GlyphImage(.rulerStar, size: 9)
                .foregroundStyle(Instrument.lamp)
                .offset(x: places[index] - 4.5, y: -6) // grid: ok the board's `.lm-st`
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Cut in, and on top

/// What is read or watched, cut into the plate: paper, the display, the track of a choice. `round`: the boards cut its face round as well.
struct Opening: View {
    enum Kind { case paper, display, track }

    private let kind: Kind
    private let corners: Corners
    private let face: Corners
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(_ kind: Kind, corner: CGFloat = 30, round: CGFloat = 21) {
        (self.kind, corners, face) = (kind, Corners(all: corner), Corners(all: round / 0.7))
    }

    var body: some View {
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            context.dropping(Instrument.groundSunk[scheme]) { context in
                context.drawLayer { context in
                    context.clip(to: corners.path(in: box))
                    context.clip(to: face.roundPath(in: box))
                    let (fill, shade): (AnyShapeStyle, Shades) = switch kind {
                    case .paper: (AnyShapeStyle(Instrument.sheet), Instrument.openInset)
                    case .display: (AnyShapeStyle(Instrument.glass), Instrument.glassInset)
                    case .track: (AnyShapeStyle(Instrument.faceDown), Instrument.bevelDown)
                    }
                    context.fill(Path(box), with: .style(fill))
                    if kind == .display {
                        context.perforate(box, corner: max(corners.topLeading, face.topLeading))
                        context.insets(Instrument.plateInset[scheme], in: box, corners: face)
                    }
                    context.insets(shade[scheme], in: box, corners: face)
                }
                context.fill(corners.ring(in: box, width: 1),
                             with: contrast == .increased ? .color(Instrument.edge) : .style(kind == .track && scheme == .light ? Instrument.rimDown : Instrument.openRim),
                             style: FillStyle(eoFill: true))
            }
        }
        .padding(-2) // grid: ok room for its light edge
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What stands on the plate and carries parts: a sheet, an alert, a menu, a machine. A wall with a face on it; nothing of it can be pressed.
struct Slab: View {
    struct Kind {
        var corner, travel: CGFloat
        var face = Instrument.overFace, bevel = Instrument.overBevel, ground = Instrument.groundOver
        /// A dialog's insets on it, the boards' own: a sheet's and an alert's 24, what stands over the page without a scrim 20, a tip's
        /// 9 13 13.
        var inset = EdgeInsets(top: 24, leading: 24, bottom: 24, trailing: 24)

        static let over = Kind(corner: 30, travel: 5, inset: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20))
        static let alert = Kind(corner: 34, travel: 7)
        static let menu = Kind(corner: 22, travel: 4)
        /// Onboarding's popover (`.tip`, `V5-model`): radius 22 as the native continuous corner (R 22 × 1.528), a menu's wall of 4.
        static let tip = Kind(corner: 22 * 1.528, travel: 4, inset: EdgeInsets(top: 9, leading: 13, bottom: 13, trailing: 13))
        /// A body has the plate's color, so it never looks like a key.
        static let machine = Kind(corner: 34, travel: 8, face: Instrument.bodyFace, bevel: Instrument.bodyBevel, ground: Instrument.groundBody)
        /// The file's settings, in the display.
        static let panel = Kind(corner: 27, travel: 6, face: Instrument.bodyFace, bevel: Instrument.bodyBevel, ground: Instrument.groundPanel)
    }

    let kind: Kind
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    /// Room for the shadow.
    private static let reach: CGFloat = 64

    var body: some View {
        Canvas { context, size in
            context.slab(kind, in: CGRect(origin: .zero, size: size).insetBy(dx: Self.reach, dy: Self.reach))
        }
        .padding(-Self.reach)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension GraphicsContext {
    /// A slab in `box`, its wall at the bottom; also the microphone's base.
    func slab(_ kind: Slab.Kind, in box: CGRect) {
        let scheme = environment.colorScheme
        let wall = CGRect(x: box.minX, y: box.minY + kind.travel, width: box.width, height: box.height - kind.travel)
        let cap = wall.offsetBy(dx: 0, dy: -kind.travel), corners = Corners(all: kind.corner)
        // The boards cut every face round to the same corner.
        let face = Corners(all: 21 / 0.7)
        dropping(kind.ground[scheme]) { $0.fill(corners.path(in: wall), with: .style(Instrument.wall)) }
        drawLayer { context in
            context.clip(to: corners.path(in: cap))
            context.clip(to: face.roundPath(in: cap))
            context.fill(Path(cap), with: .style(kind.face))
            context.insets(kind.bevel[scheme], in: cap, corners: face)
        }
        let strong = environment.colorSchemeContrast == .increased
        fill(corners.ring(in: cap, width: strong ? 1 : Instrument.rimWidth[scheme]),
             with: strong ? .color(Instrument.edge) : .style(Instrument.rim), style: FillStyle(eoFill: true))
    }
}

extension View {
    /// Cut into the plate: what is in it is read in order.
    func opening(_ kind: Opening.Kind, corner: CGFloat = 30, round: CGFloat = 21) -> some View {
        environment(\.onDisplay, kind == .display)
            .accessibilityElement(children: .contain)
            .background { Opening(kind, corner: corner, round: round) }
    }

    /// On a body, a sheet or a menu. Its wall is in the frame, at the bottom.
    func slab(_ kind: Slab.Kind) -> some View {
        environment(\.onDisplay, false)
            .accessibilityElement(children: .contain)
            .background { Slab(kind: kind) }
    }

    /// The reading page, as high as the window. The library's plate throws its shade on its left edge.
    func paper() -> some View {
        accessibilityElement(children: .contain)
            .background { PaperFace() }
    }
}

private struct PaperFace: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Instrument.sheet
            .overlay {
                Canvas { context, size in
                    context.clip(to: Path(CGRect(origin: .zero, size: size)))
                    context.insets(Instrument.paperShade[scheme], in: CGRect(origin: .zero, size: size), corners: Corners(all: 0))
                }
            }
            .background { Sides(shades: Instrument.paperShade) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Lamps

/// The lamp under the recording's time (`S-2-recording`), as the launch film's: an LED with a pale middle that grades out to its
/// coral edge, and its light escaping over the display's metal to about two and a half of its radii. No hole or lip round it: lit,
/// it reads as a light, not a key. Still: it is on for the whole recording.
struct RecordingLamp: View {
    var body: some View {
        Circle()
            .fill(RadialGradient(stops: [.init(color: Instrument.ledCore, location: 0), .init(color: Instrument.gc, location: 0.8)],
                                 center: .center, startRadius: 0, endRadius: 8))
            .frame(width: 16, height: 16)
            .background {
                Circle()
                    .fill(RadialGradient(stops: [.init(color: Instrument.ledGlow, location: 0.4),
                                                 .init(color: Instrument.ledGlowFar, location: 0.65),
                                                 .init(color: Instrument.ledGlowFar.opacity(0), location: 1)],
                                         center: .center, startRadius: 0, endRadius: 20))
                    .frame(width: 40, height: 40) // grid: ok the film's glow, 2.5 lamp radii
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Scroll edges

/// The shadows a box throws, under it.
struct Sides: View {
    let shades: Shades
    var corner: CGFloat = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // Drawn, not a `.blur`: a snapshot without a Retina display draws the window into a bitmap (`Snapshot.capture`), which leaves out a layer's blur.
        let drops = shades[scheme].filter { $0.kind == .box }
        let room = drops.map { 3 * $0.radius + max(abs($0.x), abs($0.y)) }.max() ?? 0
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size).insetBy(dx: room, dy: room)
            for shade in drops.reversed() {
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: shade.radius))
                    layer.fill(RoundedRectangle(cornerRadius: corner, style: .circular).path(in: box.offsetBy(dx: shade.x, dy: shade.y)), with: .color(shade.color))
                }
            }
        }
        .padding(-room) // grid: ok room for the shadow
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The plate over what scrolls under it, with an edge: the key row (`bedShade`), the library's foot (`footShade`), and without the lip
/// its side (`sideShade`). As a background.
struct PlateEdge: View {
    let shades: Shades
    var lip = true

    var body: some View {
        Instrument.plate
            .overlay(alignment: .top) { if lip { Instrument.lip.frame(height: 1) } }
            .background { Sides(shades: shades) }
            .accessibilityHidden(true)
    }
}

/// The top edge of a list that scrolls under what stands over it.
struct ListEdge: View {
    var body: some View {
        VStack(spacing: 0) {
            Instrument.pe.frame(height: 1)
            Instrument.lip.frame(height: 1)
        }
        .padding(.top, -1) // grid: ok an edge
        .accessibilityHidden(true)
    }
}

/// The shade the paper throws on what is right of it.
struct PaperCast: View {
    var body: some View {
        Rectangle().fill(Instrument.cast)
            .frame(width: 16)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct Groove: View {
    var paint = Instrument.groove

    var body: some View {
        Rectangle().fill(paint)
            .frame(height: 2)
            .accessibilityHidden(true)
    }
}

/// A group's name in a list, which stays at the top while the group scrolls under it.
struct ListLabel: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Typeset(text, .group, Instrument.ink2)
            .accessibilityAddTraits(.isHeader)
            .padding(EdgeInsets(top: 8, leading: 18, bottom: 5, trailing: 10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                VStack(spacing: 0) {
                    Instrument.plate
                    LinearGradient(colors: [Instrument.plate, Instrument.plate.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 4)
                }
                .padding(.bottom, 4)
            }
    }
}

extension View {
    /// A list's last points fade out, so that it goes on is seen.
    func fadesOut() -> some View {
        mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 26) // grid: ok the board's fade
            }
        }
    }
}

// MARK: - Printed controls

/// A word printed on the paper or a body: Copy, Starred.
struct PrintedFace: ButtonStyle {
    var on = false
    /// 26: the running head's title (`.lm-ttl`).
    var height: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        Touch(pressed: configuration.isPressed) { touch in
            configuration.label
                .words(.key, touch.enabled ? Instrument.ink : Instrument.disabledInk)
                .padding(.horizontal, 8)
                .frame(height: height)
                .background { RoundedRectangle(cornerRadius: 7, style: .circular).fill(on ? Instrument.hi : touch.pressed ? Instrument.pressTab : touch.hover ? Instrument.hover : .clear) } // grid: ok the board's corner
                .outline(touch.focus, radius: 7, offset: 1)
        }
    }
}

extension PrimitiveButtonStyle where Self == KeyStyle<PrintedFace> {
    static func printed(height: CGFloat = 28) -> KeyStyle<PrintedFace> { KeyStyle(face: PrintedFace(height: height)) }
}

/// Copy, printed: `copy` puts the text on the clipboard, then a check stands in its icon's place for a moment, so the click shows.
/// Every copy key is this one.
struct CopyKey: View {
    /// For VoiceOver: Copy Summary.
    let name: String
    let copy: () -> Void
    @State private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            copy()
            withAnimation(Move.copied.animation(reduceMotion: reduceMotion)) { copied = true }
            AccessibilityNotification.Announcement("Copied").post()
        } label: { KeyLabel("Copy", icon: copied ? .check : .copy) }
            .buttonStyle(.printed())
            .accessibilityLabel(name)
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(1.5))
                withAnimation(Move.copied.animation(reduceMotion: reduceMotion)) { copied = false }
            }
    }
}

/// On or off, printed: lit, with three coral dots, when on. `star`: a star in the dots' place, coral when on, for Starred: its dots
/// off read as a ⋯ menu beside the word.
struct PrintedLatch: ToggleStyle {
    var star = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            // A click strikes the star in; the shortcut and Undo change the value without this, so at once.
            if star {
                withAnimation(Move.copied.animation(reduceMotion: reduceMotion)) { configuration.isOn.toggle() }
            } else {
                configuration.isOn.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                if star {
                    StarGlyph(on: configuration.isOn, off: Instrument.ink2).accessibilityHidden(true)
                } else {
                    Lamp(on: configuration.isOn)
                }
                configuration.label
            }
        }
        .buttonStyle(KeyStyle(face: PrintedFace(on: configuration.isOn)))
        .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
    }
}

extension ToggleStyle where Self == PrintedLatch {
    static var printed: PrintedLatch { .init() }
    static var printedStar: PrintedLatch { .init(star: true) }
}

/// A word in blue: a time, Show All. Its words are a `Typeset`.
struct LinkFace: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Touch(pressed: configuration.isPressed) { touch in
            configuration.label
                .underline(touch.hover)
                .outline(touch.focus, radius: 6, offset: 2)
        }
    }
}

/// The search field's clear key (`.lb-x0`): its cross in ink under the pointer.
struct ClearFace: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Touch(pressed: configuration.isPressed) { touch in
            configuration.label
                .foregroundStyle(touch.hover ? Instrument.ink : Instrument.ink2)
                .frame(width: 24, height: 24)
                .outline(touch.focus, radius: 8, offset: 0)
        }
    }
}

extension PrimitiveButtonStyle where Self == KeyStyle<LinkFace> {
    static var printedLink: KeyStyle<LinkFace> { KeyStyle(face: LinkFace()) }
}

/// A turn's star. `shown`: the pointer is on its turn; on, and with keyboard focus, it always shows.
struct StarStyle: ToggleStyle {
    var shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        // A click strikes the star in; the shortcut and Undo change the value without this, so at once.
        Button { withAnimation(Move.copied.animation(reduceMotion: reduceMotion)) { configuration.isOn.toggle() } } label: { configuration.label }
            .buttonStyle(KeyStyle(face: Face(on: configuration.isOn, shown: shown)))
            .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
    }

    private struct Face: ButtonStyle {
        let on, shown: Bool

        func makeBody(configuration: Configuration) -> some View {
            Touch(pressed: configuration.isPressed) { touch in
                StarGlyph(on: on, off: touch.hover ? Instrument.ink : Instrument.ink2)
                    .opacity(on || shown || touch.focus ? 1 : 0)
                    .frame(width: 28, height: 28)
                    .outline(touch.focus, radius: 6, offset: 2)
            }
        }
    }
}

/// A star, outlined or coral. Changed in an animation (a click), the new one takes the old one's place as Copy's check does (`KeyLabel`).
private struct StarGlyph: View {
    let on: Bool
    let off: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            GlyphImage(on ? .starOn : .star)
                .foregroundStyle(on ? Instrument.lamp : off)
                .id(on)
                .transition(.givesWay(reduceMotion))
        }
    }
}

extension ToggleStyle where Self == StarStyle {
    static func star(shown: Bool) -> StarStyle { StarStyle(shown: shown) }
}

// MARK: - Menu line

extension View {
    /// The words of a menu's line: ink where it is lit. `checked`: nil where the menu has no marks. The menu itself is in Menus.swift.
    func menuLine(checked: Bool?, lit: Bool, ink: Color) -> some View {
        HStack(spacing: 8) {
            if let checked {
                GlyphImage(.check, size: 14).foregroundStyle(ink).opacity(checked ? 1 : 0).accessibilityHidden(true)
            }
            words(.body, ink)
        }
        .padding(.horizontal, 11) // grid: ok the board's inset
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 30) // grid: ok the board's line
        .background { if lit { RoundedRectangle(cornerRadius: Instrument.litLine, style: .continuous).fill(Instrument.ink) } } // grid: ok the board's corner
    }
}

// MARK: - Library row

/// One recording or transcript in the library. The list gives it the choice, the arrow keys and the menu. `detail` gives way when the row is
/// narrow, `status` after it does not; `statusFirst` puts the status before it (an anonymized copy). A title's part after its last comma
/// stays whole and the part before it is cut. `live`: it is being recorded. `menuOpen`: its menu is. `ring`: a progress ring instead of
/// the icon. `why`: a line under the row, why it failed. `found`: the search's words, marked in the title and in `excerpt`, two lines
/// under the row from the transcript (`S-7-search`).
struct LibraryCard: View {
    enum Progress: Equatable { case done(Double), spinning }

    let icon: Glyph
    let title: String
    let detail: String
    var status = ""
    var statusFirst = false
    var chosen = false
    var live = false
    var menuOpen = false
    var ring: Progress?
    var why: String?
    var found = ""
    var excerpt: String?
    /// Renamed in the row (`S-7-rename`): the title is a field, given the typed words, or nil for Escape.
    var renaming: ((String?) -> Void)?
    let choose: () -> Void

    var body: some View {
        Button(action: choose) { EmptyView() }
            .buttonStyle(KeyStyle(face: Face(row: self)))
            // The list is the stop, its arrows choose (S26): with Keyboard navigation on, Tab would stop at every row too.
            .focusable(false)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .overlay(alignment: .top) {
                // Over the row, not in its button: the field takes its own clicks. The board's margins: 4 over the title, 8 before its words.
                if let renaming { TitleField(title: title, done: renaming).padding(EdgeInsets(top: 2, leading: 30, bottom: 0, trailing: 10)) } // grid: ok the board's field
            }
    }

    /// The title being renamed: the field kind, 24 high. Return or a click elsewhere gives its words (Return refuses no words),
    /// Escape nil.
    private struct TitleField: View {
        let done: (String?) -> Void
        @State private var text: String
        /// The caret after the title, nothing selected, as the board draws it.
        @State private var selection: TextSelection?
        @State private var finished = false
        @FocusState private var focused: Bool
        @Environment(\.colorScheme) private var scheme

        private static let corners = Corners(all: 12)

        init(title: String, done: @escaping (String?) -> Void) {
            (_text, self.done) = (State(initialValue: title), done)
        }

        var body: some View {
            // Not "Title": the open transcript's page has that field.
            TextField("New title", text: $text, selection: $selection, prompt: Text(verbatim: ""))
                .textFieldStyle(.plain)
                .focused($focused)
                .focusEffectDisabled()
                .frame(height: TypeStyle.rowChosen.line)
                .typeset(text, .rowChosen, Instrument.ink)
                .accessibilityLabel("New title")
                .padding(.horizontal, 8)
                .frame(height: 24) // grid: ok the board's field
                .background { Field.well(Self.corners, scheme) }
                // The board's title clips its field (`overflow: hidden`): the inner half of the ring shows.
                .overlay { FocusRing(corner: 12, out: 1).clipped() } // grid: ok the board's ring
                // After the key that opened it is done with: the list would take the focus back.
                .onAppear { DispatchQueue.main.async { focused = true } }
                .onSubmit {
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { NSSound.beep() } else { finish(text) }
                }
                .onKeyPress(.escape) {
                    finish(nil)
                    return .handled
                }
                // A click elsewhere keeps what was typed; no words keep the old title.
                .onChange(of: focused) {
                    // Taking focus selects all of it; the board draws the caret after the title.
                    if focused { DispatchQueue.main.async { selection = TextSelection(insertionPoint: text.endIndex) } } else { finish(text) }
                }
        }

        private func finish(_ words: String?) {
            guard !finished else { return }
            finished = true
            done(words)
        }
    }

    /// Title, time, length and status, each its own phrase (manual QA: VoiceOver down the library).
    private var spoken: String {
        let parts = (statusFirst ? status + detail : detail + status).split(separator: "·").map { $0.trimmingCharacters(in: .whitespaces) }
        return ([title] + parts + [why, excerpt].compactMap(\.self)).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private struct Face: ButtonStyle {
        let row: LibraryCard

        func makeBody(configuration: Configuration) -> some View { Look(row: row, pressed: configuration.isPressed) }
    }

    private struct Look: View {
        let row: LibraryCard
        let pressed: Bool
        @Environment(\.appearsActive) private var active
        @Environment(\.colorScheme) private var scheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private static let size = KeySize(cap: 44, travel: 3, corner: 18, inset: 0, gap: 0, type: .row)
        private static let corners = Corners(all: 18)
        private static let plateCorner: CGFloat = 7

        var body: some View {
            Touch(pressed: pressed) { touch in
                let stands = row.chosen && active
                words(touch)
                    .background {
                        if stands {
                            KeyCap(size: Self.size, rim: !touch.focus)
                        } else if row.chosen, !touch.focus {
                            Ring(corners: Self.corners, width: 1).fill(Instrument.edge, style: FillStyle(eoFill: true))
                        } else if touch.hover {
                            Wash(corners: Self.corners).fill(touch.pressed ? Instrument.pressRow : Instrument.hover)
                        }
                    }
                    .overlay { if row.menuOpen { Ring(corners: Self.corners, width: 1.5).fill(Instrument.ink2, style: FillStyle(eoFill: true)) } } // grid: ok the board's edge
                    .overlay { if touch.focus { FocusRing(corner: Self.size.corner, out: Instrument.ringField) } }
                    .padding(.bottom, Self.size.travel)
                    .background { if stands { KeyWall(size: Self.size) } }
            }
        }

        private func words(_ touch: Touched) -> some View {
            let titleStyle = row.chosen || row.live ? TypeStyle.rowChosen : .row
            let titleColor = touch.enabled || row.chosen || row.live ? Instrument.ink : Instrument.ink2
            let tall = row.why != nil || row.excerpt != nil
            return HStack(alignment: tall ? .top : .center, spacing: 8) {
                mark
                    .frame(width: 22, height: 22) // grid: ok the board's plate
                    .background { if row.chosen { plate } }
                    .padding(.top, tall ? 4 : 0) // grid: ok the board's tall row
                VStack(alignment: .leading, spacing: 0) {
                    if row.renaming != nil {
                        Color.clear.frame(height: titleStyle.line)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            marked(row.title, titleStyle, titleColor).lineLimit(1).fixedSize()
                            HStack(spacing: 0) {
                                marked(Self.head(of: row.title), titleStyle, titleColor).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                if let tail = Self.tail(of: row.title) { marked(tail, titleStyle, titleColor).lineLimit(1).fixedSize() }
                            }
                        }
                        .padding(.trailing, 3) // grid: ok the board's inset
                    }
                    ViewThatFits(in: .horizontal) {
                        // A text is as wide as its words rounded up to the pixel; the second starts where the words end, as WebKit's.
                        HStack(spacing: -0.5) { // grid: ok half a pixel of rounding
                            detail(first).fixedSize()
                            detail(second).fixedSize()
                        }
                        HStack(spacing: 0) {
                            if row.statusFirst {
                                detail(first).fixedSize()
                                detail(second).frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                detail(first).frame(maxWidth: .infinity, alignment: .leading)
                                detail(second).fixedSize()
                            }
                        }
                    }
                    if let why = row.why {
                        Typeset(why, .rowDetail, row.chosen ? Instrument.quiet : Instrument.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    if let excerpt = row.excerpt {
                        marked(excerpt, .rowDetail, row.chosen ? Instrument.quiet : Instrument.ink2, spaced: true)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2) // grid: ok the board's excerpt
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 8)
            .padding(.trailing, 5) // grid: ok the board's inset
            .padding(.top, tall ? 6 : 0) // grid: ok the board's tall row
            .padding(.bottom, tall ? 7 : 0) // grid: ok the board's tall row
            .frame(minHeight: Self.size.cap)
        }

        private var first: String { row.statusFirst ? row.status : row.detail }
        private var second: String { row.statusFirst ? row.detail : row.status }

        private var mark: some View {
            let color = row.chosen ? active ? Instrument.onInk : Instrument.plate : row.live ? Instrument.lamp : Instrument.ink2
            return ZStack {
                if let ring = row.ring {
                    StageRing(ring: ring).foregroundStyle(color).transition(.opacity)
                } else {
                    // When the work ends the ring gives way to the icon, as Copy's icon to its check (`KeyLabel`).
                    GlyphImage(row.icon).foregroundStyle(color).transition(.givesWay(reduceMotion))
                }
            }
            // Only on the mark, keyed on the ring's end: a row that opens or scrolls in shows its mark at once.
            .animation(Move.copied.animation(reduceMotion: reduceMotion), value: row.ring == nil)
        }

        /// The part of a title before its last comma, comma included; all of it if it has none.
        static func head(of title: String) -> String {
            guard let comma = title.range(of: ",", options: .backwards), comma.upperBound < title.endIndex else { return title }
            return String(title[..<comma.upperBound])
        }

        static func tail(of title: String) -> String? {
            let head = head(of: title)
            return head == title ? nil : String(title.dropFirst(head.count))
        }

        @ViewBuilder private var plate: some View {
            if active {
                Canvas { context, size in
                    let box = CGRect(origin: .zero, size: size), corners = Corners(all: Self.plateCorner / 0.7)
                    context.clip(to: corners.roundPath(in: box))
                    context.fill(Path(box), with: .style(Instrument.inkFace))
                    context.insets(Instrument.lbk[scheme], in: box, corners: corners)
                }
                .background { Sides(shades: Instrument.lbk, corner: Self.plateCorner) }
            } else {
                RoundedRectangle(cornerRadius: Self.plateCorner, style: .circular).fill(Instrument.ink2)
            }
        }

        /// The boards' word-spacing: each space 0.6 pt narrower.
        private func detail(_ text: String) -> some View {
            Text(Self.spaced(AttributedString(text))).typeset(text, .rowDetail, row.chosen ? Instrument.quiet : Instrument.ink2).lineLimit(1)
        }

        private static func spaced(_ text: AttributedString) -> AttributedString {
            var words = text
            for index in words.characters.indices where words.characters[index] == " " {
                words[index ..< words.characters.index(after: index)].tracking = -0.6
            }
            return words
        }

        /// The search's words in ink, bold and underlined (the board's `mark`). The lines are drawn under the words: a text with a
        /// renderer of its own gets the system's font smoothing.
        private func marked(_ text: String, _ style: TypeStyle, _ color: Color, spaced: Bool = false) -> some View {
            let bold: TypeStyle = style == .rowDetail ? .rowDetailFound : .rowFound
            let plain = { (part: Substring) in Text(spaced ? Self.spaced(AttributedString(part)) : AttributedString(part)) }
            var words = Text(""), rest = text.startIndex
            while !row.found.isEmpty, let hit = text.range(of: row.found, options: .caseInsensitive, range: rest ..< text.endIndex) {
                let found = Text(text[hit]).font(bold.font).foregroundStyle(Instrument.ink).customAttribute(Mark())
                words = Text("\(words)\(plain(text[rest ..< hit.lowerBound]))\(found)")
                rest = hit.upperBound
            }
            words = Text("\(words)\(plain(text[rest...]))")
            return words
                .background { if !row.found.isEmpty { words.textRenderer(Underlines()).accessibilityHidden(true) } }
                .typeset(text, style, color)
        }
    }

    private struct Mark: TextAttribute {}

    /// Only the lines under the search's words: 1 pt, 2 pt under the baseline (CSS's `text-underline-offset`).
    private struct Underlines: TextRenderer {
        func draw(layout: Text.Layout, in context: inout GraphicsContext) {
            for line in layout {
                for run in line where run[Mark.self] != nil {
                    let box = run.typographicBounds
                    context.fill(Path(CGRect(x: box.rect.minX, y: box.origin.y + 2, width: box.rect.width, height: 1)), with: .color(Instrument.ink))
                }
            }
        }
    }

    /// As wide as the native corner and the boards' round one both let it be.
    nonisolated private struct Wash: Shape {
        let corners: Corners
        func path(in rect: CGRect) -> Path { corners.path(in: rect).intersection(corners.roundPath(in: rect)) }
    }
}

/// A library row's progress ring (`.lb-ring`): 42 % drawn from the top, or a quarter that turns once in 1400 ms while it summarizes,
/// still under Reduce Motion (SPEC.md "Motion").
private struct StageRing: View {
    let ring: LibraryCard.Progress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A clock, not `withAnimation(.repeatForever())` from `.onAppear`: it turns whenever the row becomes Summarizing, also
        // in a row that was Transcribing, and stops with it.
        let still = ring != .spinning || Snapshot.voice != nil || Move.spin.animation(reduceMotion: reduceMotion) == nil
        TimelineView(.animation(paused: still)) { context in
            ZStack {
                Circle().stroke(lineWidth: 2).opacity(Instrument.ringTrack)
                switch ring {
                case .done(let done): Circle().trim(from: 0, to: done).stroke(lineWidth: 2).rotationEffect(.degrees(-90))
                case .spinning:
                    let turn = still ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Move.spin.ms / 1000) / (Move.spin.ms / 1000)
                    Circle().trim(from: 0, to: 0.26).stroke(lineWidth: 2).rotationEffect(.degrees(360 * turn))
                }
            }
        }
        .frame(width: 12, height: 12) // grid: ok the board's ring: r 6 in a 16 box
        .frame(width: 16, height: 16) // grid: ok the board's icon box
        .accessibilityHidden(true)
    }
}
