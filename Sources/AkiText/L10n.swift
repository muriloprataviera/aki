import Foundation

/// Aki's texts: written in English in the code (`L10n.t("…")`), one table per
/// language in `L10n+<Language>.swift`. Plain dictionaries, so it builds without Xcode.
/// A repeated key crashes the app at launch: check before adding one.
public enum L10n {
    /// Only written from the main actor (Preferences); read anywhere.
    nonisolated(unsafe) public static var language: AppLanguage = .system
    /// The shortcuts as chosen; `{mark}` and `{history}` in any text become them.
    nonisolated(unsafe) public static var markKeys = "⇧⌘A"
    nonisolated(unsafe) public static var historyKeys = "⇧⌘H"
    public static var mark: String { markKeys }
    public static var history: String { historyKeys }

    /// The language in use: the one chosen, or the Mac's when it's one Aki speaks.
    public static var code: String? {
        if language != .system { return language.code }
        return macLanguage
    }

    /// The Mac's language, when Aki speaks it: looked up once (every text asks), and
    /// again when the Mac's language changes.
    nonisolated(unsafe) private static var macLanguage: String? = {
        NotificationCenter.default.addObserver(forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil) { _ in
            macLanguage = lookUpMacLanguage()
        }
        return lookUpMacLanguage()
    }()

    private static func lookUpMacLanguage() -> String? {
        #if os(macOS)
        let mac = String((Locale.preferredLanguages.first ?? "en").prefix(2))
        #else
        // Linux says it in the environment, in the order gettext reads it.
        let environment = ProcessInfo.processInfo.environment
        let chosen = ["LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"].lazy.compactMap { environment[$0] }.first { !$0.isEmpty }
        let mac = String((chosen ?? "en").prefix(2))
        #endif
        return ["pt", "es", "fr", "de", "ja", "zh", "ko", "it"].contains(mac) ? mac : nil
    }

    public static var isPortuguese: Bool { code == "pt" }
    /// Dates and numbers in the language in use.
    public static var locale: Locale {
        if let code { return Locale(identifier: code) }
        // English chosen: dates in English too, whatever the Mac's language.
        return language == .english ? Locale(identifier: "en") : .current
    }

    public static func t(_ english: String) -> String {
        let table: [String: String]? = switch code {
        case "pt": portuguese
        case "es": spanish
        case "fr": french
        case "de": german
        case "ja": japanese
        case "zh": chinese
        case "ko": korean
        case "it": italian
        default: nil
        }
        let text = table?[english] ?? english
        guard text.contains("{") else { return text }
        return text.replacingOccurrences(of: "{mark}", with: markKeys).replacingOccurrences(of: "{history}", with: historyKeys)
    }

    /// One language's whole table (English text → its translation), for a shell that
    /// isn't written in Swift (Linux's GNOME extension asks `aki strings`). Empty for English.
    public static func table(code: String?) -> [String: String] {
        switch code {
        case "pt": portuguese
        case "es": spanish
        case "fr": french
        case "de": german
        case "ja": japanese
        case "zh": chinese
        case "ko": korean
        case "it": italian
        default: [:]
        }
    }
}
