// grid: boards
import SwiftUI
import TranscribeKit

/// The Instrument's own menus, sheets and alerts (docs/design/instrument/SPEC.md "Own menus, sheets and alerts"), drawn in the window.
///   ContentView().overlaysHere()                    the window's root: what opens inside it is drawn over it, and it is out of reach meanwhile
///   Button { open = true } label: { KeyLabel("Share", icon: .share) }.buttonStyle(.key())
///       .ownMenu("Share", isOpen: $open, [.init("Copy Transcript") { … }, .separator, .init("Share…") { … }], at: .init(…))
///   page.ownAlert("The recording is silent", isOpen: $silent, "Test the microphone.")
///   page.ownDialog("Set Up Transcript", isOpen: $setup, width: 400, keys: [.cancel()]) { … }
///   Button { … } … .opens($setup)                   the key that opens a dialog: Return and Down open it too, and focus comes back to it
struct MenuLine {
    /// Empty: a separator.
    let name: String
    var detail = ""
    /// Nil where the menu has no marks.
    var checked: Bool?
    var off = false
    /// Opens another menu beside it (`.pm-r`).
    var more = false
    var action: () -> Void = {}

    init(_ name: String, detail: String = "", checked: Bool? = nil, off: Bool = false, more: Bool = false, action: @escaping () -> Void = {}) {
        (self.name, self.detail, self.checked, self.off, self.more, self.action) = (name, detail, checked, off, more, action)
    }

    static let separator = MenuLine("")

    /// Its name, if it can be chosen.
    fileprivate var open: String? { name.isEmpty || off ? nil : name }
}

/// Where a menu opens: this point of it lies so far from this point of what opens it. It stays in the window.
struct MenuPlace {
    var opener: UnitPoint, menu: UnitPoint, x: CGFloat, y: CGFloat
}

/// A key of a dialog. Return presses the ink key, Escape presses Cancel.
struct DialogKey {
    enum Role { case plain, ink, cancel }

    let name: String
    let role: Role
    let action: () -> Void

    init(_ name: String, _ role: Role = .plain, action: @escaping () -> Void = {}) { (self.name, self.role, self.action) = (name, role, action) }

    static func cancel(action: @escaping () -> Void = {}) -> DialogKey { .init("Cancel", .cancel, action: action) }
}

/// Where a dialog stands: in the middle, on a scrim, or over the page, so far from its edges. `tip`: over the page as well, in the
/// V5 boards' popover look (`.tip`, `Slab.Kind.tip`), beside the key that opens it, and so far from the top left of the view it is on:
/// in full screen onboarding's page is not at the window's.
enum DialogPlace {
    case middle
    case over(Alignment, EdgeInsets)
    case tip(EdgeInsets)
}

extension View {
    /// On what opens it: a click, Space, Return or Down. `keys` false: those keys are the opener's own (a library row's menu opens on a
    /// right-click), and focus goes back to where it was.
    func ownMenu(_ name: String, isOpen: Binding<Bool>, _ lines: [MenuLine], width: CGFloat = 190, at place: MenuPlace, keys: Bool = true) -> some View {
        modifier(Opens(isOpen: isOpen, keys: keys))
            .modifier(Shows(isOpen: isOpen, kind: .menu(name, lines, width, place)))
    }

    /// `keys`: from the left. None: only Escape and a click outside close it. `onCancel`: runs after they close it; nil: they don't.
    func ownDialog(_ name: String, isOpen: Binding<Bool>, width: CGFloat, at place: DialogPlace = .middle, keys: [DialogKey] = [],
                   onCancel: (() -> Void)? = {}, @ViewBuilder content: () -> some View) -> some View {
        modifier(Shows(isOpen: isOpen, kind: .dialog(name, nil, keys, place, width, AnyView(content())), onCancel: onCancel))
    }

    /// `message`: what is in `backticks` is a command.
    /// `width`: 440 for three keys with long words (`S-12-folder-change`).
    func ownAlert(_ title: String, isOpen: Binding<Bool>, _ message: String, keys: [DialogKey] = [.init("OK", .ink)], width: CGFloat = 360) -> some View {
        modifier(Shows(isOpen: isOpen, kind: .dialog(title, message, keys, .middle, width, AnyView(AlertWords(title: title, message: message)))))
    }

