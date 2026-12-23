// grid: boards
import SwiftUI
import TranscribeKit

/// The Instrument's keys (docs/design/instrument/SPEC.md "Kinds"): a wall with a cap on it. The wall and the click area never move, the
/// cap travels. Every key is a real Button, Toggle or Menu in one of these styles, its words a `KeyLabel`.
///   Button { … } label: { KeyLabel("Share", icon: .share) }.buttonStyle(.key())
///   Button { … } label: { KeyLabel("Play", icon: .play) }.buttonStyle(.key(square: true))      an icon; the words are its name
///   Toggle(isOn: $on) { KeyLabel("Speakers") }.toggleStyle(.latch())
///   Toggle(isOn: $on) { Typeset("Replace Alva", .body, Instrument.ink) }.toggleStyle(.check)
///   KeyPicker("Model", selection: $model, options: [.init("Large", 0)])
///   Button { … } label: { Typeset("i", .group, Instrument.ink2) }.buttonStyle(.key(.mini, square: true)).opens($about).accessibilityLabel("About KB-Whisper Large")
struct KeySize: Equatable {
    /// The cap's height, how far it goes down, and where a corner starts.
    var cap, travel, corner: CGFloat
    /// Beside the words, and between them and their icon.
    var inset, gap: CGFloat
    var type: TypeStyle
    /// The key drawn so many times larger, as on the sheet of kinds.
    var zoom: CGFloat = 1
    /// Its words exactly as wide as Core Text sets them. Only where the error would add up into a place: the Small window's key row,
    /// whose pop-up gets what the keys leave. Elsewhere a spacer takes it, and rounded widths keep the words on the pixel where WebKit paints them.
    var exact = false
    /// The narrowest the whole cap may be: the words centre in it.
    var minWidth: CGFloat = 0

    static let regular = KeySize(cap: 36, travel: 4, corner: 18, inset: 17, gap: 8, type: .key)
    static let large = KeySize(cap: 50, travel: 6, corner: 24, inset: 26, gap: 10, type: .keyLarge)
    static let small = KeySize(cap: 28, travel: 3, corner: 14, inset: 13, gap: 8, type: .key)
    static let check = KeySize(cap: 20, travel: 3, corner: 10, inset: 0, gap: 0, type: .key)
    /// The info key (onboarding's model step, option C of V5-info-options): square, a letter on it, its name the label.
    static let mini = KeySize(cap: 24, travel: 3, corner: 12, inset: 0, gap: 0, type: .group)
    /// A key of the choice of several (Kinds.swift `Choices`): the boards' 30, radius 15, 14 beside the words.
    static let choices = KeySize(cap: 30, travel: 3, corner: 15, inset: 14, gap: 8, type: .key)
    /// The onboarding window's main key (`V5-*`): the boards' `.key.l` is 46 high, radius 23, wall 6, where the main window's large
    /// key is 50; 184 wide at least, so Continue and Get Started stand as wide as the longest step's key.
    static let bar = KeySize(cap: 46, travel: 6, corner: 23, inset: 28, gap: 10, type: .keyLarge, minWidth: 184)
    /// The bar's other keys: as high, on the regular key's wall of 4.
    static let barPlain = KeySize(cap: 46, travel: 4, corner: 23, inset: 22, gap: 10, type: .barKey)

    func enlarged(_ by: CGFloat) -> KeySize {
        var type = type
        (type.size, type.line) = (type.size * by, type.line * by)
        return KeySize(cap: cap * by, travel: travel * by, corner: corner * by, inset: inset * by, gap: gap * by, type: type, zoom: by, minWidth: minWidth * by)
    }
}

/// Ink is the main action, coral Record and Stop. `checked` is a check that is on.
enum KeyTone {
    case plain, ink, coral, checked

