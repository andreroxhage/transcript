import AVFoundation
import SwiftUI
import TranscribeKit

extension Microphone {
    /// A working microphone hears at least room noise (about -70). Silence is about -91 or lower. Nil: none is open.
    static func isSilent(_ level: Float?) -> Bool { level.map { $0 <= -85 } ?? false }

    /// dBFS as 0…1 for the drawings: -60 (a quiet room) is the baseline, 0 the top.
    static func scale(_ db: Float) -> Double { Double(min(1, max(0, (db + 60) / 60))) }
}

/// The warning that the microphone is silent, with its fix.
struct MicrophoneSilence: View {
    var style = TypeStyle.body
    var color = Instrument.warn

    var body: some View {
        Warning(text: "The microphone is silent. Check that \(AppInfo.name) is on in System Settings > Privacy & Security > Microphone, or choose another microphone.",
                style: style, color: color)
            .onAppear { AccessibilityNotification.Announcement("The microphone is silent").post() }
    }
}

/// A problem in words with the boards' triangle before it (`.warn`).
struct Warning: View {
    let text: String
    var style = TypeStyle.body
    var color = Instrument.warn

    var body: some View {
        HStack(alignment: .top, spacing: 8) { // grid: ok the board's `.warn`
            GlyphImage(.warning)
                .padding(.top, style.line == 18 ? 1 : 0) // grid: ok the board's `.warn svg`
                .accessibilityHidden(true)
            Typeset(text, style, color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
    }
}

/// The microphone test behind the start card's Test Microphone popover: opening the chosen input,
/// and "Record 5 Seconds and Play Back". One for the app, as there is one microphone: what one view closes,
/// a late open or test cannot leave running.
@Observable
final class MicrophoneCheck {
    static let shared = MicrophoneCheck()
    /// "Recording…", "Playing back…", or empty.
    private(set) var status = ""
    private(set) var error: String?
    private var player: AVAudioPlayer?
    /// False once the view that opened the microphone closed it: a running open or test closes it when done.
    private var isOpen = false
    /// The device asked for, and its open in flight or done: a second caller waits for it instead of swapping
    /// the session's inputs again. Nil after `close()`, so the next open starts over.
    private var openID: String?
    private var opening: Task<Void, Never>?
    private var test: Task<Void, Never>?

    func open(_ deviceID: String) async {
        isOpen = true
        guard Snapshot.voice == nil else { return }
        if openID != deviceID {
            let previous = opening
            openID = deviceID
            opening = Task {
                await previous?.value
                do {
                    try await Microphone.shared.open(deviceID: deviceID)
                    error = nil
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
        await opening?.value
        // Closed while it opened: the session must not run on with no test showing.
        if !isOpen { Microphone.shared.close() }
    }

    func close() {
        isOpen = false
        openID = nil
        error = nil
        test?.cancel()
        player?.stop()
        Microphone.shared.close()
    }

    /// With `computerAudio`, the test records the computer channel too, and plays a chime for it to catch.
    func recordAndPlay(_ deviceID: String, computerAudio: Bool) {
        // Snapshot mode records nothing: the computer channel's tap would open the default microphone.
        guard Snapshot.voice == nil else { return }
        guard !computerAudio || !ComputerAudio.refused else {
            error = Failure.callAudioRefused.localizedDescription
            return
        }
        test = Task {
            await open(deviceID)
            guard error == nil, isOpen else { return }
            let url = FileManager.default.temporaryDirectory.appending(path: "\(AppInfo.name)-microphone-test.caf")
            try? FileManager.default.removeItem(at: url)
            do {
                status = "Recording…"
                try await Microphone.shared.record(to: url, computerAudio: computerAudio)
                // The process tap excludes no process, so the app's own sound reaches the computer channel.
                if computerAudio { NSSound(named: "Glass")?.play() }
                // Cut short by close(): still stop, so the file and then the microphone close.
                try? await Task.sleep(for: .seconds(5))
                await Microphone.shared.stopRecording()
                try Task.checkCancellation()
                status = "Playing back…"
                player = try AVAudioPlayer(contentsOf: url)
                player?.play()
                try await Task.sleep(for: .seconds(5.3))
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
            status = ""
            // Closed during the test: turn the microphone off now that the test file is done.
            if !isOpen { Microphone.shared.close() }
        }
    }
}

/// Test Microphone's dialog over the start page (boards `S-1-test-microphone`, `S-1-silent-microphone`): the microphone's meter, the
/// computer's with call audio, and a 5-second test. Silent, the warning stands in place of the channels. The start page's key opens the
/// microphone while this shows and closes it when it closes. Snapshot mode draws the boards' meters and opens nothing.
struct MicrophoneTestDialog: View {
    let microphone: String
    /// Record call audio is on: the test checks the computer channel too.
    let computerAudio: Bool
    private let check = MicrophoneCheck.shared
    /// Loudness each 0.1 s, the newest last.
    @State private var voice: [Double] = []
    @State private var call: [Double] = []
    @State private var level: Float?
    @State private var callLevel: Float?

    var body: some View {
        let silent = Snapshot.voice == nil ? Microphone.isSilent(level) : Snapshot.silent
        let channels = computerAudio && !silent
        if channels { channel("Microphone", .microphone) }
        meter(Snapshot.voice == nil ? Self.columns(voice, high: 48) : silent ? [] : Snapshot.meterVoice, high: 48, Instrument.gc)
            // A drawing: one label with its state.
            .accessibilityLabel("Microphone level" + (level.map { ", \(Int($0)) decibels" } ?? ""))
            .accessibilityAddTraits([.isImage, .updatesFrequently])
            .task {
                guard Snapshot.voice == nil else { return }
                while (try? await Task.sleep(for: .seconds(0.1))) != nil {
                    let microphone = Microphone.shared
                    level = microphone.level
                    callLevel = microphone.computerLevel
                    // No microphone open: nothing on the meter.
                    guard let level else { (voice, call) = ([], []); continue }
                    voice = Array((voice + [Microphone.scale(level)]).suffix(Meter.count))
                    call = Array((call + [microphone.computerLevel.map(Microphone.scale) ?? 0]).suffix(Meter.count))
                }
            }
        if silent { MicrophoneSilence() }
        if channels {
            // The test plays a chime for this meter to catch.
            channel("Computer audio", .speaker)
            meter(Snapshot.voice == nil ? Self.columns(call, high: 24) : Snapshot.meterCall, high: 24, Instrument.gb)
                .accessibilityLabel("Computer audio level" + (callLevel.flatMap { $0.isFinite ? ", \(Int($0)) decibels" : nil } ?? ""))
                .accessibilityAddTraits([.isImage, .updatesFrequently])
        }
        HStack(spacing: 12) { // grid: ok the board's `.keys`
            Button { check.recordAndPlay(microphone, computerAudio: computerAudio) } label: { KeyLabel("Record 5 Seconds and Play Back") }
                .buttonStyle(.key(.regular))
                .disabled(!check.status.isEmpty || check.error != nil)
            if !check.status.isEmpty { Typeset(check.status, .body, Instrument.ink2) }
        }
        if let error = check.error { Warning(text: error) }
    }

    /// A channel's meter in the display's glass: 8 above and below, 14 beside (`.mtr`).
    private func meter(_ columns: [Double], high: CGFloat, _ color: Color) -> some View {
        MeterView(columns: columns, height: high, color: color)
            .padding(.horizontal, 14) // grid: ok the board's `.mtr svg`
            .padding(.vertical, 8) // grid: ok the board's `.mtr svg`
            .frame(maxWidth: .infinity)
            .opening(.display, corner: 20, round: 14)
            .accessibilityElement()
    }

    /// The loudness as `Meter`'s columns, the newest at the right.
    private static func columns(_ loudness: [Double], high: CGFloat) -> [Double] {
        Array(repeating: 0, count: Meter.count - loudness.count) + loudness.map { $0 * high }
    }

    private func channel(_ name: String, _ glyph: Glyph) -> some View {
        HStack(spacing: 8) { // grid: ok the board's `.lab`
            GlyphImage(glyph).accessibilityHidden(true)
            Typeset(name, .body, Instrument.ink2)
        }
        .foregroundStyle(Instrument.ink2)
        .accessibilityAddTraits(.isHeader)
    }
}
