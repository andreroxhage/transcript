import SwiftUI

/// Manuscript Soft's colors (DESIGN.md "Color tokens"), for the screens not yet rebuilt.
enum Paper {
    /// Window and detail background.
    static let desk = Color(light: 0xF7F2EB, dark: 0x17140F)
    /// The paper: transcript page, start card, fields, popups.
    static let sheet = Color(light: 0xFFFCF7, dark: 0x211D18)
    /// Body text, titles, the ink line.
    static let ink = Color(light: 0x231F1A, dark: 0xEFE8DC)
    /// Secondary text, labels, icons, bullets.
    static let ink2 = Color(light: 0x6E665B, dark: 0xABA192)
    /// Hairlines between rows, the ink line's baseline.
    static let rule = Color(light: 0xE8DFD2, dark: 0x36302A)
    /// Timecodes and links (`.textLink`). Never a button or control tint.
    static let bluePencil = Color(light: 0x3A5BA0, dark: 0x9DB6EC)
    /// The one primary action that is not recording, and its text.
    static let primary = Color(light: 0x231F1A, dark: 0xEFE8DC)
    static let onPrimary = Color(light: 0xFFFCF7, dark: 0x17140F)
    /// Control borders that must reach 3:1 (checkboxes).
    static let edge = Color(light: 0x8E8374, dark: 0x7A7266)
    /// Softer borders of fields, popups and capsule buttons.
    static let edgeSoft = Color(light: 0xD3C8B8, dark: 0x4A443B)
    /// A pressed checkbox.
    static let pressWash = ink.opacity(0.1)
    /// The hovered or pressed primary fill.
    static let primaryHover = Color(light: 0x393530, dark: 0xD9D3C8)
    /// The switch track when on: ink in light; lighter in dark, where the white knob on ink would vanish.
    static let switchOn = Color(light: 0x231F1A, dark: 0x7D7262)
    /// Shadows: warm brown by day, black at night. Always used with an opacity.
    static let shade = Color(light: 0x503214, dark: 0x000000)
}

// MARK: - Controls (DESIGN.md "Components and states")

/// A look the `states` snapshot forces on a control, because a snapshot has no pointer or keyboard. Nil in the app.
/// `moving`: it has just been pressed, or turned on or off, and `\.frozenAt` is how far it has come (the Instrument's keys).
enum ForcedState { case hover, pressed, focus, moving }

extension EnvironmentValues {
    @Entry var forcedState: ForcedState?
}

/// What a custom control shows now. Hover and press only while enabled; pressing counts as hovering.
private struct ControlLook: Equatable {
    let hover: Bool
    let pressed: Bool
    let focus: Bool
    let enabled: Bool
    /// The press scale, 0.96, for fills and quiet buttons; none under Reduce Motion.
    let scale: CGFloat

    init(pressed: Bool, hovering: Bool, focused: Bool, enabled: Bool, forced: ForcedState?, reduceMotion: Bool) {
        self.pressed = enabled && (pressed || forced == .pressed)
        hover = enabled && (hovering || forced == .hover || self.pressed)
        focus = focused || forced == .focus
        self.enabled = enabled
        scale = self.pressed && !reduceMotion ? 0.96 : 1
    }
}

/// What every custom control shares: hover, its environment, 40 % while disabled, and 150 ms ease-out between looks.
/// `focus`: focus the control tracks itself (a text field), on top of the button's own.
private struct Control<Content: View>: View {
    var pressed = false
    var focus = false
    @ViewBuilder let content: (ControlLook) -> Content
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.forcedState) private var forced
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var active

    var body: some View {
        let look = ControlLook(pressed: pressed, hovering: hovering, focused: focused || focus, enabled: enabled,
                               forced: forced, reduceMotion: reduceMotion)
        content(look)
            .opacity(enabled ? 1 : 0.4)
            .onContinuousHover { hovering = $0 != .ended }
            // The exit can go unseen (a menu opens, the app is switched away); the next pointer move restores hover.
            .onChange(of: pressed || !active) { hovering = false }
            .animation(.easeOut(duration: 0.15), value: look)
    }
}

extension View {
    /// The keyboard focus ring a custom control draws itself (SwiftUI draws none for a custom style):
    /// the system's focus color, 2 pt, just outside `shape`.
    fileprivate func focusRing(_ on: Bool, _ shape: some InsettableShape) -> some View {
        overlay {
            if on { shape.inset(by: -2).strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2) }
        }
    }

    /// A fill behind text in the highlighter's geometry, outside the text's frame so nothing moves.
    fileprivate func plate(_ fill: Color, ring: Bool = false) -> some View {
        background {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(fill)
                .focusRing(ring, RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(.horizontal, -Space.xs)
                .padding(.vertical, -2) // grid: ok the highlighter's 2 pt reach
        }
    }
}

/// The filled capsule button: `.buttonStyle(.primary)` for the one primary action that is not recording (ink). The size follows `.controlSize` (`.large` on the main screens).
///
/// Secondary buttons stay system: `.secondaryButton()`. Nothing else is filled.
struct CapsuleButtonStyle: ButtonStyle {
    let fill: Color
    let hover: Color
    let text: Color

