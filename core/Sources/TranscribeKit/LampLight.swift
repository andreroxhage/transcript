/// The lamp's LED behind its hole, so many ms after it was turned on or off. On, it strikes: lit by `peakMs`, a touch too bright with a
/// wide glow at `peakMs`, settled by `onMs`. A lamp that does not strike (a speaker's, which changes as the meeting plays) only fades in.
/// Off, it dims in `offMs`, the glow first. Every move starts from the light it had (`from`), so a press mid-move never jumps.
/// Still at rest, so nothing draws then.
public struct LampLight: Equatable, Sendable {
    /// 0…1: how much of the light shows in the hole.
    public var lit: Double
    /// Brightness added over the light's color.
    public var flash: Double
    /// 0…1: the halo around the hole.
    public var glow: Double

    public static let peakMs = 98.0, onMs = 280.0, offMs = 150.0
    public static let restGlow = 0.35, peakFlash = 0.35, peakGlow = 0.9
    public static let dark = LampLight(lit: 0, flash: 0, glow: 0)
    public static let lit = LampLight(lit: 1, flash: 0, glow: restGlow)

    public static func at(_ ms: Double, on: Bool, from: LampLight? = nil, strikes: Bool = true) -> LampLight {
        let out = MotionCurve.out
        let from = from ?? (on ? dark : lit)
        guard on else {
            let dim = out.progress(at: ms, duration: offMs)
            return LampLight(lit: from.lit * (1 - dim), flash: from.flash * (1 - dim), glow: from.glow * (1 - out.progress(at: ms, duration: offMs * 0.6)))
        }
        guard strikes else {
            let fade = out.progress(at: ms, duration: offMs)
            return LampLight(lit: from.lit + (1 - from.lit) * fade, flash: from.flash * (1 - fade), glow: from.glow + (restGlow - from.glow) * fade)
        }
        guard ms > peakMs else {
            let rise = out.progress(at: ms, duration: peakMs)
            return LampLight(lit: from.lit + (1 - from.lit) * rise, flash: from.flash + (peakFlash - from.flash) * rise,
                             glow: from.glow + (peakGlow - from.glow) * rise)
        }
        let settle = out.progress(at: ms - peakMs, duration: onMs - peakMs)
        return LampLight(lit: 1, flash: peakFlash * (1 - settle), glow: peakGlow + (restGlow - peakGlow) * settle)
    }
}
