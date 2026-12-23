// grid: boards
import AppKit
import SwiftUI
import TranscribeKit

/// Step 3's picture of macOS (`V5-recording`, `V5-3-*`): a System Settings window at the pane where the user turns Transcript on, with
/// macOS's own switch and pointer. It pictures the system, so it is not an Instrument kind, and it is part of the card's image: never a
/// control, never focusable (S-onboarding-v5 "Reduced motion and accessibility"). 396 × 151, in the card at 24 from its bottom.
struct SystemSettingsPicture: View {
    /// The microphone's pane, or call audio's.
    let source: RecordingStepState.Source
    /// Transcript's switch.
    var on: Bool
    /// macOS will not let it be turned on: whoever manages this Mac blocked it.
    var dim = false
    /// The pointer on the switch: what the user does there.
    var pointer = Pointer()
    /// The knob's slide and the track's color, when `on` changes.
    var slide: Animation?

    /// macOS's arrow: shown, at home on the switch, and pressed (the click), each moved on its own by step 3's explanation.
    struct Pointer {
        var shown = false
        var home = true
        var pressed = false
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            titleBar
            Typeset(source.pick("Microphone", "System Audio Recording Only"), .group, Instrument.ink).offset(x: 16, y: 52)
            Typeset(source.pick("Allow the apps below to use your microphone.", "Allow the apps below to record the sound your Mac plays."), .caption, Instrument.ink2).offset(x: 16, y: 70)
            row.offset(x: 16, y: 95)
        }
        .frame(width: 396, height: 151, alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 12, style: .circular).path(in: CGRect(x: 0, y: 0, width: 396, height: 151))
            ZStack {
                // CSS's `0 10px 28px -10px`: the shadow of a box 10 smaller, blurred.
                RoundedRectangle(cornerRadius: 2).fill(Instrument.Onboarding.dropShadow).padding(10).offset(y: 10).blur(radius: 14)
                RoundedRectangle(cornerRadius: 12.5, style: .circular).path(in: CGRect(x: -0.5, y: -0.5, width: 397, height: 152)).fill(Instrument.Onboarding.keyRim)
                shape.fill(Instrument.sheet)
            }
        }
        .accessibilityHidden(true)
    }

    private var titleBar: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(Instrument.dotOff)
                        .overlay { Circle().strokeBorder(Instrument.Onboarding.keyRim, lineWidth: 0.5) }
                        .frame(width: 12, height: 12)
                }
            }
            .offset(x: 14, y: 16)
            HStack(spacing: 14) {
                Chevron(back: true)
                Chevron(back: false)
            }
            .opacity(0.55)
            .offset(x: 88, y: 16)
            Typeset(source.pick("Privacy & Security", "Screen & System Audio Recording"), TypeStyle.Onboarding.paneTitle, Instrument.ink).fixedSize().offset(x: 134, y: 14)
        }
    }

    private var row: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8, style: .circular).fill(Instrument.Onboarding.paneRow)
                .overlay { RoundedRectangle(cornerRadius: 8, style: .circular).strokeBorder(Instrument.barLine, lineWidth: 0.5) }
                .frame(width: 364, height: 40)
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 28, height: 28).offset(x: 10, y: 6)
            Typeset(AppInfo.name, TypeStyle.Onboarding.paneText, Instrument.ink).fixedSize().offset(x: 48, y: 12)
            Switch(on: on, slide: slide).opacity(dim ? 0.45 : 1).offset(x: 314, y: 9)
            Arrow()
                .scaleEffect(pointer.pressed ? 0.86 : 1, anchor: UnitPoint(x: 2 / 17, y: 2 / 24))
                .offset(x: pointer.home ? 0 : -160, y: pointer.home ? 0 : 8)
                .opacity(pointer.shown ? 1 : 0)
                .offset(x: 345, y: 22)
        }
    }
}

/// macOS's switch, 38 × 22: green when on (`--ready`), the well's color when off.
private struct Switch: View {
    let on: Bool
    let slide: Animation?

    var body: some View {
        Capsule()
            .fill(on ? Instrument.ready : Instrument.Onboarding.well)
            .overlay {
                Canvas { context, size in
                    let box = CGRect(origin: .zero, size: size)
                    context.clip(to: Capsule().path(in: box))
                    context.insets(Instrument.Onboarding.fieldCut[context.environment.colorScheme], in: box, corners: Corners(all: 11 / 0.7))
                }
            }
            .overlay(alignment: .topLeading) {
                Circle().fill(Instrument.face)
                    .overlay { Circle().strokeBorder(Instrument.Onboarding.keyRim, lineWidth: 0.5).padding(-0.5) }
                    .shadow(color: Instrument.Onboarding.knobShadow, radius: 1, y: 1)
                    .frame(width: 18, height: 18)
                    .offset(x: on ? 18 : 2, y: 2)
            }
            .frame(width: 38, height: 22)
            .animation(slide, value: on)
    }
}

/// The board's chevrons, 8 × 12.
private struct Chevron: View {
    let back: Bool

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: back ? 6 : 2, y: 1))
            path.addLine(to: CGPoint(x: back ? 1.5 : 6.5, y: 6))
            path.addLine(to: CGPoint(x: back ? 6 : 2, y: 11))
        }
        .stroke(Instrument.ink2, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        .frame(width: 8, height: 12)
    }
}

/// macOS's arrow pointer, 17 × 24, black with its white edge.
private struct Arrow: View {
    var body: some View {
        let shape = Path { path in
            path.addLines([CGPoint(x: 1.5, y: 1.5), CGPoint(x: 1.5, y: 19), CGPoint(x: 5.6, y: 15.2), CGPoint(x: 8.4, y: 21.8),
                           CGPoint(x: 11.2, y: 20.6), CGPoint(x: 8.5, y: 14.2), CGPoint(x: 14, y: 14.2)])
            path.closeSubpath()
        }
        ZStack {
            shape.fill(Instrument.Onboarding.pointerFill)
            shape.stroke(Instrument.Onboarding.pointerEdge, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
        }
        .frame(width: 17, height: 24)
        .compositingGroup()
        .shadow(color: Instrument.Onboarding.dropShadow, radius: 1.5, y: 1)
    }
}