    func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, style: self)
    }
}

extension ButtonStyle where Self == CapsuleButtonStyle {
    static var primary: Self { .init(fill: Paper.primary, hover: Paper.primaryHover, text: Paper.onPrimary) }
}

private struct CapsuleButton: View {
    let configuration: ButtonStyleConfiguration
    let style: CapsuleButtonStyle
    @Environment(\.controlSize) private var size

    var body: some View {
        let (height, font, inset): (CGFloat, CGFloat, CGFloat) = switch size {
        case .mini, .small: (22, 12, Space.md)
        case .large, .extraLarge: (36, 14, Space.xl)
        default: (28, 13, Space.lg)
        }
        Control(pressed: configuration.isPressed) { look in
            configuration.label
                .font(.system(size: font, weight: .semibold, design: .rounded))
                .foregroundStyle(style.text)
                .padding(.horizontal, inset)
                .frame(height: height)
                .background(look.hover ? style.hover : style.fill, in: Capsule())
                .focusRing(look.focus, Capsule())
                .contentShape(Capsule())
                .scaleEffect(look.scale)
        }
    }
}

/// Links and playable times: blue pencil, underlined on hover, 60 % pressed. Set the font (rounded, 11–12) where it
/// is used. SwiftUI already owns `.link`.
struct TextLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Control(pressed: configuration.isPressed) { look in
            configuration.label
                .foregroundStyle(Paper.bluePencil)
                .underline(look.hover)
                .plate(.clear, ring: look.focus)
                .contentShape(Rectangle())
                .opacity(look.pressed ? 0.6 : 1)
                .pointerStyle(look.enabled ? .link : nil)
        }
    }
}

extension ButtonStyle where Self == TextLinkStyle {
    static var textLink: Self { .init() }
}

/// A checkbox with an `edge` border and an ink check (DESIGN.md "Sheets"): the system one can only be tinted, and
/// a light tint in dark mode loses its white check. The label sits beside the box, inside the hit area (`.labelsHidden()`
/// hides it). VoiceOver and Space still see a real toggle.
struct PaperCheckbox: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { configuration.label }
            .buttonStyle(CheckboxBox(on: configuration.isOn))
            .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
    }
}

extension ToggleStyle where Self == PaperCheckbox {
    static var paperCheckbox: Self { .init() }
}

private struct CheckboxBox: ButtonStyle {
    let on: Bool

    func makeBody(configuration: Configuration) -> some View {
        CheckboxBody(configuration: configuration, on: on)
    }
}

private struct CheckboxBody: View {
    let configuration: ButtonStyleConfiguration
    let on: Bool
    // A custom style draws its label even under `.labelsHidden()`, so it checks.
    @Environment(\.labelsVisibility) private var labels

    var body: some View {
        let box = RoundedRectangle(cornerRadius: 4, style: .continuous)
        Control(pressed: configuration.isPressed) { look in
            HStack(spacing: Space.sm) {
                box.fill(Paper.sheet)
                    .overlay { box.fill(look.pressed ? Paper.pressWash : .clear) }
                    .overlay { box.strokeBorder(on ? Paper.ink : look.hover ? Paper.ink2 : Paper.edge) }
                    .overlay {
                        if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(Paper.ink) }
                    }
                    .frame(width: 14, height: 14) // grid: ok the system checkbox's size
                    .focusRing(look.focus, box)
                if labels != .hidden { configuration.label }
            }
            .contentShape(Rectangle())
        }
    }
}

extension View {
    /// The house secondary button: the system bordered capsule in SF Pro Rounded, ink from the app tint.
    /// Size it with `.controlSize`.
    func secondaryButton() -> some View {
        buttonStyle(.bordered).buttonBorderShape(.capsule).fontDesign(.rounded)
    }

    /// The system switch with its on track in `switchOn`.
    func paperSwitch() -> some View {
        toggleStyle(.switch).tint(Paper.switchOn)
    }

    /// A boxed text field (speaker names, Anonymize labels): `sheet`, a 1 pt `edge` border (3.4:1), 8 pt corners,
    /// 24 pt high, and the focus ring while it is edited.
    func paperField() -> some View {
        modifier(PaperField())
    }
}

private struct PaperField: ViewModifier {
    // A plain field draws no ring of its own, so the field tracks its focus to draw one.
    @FocusState private var focused: Bool
    @Environment(\.forcedState) private var forced

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        content
            .textFieldStyle(.plain)
            .focused($focused)
            .padding(.horizontal, Space.sm)
            .frame(height: Space.xxl)
            // A click in the inset, outside the text field's own frame, still focuses it; the text keeps its clicks.
            .background { shape.fill(Paper.sheet).onTapGesture { focused = true } }
            .overlay { shape.strokeBorder(Paper.edge) }
            .focusRing(focused || forced == .focus, shape)
    }
}

/// A 1 pt line across, between rows.
struct Hairline: View {
    var color = Paper.rule

    var body: some View {
        Rectangle().fill(color).frame(height: 1)
    }
}

