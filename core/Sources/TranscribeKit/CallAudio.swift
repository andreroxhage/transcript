import Foundation

/// Recording the computer's audio with the microphone: on by default, and the owner's own choice kept after that.
public enum CallAudio {
    public static let key = "computerAudio"
    public static let switchedOnKey = "computerAudioOnByDefault"

    /// Installs from before S41 had it off after every call recording (#111): switch it on once, then leave the owner's choice alone.
    public static func switchOnOnce(_ defaults: UserDefaults) {
        guard defaults.object(forKey: switchedOnKey) == nil else { return }
        defaults.set(true, forKey: key)
        defaults.set(true, forKey: switchedOnKey)
    }
}