    fileprivate var paints: KeyPaints {
        switch self {
        case .plain: KeyPaints()
        case .ink: KeyPaints(face: Instrument.inkFace, hover: Instrument.inkHover, down: Instrument.inkDown, wall: Instrument.inkWall,
                             rim: Instrument.inkRim, rimDown: Instrument.inkRim, bevel: Instrument.inkBevel, bevelDown: Instrument.inkBevelDown, ink: Instrument.onInk)
        case .coral: KeyPaints(face: Instrument.coFace, hover: Instrument.coHover, down: Instrument.coDown, wall: Instrument.coWall,
                               rim: Instrument.coRim, rimDown: Instrument.coRim, bevel: Instrument.coBevel, bevelDown: Instrument.coBevelDown, ink: Instrument.onCo)
        case .checked: KeyPaints(down: Instrument.inkDown, rimDown: Instrument.inkRim, bevelDown: Shades(), ink: Instrument.onInk)
        }
    }
}

private struct KeyPaints {
    var face = Instrument.face, hover = Instrument.faceHover, down = Instrument.faceDown, wall = Instrument.wall
    var rim = Instrument.rim, rimDown = Instrument.rimDown
    var bevel = Instrument.bevel, bevelDown = Instrument.bevelDown
    var ink = Instrument.ink
}

// MARK: - Styles

/// What every button of the Instrument does, in the look of its face: it follows keyboard focus, and a double-click presses it once.
struct KeyStyle<Face: ButtonStyle>: PrimitiveButtonStyle {
    var face: Face

    func makeBody(configuration: Configuration) -> some View { Press(configuration: configuration, face: face) }

    private struct Press: View {
        let configuration: PrimitiveButtonStyleConfiguration
        let face: Face
        @State private var appeared: TimeInterval = 0

        var body: some View {
            Button(role: configuration.role) {
                // The second click of a double-click never presses a key that has just appeared under the pointer.
                if let click = NSApp.currentEvent, click.type == .leftMouseUp, click.clickCount > 1,
                   click.timestamp - appeared < NSEvent.doubleClickInterval { return }
                configuration.trigger()
            } label: { configuration.label }
                .buttonStyle(face)
                .modifier(FollowsFocus())
                .onAppear { appeared = ProcessInfo.processInfo.systemUptime }
        }
    }
}

extension PrimitiveButtonStyle where Self == KeyStyle<KeyFace> {
    /// A key that is a button. `held`: what it opened is open. `fill`: as wide as its place, its words there. `joined`: the sides on which
    /// another key stands 2 pt away.
    static func key(_ size: KeySize = .regular, _ tone: KeyTone = .plain, square: Bool = false, held: Bool = false,
                    fill: Alignment? = nil, joined: HorizontalEdge.Set = []) -> KeyStyle<KeyFace> {
        KeyStyle(face: KeyFace(size: size, tone: tone, square: square, held: held, fill: fill, joined: joined))
    }
}

/// On or off: pressed, with three coral dots, when on.
struct LatchStyle: ToggleStyle {
    var face: KeyFace

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: face.size.gap) {
                LatchLamp(on: configuration.isOn)
                configuration.label
            }
        }
        .buttonStyle(KeyStyle(face: face.held(configuration.isOn)))
        // A trait, not an `accessibilityRepresentation`: with one, keyboard focus landed on a nameless copy VoiceOver could not read.
        .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
    }
}

/// Greyed when disabled, so a latch that is on but not in force does not read as on.
private struct LatchLamp: View {
    let on: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View { Lamp(on: on).opacity(enabled ? 1 : Instrument.disabledOpacity) }
}

extension ToggleStyle where Self == LatchStyle {
    static func latch(_ size: KeySize = .regular, fill: Alignment? = nil) -> LatchStyle { LatchStyle(face: KeyFace(size: size, fill: fill, latch: true)) }
}

/// A check with its words beside it, inside the click area. `.labelsHidden()` hides them.
struct CheckStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { configuration.label }
            .buttonStyle(KeyStyle(face: KeyFace(size: .check, tone: configuration.isOn ? .checked : .plain, square: true, held: configuration.isOn, latch: true, mark: true)))
            .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
    }
}

extension ToggleStyle where Self == CheckStyle {
    static var check: CheckStyle { .init() }
}

/// A pop-up key: what is chosen, and the system's menu of the rest.
struct KeyPicker<Value: Hashable>: View {
    struct Option {
        let name: String, value: Value
        /// A second line, in the menu only (a model's needs).
        var detail: String?
        init(_ name: String, _ value: Value, detail: String? = nil) { (self.name, self.value, self.detail) = (name, value, detail) }
    }

