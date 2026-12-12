/// Where a transcription run is (board `S-3-transcribing`).
public enum RunPhase: Equatable, Sendable {
    case starting
    case reading
    /// whisper's percent, once it reports one.
    case transcribing(Int?)

    /// whisper-cli's progress line on stderr ("progress =  42%"); nil for any other line.
    public init?(whisper text: String) {
        guard let match = text.firstMatch(of: /progress =\s+(\d+)%/), let percent = Int(match.1) else { return nil }
        self = .transcribing(percent)
    }

    /// What the display's status says.
    public var word: String {
        switch self {
        case .starting: "Starting"
        case .reading: "Reading audio"
        case .transcribing: "Transcribing"
        }
    }

    /// The CLI's progress line.
    public var line: String {
        if case .transcribing(let percent?) = self { return "Transcribing \(percent)%" }
        return word
    }

    public var fraction: Double? {
        if case .transcribing(let percent?) = self { return Double(percent) / 100 }
        return nil
    }
}
