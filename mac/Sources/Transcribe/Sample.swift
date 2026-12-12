import AVFoundation
import TranscribeKit

/// Try a Sample's audio (S47-D6): the made-up meeting spoken by two of this Mac's own voices, made here the first time it is used.
enum Sample {
    /// Writes the meeting in `language`'s script to `url` (CAF, mono).
    static func write(language: String, to url: URL) async throws {
        let script = SampleMeeting.script(language: language)
        let voices = Self.voices(script.language)
        guard !voices.isEmpty else { throw Failure("This Mac has no voice for the sample", fix: "Add one in System Settings › Accessibility › Spoken Content › System Voice.") }
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 22_050, channels: 1, interleaved: false)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let synthesizer = AVSpeechSynthesizer()
        let pause = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 15_000)!
        pause.frameLength = pause.frameCapacity
        for line in script.lines {
            let utterance = AVSpeechUtterance(string: line.text)
            utterance.voice = voices[line.speaker % voices.count]
            // Two voices of one gender, or one voice for both: the second person is played 20 % slower, which lowers the voice's
            // pitch and timbre, as tools/make-test-audio.sh does; pitch alone leaves one speaker to the diarizer.
            let lower = line.speaker == 1 && (voices.count == 1 || voices[0].gender == voices[1].gender)
            if lower { utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.15 }
            for buffer in try await speak(utterance, with: synthesizer, within: 60) {
                let even = try convert(buffer, to: format)
                try file.write(from: lower ? convert(slowed(even), to: format) : even)
            }
            try file.write(from: pause)
        }
    }

    /// Two people of the language, of two genders where it has them; novelty and personal voices are left out. A Mac has only
    /// Alva for Swedish, so Norwegian Nora reads the second part, as in tools/make-test-audio.sh.
    private static func voices(_ language: String) -> [AVSpeechSynthesisVoice] {
        func voices(_ language: String) -> [AVSpeechSynthesisVoice] {
            AVSpeechSynthesisVoice.speechVoices().filter {
                $0.language.hasPrefix(language) && !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.voiceTraits.contains(.isPersonalVoice)
            }.sorted { $0.quality.rawValue > $1.quality.rawValue }
        }
        let all = voices(language)
        guard let first = all.first else { return [] }
        let second = all.first { $0.gender != first.gender } ?? all.first { $0.name != first.name } ?? (language == "sv" ? voices("nb").first : nil)
        return [first] + (second.map { [$0] } ?? [])
    }

    /// The synthesizer calls back on its own queue. It may never end a line (a voice that fails to load): after `limit` the line
    /// fails instead of waiting forever.
    nonisolated private static func speak(_ utterance: AVSpeechUtterance, with synthesizer: AVSpeechSynthesizer,
                                          within limit: TimeInterval) async throws -> [AVAudioPCMBuffer] {
        try await withCheckedThrowingContinuation { done in
            let line = Line(done)
            DispatchQueue.global().asyncAfter(deadline: .now() + limit) {
                line.end(.failure(Failure("The sample could not be made", fix: "This Mac's voice did not answer. Try again.")))
            }
            synthesizer.write(utterance) { @Sendable buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                // An empty buffer ends the utterance.
                if pcm.frameLength == 0 { line.end(nil) } else { line.add(pcm) }
            }
        }
    }

    /// One line's buffers, and its continuation resumed once: by its last buffer or by the time limit, whichever comes first.
    /// The lock guards both, so it is Sendable though the compiler cannot see it.
    nonisolated private final class Line: @unchecked Sendable {
        private let lock = NSLock()
        private var done: CheckedContinuation<[AVAudioPCMBuffer], Error>?
        private var buffers: [AVAudioPCMBuffer] = []
        init(_ done: CheckedContinuation<[AVAudioPCMBuffer], Error>) { self.done = done }
        func add(_ buffer: AVAudioPCMBuffer) { lock.withLock { buffers.append(buffer) } }
        func end(_ failure: Result<Void, Error>?) {
            let (done, buffers) = lock.withLock { () -> (CheckedContinuation<[AVAudioPCMBuffer], Error>?, [AVAudioPCMBuffer]) in
                defer { self.done = nil }
                return (self.done, self.buffers)
            }
            guard let done else { return }
            if case .failure(let error)? = failure { done.resume(throwing: error) } else { done.resume(returning: buffers) }
        }
    }

    /// The same samples, played at 80 % of their rate.
    private static func slowed(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: buffer.format.sampleRate * 0.8, channels: 1, interleaved: false)!
        let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength)!
        out.frameLength = buffer.frameLength
        out.floatChannelData![0].update(from: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        return out
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        guard let converter = AVAudioConverter(from: buffer.format, to: format) else { throw Failure("The sample could not be made", fix: "Try again.") }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64)!
        var given = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if given { status.pointee = .endOfStream; return nil }
            given = true
            status.pointee = .haveData
            return buffer
        }
        if let error { throw error }
        return out
    }
}
