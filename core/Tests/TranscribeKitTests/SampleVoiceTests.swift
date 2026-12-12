import Testing
@testable import TranscribeKit

/// Values from the boards' own `talk` in node (docs/design/instrument/tool.sh source S-1-start logic).
@Suite struct SampleVoiceTests {
    @Test(arguments: [
        (761.6, 0.0, 6.0, 0.6391849424970781), (761.6, 4.2, 9.6, 0), (0.2, 0, 6, 0.31312449371816775),
        (5.5, 0, 6, 0.45508681553394514), (7, 4.2, 9.6, 0.6175504778785322), (8, 0, 6, 0), (-1, 4.2, 9.6, 0),
    ])
    func speaksAsTheBoards(time: Double, from: Double, to: Double, loud: Double) {
        #expect(abs(SampleVoice.loudness(at: time, from: from, to: to) - loud) < 1e-9)
    }
}
