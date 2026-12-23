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

    /// How much of each side stays in its own ear on playback; the rest goes to the other ear.
    /// Both sides are heard in both ears, the microphone a little to the left and the call a little to the right.
    public static let playbackNear: Float = 0.65

    /// Mixes two channels in place for playback: each ear gets `near` of its own side and `1 - near` of the other.
    /// The weights add up to one, so it never clips. `stride` is 2 for L R L R, 1 for two separate buffers.
    /// It runs on the audio thread, so it never allocates or locks.
    public static func spread(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, stride: Int, frames: Int, near: Float) {
        let far = 1 - near
        for i in 0..<frames {
            let (l, r) = (left[i * stride], right[i * stride])
            left[i * stride] = near * l + far * r
            right[i * stride] = far * l + near * r
        }
    }
}
