import AVFoundation
import CoreAudio
import IOKit
import Foundation
import TranscribeKit

/// Records a chosen input to the library (`folder`) as 48 kHz
/// 16-bit PCM in CAF: lossless, and CAF stays readable if the app stops mid-recording.
/// The capture session runs while the microphone test is open or a recording runs.
/// With computer audio the file is stereo instead (`ComputerAudio`); the session still feeds `level`.
final class Microphone: NSObject, AVCaptureFileOutputRecordingDelegate {
    static let shared = Microphone()
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioFileOutput()
    private var activity: NSObjectProtocol?
    private var finished: CheckedContinuation<Void, Never>?
    /// Why the file output ended before Stop (a microphone unplugged, a full disk): Stop says so, as it does for computer audio.
    private var lost: String?
    private var computer: ComputerAudio?
    private(set) var deviceName = Snapshot.voice == nil ? "" : sampleName
    /// From `record` until `stopRecording` is done. Not `output.isRecording`: that turns true only once the first
    /// buffer is written, and a `close()` in between stopped the session and left a 0 s file.
    private(set) var isRecording = false

    /// The library: the current project's folder (S56). Snapshot mode and the anonymize self-check get a throwaway one, never the owner's recordings.
    static var folder: URL {
        if let test = CLI.selfTestFolder { return test.appending(path: "Recordings") }
        return ProcessInfo.processInfo.environment["APP_SNAPSHOT", default: ""].isEmpty ? ProjectStore.shared.folder : snapshotLibrary
    }
    static let snapshotLibrary = FileManager.default.temporaryDirectory.appending(path: "\(AppInfo.name)-snapshot-library")