    private let name: String
    @Binding private var selection: Value
    private let options: [Option]
    private let size: KeySize
    private let icon: Glyph?
    private let fill: Alignment?
    private let shortens: Bool
    /// Shortening, the key's width with all its words: a cut text is only as wide as what shows, and the key fills its room up to this.
    @State private var whole: CGFloat = 0

    /// `name`: what it chooses, for VoiceOver. `shortens`: in a row too narrow for it, its words end in an ellipsis and its icon goes (a Small window's key row).
    init(_ name: String, selection: Binding<Value>, options: [Option], size: KeySize = .regular, icon: Glyph? = nil, fill: Alignment? = nil,
         shortens: Bool = false) {
        (self.name, _selection, self.options, self.size, self.icon, self.fill, self.shortens) = (name, selection, options, size, icon, fill, shortens)
    }

    var body: some View {
        let chosen = options.first { $0.value == selection }?.name ?? ""
        Menu {
            // Toggles, not a Picker: only they give a menu item its subtitle (macOS 26), which VoiceOver reads after the title.
            ForEach(options, id: \.value) { option in
                Toggle(isOn: Binding { selection == option.value } set: { if $0 { selection = option.value } }) {
                    Text(option.name)
                    if let detail = option.detail { Text(detail) }
                }
            }
        } label: {
            KeyLabel(chosen, icon: shortens ? nil : icon)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(KeyFace(size: size, fill: shortens ? .leading : fill, popUp: true, shortens: shortens))
        .modifier(FollowsFocus())
        .fixedSize(horizontal: fill == nil && !shortens, vertical: true)
        // The board's `min-width: 96px`; it takes its room before a spacer beside it does.
        .frame(minWidth: shortens ? 96 : nil, maxWidth: shortens ? max(96, whole) : nil) // grid: ok the board's least width
        .background {
            if shortens {
                // A plain text, so it is not in the layout file.
                Text(chosen).font(size.type.font).fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { whole = $0 + size.inset + 32 } // grid: ok the chevron's room
            }
        }
        .layoutPriority(shortens ? 1 : 0)
        .accessibilityLabel(name)
        .accessibilityValue(chosen)
    }
}

/// Tells the key when keyboard focus is on its control: a button's own content is not told (`\.isFocused` stays false there).
/// The key draws the ring, so the system's is off.
struct FollowsFocus: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.focused($focused).environment(\.keyFocused, focused).focusEffectDisabled()
    }
}

// MARK: - The key itself

/// How a key looks and moves, under a button or a menu.
struct KeyFace: ButtonStyle {
    var size = KeySize.regular
    var tone = KeyTone.plain
    var square = false
    var held = false
    var fill: Alignment?
    var joined: HorizontalEdge.Set = []
    var popUp = false
    /// A pop-up key whose words may end in an ellipsis: 4 pt less beside its chevron, as on the boards.
    var shortens = false
    /// On or off, so `held` says which.
    var latch = false
    /// A check: its mark on the cap, its words beside it.
    var mark = false
    /// The chosen one of several: it stays up while it is pressed.
    var chosen = false
    /// Its words this far from the left edge, where a board says so (the project key's `.pj-k`, 11).
    var leading: CGFloat?
    /// Under the pointer, the sidebar's flat wash on its face (`.lb-r`, `.lb-f`) in place of the hover face, which in light mode hardly shows.
    var washes = false

    func held(_ on: Bool) -> KeyFace {
        var face = self
        face.held = on
        return face
    }

    func makeBody(configuration: Configuration) -> some View { Key(label: configuration.label, face: self, pressed: configuration.isPressed) }
}

