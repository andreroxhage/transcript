import Foundation

/// The boards' made-up voice (docs/design/instrument, `talk`): snapshots draw it, so that board and app show the same sound.
public enum SampleVoice {
    /// The second every board is drawn at.
    public static let second = 761.6

    /// The microphone speaks from 0 to 6 in every 11 seconds, the call from 4.2 to 9.6. 0…1.
    public static func loudness(at time: Double, from: Double, to: Double) -> Double {
        let u = time.truncatingRemainder(dividingBy: 11)
        return MotionCurve.smoothstep.value((u - from) / 0.5) * MotionCurve.smoothstep.value((to - u) / 0.9)
            * (0.75 + 0.18 * sin(time * 2.3) + 0.07 * sin(time * 5.1))
    }

    /// The ripple of the boards' file over its loudness, at `f` (0…1) of the disc's turn: 5.3 per unit of their 130 units a turn.
    public static func ripple(_ f: Double) -> Double { 0.75 + 0.25 * sin(f * 130 * 5.3) }
}
