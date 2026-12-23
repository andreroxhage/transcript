import Foundation

/// A local AI model that Ollama pulls to write summaries (decision 24). Sizes from ollama.com/library/gemma4/tags (2026-12-21):
/// the default tag of each, the larger of the sizes listed.
public struct SummaryModel: Sendable, Equatable, Identifiable {
    public let name: String
    /// The download's size, in decimal bytes as Finder shows them.
    public let bytes: Int64
    /// The memory this Mac needs to run it beside macOS and the speech model.
    public let memory: UInt64

    public var id: String { name }

    /// The usual model first, then a smaller one for a Mac with less memory.
    public static let catalog = [
        SummaryModel(name: "gemma4:12b", bytes: 8_000_000_000, memory: 16 << 30),
        SummaryModel(name: "gemma4:e4b", bytes: 6_600_000_000, memory: 8 << 30),
    ]

    public static func named(_ name: String) -> SummaryModel? { catalog.first { $0.name == name } }

    /// The first that fits this Mac; when none does, the smallest, whose Download is then off and says why.
    public static func recommended(on mac: ThisMac) -> SummaryModel {
        catalog.first { $0.fit(on: mac) == .runsWell } ?? catalog.last!
    }

    /// The model in Ollama (`tags`, its `/api/tags`) that writes the summaries: only the one chosen on the summaries step when there is
    /// one, else the setting's (`saved`), else the one this Mac should have. Nil: none of them is there.
    public static func found(chosen: String?, saved: String, on mac: ThisMac, tags: Data) -> String? {
        (chosen.map { [$0] } ?? [saved, recommended(on: mac).name]).first { Onboarding.ollamaHas($0, tags: tags) }
    }

    /// Whether the model summaries will use is there: Ollama had it when last asked (`found`), or the pull brought it (`pulled`), also
    /// while Ollama is not asked again or does not answer.
    public static func isThere(_ used: String, found: String?, pulled: String?) -> Bool { used == found || used == pulled }

    /// The setting once `model` is pulled, or found ready: that model, unless the owner changed the setting meanwhile (from `before`,
    /// as the pull or the check saw it, to `now`).
    public static func setting(to model: String, from before: String, now: String) -> String { now == before ? model : now }

    /// Memory first, as more disk can be freed but not more memory.
    public func fit(on mac: ThisMac, installed: Bool = false) -> ModelFit {
        if mac.memory < memory { return .doesNotFit("Needs \(Size.memory(memory)) of memory. This Mac has \(Size.memory(mac.memory)).") }
        if !installed && !mac.hasRoom(for: name, bytes: bytes) {
            return .doesNotFit("Needs \(Size.disk(mac.room(for: name, bytes: bytes))) free. This Mac has \(Size.disk(mac.freeDisk)).")
        }
        return .runsWell
    }

    /// A row's second line on the summaries step: only the recommended one says so.
    public func line(on mac: ThisMac, installed: Bool) -> String {
        if installed { return "On this Mac. Ready." }
        if case .doesNotFit(let reason) = fit(on: mac) { return reason }
        return self == Self.recommended(on: mac) ? "Recommended. It fits this Mac." : "It fits this Mac."
    }
}

/// The summary model's pull through Ollama: it keeps going after the step and after onboarding (decision 23).
public enum SummaryDownload: Sendable, Equatable {
    /// The part done, 0…1.
    case running(Double)
    case failed, done
}