private struct Key: View {
    let label: ButtonStyleConfiguration.Label
    let face: KeyFace
    let pressed: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.keyFocused) private var focused
    @Environment(\.forcedState) private var forced
    @Environment(\.frozenAt) private var frozenAt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.labelsVisibility) private var labels

    private var size: KeySize { face.size }

    var body: some View {
        // What begins to move: a button goes down, a latch or a check to what it now is.
        let press = pressed || forced == .pressed || forced == .moving && !face.latch
        let down = !enabled || face.held || press
        let state: KeyCap.State = !enabled ? .disabled : down ? .down : hovering || forced == .hover ? .hover : .rest
        HStack(spacing: 10) { // grid: ok the board's gap beside a check
            key(down: down, state: state)
            if face.mark, labels != .hidden { label }
        }
        .contentShape(Rectangle())
        .modifier(FollowsPointer(hovering: $hovering, pressed: pressed))
    }

    private func key(down: Bool, state: KeyCap.State) -> some View {
        content
            .environment(\.keyLook, KeyLook(type: size.type, gap: size.gap, square: face.square,
                                            ink: enabled ? face.tone.paints.ink : Instrument.disabledInk, zoom: size.zoom, exact: size.exact))
            .background { KeyCap(size: size, tone: face.tone, joined: face.joined, state: state, washes: face.washes) }
            // Only the place moves, and only it is animated: the faces change at once, as on the boards.
            .animation((down ? Move.keyDown : .keyUp).animation(reduceMotion: reduceMotion)) { $0.offset(y: face.chosen ? 0 : travel(down)) } // grid: ok a key's travel
            .padding(.bottom, size.travel)
            .background { if enabled { KeyWall(size: size, tone: face.tone, joined: face.joined, sunk: down) } }
            .overlay { if focused || forced == .focus { FocusRing(corner: size.corner, zoom: size.zoom) } }
    }

    @ViewBuilder private var content: some View {
        if face.mark {
            GlyphImage(.check, size: 14)
                .foregroundStyle(enabled ? face.tone.paints.ink : Instrument.disabledInk)
                // The mark punches in as the cap goes down, and back out the same way; only its scale and opacity animate.
                .animation(Move.lamp.animation(reduceMotion: reduceMotion)) { $0.scaleEffect(face.held ? 1 : 0.6).opacity(face.held ? 1 : 0) }
                .frame(width: size.cap, height: size.cap)
        } else if face.square {
            label.frame(width: size.cap, height: size.cap)
        } else {
            let outer = 16 * size.zoom
            label
                .padding(.leading, face.leading ?? (face.joined == .trailing ? outer : size.inset))
                .padding(.trailing, face.popUp ? (face.shortens ? 32 : 36) : face.joined == .leading ? outer : size.inset)
                .frame(minWidth: size.minWidth, maxWidth: face.fill == nil ? nil : .infinity, alignment: face.fill ?? .center)
                .frame(height: size.cap)
                .overlay(alignment: .trailing) {
                    if face.popUp {
                        GlyphImage(.chevron, size: 14)
                            .foregroundStyle(enabled ? face.tone.paints.ink : Instrument.disabledInk)
                            .padding(.trailing, 14) // grid: ok the board's place
                            .accessibilityHidden(true)
                    }
                }
        }
    }

    private func travel(_ down: Bool) -> CGFloat {
        (down ? Move.keyDown : .keyUp).travel(size.travel, down: down, frozenAt: forced == .moving ? frozenAt : nil)
    }
}

extension Move {
    /// Where what goes down so far stands. In a snapshot of its move: where it is then.
    func travel(_ way: CGFloat, down: Bool, frozenAt: Double?) -> CGFloat {
        let end = down ? way : 0
        guard let frozenAt else { return end }
        return way - end + (2 * end - way) * curve.progress(at: frozenAt, duration: ms)
    }
}

struct FollowsPointer: ViewModifier {
    @Binding var hovering: Bool
    let pressed: Bool
    @Environment(\.appearsActive) private var active

    func body(content: Content) -> some View {
        content
            .onContinuousHover { hovering = $0 != .ended && Snapshot.followsPointer }
            // The exit can go unseen (a menu opens, the app is switched away); the next pointer move restores hover.
            .onChange(of: pressed || !active) { hovering = false }
    }
}

/// The words and the icon of a key. On a square key only the icon shows, and the words are its name.
struct KeyLabel: View {
    private let text: String
    private let icon: Glyph?
    private let iconSize: CGFloat
    private let tint: Color?
    @Environment(\.keyLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ text: String, icon: Glyph? = nil, iconSize: CGFloat = 16, tint: Color? = nil) {
        (self.text, self.icon, self.iconSize, self.tint) = (text, icon, iconSize, tint)
    }

