import AkiText

// The settings' options every system shows (from the Mac app's Preferences).

/// What a new mark comes with ticked: the text it covers, its crop, both or none.
public enum MarkContent: String, CaseIterable, Identifiable, Sendable {
    /// Text always; the crop only when what you marked looks visual.
    case automatic, text, image, both, none
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .automatic: L10n.t("Automatic")
        case .text: L10n.t("Text")
        case .image: L10n.t("Crop")
        case .both: L10n.t("Both")
        case .none: L10n.t("None")
        }
    }
}

/// What marking does under the pointer: outline the element there (a click marks
/// it), or nothing, like a screenshot of an area (drag an area, click a point).
public enum MarkMode: String, CaseIterable, Identifiable, Sendable {
    case elements, picture
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .elements: L10n.t("Elements")
        case .picture: L10n.t("Just a picture")
        }
    }
}

/// Light or dark: following the system, or fixed.
public enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .system: L10n.t("Automatic")
        case .light: L10n.t("Light")
        case .dark: L10n.t("Dark")
        }
    }
}

/// The colour that marks things: Aki's red, the system's accent, or one of its colours.
public enum AccentChoice: String, CaseIterable, Identifiable, Sendable {
    case aki, system, blue, purple, pink, red, orange, yellow, green, graphite
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .aki: "Aki"
        case .system: L10n.t(SidebarCards.onMac ? "Mac's accent" : "System accent")
        default: L10n.t(rawValue.capitalized)
        }
    }
}

public enum SurfaceStyle: String, CaseIterable, Identifiable, Sendable {
    case glass, darkGlass, solid
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .glass: L10n.t("Glass")
        case .darkGlass: L10n.t("Dark glass")
        case .solid: L10n.t("Solid")
        }
    }
}

public enum AppPresence: String, CaseIterable, Identifiable, Sendable {
    case dock, menuBar, hidden
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .dock: L10n.t("Dock")
        case .menuBar: L10n.t("Menu bar")
        case .hidden: L10n.t("Neither")
        }
    }
}

public enum CardDetail: String, CaseIterable, Identifiable, Sendable {
    /// Just the terminals.
    case compact
    /// Terminals, today's numbers and the 30-day chart.
    case full
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .compact: L10n.t("Terminals only")
        case .full: L10n.t("Terminals and stats")
        }
    }
}
