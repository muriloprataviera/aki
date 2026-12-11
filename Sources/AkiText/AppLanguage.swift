import Foundation

/// The languages Aki speaks (the site's, plus Italian).
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    // The site's languages, in its order (Italian after them).
    case system, english, portuguese, spanish, french, german, japanese, chinese, korean, italian
    public var id: String { rawValue }
    /// Each language in its own words with its flag (so you find yours whatever is showing).
    public var title: String {
        switch self {
        case .system: "🌐 " + L10n.t("System")
        case .english: "🇺🇸 English"
        case .portuguese: "🇧🇷 Português"
        case .spanish: "🇪🇸 Español"
        case .french: "🇫🇷 Français"
        case .german: "🇩🇪 Deutsch"
        case .japanese: "🇯🇵 日本語"
        case .chinese: "🇨🇳 中文"
        case .korean: "🇰🇷 한국어"
        case .italian: "🇮🇹 Italiano"
        }
    }
    /// The two-letter code ("pt", "es"…); nil for English.
    public var code: String? {
        switch self {
        case .system, .english: nil
        case .portuguese: "pt"
        case .spanish: "es"
        case .french: "fr"
        case .german: "de"
        case .japanese: "ja"
        case .chinese: "zh"
        case .korean: "ko"
        case .italian: "it"
        }
    }
}