    var body: some View {
        if look.square, let icon {
            glyph(icon).accessibilityLabel(text)
        } else {
            HStack(spacing: look.gap) {
                // An icon changed in an animation (Copy's check) takes the old one's place, not a jump.
                if let icon { glyph(icon).id(icon).transition(.givesWay(reduceMotion)).accessibilityHidden(true) }
                ExactWidth(width: look.exact && !look.type.tabular ? look.type.width(of: text) : .infinity) {
                    Typeset(text, look.type, look.ink)
                        .lineLimit(1)
                }
            }
        }
    }

    private func glyph(_ icon: Glyph) -> some View {
        GlyphImage(icon, size: iconSize * look.zoom).foregroundStyle(tint ?? look.ink)
    }
}

/// Words as wide as the board's: SwiftUI rounds a text's width up to the half point, and along a row of keys that adds up (`KeySize.exact`).
/// The text itself keeps its room, so it is never cut for the difference.
private struct ExactWidth: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(room(proposal.width, proposal.height, subviews))
        return CGSize(width: min(size.width, width), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: room(bounds.width, bounds.height, subviews))
    }

    /// Within a pixel of its width is the rounding, not a lack of room: the text gets all it asks for.
    private func room(_ offered: CGFloat?, _ height: CGFloat?, _ subviews: Subviews) -> ProposedViewSize {
        guard let offered, offered >= width - 0.5 else { return ProposedViewSize(width: offered, height: height) }
        return ProposedViewSize(width: max(offered, subviews[0].sizeThatFits(.unspecified).width), height: height)
    }
}

extension TypeStyle {
    /// The words' width as Core Text sets them, unrounded.
    func width(of text: String) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: nsFont, .kern: tracking]))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }
}

/// What a key tells the words on it.
struct KeyLook {
    var type = TypeStyle.key
    var gap: CGFloat = 8
    var square = false
    var ink = Instrument.ink
    var zoom: CGFloat = 1
    var exact = false
}

extension EnvironmentValues {
    @Entry var keyLook = KeyLook()
    @Entry var keyFocused = false
}

// MARK: - Drawn once

/// The wall and the shadow it throws. It is drawn when its look changes, and never while the cap moves.
struct KeyWall: View {
    let size: KeySize
    var tone = KeyTone.plain
    var joined: HorizontalEdge.Set = []
    var sunk = false
    @Environment(\.colorScheme) private var scheme

    /// Room for the shadow.
    private static let margin: CGFloat = 24

