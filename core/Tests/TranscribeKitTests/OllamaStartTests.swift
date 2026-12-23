import Foundation
import Synchronization
import Testing
@testable import TranscribeKit

private let app = URL(fileURLWithPath: "/Applications/Ollama.app"), tool = URL(fileURLWithPath: "/opt/homebrew/bin/ollama")

@Test func openOllamaOpensTheAppElseStartsTheTool() {
    #expect(OllamaStart(app: app, tool: tool) == .app(app))
    #expect(OllamaStart(app: app, tool: nil) == .app(app))
    #expect(OllamaStart(app: nil, tool: tool) == .serve(tool))
    #expect(OllamaStart(app: nil, tool: nil) == .missing)
}

/// A made-up `ollama` that notes its arguments and ends with `status`; never the real one.
private func fakeTool(status: Int, in folder: URL) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let tool = folder.appending(path: "ollama")
    try "#!/bin/sh\necho \"$@\" > '\(folder.path)/arguments'\nexit \(status)\n".write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    return tool
}

@Test func theToolIsStartedAsAServerAndItsEndIsTold() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "OllamaStartTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let tool = try fakeTool(status: 1, in: folder)
    // The end comes only once: a server that cannot start ends at once.
    await withCheckedContinuation { ended in
        do { _ = try OllamaStart.serve(tool) { ended.resume() } } catch { Issue.record(error); ended.resume() }
    }
    #expect(try String(contentsOf: folder.appending(path: "arguments"), encoding: .utf8) == "serve\n")
}

@Test func aToolThatIsGoneThrows() {
    #expect(throws: (any Error).self) { try OllamaStart.serve(URL(fileURLWithPath: "/nowhere/ollama")) {} }
}
