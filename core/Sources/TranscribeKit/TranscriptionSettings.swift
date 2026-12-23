import Foundation

/// The language and model the next transcription uses.
public enum TranscriptionSettings {
    /// KB-Whisper for Swedish, the general model for every other language.
    public static func usualModel(language: String) -> String { language == "sv" ? "kb-whisper-large" : "whisper-large-v3-turbo" }

    /// A new user's language and model, from the Mac's preferred languages (`Locale.preferredLanguages`): a Mac set to Swedish
    /// first gets Swedish and KB-Whisper, every other Mac Auto-Detect and the general model (S47-D5).
    public static func defaults(preferredLanguages: [String]) -> (language: String, model: String) {
        let language = preferredLanguages.first.map { Locale.Language(identifier: $0).languageCode?.identifier == "sv" } == true ? "sv" : "auto"
        return (language, usualModel(language: language))
    }

    /// The chosen model, except a Swedish-only KB-Whisper (it translates any speech into Swedish) for another language: then that language's usual model.
    /// Auto-Detect that could not detect keeps the chosen model.
    public static func model(_ chosen: String, language: String) -> String {
        chosen.hasPrefix("kb-") && language != "sv" && language != "auto" ? usualModel(language: language) : chosen
    }

    /// Auto-Detect heard `heard`: a usual model (KB-Whisper or the general one) gives way to that language's usual model; any other is kept.
    public static func model(_ chosen: String, heard: String) -> String {
        [usualModel(language: "sv"), usualModel(language: "auto")].contains(chosen) ? usualModel(language: heard) : model(chosen, language: heard)
    }
}
