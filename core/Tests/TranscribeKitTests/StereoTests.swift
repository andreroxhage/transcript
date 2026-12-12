import Testing
@testable import TranscribeKit

@Test func stereoTakesChannelZeroOfEachSourceLeftThenRight() {
    let microphone: [Float] = [1, 9, 2, 9, 3, 9]  // two channels; the second is ignored
    let computer: [Float] = [4, 5, 6]
    var out = [Float](repeating: 0, count: 6)
    _ = Stereo.interleave(left: microphone, leftChannels: 2, right: computer, rightChannels: 1, frames: 3, into: &out)
    #expect(out == [1, 4, 2, 5, 3, 6])
}

@Test func stereoReturnsTheComputerLevelInDBFS() {
    var out = [Float](repeating: 0, count: 8)
    let half = Stereo.interleave(left: [1, 1, 1, 1], leftChannels: 1, right: [0.5, -0.5, 0.5, -0.5], rightChannels: 1, frames: 4, into: &out)
    #expect(abs(half - -6.02) < 0.01)  // half of full scale
    #expect(Stereo.interleave(left: [1, 1], leftChannels: 1, right: [0, 0], rightChannels: 1, frames: 2, into: &out) == -160)
    #expect(Stereo.interleave(left: [], leftChannels: 1, right: [], rightChannels: 1, frames: 0, into: &out) == -160)
}
