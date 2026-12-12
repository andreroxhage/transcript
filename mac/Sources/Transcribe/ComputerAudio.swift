import AVFoundation
import CoreAudio
import Synchronization
import TranscribeKit

/// Records the microphone (left) and everything the Mac plays (right) into one stereo 16-bit CAF.
/// A Core Audio process tap and the microphone share one private aggregate device: one clock, one IOProc.
/// Unchecked Sendable: `Microphone` starts and stops it one after the other, and the audio thread only touches the atomics.
nonisolated final class ComputerAudio: @unchecked Sendable {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private var file: ExtAudioFileRef?
    private static let chunk = 4096
    private let buffer = UnsafeMutablePointer<Float>.allocate(capacity: 2 * chunk)
    /// The computer channel's level as Float bits, so the audio thread never takes a lock.
    private let levelBits = Atomic<UInt32>(Float(-160).bitPattern)
    /// The first thing that lost audio on the audio thread (a write error, or the microphone gone); 0 while all is saved.
    private let failure = Atomic<Int32>(0)

    /// The computer channel's level in dBFS.
    var level: Float { Float(bitPattern: levelBits.load(ordering: .relaxed)) }

    deinit { buffer.deallocate() }

    /// macOS has refused the permission a process tap needs: a tap would only record silence, so Record says so before it starts.
    /// shortcut: TCC's private preflight, looked up at run time; if it disappears this is false and Record keeps today's prompt and wait.
    static var refused: Bool { allowed == false }

    /// The owner's answer to that permission; nil: not asked yet (onboarding's row, S48 G7).
    static var allowed: Bool? {
        guard let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW),
              let preflight = dlsym(tcc, "TCCAccessPreflight") else { return nil }
        typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32
        return switch unsafeBitCast(preflight, to: Preflight.self)("kTCCServiceAudioCapture" as CFString, nil) { // 0 granted, 1 denied, 2 not asked
        case 0: true
        case 1: false
        default: nil
        }
    }

    /// Asks macOS for that permission without opening a tap (onboarding, S44-D4); returns when the owner has answered.
    /// shortcut: TCC's private request, looked up at run time; if it disappears this returns at once and the first Record asks as today.
    static func ask() async {
        guard let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW),
              let request = dlsym(tcc, "TCCAccessRequest") else { return }
        typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) @Sendable (Bool) -> Void) -> Void
        await withCheckedContinuation { (answered: CheckedContinuation<Void, Never>) in
            unsafeBitCast(request, to: Request.self)("kTCCServiceAudioCapture" as CFString, nil) { _ in answered.resume() }
        }
    }

    /// Starts recording to `url`. Off the main thread: the first start waits until the owner answers the
    /// system audio prompt. A failed start leaves no file and no Core Audio objects behind.
    @concurrent static func start(microphoneUID: String, to url: URL) async throws -> ComputerAudio {
        let recorder = ComputerAudio()
        do {
            try recorder.start(microphoneUID: microphoneUID, to: url)
        } catch {
            let created = recorder.file != nil
            recorder.close()
            if created { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        return recorder
    }

    /// Stops recording and waits until the file is closed. Returns what lost audio on the way, or noErr.
    @concurrent func stop() async -> OSStatus {
        close()
        return failure.load(ordering: .relaxed)
    }

    private func start(microphoneUID: String, to url: URL) throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.isPrivate = true
        description.muteBehavior = .unmuted  // the owner still hears the call
        try check(AudioHardwareCreateProcessTap(description, &tap),
                  "\(AppInfo.name) can't record the computer's audio", "Record without computer audio, or restart the Mac and try again.")
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: AppInfo.name, kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: microphoneUID, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: microphoneUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        try check(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device),
                  "\(AppInfo.name) can't record this microphone together with the computer's audio",
                  "Choose another microphone, or record without computer audio.")
        var rate = Float64(0)
        var size = UInt32(MemoryLayout<Float64>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        try check(AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate),
                  "\(AppInfo.name) can't read the microphone's sample rate", "Choose another microphone, or record without computer audio.")

        let stored = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 2, interleaved: true)!
        let client = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 2, interleaved: true)!
        let cantWrite = "\(AppInfo.name) can't write \(url.path)", writeFix = "Check that the folder exists and the disk has free space."
        try check(ExtAudioFileCreateWithURL(url as CFURL, kAudioFileCAFType, stored.streamDescription, nil,
                                            AudioFileFlags.eraseFile.rawValue, &file), cantWrite, writeFix)
        guard let file else { return }
        try check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                                          UInt32(MemoryLayout<AudioStreamBasicDescription>.size), client.streamDescription),
                  cantWrite, writeFix)
        // The first async write allocates its buffers, which the audio thread must never do.
        try check(ExtAudioFileWriteAsync(file, 0, nil), cantWrite, writeFix)

        // The audio thread: no allocation, no locks. Buffers: the microphone first, the tap last.
        let buffer = buffer, chunk = Self.chunk
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { [self] _, input, _, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard buffers.count > 1, let mic = buffers.first, let tap = buffers.last,
                  let left = mic.mData?.assumingMemoryBound(to: Float.self),
                  let right = tap.mData?.assumingMemoryBound(to: Float.self) else {
                _ = failure.compareExchange(expected: 0, desired: kAudioHardwareBadDeviceError, ordering: .relaxed)
                return
            }
            let leftChannels = max(1, Int(mic.mNumberChannels)), rightChannels = max(1, Int(tap.mNumberChannels))
            let frames = min(Int(mic.mDataByteSize) / 4 / leftChannels, Int(tap.mDataByteSize) / 4 / rightChannels)
            var done = 0
            while done < frames {
                let count = min(frames - done, chunk)
                let level = Stereo.interleave(left: left + done * leftChannels, leftChannels: leftChannels,
                                              right: right + done * rightChannels, rightChannels: rightChannels,
                                              frames: count, into: buffer)
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                    mNumberChannels: 2, mDataByteSize: UInt32(count * 8), mData: buffer))
                let status = ExtAudioFileWriteAsync(file, UInt32(count), &list)
                if status != noErr { _ = failure.compareExchange(expected: 0, desired: status, ordering: .relaxed) }
                levelBits.store(level.bitPattern, ordering: .relaxed)
                done += count
            }
        }, "\(AppInfo.name) can't record the computer's audio", "Record without computer audio, or restart the Mac and try again.")
        try check(AudioDeviceStart(device, proc),
                  "\(AppInfo.name) can't start recording the computer's audio",
                  "Allow \(AppInfo.name) in System Settings > Privacy & Security > Screen & System Audio Recording, then try again.")
    }

    /// Stops the audio thread, closes the file, then removes the aggregate device and the tap.
    /// Safe to call twice: each handle is cleared once it is gone.
    private func close() {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
            self.proc = nil
        }
        if let file {
            let status = ExtAudioFileDispose(file)  // writes what is still queued, then closes the file
            if status != noErr { _ = failure.compareExchange(expected: 0, desired: status, ordering: .relaxed) }
            self.file = nil
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device); device = kAudioObjectUnknown }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = kAudioObjectUnknown }
    }

    private func check(_ status: OSStatus, _ problem: String, _ fix: String) throws {
        guard status != noErr else { return }
        throw Failure(problem, fix: "\(fix) (Core Audio error \(status))")
    }
}