    /// On the key that opens a dialog.
    func opens(_ isOpen: Binding<Bool>) -> some View { modifier(Opens(isOpen: isOpen)) }

    /// On the window's root, and only there.
    func overlaysHere() -> some View { modifier(Stage()) }
}

// MARK: - Bodies

struct MenuBody: View {
    let lines: [MenuLine]
    var lit: Int?
    var width: CGFloat = 190
    /// A line's fill under its words, as a drop target's (`.pm .item.drop`).
    var fill: (Int) -> Color = { _ in .clear }
    var placed: (Int, CGRect) -> Void = { _, _ in }

    var body: some View {
        VStack(spacing: 1) { // grid: ok the board's gap
            ForEach(lines.indices, id: \.self) { index in
                let line = lines[index]
                if line.name.isEmpty {
                    Instrument.separator.frame(height: 1).padding(.vertical, Instrument.menuSeparatorGap).padding(.horizontal, 11)
                } else {
                    HStack(spacing: 8) {
                        KeyLabel(line.name)
                        if !line.detail.isEmpty {
                            Spacer(minLength: 0)
                            Typeset(line.detail, .menuTape, lit == index ? Instrument.onInk : Instrument.ink)
                        }
                        if line.more {
                            Spacer(minLength: 0)
                            GlyphImage(.more, size: 14).foregroundStyle(lit == index ? Instrument.onInk : Instrument.ink).accessibilityHidden(true)
                        }
                    }
                    .menuLine(checked: line.checked, lit: lit == index, ink: lit == index ? Instrument.onInk : Instrument.ink)
                    .background(fill(index), in: RoundedRectangle(cornerRadius: Instrument.litLine, style: .continuous)) // grid: ok the lit line's corner
                    .opacity(line.off ? Instrument.disabledOpacity : 1)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Stage.space)) } action: { placed(index, $0) }
                }
            }
        }
        .padding(EdgeInsets(top: 7, leading: 7, bottom: 11, trailing: 7))
        .frame(width: width)
        .slab(.menu)
    }
}

