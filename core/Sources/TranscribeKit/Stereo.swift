import Foundation

/// A two-channel recording: left the microphone, right the computer's audio.
public enum Stereo {
    /// Writes `frames` frames as L R L R into `out`: channel 0 of `left` and of `right`, each interleaved
    /// with its own channel count. Returns the right side's level in dBFS, -160 for silence.
    /// It runs on the audio thread, so it never allocates or locks.
    public static func interleave(left: UnsafePointer<Float>, leftChannels: Int, right: UnsafePointer<Float>,
                                  rightChannels: Int, frames: Int, into out: UnsafeMutablePointer<Float>) -> Float {
        var power: Float = 0
        for i in 0..<frames {
            let sample = right[i * rightChannels]
            out[2 * i] = left[i * leftChannels]
            out[2 * i + 1] = sample
            power += sample * sample
        }
        return power > 0 ? max(-160, 10 * log10(power / Float(frames))) : -160
    }
}