    var body: some View {
        let reach = Self.margin * size.zoom
        Canvas { context, canvas in
            let box = CGRect(origin: .zero, size: canvas).insetBy(dx: reach, dy: reach)
            context.dropping((sunk ? Instrument.groundSunk : Instrument.ground)[scheme], zoom: size.zoom) {
                $0.fill(size.corners(joined).path(in: box), with: .style(tone.paints.wall))
            }
        }
        .padding(-reach)
        .padding(.top, size.travel)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The cap: its face, its bevel and its rim. It is drawn when its look changes, and then only moved.
struct KeyCap: View {
    enum State { case rest, hover, down, disabled }

    let size: KeySize
    var tone = KeyTone.plain
    var joined: HorizontalEdge.Set = []
    var state = State.rest
    /// Off where a ring takes its place.
    var rim = true
    var washes = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Canvas { context, canvas in
            let box = CGRect(origin: .zero, size: canvas), corners = size.corners(joined), paints = tone.paints
            let sunk = state == .down
            if state != .disabled {
                context.drawLayer { context in
                    context.clip(to: corners.path(in: box))
                    // The boards cut the face round as well, and the wall shows in the corners, under the rim.
                    context.clip(to: corners.roundPath(in: box))
                    let lit = state == .hover && !washes
                    context.fill(Path(box), with: .style(sunk ? paints.down : lit ? paints.hover : paints.face))
                    if washes, state == .hover { context.fill(Path(box), with: .color(Instrument.hover)) }
                    context.insets((sunk ? paints.bevelDown : paints.bevel)[scheme], in: box, corners: corners, zoom: size.zoom)
                }
            }
            guard rim else { return }
            let strong = contrast == .increased
            let width = strong || sunk || state == .disabled ? Instrument.rimDownWidth : Instrument.rimWidth[scheme]
            let paint: GraphicsContext.Shading = strong ? .color(Instrument.edge) : state == .disabled ? .color(Instrument.disabledEdge)
                : .style(sunk ? paints.rimDown : paints.rim)
            context.fill(corners.ring(in: box, width: width * size.zoom), with: paint, style: FillStyle(eoFill: true))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The blue ring of keyboard focus. `out`: how far outside the control its outer edge lies.
struct FocusRing: View {
    let corner: CGFloat
    var out = Instrument.ringKey
    var zoom: CGFloat = 1

    var body: some View {
        Ring(corners: Corners(all: corner + out * zoom), width: Instrument.ringWidth * zoom)
            .fill(Instrument.blue, style: FillStyle(eoFill: true))
            .padding(-out * zoom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

nonisolated struct Ring: Shape {
    var corners: Corners
    var width: CGFloat
    func path(in rect: CGRect) -> Path { corners.ring(in: rect, width: width) }
}

/// A lamp is a hole punched in the key with an LED behind it: dark when off; on, the light strikes a touch too bright and settles
/// with a soft glow (`LampLight`). A speaker's in the machine is a little larger and lit in their color; `name` says whether they
/// speak now. It draws only while its light changes; at rest the timeline stands.
struct Lamp: View {
    let on: Bool
    var width: CGFloat = 8
    var color = Instrument.lamp
    var speaker = false
    var name: String?
    @Environment(\.forcedState) private var forced
    @Environment(\.frozenAt) private var frozenAt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// When `on` last changed, while its light still moves, and the light it had then.
    @State private var changed: Date?
    @State private var from: LampLight?

    var body: some View {
        TimelineView(.animation(paused: changed == nil)) { timeline in
            hole(light(at: timeline.date))
        }
        .frame(width: width, height: 8) // grid: ok the board's lamp
        .onChange(of: on) { old, _ in
            from = reduceMotion ? nil : light(at: .now, on: old)
            changed = reduceMotion ? nil : .now
        }
        .task(id: changed) {
            guard changed != nil else { return }
            try? await Task.sleep(for: .milliseconds(Int(LampLight.onMs) + 20))
            if !Task.isCancelled { changed = nil }
        }
        .accessibilityHidden(name == nil)
        .accessibilityLabel(name ?? "")
        .accessibilityAddTraits(.isImage)
    }

    /// A speaker's lamp changes as the meeting plays, beside the words: it fades, never strikes.
    private func light(at date: Date, on: Bool? = nil) -> LampLight {
        let on = on ?? self.on
        if let frozenAt, forced == .moving { return .at(frozenAt, on: on, strikes: !speaker) }
        return .at(changed.map { date.timeIntervalSince($0) * 1000 } ?? .infinity, on: on, from: changed == nil ? nil : from, strikes: !speaker)
    }

    private func hole(_ light: LampLight) -> some View {
        let side: CGFloat = speaker ? 8 : 7
        // A dark lamp is only its hole: the machine draws every speaker's lamp again at each key typed in a name.
        // The glow is a gradient, not a blur, for the same reason.
        return ZStack {
            if light.glow > 0 {
                Circle()
                    .fill(RadialGradient(colors: [color, color.opacity(0)], center: .center, startRadius: side / 2 - 1, endRadius: side / 2 + 3))
                    .frame(width: side + 6, height: side + 6)
                    .opacity(light.glow)
            }
            Circle().fill(Instrument.holeLip).offset(y: 0.5)
            Circle().fill(Instrument.hole)
            if light.lit > 0 {
                // The light sits a little inside the hole, so its dark wall still shows.
                Circle()
                    .fill(color)
                    .overlay { Circle().fill(RadialGradient(colors: [Instrument.ledShine, .clear], center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: side / 2)) }
                    .padding(0.75)
                    .brightness(light.flash)
                    .opacity(light.lit)
            }
        }
        .frame(width: side, height: side)
    }
}

private extension KeySize {
    func corners(_ joined: HorizontalEdge.Set) -> Corners {
        let (leading, trailing) = (joined.contains(.leading) ? 4 * zoom : corner, joined.contains(.trailing) ? 4 * zoom : corner)
        return Corners(topLeading: leading, topTrailing: trailing, bottomTrailing: trailing, bottomLeading: leading)
    }
}
