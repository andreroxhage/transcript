import Accelerate
import AVFoundation

/// How loud a whole file is, for the file's disc: 520 values a channel, left (the microphone) outside, right (the call) inside.
/// A mono file gives both halves its one channel.
public struct FileLoudness: Sendable, Equatable {
    public static let count = 520
    public let outer, inner: [Double]

    /// At a part of the file, 0…1, between the values.
    public func outer(at part: Double) -> Double { Self.at(part, outer) }
    public func inner(at part: Double) -> Double { Self.at(part, inner) }

    private static func at(_ part: Double, _ values: [Double]) -> Double {
        let place = min(Double(count) - 1, max(0, part * Double(count) - 0.5)), i = Int(place), next = min(count - 1, i + 1)
        return values[i] + (values[next] - values[i]) * (place - Double(i))
    }

    /// Reads the file in chunks, off the caller's thread, in little memory. Throws if it cannot be read, and when cancelled.
    @concurrent public static func read(_ url: URL) async throws -> FileLoudness {
        let file = try AVAudioFile(forReading: url)
        let channels = min(2, Int(file.processingFormat.channelCount)), length = Int(file.length)
        let chunk: AVAudioFrameCount = 1 << 16
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else { throw CocoaError(.fileReadCorruptFile) }
        var power = [[Float]](repeating: [Float](repeating: 0, count: count), count: channels), frames = [Int](repeating: 0, count: count)
        var at = 0
        while at < length {
            try Task.checkCancellation()
            try file.read(into: buffer, frameCount: chunk)
            let read = Int(buffer.frameLength)
            guard read > 0, let data = buffer.floatChannelData else { break }
            var i = 0
            while i < read {
                let bucket = min(count - 1, (at + i) * count / length)
                let end = bucket == count - 1 ? read : min(read, ((bucket + 1) * length + count - 1) / count - at)
                for channel in 0..<channels {
                    var sum: Float = 0
                    vDSP_svesq(data[channel] + i, 1, &sum, vDSP_Length(end - i))
                    power[channel][bucket] += sum
                }
                frames[bucket] += end - i
                i = end
            }
            at += read
        }
        let loud = power.map { channel in
            heard(channel.indices.map { frames[$0] > 0 ? Double(min(1, max(0, (10 * log10(channel[$0] / Float(frames[$0])) + 60) / 60))) : 0 })
        }
        return FileLoudness(outer: loud.first ?? Array(repeating: 0, count: count), inner: loud.last ?? Array(repeating: 0, count: count))
    }

    /// As the recording wave hears a level (`Loudness`): above the room, which is the file's quietest tenth, and eased to 0…1.
    private static func heard(_ levels: [Double]) -> [Double] {
        let room = min(0.25, levels.sorted()[levels.count / 10])
        return levels.map { 1 - exp(-max(0, $0 - max(0.04, room + 0.06)) * 2.1) }
    }
}
