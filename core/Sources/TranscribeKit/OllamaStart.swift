import Foundation

/// What Open Ollama does: its app starts the server when opened; with only the command-line tool on this Mac (Homebrew), the tool
/// starts it in the background.
public enum OllamaStart: Sendable, Equatable {
    case app(URL), serve(URL)
    /// Neither is here any more.
    case missing

    public init(app: URL?, tool: URL?) { self = app.map(OllamaStart.app) ?? tool.map(OllamaStart.serve) ?? .missing }

    /// Runs `ollama serve`, which goes on after the app has quit, as Ollama's own app does. `ended`: the server has ended, at once
    /// when it cannot start or another one runs.
    public static func serve(_ tool: URL, ended: @escaping @Sendable () -> Void) throws -> Process {
        let server = Process()
        (server.executableURL, server.arguments) = (tool, ["serve"])
        (server.standardInput, server.standardOutput, server.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        server.terminationHandler = { _ in ended() }
        try server.run()
        return server
    }
}
