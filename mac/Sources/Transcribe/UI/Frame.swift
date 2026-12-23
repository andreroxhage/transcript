// grid: boards
import AppKit
import SwiftUI

/// The Instrument's window (SPEC.md "Frame", boards `S-7-*`): the sidebar on the plate, 230 wide, with the traffic lights in its 52 pt strip,
/// the stage, and the key row's plate, 80 high, along the bottom. No title, no toolbar, no inspector.
///   InstrumentFrame(showsSidebar: shown) { sidebar } stage: { … } keys: { … }
nonisolated enum FrameSize {
    static let sidebar: CGFloat = 230, strip: CGFloat = 52, keyRow: CGFloat = 80
}

struct InstrumentFrame<Sidebar: View, Stage: View, Keys: View>: View {
    let showsSidebar: Bool
    @ViewBuilder let sidebar: Sidebar
    @ViewBuilder let stage: Stage
    @ViewBuilder let keys: Keys

    var body: some View {
        HStack(spacing: 0) {
            if showsSidebar {
                sidebar
                    .frame(width: FrameSize.sidebar)
                    .frame(maxHeight: .infinity)
                    .background { ZStack { PlateEdge(shades: Instrument.sideShade, lip: false); PlateGrip() } }
                    // Tab goes through the sidebar, then the stage and its keys, not row by row across both.
                    .focusSection()
                    // Its edge lies over the stage: outermost, or it is not.
                    .zIndex(1)
            }
            VStack(spacing: 0) {
                stage.frame(maxWidth: .infinity, maxHeight: .infinity)
                    // No board draws the sidebar hidden: the traffic lights keep their strip, on the plate.
                    .padding(.top, showsSidebar ? 0 : FrameSize.strip)
                HStack(spacing: 14) { keys }
                    .focusSection()
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, minHeight: FrameSize.keyRow, maxHeight: FrameSize.keyRow)
                    .background { ZStack { PlateEdge(shades: Instrument.bedShade); PlateGrip() } }
            }
            // One part for VoiceOver: the key row is read right after the stage, not after the sidebar's foot beside it.
            .accessibilityElement(children: .contain)
            .focusSection()
        }
        .background(Instrument.plate)
        .ignoresSafeArea()
        .background(WindowChrome())
    }
}

/// The smallest window where no screen clips, the speakers panel open (S12; boards `S-10-small-*`, 960 × 600). SwiftUI adds the title
/// bar's height to a minimum, so it is taken off here.
struct WindowMinimum: ViewModifier {
    @State private var titleBar: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { titleBar = $0 }
            .frame(minWidth: 960, minHeight: 600 - titleBar)
    }
}

/// The sidebar's foot: as high as the key row, its edge the key row's edge, one line across the window.
struct SidebarFoot<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .buttonStyle(KeyStyle(face: FootFace()))
            .padding(EdgeInsets(top: 4, leading: 8, bottom: 3, trailing: 8))
            .frame(height: FrameSize.keyRow, alignment: .top)
            .background { ZStack { PlateEdge(shades: Instrument.footShade); PlateGrip() } }
    }
}

/// A line of the foot (`.lb-f`): an icon in a 22 pt box, then the words, in ink 2 (ink under the pointer); pale while it cannot act.
struct FootLabel: View {
    let title: String
    let icon: Glyph
    @Environment(\.footLit) private var lit

    var body: some View {
        HStack(spacing: 8) {
            GlyphImage(icon).frame(width: 22).accessibilityHidden(true)
            Typeset(title, .body, lit ? Instrument.ink : Instrument.ink2)
        }
    }
}

extension EnvironmentValues {
    @Entry var footLit = false
}

private struct FootFace: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { FootLook(label: configuration.label, pressed: configuration.isPressed) }
}

private struct FootLook<Label: View>: View {
    let label: Label
    let pressed: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.keyFocused) private var focused
    @Environment(\.forcedState) private var forced
    @State private var hovering = false

    var body: some View {
        let down = enabled && (pressed || forced == .pressed)
        let lit = enabled && (hovering || forced == .hover || down)
        label
            .environment(\.footLit, lit)
            .foregroundStyle(lit ? Instrument.ink : Instrument.ink2)
            .padding(.leading, 8)
            .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24, alignment: .leading)
            .background { if lit { RoundedRectangle(cornerRadius: 8, style: .circular).fill(down ? Instrument.pressTab : Instrument.hover) } } // grid: ok the board's corner
            .outline(focused || forced == .focus, radius: 10, offset: -1) // grid: ok the board's ring
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.6)
            .onContinuousHover { hovering = $0 != .ended && Snapshot.followsPointer }
    }
}

/// The empty plate: drags the window, and a double-click does what System Settings > Desktop & Dock says of a title bar.
struct PlateGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) {}

    final class Grip: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 { Self.doubleClick(window) } else { window.performDrag(with: event) }
        }

        static func doubleClick(_ window: NSWindow) {
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "Minimize": window.performMiniaturize(nil)
            case "None", "Do Nothing": break
            case "Fill": window.setFrame(window.screen?.visibleFrame ?? window.frame, display: true, animate: true)
            default: window.performZoom(nil)
            }
        }
    }
}

/// The title bar as tall as the board's strip, so the system's traffic lights sit in it (SPEC.md "Allowed differences").
struct WindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ probe: Probe, context: Context) {}

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.styleMask.insert(.fullSizeContentView)
            // An empty unified toolbar makes the title bar 52 high and centers the traffic lights in it; it holds no items.
            if window.toolbar == nil {
                let bar = NSToolbar(identifier: "frame")
                bar.allowsUserCustomization = false
                window.toolbar = bar
            }
            window.toolbarStyle = .unified
        }
    }
}