struct DialogBody<Content: View>: View {
    var kind = Slab.Kind.alert
    let width: CGFloat
    let keys: [DialogKey]
    var press: (DialogKey) -> Void = { _ in }
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { // grid: ok the board's gap
            content
            if !keys.isEmpty {
                HStack(spacing: 12) {
                    ForEach(keys.indices, id: \.self) { index in
                        Button { press(keys[index]) } label: { KeyLabel(keys[index].name) }
                            .buttonStyle(.key(.regular, keys[index].role == .ink ? .ink : .plain))
                            // Three keys fill an alert: none gives up its words.
                            .fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(kind.inset)
        .padding(.bottom, kind.travel)
        .frame(width: width, alignment: .leading)
        .slab(kind)
    }
}

/// An alert's title and message.
struct AlertWords: View {
    let title, message: String

    var body: some View {
        Typeset(title, .bodyTitle, Instrument.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        // A failure that knows no fix has only its title.
        if !message.isEmpty { CodeWords(text: message) }
    }
}

/// A text whose commands, marked as `code`, stand in SF Mono on plates.
struct CodeWords: View {
    let text: String
    var style = TypeStyle.bodyDigits
    var color = Instrument.ink2
    /// The commands' own color, when it is not the text's.
    var code: Color?

    var body: some View {
        // Its plates are drawn under it: a text with a renderer of its own gets the system's font smoothing.
        words
            // A selectable text draws without its renderer: the plates are never selectable, the words may be.
            .background { words.textRenderer(CodePlates()).textSelection(.disabled).accessibilityHidden(true) }
            .typeset(text.replacing("`", with: ""), style, color)
            .fixedSize(horizontal: false, vertical: true)
            // shortcut: in CSS a line with a command is 0.375 pt higher; this counts commands, as each board has one a line. Count lines when one has two.
            .padding(.bottom, 0.375 * CGFloat(text.split(separator: "`", omittingEmptySubsequences: false).count / 2)) // grid: ok the board's line
    }

    private var words: Text {
        text.split(separator: "`", omittingEmptySubsequences: false).enumerated().reduce(Text("")) { text, part in
            guard part.offset % 2 == 1 else { return Text("\(text)\(Text(part.element))") }
            // The plate's 5 pt beside the command. A space that breaks no line is 0.6 of its size wide in SF Mono.
            let edge = Text("\u{a0}").font(TypeStyle(size: 5 / 0.6, line: 18, mono: true).font)
            var command = Text(part.element).font(TypeStyle.code.font)
            if let code { command = command.foregroundStyle(code) }
            let plated = Text("\(edge)\(command)\(edge)").customAttribute(CodePlate())
            return Text("\(text)\(plated)")
        }
    }
}

private struct CodePlate: TextAttribute {}

/// Only the plates under the commands in a text.
private struct CodePlates: TextRenderer {
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            let code = line.filter { $0[CodePlate.self] != nil }
            // Two commands in one line have words between them.
            for part in code.chunked(by: { abs($0.typographicBounds.rect.maxX - $1.typographicBounds.rect.minX) < 1 }) {
                let boxes = part.map(\.typographicBounds)
                guard let high = boxes.max(by: { $0.ascent < $1.ascent }) else { continue }
                let box = boxes.dropFirst().reduce(boxes[0].rect) { $0.union($1.rect) }
                let plate = CGRect(x: box.minX, y: high.origin.y - high.ascent - 1, width: box.width, height: high.ascent + high.descent + 2)
                context.fill(Path(roundedRect: plate, cornerRadius: 4, style: .circular), with: .color(Instrument.codeFill))
            }
        }
    }
}

private extension Array {
    func chunked(by together: (Element, Element) -> Bool) -> [[Element]] {
        reduce(into: []) { chunks, element in
            if let last = chunks.last?.last, together(last, element) { chunks[chunks.count - 1].append(element) } else { chunks.append([element]) }
        }
    }
}

// MARK: - Opening

/// Keys that open what `isOpen` shows, and focus back to them when it closes. A click is the button's own.
private struct Opens: ViewModifier {
    @Binding var isOpen: Bool
    var keys = true
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        if keys {
            content
                .focused($focused)
                .onKeyPress(keys: [.space, .return, .downArrow], phases: .down) { _ in
                    isOpen = true
                    return .handled
                }
                .onChange(of: isOpen) { if !isOpen { focused = true } }
        } else {
            content
        }
    }
}

private struct Shows: ViewModifier {
    @Binding var isOpen: Bool
    let kind: Shown.Kind
    var onCancel: (() -> Void)? = {}
    @Namespace private var id

    func body(content: Content) -> some View {
        content.transformAnchorPreference(key: ShownKey.self, value: .bounds) { shown, bounds in
            if isOpen { shown.append(Shown(id: id, bounds: bounds, kind: kind, onCancel: onCancel) { isOpen = false }) }
        }
    }
}

/// One open menu or dialog.
private struct Shown: Identifiable {
    enum Kind {
        case menu(String, [MenuLine], CGFloat, MenuPlace)
        /// Its name; an alert's message; keys, place, width, content.
        case dialog(String, String?, [DialogKey], DialogPlace, CGFloat, AnyView)
    }

    let id: Namespace.ID
    let bounds: Anchor<CGRect>
    let kind: Kind
    /// After Escape or a click outside has closed it; nil: they leave it open.
    let onCancel: (() -> Void)?
    let close: () -> Void
}

private struct ShownKey: PreferenceKey {
    static var defaultValue: [Shown] { [] }
    static func reduce(value: inout [Shown], nextValue: () -> [Shown]) { value += nextValue() }
}

/// A window's content, and over it what is open.
private struct Stage: ViewModifier {
    nonisolated static let space = "stage"
    @State private var covered = false

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!covered)
            .accessibilityHidden(covered)
            .overlayPreferenceValue(ShownKey.self) { shown in
                GeometryReader { area in
                    ForEach(shown) { LayerView(shown: $0, opener: area[$0.bounds]) }
                }
                .ignoresSafeArea()
                .onChange(of: shown.isEmpty, initial: true) { covered = !shown.isEmpty }
            }
            .transformPreference(ShownKey.self) { $0 = [] }
    }
}

