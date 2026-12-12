import Foundation

/// Whisper language codes offered in the picker. "auto" lets Whisper detect it.
public enum Language {
    public static let codes = ["sv", "en", "no", "da", "fi", "de", "fr", "es", "it", "nl", "pl", "auto"]

    /// In the Mac's own language, for the picker.
    public static func title(_ code: String) -> String {
        code == "auto" ? "Auto-Detect" : Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    /// In English, for the export and the summary prompt. Nil for "auto".
    public static func english(_ code: String) -> String? {
        code == "auto" ? nil : Locale(identifier: "en").localizedString(forLanguageCode: code)
    }

    /// The code of a language saved by its English name, also one Auto-Detect heard that the picker does not offer (#115). Two-letter
    /// codes first, as Whisper gives them. "auto" for any other name.
    public static func code(english name: String) -> String {
        let iso = Locale.LanguageCode.isoLanguageCodes.map(\.identifier)
        return (codes + iso.filter { $0.count == 2 } + iso.filter { $0.count != 2 }).first { english($0) == name } ?? "auto"
    }
}
