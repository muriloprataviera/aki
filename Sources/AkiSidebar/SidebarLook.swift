import AkiCore
import Foundation

/// A colour, as every system draws it: 0–255 per channel and an opacity.
public struct RGBA: Codable, Equatable, Hashable, Sendable {
    public var r: Int
    public var g: Int
    public var b: Int
    public var a: Double

    public init(_ r: Int, _ g: Int, _ b: Int, _ a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public func opacity(_ a: Double) -> RGBA { RGBA(r, g, b, self.a * a) }
}

/// Aki's look (brand/tokens.json): paper, ink and one red, #FF3B1F, only on what marks
/// something. The dark theme, the one the sidebar is drawn in by default.
public enum SidebarLook {
    public static let red = RGBA(255, 59, 31)
    public static let redPress = RGBA(226, 48, 15)
    public static let paper = RGBA(243, 239, 230)
    public static let ink = RGBA(17, 17, 17)
    public static let night2 = RGBA(28, 28, 28)
    public static let nightLine = RGBA(42, 42, 42)
    /// Secondary text (nightInk2).
    public static let secondary = RGBA(163, 158, 147)
    public static let white = RGBA(255, 255, 255)
    public static let black = RGBA(0, 0, 0)
    public static var ringTrack: RGBA { paper.opacity(0.19) }

    /// Aki's session colours: earthy tones that sit beside the paper, ink and the
    /// pointer's red without glowing. None is red: that's for the chosen one.
    public static let sessionHues: [RGBA] = [
        RGBA(111, 147, 189),  // slate
        RGBA(217, 164, 65),  // ochre
        RGBA(143, 174, 134),  // sage
        RGBA(165, 135, 176),  // plum
        RGBA(201, 123, 92),  // clay
        RGBA(95, 163, 160),  // teal
        RGBA(207, 142, 152),  // rose
        RGBA(169, 163, 94),  // olive
        RGBA(205, 185, 143),  // sand
        RGBA(140, 135, 124),  // warm grey
    ]

    /// A session's colour by its number on the sidebar.
    public static func hue(number: Int?) -> RGBA {
        guard let number, number > 0 else { return white.opacity(0.6) }
        return sessionHues[(number - 1) % sessionHues.count]
    }

    /// A steady colour for anything with an id (FNV-1a: stable across launches).
    public static func hue(for key: String) -> RGBA {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return sessionHues[Int(hash % UInt64(sessionHues.count))]
    }

    /// How full a limit is, in Codenotch's bands: green under half, yellow to 70%,
    /// orange to 90%, then Aki's red.
    public static func band(_ percent: Int) -> RGBA {
        switch percent {
        case ..<50: RGBA(0, 224, 122)
        case ..<70: RGBA(242, 230, 0)
        case ..<90: RGBA(255, 140, 0)
        default: red
        }
    }

    /// The pace is fine up to 100% (on track for an even week), so it gets its own bands.
    public static func band(_ metric: UsageMetric, _ percent: Int) -> RGBA {
        guard metric == .today else { return band(percent) }
        switch percent {
        case ..<90: return band(0)
        case ...100: return band(50)
        case ...120: return band(70)
        default: return band(100)
        }
    }

    /// The colour of an agent's arc while it works: Claude's orange, Codex's blue…
    public static func working(_ agent: AgentSession.Agent) -> RGBA {
        switch agent {
        case .claude: RGBA(217, 119, 87)
        case .codex: RGBA(107, 125, 255)
        case .gemini: RGBA(66, 133, 245)
        case .grok, .cursor, .opencode: RGBA(140, 153, 255)
        }
    }

    /// The agent's own colours (badge fill, glyph).
    public static func brand(_ agent: AgentSession.Agent) -> (fill: RGBA, glyph: RGBA) {
        switch agent {
        case .claude: (RGBA(217, 119, 87), white)
        case .codex, .grok, .cursor: (white, black)
        case .gemini: (RGBA(66, 133, 245), white)
        case .opencode: (RGBA(46, 46, 51), white)
        }
    }
}
