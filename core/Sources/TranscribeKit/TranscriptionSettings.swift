import Foundation

/// The one line that says what the next transcription uses: "Swedish · Detect speakers".
public enum TranscriptionSettings {
    /// The language and the speakers always; the model only when it is not the language's default, the terms only when there are any.
    /// Titles come in already readable (Language.title, Format.model): this module has no list of them.
    public static func line(language: String, languageTitle: String, speakers: Int, model: String, modelTitle: String, terms: Int) -> String {
        let usual = usualModel(language: language)
        return [languageTitle,
                speakers == 0 ? "Detect speakers" : speakers == 1 ? "1 speaker" : "\(speakers) speakers",
                model == usual ? nil : modelTitle,
                terms == 0 ? nil : terms == 1 ? "1 term" : "\(terms) terms"]
            .compactMap(\.self).joined(separator: " · ")
    }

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
