// grid: boards
import AppKit
import SwiftUI
import TranscribeKit

/// Step 1 (`V5-welcome`): the headline on the left, the app icon's microphone on the right. The microphone rises and the headline
/// settles once, as the step opens; with Reduce Motion they stand still and only fade in.
struct WelcomeStep: OnboardingStepView {
    static let snapshotStates = ["V5-welcome"]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Typeset("Quote the meeting, not your memory.", .welcome, Instrument.ink)
                .frame(width: 340, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .voiceOverStart()
                .arriving(Move.welcomeHeadline.travelOnly, y: 8)
                .arriving(.welcomeHeadline, fades: true)
                .offset(x: 56, y: 176)
            IconMicrophone()
                // One picture with one name (SPEC.md "Access"), however many layers draw it.
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("\(AppInfo.name)'s microphone")
                .frame(width: 460, height: 460)
                .arriving(.welcomeRise, y: 24)
                .arriving(.welcomeIn, fades: true)
                .offset(x: 470, y: 30)
        }
    }
}

/// The app icon's microphone, lit, without its tile: the icon's own layers, per mode (steps 1 and 7). A picture's part: who shows it
/// names it.
struct IconMicrophone: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            ForEach(Self.layers(scheme), id: \.self) { Image(nsImage: $0).resizable() }
        }
    }

    /// Read once a mode: a picture that moves asks again each frame.
    private static var read: [ColorScheme: [NSImage]] = [:]

    private static func layers(_ scheme: ColorScheme) -> [NSImage] {
        if let layers = read[scheme] { return layers }
        let layers = (scheme == .dark ? ["mic-dark", "lit", "top-dark"] : ["mic", "lit", "top"]).compactMap { name in
            Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "IconLayers").flatMap(NSImage.init(contentsOf:))
        }
        read[scheme] = layers
        return layers
    }
}
