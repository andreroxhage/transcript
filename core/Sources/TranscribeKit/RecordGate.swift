import Foundation

/// Whether Record can start, and if not, why and what fixes it (S58). Every way into Record reads this one answer: the start page's
/// key, File › Record, Return, onboarding's Record way and the press itself. What macOS has not decided yet is asked at the press
/// (the system's prompt), never blocked; a model is never asked for: a meeting must not wait on one.
public enum RecordGate: Sendable, Equatable {
    case ready
    /// Record stays on, the start page says what went wrong last time.
    case warns(Reason)
    case blocked(Reason)

    /// Under this much free space Record is off: about 25 minutes of a call (stereo, 48 kHz, 16 bit: 691 MB an hour).
    public static let leastFreeBytes: Int64 = 300_000_000

    /// What macOS answered for the microphone (`AVAuthorizationStatus`).
    public enum Access: Sendable { case notAsked, allowed, denied, restricted }

    /// The facts the answer is made of, read by the app.
    public struct Facts: Sendable, Equatable {
        public var microphone: Access
        /// Record call audio (Settings › General) is on.
        public var callAudioOn: Bool
        /// macOS's answer for call audio; nil: not asked, or unknown.
        public var callAudio: Bool?
        /// Audio inputs on this Mac.
        public var inputs: Int
        /// The input Record would open is the built-in microphone, and the lid is closed: it is off in hardware.
        public var builtInWithLidClosed: Bool
        /// Free space where the recording goes; nil: unknown.
        public var freeBytes: Int64?
        /// The last recording heard digital silence and stopped (`SilenceProbe`).
        public var heardNoSound: Bool
        /// A transcription runs.
        public var busy: Bool
        /// The current project's folder is gone (`S-12-folder-missing`).
        public var projectGone: Bool
        /// The microphone test has the microphone.
        public var testing: Bool

        public init(microphone: Access, callAudioOn: Bool, callAudio: Bool?, inputs: Int, builtInWithLidClosed: Bool, freeBytes: Int64?,
                    heardNoSound: Bool, busy: Bool, projectGone: Bool, testing: Bool) {
            (self.microphone, self.callAudioOn, self.callAudio, self.inputs, self.builtInWithLidClosed) =
                (microphone, callAudioOn, callAudio, inputs, builtInWithLidClosed)
            (self.freeBytes, self.heardNoSound, self.busy, self.projectGone, self.testing) = (freeBytes, heardNoSound, busy, projectGone, testing)
        }
    }

    /// One reason shows at a time, in this order: fixing it shows the next.
    /// A Mac where Record works: what the app assumes until it has read its own, and snapshot mode's start.
    public static let fine = Facts(microphone: .allowed, callAudioOn: false, callAudio: nil, inputs: 1, builtInWithLidClosed: false,
                                   freeBytes: nil, heardNoSound: false, busy: false, projectGone: false, testing: false)

    public init(_ facts: Facts) {
        let block: Reason? =
            facts.projectGone ? .projectGone
            : facts.busy ? .busy
            : facts.testing ? .testing
            : facts.microphone == .restricted ? .microphoneRestricted
            : facts.microphone == .denied ? .microphoneDenied
            : facts.inputs == 0 ? .noMicrophone
            : facts.builtInWithLidClosed ? .lidClosed
            : facts.callAudioOn && facts.callAudio == false ? .callAudioDenied
            : facts.freeBytes.map { $0 < Self.leastFreeBytes } == true ? .diskFull
            : nil
        self = block.map(Self.blocked) ?? (facts.heardNoSound ? .warns(.noSound) : .ready)
    }

    public var recordOn: Bool { if case .blocked = self { false } else { true } }

    public var reason: Reason? {
        switch self {
        case .ready: nil
        case .warns(let reason), .blocked(let reason): reason
        }
    }

    /// The lid and the disk change without telling the app: read them again every 2 s while their block shows, and never at rest.
    public var checksAgain: Bool { self == .blocked(.lidClosed) || self == .blocked(.diskFull) }

    public enum Reason: Sendable, Equatable {
        case projectGone, busy, testing, microphoneRestricted, microphoneDenied, noMicrophone, lidClosed, callAudioDenied, diskFull, noSound

