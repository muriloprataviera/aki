// The sidebar's options (Codenotch's setting enums, MIT, Copyright (c) 2026 Vinz,
// https://github.com/vinzdg/codenotch): the same on every system; each stores them its own way.

import AkiText
import Foundation

public enum SidebarEdge: String, CaseIterable, Identifiable, Sendable {
    case left, right, top, bottom
    public var id: String { rawValue }
    public var isVertical: Bool { self == .left || self == .right }
    public var title: String {
        switch self {
        case .left: L10n.t("Left")
        case .right: L10n.t("Right")
        case .top: L10n.t("Top")
        case .bottom: L10n.t("Bottom")
        }
    }
}

public enum SidebarSize: String, CaseIterable, Identifiable, Sendable {
    // Two sizes past Large for big monitors (Murilo, 06/10/2026); the bar still shrinks
    // by itself when it wouldn't fit the screen.
    case tiny, small, medium, large, extraLarge, huge
    public var id: String { rawValue }
    public var scale: CGFloat {
        switch self {
        case .tiny: 0.65
        case .small: 0.8
        case .medium: 1
        case .large: 1.25
        case .extraLarge: 1.5
        case .huge: 1.8
        }
    }
    public var title: String {
        switch self {
        case .tiny: L10n.t("Extra small")
        case .small: L10n.t("Small")
        case .medium: L10n.t("Medium")
        case .large: L10n.t("Large")
        case .extraLarge: L10n.t("Extra large")
        case .huge: L10n.t("Huge")
        }
    }
}

public enum SidebarVisibility: String, CaseIterable, Identifiable, Sendable {
    /// Always open.
    case alwaysShow
    /// A thin pill that opens when the pointer reaches it.
    case onHover
    case hidden
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .alwaysShow: L10n.t("Always")
        case .onHover: L10n.t("On hover")
        case .hidden: L10n.t("Hidden")
        }
    }
}

/// The sidebar's outline: a card with four round corners, floating a little off
/// the edge (Aki's), or Codenotch's flares hugging the edge.
public enum BarShape: String, CaseIterable, Identifiable, Sendable {
    case card, flares
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .card: L10n.t("4 corners")
        case .flares: L10n.t("Flares")
        }
    }
}

public enum RingMode: String, CaseIterable, Identifiable, Sendable {
    /// One ring per terminal, with its name under it.
    case terminals
    /// One ring per agent (Claude, Codex).
    case agents
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .terminals: L10n.t("Terminals")
        case .agents: L10n.t("Agents")
        }
    }
}

/// What a limits ring (or the line under it) shows: a share used, or the time
/// left until a window renews (those only fit under the ring).
public enum UsageMetric: String, CaseIterable, Identifiable, Sendable {
    case week, today, fiveHour, month, fiveHourLeft, weekLeft, none
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .week: L10n.t("Week")
        case .today: L10n.t("Pace")
        case .fiveHour: L10n.t("5-hour session")
        case .month: L10n.t("Month")
        case .fiveHourLeft: L10n.t("Time left in the 5-hour session")
        case .weekLeft: L10n.t("Time until the week renews")
        case .none: L10n.t("Just what the ring shows")
        }
    }
    /// The short name under the ring.
    public var short: String {
        switch self {
        case .week, .weekLeft: L10n.t("week").uppercased()
        case .today: L10n.t("pace").uppercased()
        case .fiveHour, .fiveHourLeft: "5H"
        case .month: L10n.t("month").uppercased()
        case .none: ""
        }
    }
    /// A share, so it can fill the ring (the times only go under it).
    public var isShare: Bool { [.week, .today, .fiveHour, .month].contains(self) }
}

/// The sidebar's rings: sessions and limits, only the limits (like a usage meter), or only sessions.
public enum SidebarContent: String, CaseIterable, Identifiable, Sendable {
    case both, limits, sessions
    public var id: String { rawValue }
    public var showsSessions: Bool { self != .limits }
    public var title: String {
        switch self {
        case .both: L10n.t("My week and pointing")
        case .limits: L10n.t("Only my week")
        case .sessions: L10n.t("Only pointing")
        }
    }
    public var detail: String {
        switch self {
        case .both: L10n.t("Everything: your limits at the edge of the screen, and marking things for your agents.")
        case .limits: L10n.t("Just how much of the week's limit you've used, and what today cost. No permissions needed.")
        case .sessions: L10n.t("Mark anything on screen and send it to your agent's terminal.")
        }
    }
    public var symbols: [String] {
        switch self {
        case .both: ["gauge.with.dots.needle.50percent", "scope"]
        case .limits: ["gauge.with.dots.needle.50percent"]
        case .sessions: ["scope"]
        }
    }
}
