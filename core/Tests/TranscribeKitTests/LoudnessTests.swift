import Foundation
import Testing
@testable import TranscribeKit

@Suite struct LoudnessTests {
    private func loudness(_ levels: [Double]) -> Loudness {
        var loudness = Loudness()
        for level in levels { loudness.add(level) }
        return loudness
    }

    @Test func nothingHeardIsZero() {
        #expect(Loudness().value(age: 0) == 0)
        #expect(loudness([0, 0, 0]).value(age: 0.05) == 0)
    }

    /// A fan or a noisy room is not a voice: steady noise at about -48 dBFS draws nothing once its level is known.
    @Test func steadyRoomNoiseIsZero() {
        let room = (0..<40).map { 0.2 + 0.02 * sin(Double($0) * 1.7) }
        #expect(loudness(room).value(age: 0) == 0)
    }

    /// The microphone's first sample can be digital silence; it must not make the room's noise count as a voice.
    @Test func digitalSilenceAtTheStartDoesNotHideTheRoom() {
        #expect(loudness([0, 0] + Array(repeating: 0.2, count: 40)).value(age: 0) == 0)
    }

    /// What the grille's own envelope hears (`Grille.Envelope`): a level over the room's floor, the same floor the waves use.
    @Test func theRoomsFloorIsKnown() {
        #expect(Loudness().floor == 0.04)
        let room = loudness(Array(repeating: 0.2, count: 30) + [0.6])
        #expect(abs(room.floor - 0.26) < 1e-9)
        #expect(abs(room.newest - 0.34) < 1e-9)
    }

    @Test func speechOverRoomNoiseRisesAndAPauseEndsIt() {
        let room = Array(repeating: 0.2, count: 30)
        let speech = Array(repeating: 0.6, count: 8)
        #expect(loudness(room + speech).value(age: 0) > 0.3)
        #expect(loudness(room + speech + Array(repeating: 0.2, count: 11)).value(age: 0) == 0)
    }

    /// The grille and the call strip look back: 1 s and 5 s of the same smoothed loudness, empty in a pause and before the first sample.
    @Test func looksBackInSteps() {
        let room = Array(repeating: 0.02, count: 20), speech = Array(repeating: 0.8, count: 30), pause = Array(repeating: 0.02, count: 15)
        let strip = loudness(room + speech + pause).values(age: 0.1, step: CallStrip.step, count: CallStrip.count)
        #expect(strip.count == 46)
        #expect(strip[0] == 0)
        #expect(strip[20] > 0.75) // 2.2 s ago: in the speech
        #expect(strip[45] == 0) // 5 s ago: the room
        #expect(Loudness().values(age: 0, step: Grille.step, count: Grille.reach) == Array(repeating: 0, count: 17))
        let talking = loudness(room + speech)
        #expect(talking.values(age: 0.05, step: Grille.step, count: 1) == [talking.value(age: 0.05)])
    }

    /// A new sample must not move the wave: the end of one sample is the start of the next.
    @Test func samplesJoinWithoutAStep() {
        var loudness = loudness([0, 0, 0.1, 0.5, 0.7])
        let before = loudness.value(age: 0.1)
        loudness.add(0.2)
        #expect(abs(loudness.value(age: 0) - before) < 0.000_001)
    }
}
