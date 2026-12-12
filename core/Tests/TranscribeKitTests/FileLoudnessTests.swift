import AVFoundation
import Foundation
import Testing
@testable import TranscribeKit

@Suite struct FileLoudnessTests {
    /// Half a minute at 48 kHz: on the left a voice-loud tone in the first half, on the right in the second, quiet room noise between.
    private func file(channels: AVAudioChannelCount, seconds: Double = 30) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "loudness-\(UUID().uuidString).caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: channels)!
        let out = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000,
                                                                AVNumberOfChannelsKey: channels, AVLinearPCMBitDepthKey: 16], commonFormat: .pcmFormatFloat32, interleaved: false)
        let frames = AVAudioFrameCount(seconds * 48_000), buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for channel in 0..<Int(channels) {
            for i in 0..<Int(frames) {
                let first = i < Int(frames) / 2, loud = channel == 0 ? first : !first
                buffer.floatChannelData![channel][i] = loud ? 0.3 * sin(Float(i) * 0.06) : 0.001 * sin(Float(i) * 1.3)
            }
        }
        try out.write(from: buffer)
        return url
    }

    @Test func stereoGivesEachHalfItsChannel() async throws {
        let url = try file(channels: 2)
        defer { try? FileManager.default.removeItem(at: url) }
        let loudness = try await FileLoudness.read(url)
        #expect(loudness.outer.count == 520 && loudness.inner.count == 520)
        #expect(loudness.outer[..<250].allSatisfy { $0 > 0.5 } && loudness.outer[270...].allSatisfy { $0 == 0 })
        #expect(loudness.inner[..<250].allSatisfy { $0 == 0 } && loudness.inner[270...].allSatisfy { $0 > 0.5 })
        #expect(loudness.outer(at: 0.25) > 0.5 && loudness.inner(at: 0.25) == 0 && loudness.inner(at: 1) > 0.5)
    }

    @Test func monoGivesBothHalvesTheOneChannel() async throws {
        let url = try file(channels: 1)
        defer { try? FileManager.default.removeItem(at: url) }
        let loudness = try await FileLoudness.read(url)
        #expect(loudness.outer == loudness.inner)
        #expect(loudness.outer[100] > 0.5 && loudness.outer[400] == 0)
    }

    @Test func anEmptyFileIsSilent() async throws {
        let url = try file(channels: 1, seconds: 0)
        defer { try? FileManager.default.removeItem(at: url) }
        let loudness = try await FileLoudness.read(url)
        #expect(loudness.outer == Array(repeating: 0, count: 520) && loudness.inner == loudness.outer)
    }

    @Test func anUnreadableFileThrows() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "loudness-\(UUID().uuidString).caf")
        try Data("not audio".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: (any Error).self) { try await FileLoudness.read(url) }
        await #expect(throws: (any Error).self) { try await FileLoudness.read(url.appending(path: "missing")) }
    }

    @Test func itStopsWhenCancelled() async throws {
        let url = try file(channels: 2, seconds: 120)
        defer { try? FileManager.default.removeItem(at: url) }
        let task = Task { try await FileLoudness.read(url) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    /// TRANSCRIBE_HOUR=<an hour of stereo audio in /tmp>: read in under 3 s. In release: swift test -c release -Xswiftc -enable-testing.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TRANSCRIBE_HOUR"] != nil)) func anHourIsReadInUnder3Seconds() async throws {
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TRANSCRIBE_HOUR"]!)
        let clock = ContinuousClock(), start = clock.now
        let loudness = try await FileLoudness.read(url)
        let took = clock.now - start
        print("an hour read in \(took)")
        #expect(took < .seconds(3))
        #expect(loudness.outer.contains { $0 > 0 })
    }
}