        /// Beside the unlit lamp on the display. Nil: the reason keeps its own words (the project's) or has none (it passes).
        public var status: String? {
            switch self {
            case .projectGone, .busy, .testing: nil
            case .microphoneRestricted: "Microphone blocked on this Mac"
            case .microphoneDenied: "Microphone not allowed"
            case .noMicrophone: "No microphone"
            case .lidClosed: "Built-in microphone off"
            case .callAudioDenied: "Call audio not allowed"
            case .diskFull: "Disk almost full"
            case .noSound: "No sound from the microphone"
            }
        }

        /// Under 0:00, in place of "Everything stays on this Mac.": the fix in words.
        public func line(app: String) -> String? {
            switch self {
            case .projectGone, .busy, .testing: nil
            case .microphoneRestricted: "The person who manages this Mac has turned the microphone off. You can still transcribe a file."
            case .microphoneDenied: "Allow \(app) in System Settings › Privacy & Security › Microphone."
            case .noMicrophone: "Connect a microphone to record."
            case .lidClosed: "The lid is closed. Open it, or choose another microphone."
            case .callAudioDenied: "Allow \(app) under System Audio Recording Only, or turn off Record call audio in Settings › General."
            case .diskFull: "Less than \(RecordGate.leastFreeBytes / 1_000_000) MB is free. Free some space to record."
            case .noSound: "Check that \(app) is on in System Settings › Privacy & Security › Microphone."
            }
        }

        /// The key the app can offer. The rest are fixed outside it (a device, the lid) or by a control already there.
        public var fix: Fix? {
            switch self {
            case .microphoneDenied: .allowMicrophone
            case .callAudioDenied: .allowCallAudio
            case .diskFull: .manageStorage
            case .noSound: .checkMicrophoneAccess
            default: nil
            }
        }

        /// Test Microphone is off where it could not hear anything.
        public var testMicrophoneOn: Bool {
            switch self {
            case .microphoneDenied, .microphoneRestricted, .noMicrophone, .lidClosed: false
            default: true
            }
        }
    }

    public enum Fix: Sendable, Equatable {
        case allowMicrophone, allowCallAudio, manageStorage, checkMicrophoneAccess

        public var title: String {
            switch self {
            case .allowMicrophone: "Allow Microphone…"
            case .allowCallAudio: "Allow Call Audio…"
            case .manageStorage: "Manage Storage…"
            case .checkMicrophoneAccess: "Check Access…"
            }
        }

        /// The System Settings pane it opens.
        public var settings: URL {
            switch self {
            case .allowMicrophone, .checkMicrophoneAccess: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
            case .allowCallAudio: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!
            case .manageStorage: URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!
            }
        }
    }

    /// File › Record (⇧⌘N). Blocked with a fix, the item is that fix, so the shortcut leads to it; blocked without one, it is off.
    public struct MenuItem: Sendable, Equatable {
        public var title: String
        public var enabled: Bool
        public var fix: Fix?
        public init(title: String, enabled: Bool, fix: Fix?) { (self.title, self.enabled, self.fix) = (title, enabled, fix) }
    }

    public func menuItem(recording: Bool) -> MenuItem {
        if recording { return MenuItem(title: "Stop Recording", enabled: true, fix: nil) }
        if case .blocked(let reason) = self {
            return reason.fix.map { MenuItem(title: $0.title, enabled: true, fix: $0) } ?? MenuItem(title: "Record", enabled: false, fix: nil)
        }
        return MenuItem(title: "Record", enabled: true, fix: nil)
    }
}

/// The first two seconds of a recording (S58 case 10a): exact digital silence is no microphone at all. macOS sends zeros when it has
/// not really given access (a test copy's signature, a launch through another app), while a working microphone hears room noise
/// (about -70 dBFS) and a muted one hums (about -91). Only zeros stop a recording: silence can be a pause.
public struct SilenceProbe: Sendable {
    public enum Verdict: Sendable, Equatable { case listening, sound, noSound }

    /// Above this a reading is sound. The meter holds zeros at -160.
    public static let floor: Float = -150
    public static let seconds: Double = 2
    /// Not counted: a start-up click on a device that sends zeros is not sound.
    public static let settle: Double = 0.3

    private var heard = false

    public init() {}

    /// A meter reading in dBFS, `at` seconds from the start.
    public mutating func add(_ level: Float, at time: Double) -> Verdict {
        guard time >= Self.settle else { return .listening }
        if level > Self.floor { heard = true }
        return heard ? .sound : time >= Self.settle + Self.seconds ? .noSound : .listening
    }
}
