import Testing
@testable import TranscribeKit

/// The curves' values are Chrome's own, which plays the boards.
@Suite struct MotionCurveTests {
    @Test(arguments: [
        (MotionCurve.out, 0.1, 0.398124), (.out, 0.25, 0.775382), (.out, 0.5, 0.965983), (.out, 0.75, 0.997362),
        (.travel, 0.01, 0.0000569319), (.travel, 0.25, 0.0528887), (.travel, 0.5, 0.595971), (.travel, 0.9, 0.994468),
        (.linear, 0.3, 0.3), (.smoothstep, 0.25, 0.15625), (.smoothstep, 0.5, 0.5),
    ])
    func valueIsTheBoards(curve: MotionCurve, x: Double, y: Double) {
        #expect(abs(curve.value(x) - y) < 1e-5)
    }

    @Test(arguments: [MotionCurve.out, .travel, .linear, .smoothstep])
    func startsAtZeroAndEndsAtOne(curve: MotionCurve) {
        #expect(curve.value(-1) == 0)
        #expect(curve.value(0) == 0)
        #expect(curve.value(1) == 1)
        #expect(curve.value(2) == 1)
    }

    /// SwiftUI plays a curve by its two control points, so they must draw what `value` gives.
    @Test(arguments: [MotionCurve.out, .travel, .linear, .smoothstep], [0.1, 0.35, 0.8])
    func theControlPointsDrawTheCurve(curve: MotionCurve, t: Double) {
        func at(_ a: Double, _ b: Double) -> Double { 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t }
        let (x1, y1, x2, y2) = curve.controls
        #expect(abs(curve.value(at(x1, x2)) - at(y1, y2)) < 1e-9)
    }

    /// The machine's body: 260 ms, 60 ms after the press.
    @Test func aDelayedMoveWaitsThenRuns() {
        #expect(MotionCurve.linear.progress(at: 60, duration: 260, delay: 60) == 0)
        #expect(MotionCurve.linear.progress(at: 190, duration: 260, delay: 60) == 0.5)
        #expect(MotionCurve.linear.progress(at: 400, duration: 260, delay: 60) == 1)
        #expect(MotionCurve.out.progress(at: 0, duration: 0) == 1)
    }
}
