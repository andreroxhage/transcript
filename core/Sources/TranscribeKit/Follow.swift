/// A long meeting's page follows the playback until the owner scrolls away (SPEC.md "Behavior the boards decide": Follow;
/// `lmFirst`, `lmVals`, `lmPage` in `tool.sh source S-4-long-meeting logic`).
public struct Follow: Sendable, Equatable {
    /// The first turn on the page since the owner scrolled; nil while the page follows.
    public var away: Int?
    /// The title was pressed: the page shows its top, and stays there until Play, a seek or the owner's scroll (`lmTop`).
    public var top: Bool

    public init(away: Int? = nil, top: Bool = false) { (self.away, self.top) = (away, top) }

    /// The boards' page: eight turns.
    static let page = 8

    /// Which way the back key points to the playing turn.
    public enum Back: Sendable { case up, down }

    /// The turn at the top of the page, cut by the running head: three above the playing one while following.
    public func first(playing: Int) -> Int { top ? 0 : away ?? Self.fourth(playing) }

    /// The turn at the top of the page that shows `turn` fourth.
    public static func fourth(_ turn: Int) -> Int { max(0, turn - 3) }

    /// The back key shows while the playing turn is off the page the owner scrolled to.
    public func back(playing: Int) -> Back? {
        guard let away, !top else { return nil }
        return playing < away ? .up : playing >= away + Self.page ? .down : nil
    }

    /// The page on the ruler, as parts of the recording: from its first turn's start to the start of its eighth, or the end.
    public func band(playing: Int, starts: [Double], length: Double) -> (from: Double, width: Double) {
        let first = first(playing: playing)
        guard length > 0, starts.indices.contains(first) else { return (0, 0) }
        let end = first + Self.page - 1, to = starts.indices.contains(end) ? starts[end] : length
        return (starts[first] / length, (to - starts[first]) / length)
    }

    /// Where a speaker's Play starts in a long meeting: their next turn after `after`, else their first (`hear`); nil if they have none.
    public static func next(turns: [(start: Double, speaker: Int)], speaker: Int, after: Double) -> Double? {
        let mine = turns.filter { $0.speaker == speaker }
        return (mine.first { $0.start > after } ?? mine.first)?.start
    }
}
