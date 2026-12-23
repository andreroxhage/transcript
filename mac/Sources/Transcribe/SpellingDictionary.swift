import AppKit
import TranscribeKit

/// The system's spelling dictionaries: what tells a real word from a misheard one (#167 spelling pass, #168 guard).
enum SpellingDictionary {
    /// Whether a word is in the system's spelling dictionary for `language` ("sv"); nil when this Mac has none for it.
    static func words(_ language: String) -> ((String) -> Bool)? {
        let checker = NSSpellChecker.shared
        guard let name = checker.availableLanguages.first(where: { $0 == language || $0.hasPrefix(language + "_") }) else { return nil }
        return { word in
            checker.checkSpelling(of: word, startingAt: 0, language: name, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }
    }

    /// macOS has no spelling dictionary for `language`: a Hunspell one in ~/Library/Spelling adds it.
    static func missing(_ language: String) -> Failure {
        Failure("This Mac has no spelling dictionary for \(Language.english(language) ?? language)",
                fix: "Add a Hunspell dictionary for it (its .aff and .dic files) to `~/Library/Spelling`, then quit and open \(AppInfo.name) again.")
    }
}
