import Foundation
import Testing
import TranscribeKit

@Test func theCommandForAnyOtherAppIsTheWholePathWithItsArgument() {
    #expect(AgentSetup.command(binary: "/Applications/Transcript.app/Contents/MacOS/Transcript")
            == "/Applications/Transcript.app/Contents/MacOS/Transcript --mcp")
    #expect(AgentSetup.command(binary: "/Users/x/My Apps/Transcript.app/Contents/MacOS/Transcript")
            == "/Users/x/My Apps/Transcript.app/Contents/MacOS/Transcript --mcp")
}
