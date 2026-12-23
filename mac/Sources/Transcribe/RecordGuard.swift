import AVFoundation
import AppKit
import CoreAudio
import SwiftUI
import TranscribeKit

/// S58: Record's gate (TranscribeKit's `RecordGate`) fed with this Mac's facts. Every way into Record reads `recordGate`: the start
/// page's key and Return, File › Record, and `toggleRecording` itself.
extension AppModel {
    var recordGate: RecordGate {
        var facts = recordFacts
        (facts.busy, facts.projectGone, facts.testing) = (busy, ProjectStore.shared.unavailable, !MicrophoneCheck.shared.status.isEmpty)
        facts.heardNoSound = heardNoSound
        return RecordGate(facts)
    }

    /// Reads the facts again. Cheap (no microphone opens): the app calls it when it becomes active, when a device comes or goes, when
    /// the microphone or Record call audio changes, and every 2 s while a lid or disk block shows. Snapshot mode keeps its state's.
    func refreshRecordFacts() {
        guard Snapshot.voice == nil else { return }
        let defaults = UserDefaults.standard
        let device = AVCaptureDevice(uniqueID: defaults.string(forKey: "microphone") ?? "") ?? AVCaptureDevice.default(for: .audio)
        let access: RecordGate.Access = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .denied: .denied
        case .restricted: .restricted
        default: .notAsked
        }
        let facts = RecordGate.Facts(
            microphone: access, callAudioOn: defaults.bool(forKey: CallAudio.key), callAudio: ComputerAudio.allowed,
            inputs: Microphone.devices.count,
            builtInWithLidClosed: device?.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn) && Microphone.lidClosed,
            freeBytes: Self.freeBytes(at: Microphone.folder), heardNoSound: false, busy: false, projectGone: false, testing: false)
        // Only a change redraws: the observers fire more often than anything changes.
        if facts != recordFacts { recordFacts = facts }
    }

    /// Free space for important use on the volume of `folder`, or of the nearest folder above it that is there (a project's folder is
    /// made when its first file goes in).
    nonisolated static func freeBytes(at folder: URL) -> Int64? {
        var url = folder
        while !FileManager.default.fileExists(atPath: url.path), url.pathComponents.count > 1 { url.deleteLastPathComponent() }
        return (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    /// Once, from the window's first appearance: what changes the facts without the app being told by SwiftUI.
    func watchRecordFacts() {
        guard Snapshot.voice == nil, recordWatchers.isEmpty else { return }
        Self.shared = self
        refreshRecordFacts()
        let center = NotificationCenter.default
        let refresh: @Sendable (Notification) -> Void = { _ in MainActor.assumeIsolated { AppModel.shared?.refreshRecordFacts() } }
        recordWatchers = [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification].map {
            center.addObserver(forName: $0, object: nil, queue: .main, using: refresh)
        } + [
            // Back from System Settings: the answer may have changed; a microphone that gave no sound gets its next try.
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    AppModel.shared?.heardNoSound = false
                    AppModel.shared?.refreshRecordFacts()
                }
            },
            // Any default changes this, a window's frame too: only the microphone and Record call audio count.
            center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    let defaults = UserDefaults.standard
                    let now = "\(defaults.string(forKey: "microphone") ?? "") \(defaults.bool(forKey: CallAudio.key))"
                    guard let model = AppModel.shared, now != model.recordDefaults else { return }
                    model.recordDefaults = now
                    // Another microphone gets its own try.
                    model.heardNoSound = false
                    model.refreshRecordFacts()
                }
            },
        ]
    }

    func open(_ fix: RecordGate.Fix) {
        NSWorkspace.shared.open(fix.settings)
    }

    /// The first two seconds of a recording (S58 case 10a): exact digital silence is no microphone at all, so the recording stops, its
    /// file of zeros goes, and the start page says so. Any sound ends the probe: silence after it can be a pause. Not with call audio:
    /// the call's side may hold the meeting while the microphone sends zeros.
    func probeSilence(from started: Date) {
        guard Snapshot.voice == nil, !recordingComputerAudio else { return }
        Task { [weak self] in
            var probe = SilenceProbe()
            while true {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, self.recordingStarted == started else { return }
                switch probe.add(Microphone.shared.level ?? -160, at: Date.now.timeIntervalSince(started)) {
                case .listening: continue
                case .sound: self.heardNoSound = false; return
                case .noSound: await self.dropSilentRecording(); return
                }
            }
        }
    }

    private func dropSilentRecording() async {
        // Stopped before the wait: a Stop pressed meanwhile must not open the file that goes.
        let url = recordingURL
        (recordingStarted, recordingURL, heardNoSound) = (nil, nil, true)
        let mic = Microphone.shared
        _ = await mic.stopRecording()
        mic.close()
        if let url { try? FileManager.default.removeItem(at: url) }
        refreshLibrary()
        AccessibilityNotification.Announcement("No sound from the microphone. The recording stopped.").post()
    }
}
