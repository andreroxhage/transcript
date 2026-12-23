import Testing
@testable import TranscribeKit

/// The numbers are the boards' (`lmVals`, `lmPage` in `tool.sh source S-4-long-meeting logic`), run on their `TURNS`.
@Suite struct FollowTests {
    /// `TURNS`' starts, `LENGTH` 3852.
    static let starts: [Double] = [
        0, 9, 16, 30, 54, 61, 99, 103, 110, 126, 130, 154, 158, 174, 192, 212, 223, 261, 265, 272, 310, 380, 450, 461, 531, 555, 566, 577,
        588, 592, 662, 686, 736, 756, 767, 771, 809, 879, 903, 973, 984, 988, 1026, 1042, 1058, 1062, 1066, 1104, 1120, 1158, 1182, 1186,
        1202, 1209, 1279, 1286, 1293, 1297, 1304, 1315, 1331, 1355, 1393, 1450, 1458, 1512, 1576, 1625, 1688, 1731, 1752, 1757, 1766,
        1774, 1783, 1797, 1804, 1815, 1831, 1858, 1868, 1873, 1886, 1899, 1904, 1907, 1913, 1924, 1930, 1934, 1941, 1944, 1951, 1962,
        1970, 1974, 1983, 1997, 2035, 2073, 2097, 2108, 2119, 2123, 2139, 2177, 2181, 2205, 2221, 2237, 2275, 2282, 2298, 2322, 2326,
        2350, 2366, 2404, 2420, 2424, 2440, 2456, 2472, 2542, 2566, 2577, 2581, 2585, 2609, 2647, 2717, 2755, 2793, 2809, 2813, 2830,
        2841, 2853, 2856, 2869, 2881, 2890, 2899, 2907, 2921, 2929, 2932, 2940, 2946, 2953, 2967, 3005, 3029, 3099, 3103, 3107, 3114,
        3121, 3130, 3134, 3150, 3220, 3227, 3234, 3272, 3283, 3294, 3364, 3371, 3375, 3391, 3398, 3409, 3420, 3431, 3435, 3439, 3477,
        3481, 3498, 3551, 3567, 3591, 3602, 3618, 3634, 3641, 3657, 3727, 3797,
    ]

    /// `S-4-long-meeting`: playing turn 85 (Alva, 31:47); the page starts three turns above it.
    @Test func followingThePageStartsThreeTurnsAboveThePlayingOne() {
        let follow = Follow()
        #expect(follow.first(playing: 85) == 82)
        #expect(follow.first(playing: 1) == 0)
        #expect(follow.back(playing: 85) == nil)
    }

    /// `S-4-long-meeting-scrolled-away` (from 135) shows ↑ for turn 85; `-long-turn` (from 65, playing 67) shows no key.
    @Test func awayTheBackKeyPointsToThePlayingTurn() {
        let away = Follow(away: 135)
        #expect(away.first(playing: 85) == 135)
        #expect(away.back(playing: 85) == .up)
        #expect(Follow(away: 60).back(playing: 85) == .down)
        #expect(Follow(away: 65).back(playing: 67) == nil)
        #expect(Follow(away: 80).back(playing: 87) == nil)
        #expect(Follow(away: 80).back(playing: 88) == .down)
        #expect(Follow(away: 80).back(playing: 79) == .up)
    }

    /// `S-4-long-meeting-summary`: the title was pressed (`lmUp`); the page shows the top and neither follows nor offers the back key.
    @Test func atTheTopThePageStaysThere() {
        let top = Follow(top: true)
        #expect(top.first(playing: 85) == 0)
        #expect(top.back(playing: 85) == nil)
        #expect(Follow(away: 135, top: true).back(playing: 85) == nil)
        #expect(Follow().top == false)
    }

    /// `lmPage`: from the first turn's start to the start of the eighth, or the end.
    @Test func theBandIsThePageAsAPartOfTheRecording() {
        let following = Follow().band(playing: 85, starts: Self.starts, length: 3852)
        #expect(abs(following.from - 0.489616) < 1e-6)
        #expect(abs(following.width - 0.012461) < 1e-6)
        let away = Follow(away: 135).band(playing: 85, starts: Self.starts, length: 3852)
        #expect(abs(away.from - 0.734683) < 1e-6)
        #expect(abs(away.width - 0.017913) < 1e-6)
        let end = Follow(away: 185).band(playing: 85, starts: Self.starts, length: 3852)
        #expect(abs(end.from - 0.943406) < 1e-6)
        #expect(abs(end.width - 0.056594) < 1e-6)
        #expect(Follow().band(playing: 0, starts: [], length: 0) == (0, 0))
    }

    /// `hear`: a speaker's Play goes to their next turn after now, or their first when none is left.
    @Test func aSpeakersPlayGoesToTheirNextTurn() {
        let turns: [(start: Double, speaker: Int)] = [(0, 0), (9, 1), (16, 0), (30, 1), (54, 0)]
        #expect(Follow.next(turns: turns, speaker: 0, after: 16) == 54)
        #expect(Follow.next(turns: turns, speaker: 0, after: 15.9) == 16)
        #expect(Follow.next(turns: turns, speaker: 1, after: 40) == 9)
        #expect(Follow.next(turns: turns, speaker: 2, after: 0) == nil)
    }

    /// Find in Transcript shows a match where the page shows the playing turn: fourth, under the running head.
    @Test func aMatchStandsFourth() {
        #expect(Follow.fourth(135) == 132)
        #expect(Follow.fourth(1) == 0)
        #expect(Follow(away: Follow.fourth(10)).first(playing: 40) == Follow().first(playing: 10))
    }
}
