import Testing
@testable import TranscribeKit

@Suite struct RulerTests {
    /// H-foundation's ruler is 481 pt wide, the display's 680.
    @Test func ticksStandEvery8PointsAndLongOnesEvery80() {
        let ticks = Ruler.ticks(width: 481)
        #expect(ticks.count == 61)
        #expect(ticks.prefix(2).map(\.x) == [0, 8])
        #expect(ticks.last?.x == 480)
        #expect(ticks.filter(\.long).map(\.x) == [0, 80, 160, 240, 320, 400, 480])
        #expect(Ruler.ticks(width: 680).last?.x == 672)
        #expect(Ruler.ticks(width: 0).isEmpty)
    }

    /// The boards: `Math.round(f * 480 / 8) * 8 + 1` of 481, and of 672 on 680.
    @Test func progressLightsWholeTicks() {
        #expect(Ruler.lit(0.62, width: 481) == 297)
        #expect(Ruler.lit(0.62, width: 680) == 417)
        #expect(Ruler.lit(0, width: 481) == 1)
        #expect(Ruler.lit(1, width: 481) == 481)
        #expect(Ruler.lit(1.2, width: 481) == 481)
        #expect(Ruler.lit(-1, width: 481) == 1)
        #expect(Ruler.lit(0.5, width: 0) == 0)
    }

    @Test func keysMoveASecondTenSecondsAndToTheEnds() {
        #expect(Ruler.move(.forward, from: 9, length: 44) == 10)
        #expect(Ruler.move(.back, from: 9, length: 44) == 8)
        #expect(Ruler.move(.pageForward, from: 9, length: 44) == 19)
        #expect(Ruler.move(.pageBack, from: 9, length: 44) == 0)
        #expect(Ruler.move(.pageForward, from: 40, length: 44) == 44)
        #expect(Ruler.move(.forward, from: 43.5, length: 44) == 44)
        #expect(Ruler.move(.back, from: 0.5, length: 44) == 0)
        #expect(Ruler.move(.start, from: 9, length: 44) == 0)
        #expect(Ruler.move(.end, from: 9, length: 44) == 44)
        #expect(Ruler.move(.end, from: 0, length: 0) == 0)
    }

    @Test func aPressOnTheCapHoldsItWhereItWasTaken() {
        // The cap stands at 100 and is 18 wide.
        #expect(Ruler.hold(at: 105, cap: 100) == 5)
        #expect(Ruler.hold(at: 91, cap: 100) == -9)
        // Beside it, the cap comes to the pointer.
        #expect(Ruler.hold(at: 110, cap: 100) == 0)
    }

    @Test func aDragFollowsThePointerAndStopsAtTheEnds() {
        #expect(Ruler.value(at: 105, held: 5, width: 400, length: 40) == 10)
        #expect(Ruler.value(at: 106, held: 5, width: 400, length: 40) == 10.1)
        #expect(Ruler.value(at: -20, held: 5, width: 400, length: 40) == 0)
        #expect(Ruler.value(at: 500, held: 0, width: 400, length: 40) == 40)
        #expect(Ruler.value(at: 10, held: 0, width: 0, length: 40) == 0)
    }

    @Test func anHourIsSoughtBySecondsAndTensExactly() {
        // The long meeting's boards: 1:04:12 long, playing at 31:47.
        #expect(Ruler.move(.forward, from: 1907, length: 3852) == 1908)
        #expect(Ruler.move(.back, from: 1907, length: 3852) == 1906)
        #expect(Ruler.move(.pageForward, from: 1907, length: 3852) == 1917)
        #expect(Ruler.move(.pageBack, from: 1907, length: 3852) == 1897)
        #expect(Ruler.move(.pageForward, from: 3845, length: 3852) == 3852)
        // A thousand seconds by keys: no step lost or rounded on the way.
        let there = (0..<1000).reduce(1907.25) { at, _ in Ruler.move(.forward, from: at, length: 3852) }
        #expect(there == 2907.25)
    }

    @Test func aClickNearAStarOrAMinuteLandsOnIt() {
        // Stars at 31:30 and 32:00; within 30 s, the nearest one.
        #expect(Ruler.snap(1906, to: [1890, 1920], within: 30) == 1920)
        #expect(Ruler.snap(1895, to: [1890, 1920], within: 30) == 1890)
        // Farther away, the click's own place.
        #expect(Ruler.snap(1960, to: [1890, 1920], within: 30) == 1960)
        #expect(Ruler.snap(1960, to: [], within: 30) == 1960)
    }
}
