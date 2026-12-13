import Foundation

/// The first launch's steps (S44): shown once, never to a returning user.
public enum Onboarding {
    public static let key = "onboarded"

    /// A store with settings but no `onboarded` belongs to someone who used the app before onboarding: they never see it (S44-D5).
    /// `domain`: the store's own (for `.standard`, the bundle id). Call it before anything else writes the store.
    public static func markReturning(_ defaults: UserDefaults, domain: String) {
        guard defaults.object(forKey: key) == nil else { return }
        // An empty store is a new user: false keeps them new on the next launch, after the app has written the store.
        defaults.set(defaults.persistentDomain(forName: domain)?.isEmpty == false, forKey: key)
    }

    /// Done, skipped to the end, or closed: the rest is done later from Settings (S44-D6).
    public static func finish(_ defaults: UserDefaults) { defaults.set(true, forKey: key) }

    public static func shows(_ defaults: UserDefaults) -> Bool { !defaults.bool(forKey: key) }
}

/// The first launch's steps, in order (S48's boards). The language is part of the model's step (S48 G5).
public enum OnboardingStep: Sendable, CaseIterable {
    case welcome, model, recording, files, summaries, firstTranscript
}

extension Onboarding {
    /// Summaries' step shows only when Ollama or its model is missing (S48 G6).
    public static func steps(summariesReady: Bool) -> [OnboardingStep] {
        OnboardingStep.allCases.filter { $0 != .summaries || !summariesReady }
    }

    /// "2 of 5"; the welcome counts but has no header.
    public static func header(_ step: OnboardingStep, in steps: [OnboardingStep]) -> String? {
        guard step != .welcome, let index = steps.firstIndex(of: step) else { return nil }
        return "\(index + 1) of \(steps.count)"
    }

    public static func next(after step: OnboardingStep, in steps: [OnboardingStep]) -> OnboardingStep? {
        steps.firstIndex(of: step).flatMap { $0 + 1 < steps.count ? steps[$0 + 1] : nil }
    }

    /// The download line's right side: "0.4 of 3.1 GB · about 4 min", in decimal GB as Finder shows them.
    public static func downloaded(_ done: Double, of bytes: Int64, secondsLeft: Double?) -> String {
        let gb = { (bytes: Double) in String(format: "%.1f", bytes / 1_000_000_000) }
        let left = secondsLeft.map { " · about \(max(1, Int(($0 / 60).rounded()))) min" } ?? ""
        return "\(gb(done * Double(bytes))) of \(gb(Double(bytes))) GB\(left)"
    }

    /// Whether Ollama's `/api/tags` answer lists `model`; a name without a tag is Ollama's `:latest`.
    public static func ollamaHas(_ model: String, tags: Data) -> Bool {
        struct Tags: Decodable { struct Model: Decodable { let name: String }; let models: [Model] }
        let full = { (name: String) in name.contains(":") ? name : name + ":latest" }
        return (try? JSONDecoder().decode(Tags.self, from: tags))?.models.contains { full($0.name) == full(model) } ?? false
    }
}
