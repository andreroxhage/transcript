import Testing
@testable import TranscribeKit

// SPEC.md "Window sizes", against the numbers the boards measure at their three window sizes.
@Test func stageAtTheBoardsOwnSizeGivesTheBoardsNumbers() {
    let stage = StageSize(width: 1050, height: 680)
    #expect(!stage.small)
    #expect(stage.paper == 736)
    #expect(stage.beside == 294)
    #expect(stage.display == 736)
    #expect(stage.displayHeight == 643)
}

@Test func largeWindowGrowsThePaperAndTheDisplay() {
    let stage = StageSize(width: 1282, height: 902)
    #expect(!stage.small)
    #expect(abs(stage.display - 875.2) < 0.001)
    #expect(abs(stage.beside - 386.8) < 0.001)
    #expect(stage.displayHeight == 865)
}

@Test func smallWindowKeeps230BesideTheDisplay() {
    let stage = StageSize(width: 730, height: 520)
    #expect(stage.small)
    #expect(stage.beside == 230)
    #expect(stage.display == 480)
    #expect(stage.displayHeight == 483)
    #expect(StageSize(width: 1009, height: 520).small)
    #expect(!StageSize(width: 1010, height: 520).small)
}

// The microphone's `.mic` transform on S-1-start, S-10-small-start and S-10-large-start: scale(0.74 k), its middle 280 right of `left`.
@Test func microphoneScalesAndStandsBesideTheDisplay() {
    let boards = [(StageSize(width: 1050, height: 680), 0.74, 899.0), (StageSize(width: 730, height: 520), 0.566, 611.0),
                  (StageSize(width: 1282, height: 902), 0.974, 1084.6)]
    for (stage, scale, middle) in boards {
        #expect(abs(0.74 * stage.scale - scale) < 0.0005)
        #expect(abs(stage.besideMiddle - middle) < 1)
    }
}

// The file's disc: `.deck .plat` on S-3-file-ready, S-10-small-file-ready and S-10-large-file-ready: scale(0.47 k) round (742, 340),
// moved to the middle beside the display and of the display's height: 341.5, 261.5 and 452.5 on the boards are 342, 262 and 452.
@Test func fileDiscScalesAndStandsBesideTheDisplay() {
    let boards = [(StageSize(width: 1050, height: 680), 0.47, 899.0, 342.0), (StageSize(width: 730, height: 520), 0.359, 611.0, 262.0),
                  (StageSize(width: 1282, height: 902), 0.618, 1084.0, 452.0)]
    for (stage, scale, x, y) in boards {
        #expect(abs(0.47 * stage.scale - scale) < 0.0005)
        #expect(abs(stage.besideMiddle - x) < 1)
        #expect(stage.discMiddle == y)
    }
}