extension EnvironmentValues {
    /// Under a scrim already: a second one is not drawn.
    @Entry fileprivate var scrimmed = false
}

/// A menu in the window, with one corner at a place, moved until it is whole.
private struct Placed: Layout {
    let opener: CGRect
    let place: MenuPlace

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for menu in subviews {
            let size = menu.sizeThatFits(.unspecified)
            let x = opener.minX + place.opener.x * opener.width + place.x - place.menu.x * size.width
            let y = opener.minY + place.opener.y * opener.height + place.y - place.menu.y * size.height
            menu.place(at: CGPoint(x: bounds.minX + max(0, min(x, bounds.width - size.width)), y: bounds.minY + max(0, min(y, bounds.height - size.height))), proposal: .unspecified)
        }
    }
}

// MARK: - The layer

/// SwiftUI has no menu or dialog of its own look, and cannot keep focus in a part of a window: the layer is AppKit, what it shows is SwiftUI.
private struct LayerView: NSViewRepresentable {
    let shown: Shown
    let opener: CGRect

    func makeNSView(context: Context) -> Layer { Layer(self, context.environment) }

    func updateNSView(_ layer: Layer, context: Context) { layer.update(self, context.environment) }
}

private final class Layer: NSView {
    /// The open layers, the topmost last: only that one has the keyboard.
    private static var open: [Layer] = []

    private var view: LayerView
    private var environment: EnvironmentValues
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    private var items: [MenuItemView] = []
    private var places: [Int: CGRect] = [:]
    /// A dialog's body.
    private var body = CGRect.zero
    private var lit: Int? { didSet { if lit != oldValue { draw() } } }
    private var typed = "", typedAt: TimeInterval = 0
    private weak var home: NSWindow?
    private weak var previous: NSResponder?
    private let opened = ProcessInfo.processInfo.systemUptime
    private let byMouse = [.leftMouseDown, .leftMouseUp, .rightMouseDown].contains(NSApp.currentEvent?.type)
    private var after: (() -> Void)?
    private var watches: [Any] = []
    private var focusWatch: NSKeyValueObservation?