    /// Every audio input: built-in, USB, Bluetooth, Continuity, and virtual devices.
    static var devices: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
    }

    /// The pickers' inputs by id and name. Snapshot mode lists one sample input (id "sample"), so a screenshot
    /// never shows the owner's device names.
    static var inputs: [(id: String, name: String)] {
        Snapshot.voice == nil ? devices.map { ($0.uniqueID, $0.localizedName) } : [("sample", sampleName)]
    }

    private static let sampleName = "MacBook Pro Microphone"

    /// Opens the input with this id, or the Mac's default input for "". Call again to switch.
    func open(deviceID: String) async throws {
        guard let device = AVCaptureDevice(uniqueID: deviceID) ?? AVCaptureDevice.default(for: .audio) else {
            throw Failure("No microphone found", fix: "Connect a microphone and try again.")
        }
        guard !isRecording else { return }
        if device.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn), Self.lidClosed {
            throw Failure.lidClosed
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw Failure("\(AppInfo.name) can't use the microphone", fix: "Turn on \(AppInfo.name) in System Settings > Privacy & Security > Microphone, then open \(AppInfo.name) again.")
        }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        session.inputs.forEach(session.removeInput)
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw Failure("\(AppInfo.name) can't use \(device.localizedName)", fix: "Quit the app that is using it, or choose another microphone.")
        }
        session.addInput(input)
        if session.outputs.isEmpty { session.addOutput(output) }
        session.commitConfiguration()
        deviceName = device.localizedName
        if !session.isRunning { session.startRunning() }
    }

    /// A MacBook cuts its built-in microphone off in hardware while the lid is closed.
    static var lidClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? Bool ?? false
    }

    func close() {
        if !isRecording { session.stopRunning() }
    }

    /// Input level in dBFS: about -60 in a quiet room, -30 to -10 for speech.
    /// Digital silence (-160) means the Mac sends no audio, usually a missing permission.
    /// Nil when no microphone is open.
    var level: Float? {
        // Pure silence reads -infinity, which crashed the meter's Int(); hold it at -160 like the computer channel.
        session.isRunning ? output.connections.first?.audioChannels.first.map { max($0.averagePowerLevel, -160) } : nil
    }

    /// The computer channel's level in dBFS while recording computer audio, else nil.
    var computerLevel: Float? { computer?.level }

    /// The drawings' loudness while recording (SPEC.md "Drawings"): the meter read each `Loudness.step`, smoothed, and read back
    /// between samples, so the waves, grille and strip need no faster meter.
    private var voice = Loudness(), call = Loudness()
    /// The grille's own, fed each frame it draws (`grilleLoudness`).
    private var grille = Grille.Envelope()
    private var sampled = Date.distantPast
    private var listening: Task<Void, Never>?

    /// Reads `levels` (dBFS: microphone, call) each `Loudness.step` until `stopListening`.
    func listen(to levels: @escaping () -> (Float?, Float?)) {
        (voice, call, grille) = (Loudness(), Loudness(), Grille.Envelope())
        listening?.cancel()
        listening = Task {
            while !Task.isCancelled {
                let (mic, computer) = levels()
                if let mic {
                    voice.add(Microphone.scale(mic))
                    call.add(computer.map(Microphone.scale) ?? 0)
                    sampled = .now
                }
                try? await Task.sleep(for: .seconds(Loudness.step))
            }
        }
    }

    func stopListening() {
        listening?.cancel()
        listening = nil
    }

    /// The loudness now and `count - 1` more each `step` back, 0…1. Snapshots of a recording under way: the boards' voice (`talk`) at
    /// `SampleVoice.second`; one that has just started, or a silent one (`S-2-silent`), has heard nothing.
    func loudness(call isCall: Bool, step: Double = 0, count: Int = 1) -> [Double] {
        guard !Snapshot.still || Snapshot.recorded == nil || Snapshot.silent else {
            return (0..<count).map { SampleVoice.loudness(at: SampleVoice.second - Double($0) * step, from: isCall ? 4.2 : 0, to: isCall ? 9.6 : 6) }
        }
        return (isCall ? call : voice).values(age: Date.now.timeIntervalSince(sampled), step: step, count: count)
    }

    /// The grille's last second of loudness, now first, each `Grille.step` (`Grille.Envelope`): the microphone's level read at each
    /// frame, over the room's floor, so each syllable shows at once. A feed gives its newest sample; snapshots stand as `loudness`.
    func grilleLoudness() -> [Double] {
        guard !Snapshot.still || Snapshot.recorded == nil || Snapshot.silent else { return loudness(call: false, step: Grille.step, count: Grille.reach) }
        let heard = (Snapshot.feeding ? nil : level).map { max(0, Microphone.scale($0) - voice.floor) } ?? voice.newest
        grille.add(heard, at: Date.now.timeIntervalSinceReferenceDate)
        return grille.past
    }

    /// Starts recording to `url`, or to a new dated file in the Recordings folder.
    /// With `computerAudio`: left the microphone, right what the Mac plays.
    @discardableResult
    func record(to url: URL? = nil, computerAudio: Bool = false) async throws -> URL {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = url ?? Self.folder.appending(path: "Recording \(stamp.string(from: .now)).caf")
        isRecording = true
        lost = nil
        if computerAudio {
            // An audio AVCaptureDevice's uniqueID is its Core Audio device UID.
            let uid = (session.inputs.first as? AVCaptureDeviceInput)?.device.uniqueID ?? ""
            do {
                computer = try await ComputerAudio.start(microphoneUID: uid, to: url)
            } catch {
                isRecording = false
                throw error
            }
        } else {
            output.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
            output.startRecording(to: url, outputFileType: .caf, recordingDelegate: self)
        }
        listen { (self.level, self.computerLevel) }
        // An hour-long meeting must not stop because the Mac idle-sleeps.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleSystemSleepDisabled, .userInitiated], reason: "Recording a meeting")
        return url
    }

    /// Stops recording and waits until the file is closed. Returns a failure when part of the audio was lost.
    @discardableResult
    func stopRecording() async -> Failure? {
        var problem: Failure?
        if let computer {
            self.computer = nil  // a second stop finds nothing to stop
            let status = await computer.stop()
            if status != noErr {
                problem = Failure("Part of the recording was not saved",
                                  fix: "The file keeps what was recorded until then. Check the microphone and the free disk space. (Core Audio error \(status))")
            }
        } else if output.isRecording {
            await withCheckedContinuation { done in
                finished = done
                output.stopRecording()
            }
        }
        if problem == nil, let lost {
            problem = Failure("Part of the recording was not saved",
                              fix: "The file keeps what was recorded until then. Check the microphone and the free disk space. (\(lost))")
        }
        lost = nil
        stopListening()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        isRecording = false
        return problem
    }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
                                from connections: [AVCaptureConnection], error: Error?) {
        // An error can come with a whole file (a size limit reached): only one that cut the file short counts.
        let cut = error.flatMap { ($0 as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true ? nil : $0.localizedDescription }
        Task { @MainActor in
            if let cut { lost = cut }
            finished?.resume()
            finished = nil
        }
    }
}
