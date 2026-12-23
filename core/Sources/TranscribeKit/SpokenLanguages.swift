import Foundation

/// The languages spoken in the owner's meetings, picked on onboarding's language keys (decision 3). Kept in the keys' order:
/// the first is the default language, and together they pick the recommended speech model.
public struct SpokenLanguages: Sendable, Equatable {
    /// The language keys' codes, in their order. "other" is any language without a key of its own.
    public static let keys = ["sv", "en", "no", "da", "fi", "de", "other"]
    public static let key = "spokenLanguages"

    public private(set) var codes: [String]

    public init(_ codes: some Sequence<String>) {
        let chosen = Set(codes)
        self.codes = Self.keys.filter(chosen.contains)
    }

    /// The key's words, in English as the app is.
    public static func name(_ code: String) -> String {
        ["sv": "Swedish", "en": "English", "no": "Norwegian", "da": "Danish", "fi": "Finnish", "de": "German", "other": "Other"][code] ?? code
    }

    public var isEmpty: Bool { codes.isEmpty }
    /// Continue is off while no language is on.
    public var continues: Bool { !isEmpty }

    public func contains(_ code: String) -> Bool { codes.contains(code) }

    /// With the open file's language among them (Get Model…): one without a key of its own is "other", Auto-Detect adds none.
    public func adding(_ language: String) -> SpokenLanguages {
        language == "auto" ? self : SpokenLanguages(codes + [Self.keys.contains(language) ? language : "other"])
    }

    /// The `language` setting: the first in key order; "other" alone lets Whisper detect it.
    public var language: String { codes.first.map { $0 == "other" ? "auto" : $0 } ?? "auto" }

    /// KB-Whisper when Swedish is among them, else the general model (`usualModel`).
    public var recommendedModel: String { TranscriptionSettings.usualModel(language: contains("sv") ? "sv" : "auto") }

    /// The saved list; before onboarding V5 there is none, so the `language` setting is the start ("auto" picks none).
    public static func load(_ defaults: UserDefaults) -> SpokenLanguages {
        if let saved = defaults.stringArray(forKey: key) { return SpokenLanguages(saved) }
        return SpokenLanguages([]).adding(defaults.string(forKey: "language") ?? "auto")
    }

    /// `languageToo`: false beside the app (Get Model…), where the start and file pages choose the language.
    public func save(_ defaults: UserDefaults, languageToo: Bool = true) {
        defaults.set(codes, forKey: Self.key)
        if languageToo { defaults.set(language, forKey: "language") }
    }
}
