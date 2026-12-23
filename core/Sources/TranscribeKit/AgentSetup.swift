import Foundation

/// The command the owner copies for an AI app Transcript does not connect itself.
public enum AgentSetup {
    /// The command any other app runs: the whole path, as apps start it without a shell to read "~" or quotes.
    public static func command(binary: String) -> String { "\(binary) --mcp" }
}
