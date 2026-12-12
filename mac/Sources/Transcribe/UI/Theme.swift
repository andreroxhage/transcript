import AppKit
import SwiftUI

extension View {
    /// The app tint (ink) for system controls. Put it on every scene's root. The palette is in Paper.swift.
    func themed() -> some View {
        tint(Paper.ink)
            // Snapshots drawn without a Retina display are 2x (`Snapshot.drawOffscreen`); SwiftUI takes the scale from the screen, not the window.
            .transformEnvironment(\.displayScale) { if Snapshot.offscreen { $0 = 2 } }
    }
}

extension Color {
    /// A color with a light and a dark value: Color(light: 0x0064D2, dark: 0x7CC0FF).
    /// Add the two high-contrast values for Increase Contrast; they default
    /// to the normal ones.
    /// Accessibility clients make SwiftUI resolve these outside any actor, so nothing here may be tied to the
    /// main actor (the app's default isolation); that crashed the app.
    nonisolated init(light: UInt32, dark: UInt32, highContrastLight: UInt32? = nil, highContrastDark: UInt32? = nil) {
        self.init(nsColor: NSColor(name: nil) { @Sendable appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                               .accessibilityHighContrastDarkAqua]) {
            case .darkAqua: NSColor(hex: dark)
            case .accessibilityHighContrastAqua: NSColor(hex: highContrastLight ?? light)
            case .accessibilityHighContrastDarkAqua: NSColor(hex: highContrastDark ?? dark)
            default: NSColor(hex: light)
            }
        })
    }
}

extension NSColor {
    nonisolated convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