    init(_ view: LayerView, _ environment: EnvironmentValues) {
        (self.view, self.environment) = (view, environment)
        super.init(frame: .zero)
        host.autoresizingMask = [.width, .height]
        // As large as the layer, not as its content.
        host.sizingOptions = []
        // The layer is the whole window: the title bar's safe area would move what is placed in it down.
        host.safeAreaRegions = []
        addSubview(host)
        focusRingType = .none
        setAccessibilityElement(true)
        setAccessibilityModal(true)
        update(view, environment)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    func update(_ view: LayerView, _ environment: EnvironmentValues) {
        (self.view, self.environment) = (view, environment)
        switch view.shown.kind {
        case .menu(let name, let lines, _, _):
            setAccessibilityRole(.menu)
            setAccessibilityLabel(name)
            let open = lines.indices.filter { !lines[$0].name.isEmpty }
            while items.count > open.count { items.removeLast().removeFromSuperview() }
            while items.count < open.count {
                items.append(MenuItemView())
                addSubview(items.last!)
            }
            for (item, index) in zip(items, open) { item.update(lines[index], index) }
            setAccessibilityChildren(items)
            if let lit, !lines.indices.contains(lit) || lines[lit].open == nil { light(nil) }
        case .dialog(let name, let message, _, _, _, _):
            // What WebKit calls role="dialog" and role="alertdialog", so VoiceOver knows them.
            setAccessibilityRole(.group)
            setAccessibilitySubrole(.init(rawValue: message == nil ? "AXApplicationDialog" : "AXApplicationAlertDialog"))
            setAccessibilityRoleDescription(message == nil ? "dialog" : "alert")
            setAccessibilityLabel(name)
            setAccessibilityHelp(message?.replacing("`", with: ""))
        }
        draw()
    }

    private func draw() {
        var environment = environment
        let scrimmed = environment.scrimmed
        let content: AnyView
        switch view.shown.kind {
        case .menu(_, let lines, let width, let place):
            content = AnyView(Placed(opener: view.opener, place: place) {
                MenuBody(lines: lines, lit: lit, width: width, placed: { [weak self] in self?.place($0, $1) })
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Stage.space)) } action: { [weak self] in self?.body = $0 }
            }
            .accessibilityHidden(true))
        case .dialog(_, _, let keys, let place, let width, let inside):
            let alignment: Alignment, kind: Slab.Kind
            var insets: EdgeInsets
            switch place {
            case .middle: (alignment, insets, kind) = (.center, EdgeInsets(), .alert)
            case .over(let corner, let edges): (alignment, insets, kind) = (corner, edges, .over)
            case .tip(let edges):
                (alignment, insets, kind) = (.topLeading, edges, .tip)
                insets.top += view.opener.minY
                insets.leading += view.opener.minX
            }
            let onScrim = kind.travel == Slab.Kind.alert.travel
            environment.scrimmed = scrimmed || onScrim
            content = AnyView(DialogBody(kind: kind, width: width, keys: keys, press: { [weak self] in self?.press($0) }, content: { inside })
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Stage.space)) } action: { [weak self] in self?.body = $0 }
                .padding(insets)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                .background { if onScrim, !scrimmed { Instrument.scrim } }
                .overlaysHere())
        }
        host.rootView = AnyView(content.coordinateSpace(.named(Stage.space)).environment(\.self, environment))
    }

    private var menuName: String {
        if case .menu(let name, _, _, _) = view.shown.kind { name } else { "" }
    }

    private func place(_ index: Int, _ place: CGRect) {
        places[index] = place
        items.first { $0.index == index }?.frame = place
    }

    // MARK: Focus

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        Self.open.append(self)
        home = window
        previous = window.firstResponder
        // Not while SwiftUI updates.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil else { return }
            window.makeFirstResponder(self)
            if let lit = Snapshot.menuLit(menu: menuName) { light(lit) } else if !byMouse { move(.first) }
        }
        focusWatch = window.observe(\.firstResponder) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.keepFocus() }
        }
        watches = [
            // A menu closes when the window is left, as the system's do; a dialog stays, as a sheet does, or switching apps would
            // press its Cancel (and end the onboarding for good).
            NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self, case .menu = self.view.shown.kind { self.cancel() } }
            },
        ]
        let keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.takes(event) == true } ? nil : event
        }
        if let keys { watches.append(keys) }
    }

    override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        // Also when it goes straight to another window: the watches belong to this one.
        guard new !== window, !watches.isEmpty else { return }
        Self.open.removeAll { $0 === self }
        focusWatch = nil
        NotificationCenter.default.removeObserver(watches[0])
        watches.dropFirst().forEach(NSEvent.removeMonitor)
        watches = []
        // Nil when the window itself goes: it may not be held any more.
        guard let window = home else { return }
        let previous = previous, after = after
        DispatchQueue.main.async {
            // Not from a layer that opened meanwhile.
            let top = Self.open.last { $0.window === window }
            if top?.holds(previous) != false, (previous as? NSView)?.window === window { window.makeFirstResponder(previous) }
            after?()
        }
    }

    private var isTop: Bool { Self.open.last { $0.window === window } === self }

    private func holds(_ responder: NSResponder?) -> Bool { (responder as? NSView)?.isDescendant(of: self) == true }

    /// Focus that leaves the layer (Tab past its end, a click on nothing) comes back into it.
    private func keepFocus() {
        guard isTop, let window, !holds(window.firstResponder) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, isTop, !holds(window.firstResponder) else { return }
            window.makeFirstResponder(self)
        }
    }

    // MARK: Keys

    /// Before anyone else: the keys of the layer itself, the shortcuts it stops, and a click beside it.
    private func takes(_ event: NSEvent) -> Bool {
        guard isTop, event.window === window, window?.attachedSheet == nil else { return false }
        if event.type != .keyDown {
            guard !body.contains(convert(event.locationInWindow, from: nil)) else { return false }
            // The second click of the double-click that opened it.
            if event.clickCount < 2 || event.timestamp - opened > NSEvent.doubleClickInterval { cancel() }
            // Its place in the window closes it and does nothing else; the window's own frame still moves it.
            return bounds.contains(convert(event.locationInWindow, from: nil))
        }
        if event.modifierFlags.contains(.command) {
            let over: MenuKeys.Over = if case .menu = view.shown.kind { .menu } else { .dialog }
            return event.stopsShortcut(under: over)
        }
        guard event.modifierFlags.isDisjoint(with: [.control, .option]) else { return false }
        // Held, Escape closes one layer, not the one under it too.
        let escape = event.charactersIgnoringModifiers == "\u{1b}", enter = [.carriageReturn, .enter].contains(event.specialKey)
        switch view.shown.kind {
        case .menu(_, let lines, _, _):
            if escape { if !event.isARepeat { cancel() } } else { menu(event, enter: enter, lines) }
            return true
        case .dialog(_, _, let keys, _, _, _):
            let text = window?.firstResponder as? NSTextView
            // An input method has the keys first, and a text of several lines its Return.
            if text?.hasMarkedText() == true { return false }
            if escape, !event.isARepeat { cancel() }
            if event.specialKey == .tab || event.specialKey == .backTab, text?.isFieldEditor != false {
                tab(back: event.modifierFlags.contains(.shift))
                return true
            }
            guard enter, text?.isFieldEditor != false, let ink = keys.first(where: { $0.role == .ink }) else { return escape }
            // A Return still held from opening it presses nothing.
            if !event.isARepeat { press(ink) }
            return true
        }
    }

    /// Round what takes focus in a dialog, in reading order. The window's own order goes on behind it.
    private func tab(back: Bool) {
        // Only now does SwiftUI make the views that take the focus of its controls.
        window?.recalculateKeyViewLoop()
        // Not into a stop: a field's editor is in the field.
        func stops(_ view: NSView) -> [NSView] { view.canBecomeKeyView ? [view] : view.subviews.flatMap(stops) }
        func place(_ view: NSView) -> CGRect { view.convert(view.bounds, to: self) }
        let order = stops(host).sorted { (one: NSView, other: NSView) -> Bool in
            let (one, other) = (place(one), place(other))
            return abs(one.midY - other.midY) < 8 ? one.minX < other.minX : one.midY < other.midY
        }
        guard !order.isEmpty else { return }
        let focus = window?.firstResponder as? NSView
        let at = order.firstIndex { focus?.isDescendant(of: $0) == true }
        let next = at.map { ($0 + (back ? -1 : 1) + order.count) % order.count } ?? (back ? order.count - 1 : 0)
        window?.makeFirstResponder(order[next])
    }

    private func menu(_ event: NSEvent, enter: Bool, _ lines: [MenuLine]) {
        let space = event.characters == " "
        if let key = event.specialKey, let step = [.upArrow: .up, .downArrow: .down, .home: .first, .end: .last][key] as MenuKeys.Step? {
            typed = ""
            move(step)
        } else if enter || space && !types(event, lines) {
            if !event.isARepeat, let lit { choose(lit) }
        } else if !space, event.specialKey == nil {
            _ = types(event, lines)
        }
    }

    /// Letters typed soon after each other are one name's start.
    private func types(_ event: NSEvent, _ lines: [MenuLine]) -> Bool {
        guard let letters = event.characters, !letters.isEmpty else { return false }
        let start = event.timestamp - typedAt < 1 ? typed : ""
        if start.isEmpty, letters == " " { return false }
        guard let index = MenuKeys.find(start + letters, from: lit, in: lines.map(\.open)) else { return false }
        (typed, typedAt) = (start + letters, event.timestamp)
        light(index)
        return true
    }

    private func move(_ step: MenuKeys.Step) {
        guard case .menu(_, let lines, _, _) = view.shown.kind else { return }
        light(MenuKeys.move(step, from: lit, in: lines.map(\.open)))
    }

    /// The lit line has the focus, so VoiceOver reads it.
    private func light(_ index: Int?) {
        lit = index
        window?.makeFirstResponder(items.first { $0.index == index } ?? self)
    }

    // MARK: Closing

    fileprivate func choose(_ index: Int) {
        guard case .menu(_, let lines, _, _) = view.shown.kind, lines.indices.contains(index), lines[index].open != nil else { return }
        close(then: lines[index].action)
    }

    private func press(_ key: DialogKey) { close(then: key.action) }

    private func cancel() {
        guard case .dialog(_, _, let keys, _, _, _) = view.shown.kind else { return close() }
        guard let onCancel = view.shown.onCancel else { return }
        let key = keys.first { $0.role == .cancel }?.action
        close { key?(); onCancel() }
    }

    /// Once: what it does comes after it is gone and focus is back.
    private func close(then action: (() -> Void)? = nil) {
        guard after == nil else { return }
        after = action ?? {}
        view.shown.close()
    }

    override func accessibilityPerformCancel() -> Bool {
        cancel()
        return after != nil
    }

    // MARK: Mouse

    /// Nothing under it is met, and a menu's mouse is the menu's.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let here = convert(point, from: superview)
        guard bounds.contains(here) else { return nil }
        if case .dialog = view.shown.kind, body.contains(here) { return super.hitTest(point) ?? self }
        return self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        if case .menu = view.shown.kind {
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        }
    }

    override func mouseMoved(with event: NSEvent) { follow(event) }
    override func mouseDragged(with event: NSEvent) { follow(event) }
    override func mouseExited(with event: NSEvent) { follow(event) }
    override func mouseDown(with event: NSEvent) { follow(event) }
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        // The second click of a double-click never presses what has just appeared under the pointer.
        guard event.clickCount < 2 || event.timestamp - opened > NSEvent.doubleClickInterval, let index = line(at: event) else { return }
        choose(index)
    }

    private func follow(_ event: NSEvent) {
        guard case .menu = view.shown.kind, Snapshot.followsPointer else { return }
        let index = line(at: event)
        if index != lit { light(index) }
    }

    private func line(at event: NSEvent) -> Int? {
        guard case .menu(_, let lines, _, _) = view.shown.kind else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        return places.first { $0.value.contains(point) && lines.indices.contains($0.key) && lines[$0.key].open != nil }?.key
    }

    /// A line as AppKit and VoiceOver know it. What lies under it draws it.
    private final class MenuItemView: NSView {
        private(set) var index = 0
        private var line = MenuLine.separator

        func update(_ line: MenuLine, _ index: Int) {
            (self.line, self.index) = (line, index)
            focusRingType = .none
            setAccessibilityElement(true)
            setAccessibilityRole(.menuItem)
            setAccessibilityLabel([line.name, line.detail].filter { !$0.isEmpty }.joined(separator: ", "))
            setAccessibilitySelected(line.checked == true)
            setAccessibilityEnabled(line.open != nil)
        }

        override var acceptsFirstResponder: Bool { line.open != nil }
        override var canBecomeKeyView: Bool { false }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func accessibilityPerformPress() -> Bool {
            guard line.open != nil else { return false }
            (superview as? Layer)?.choose(index)
            return true
        }
    }
}

extension NSEvent {
    /// Whether this Command key is a shortcut that does not work under what is open (MenuKeys.passes). Stopped, it still edits a
    /// field with an arrow or Delete outside a menu; other keys would only beep.
    func stopsShortcut(under over: MenuKeys.Over) -> Bool {
        // shortcut: spelled from the characters, so a non-Latin layout loses Edit's under a dialog; use the key code if that matters.
        let shortcut = [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧")].filter { modifierFlags.contains($0.0) }.map(\.1)
            .joined() + "⌘" + (charactersIgnoringModifiers ?? "").uppercased()
        guard !MenuKeys.passes(shortcut, under: over) else { return false }
        if over != .menu, specialKey != nil { (window?.firstResponder as? NSTextView)?.keyDown(with: self) }
        return true
    }
}
