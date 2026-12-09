import AkiCore
import AkiText
import Foundation

/// The sidebar's settings, under the same names on every system (the Mac app's keys),
/// in Aki's defaults domain: the Mac keeps them in its own (Preferences), the other
/// systems read and write them here (on Linux, ~/.config/ai.useaki.Aki.plist).
public struct SidebarPreferences: Equatable, Sendable {
    public var edge: SidebarEdge = .bottom
    public var size: SidebarSize = .small
    public var visibility: SidebarVisibility = .onHover
    public var barShape: BarShape = .card
    public var content: SidebarContent = .both
    public var showProjects = true
    public var projectNames: [String: String] = [:]
    /// The display the bar lives on (its id; nil: the main one).
    public var sidebarScreen: String?
    public var ringMode: RingMode = .terminals
    public var maxTerminals = 10
    public var minTerminals = 3
    public var hiddenTerminals: Set<String> = []
    public var hiddenWorktrees: Set<String> = []
    public var untrackedAgents: Set<String> = []
    public var tracksClaude = true
    public var tracksCodex = true
    public var ringOrder: [String] = []
    public var usageRing: UsageMetric = .week
    public var usageLine: UsageMetric = .today
    public var usageChoices: [String: String] = [:]
    public var hiddenUsage: Set<String> = []
    /// Where along its edge the bar sits (0 the start, 1 the end).
    public var alongFraction = 0.5
    /// Marks go to their session by themselves, `waitIdleSeconds` after the last one.
    public var autoDeliver = true
    public var waitIdleSeconds = 3
    /// Done marks are forgotten after this many days (0: kept); pictures stay under this size.
    public var keepDays = 30
    public var maxPicturesMB = 200

    public init() {}

    /// The wait, as the send button shows it ("3 s", "instant").
    public var waitLabel: String { waitIdleSeconds == 0 ? L10n.t("instant") : "\(waitIdleSeconds) s" }

    public var showUsage: Bool { content != .sessions }
    public var showSessions: Bool { content.showsSessions }

    public func tracks(_ agent: AgentSession.Agent) -> Bool { ringSettings.tracks(agent) }

    /// What `agent`'s ring shows in big, and the line under it.
    public func usageRing(for agent: AgentSession.Agent) -> UsageMetric {
        usageChoices["\(agent.rawValue).ring"].flatMap(UsageMetric.init(rawValue:)) ?? usageRing
    }

    public func usageLine(for agent: AgentSession.Agent) -> UsageMetric {
        usageChoices["\(agent.rawValue).line"].flatMap(UsageMetric.init(rawValue:)) ?? usageLine
    }

    /// What the ring selection needs of them.
    public var ringSettings: RingSelection.Settings {
        var settings = RingSelection.Settings()
        settings.hiddenTerminals = hiddenTerminals
        settings.hiddenWorktrees = hiddenWorktrees
        settings.untrackedAgents = untrackedAgents
        settings.tracksClaude = tracksClaude
        settings.tracksCodex = tracksCodex
        settings.showProjects = showProjects
        settings.ringOrder = ringOrder
        settings.maxTerminals = maxTerminals
        settings.minTerminals = minTerminals
        settings.mode = ringMode
        return settings
    }

    /// The keys (the Mac app's).
    public enum Key {
        public static let edge = "sidebarEdge"
        public static let size = "sidebarSize"
        public static let visibility = "sidebarVisibility"
        public static let barShape = "barShape"
        public static let content = "sidebarContent"
        public static let showProjects = "showProjects"
        public static let projectNames = "projectNames"
        public static let sidebarScreen = "sidebarScreen"
        public static let ringMode = "ringMode"
        public static let maxTerminals = "maxTerminals"
        public static let minTerminals = "minTerminals"
        public static let hiddenTerminals = "hiddenTerminals"
        public static let hiddenWorktrees = "hiddenWorktrees"
        public static let untrackedAgents = "untrackedAgents"
        public static let tracksClaude = "tracksClaude"
        public static let tracksCodex = "tracksCodex"
        public static let ringOrder = "ringOrder"
        public static let usageRing = "usageRing"
        public static let usageLine = "usageLine"
        public static let usageChoices = "usageChoices"
        public static let hiddenUsage = "hiddenUsage"
        public static let along = "sidebarAlong"
        public static let autoDeliver = "autoDeliver"
        public static let waitIdle = "waitIdleSeconds"
        public static let keepDays = "keepDays"
        public static let maxPicturesMB = "maxPicturesMB"
    }

    /// Aki's defaults domain, shared with the Mac app's and the `aki` command's.
    public static let domain = "ai.useaki.Aki"

    public static func load(from defaults: UserDefaults? = UserDefaults(suiteName: domain)) -> SidebarPreferences {
        var p = SidebarPreferences()
        guard let defaults else { return p }
        // What another process wrote meanwhile (the Settings window, the Mac app).
        defaults.synchronize()
        func value<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
            defaults.string(forKey: key).flatMap(T.init(rawValue:)) ?? fallback
        }
        p.edge = value(Key.edge, p.edge)
        p.size = value(Key.size, p.size)
        p.visibility = value(Key.visibility, p.visibility)
        p.barShape = value(Key.barShape, p.barShape)
        p.content = value(Key.content, p.content)
        p.showProjects = defaults.object(forKey: Key.showProjects) as? Bool ?? true
        p.projectNames = defaults.dictionary(forKey: Key.projectNames) as? [String: String] ?? [:]
        p.sidebarScreen = defaults.string(forKey: Key.sidebarScreen)
        p.ringMode = value(Key.ringMode, p.ringMode)
        p.maxTerminals = defaults.object(forKey: Key.maxTerminals) as? Int ?? 10
        p.minTerminals = defaults.object(forKey: Key.minTerminals) as? Int ?? 3
        p.hiddenTerminals = Set(defaults.stringArray(forKey: Key.hiddenTerminals) ?? [])
        p.hiddenWorktrees = Set(defaults.stringArray(forKey: Key.hiddenWorktrees) ?? [])
        p.untrackedAgents = Set(defaults.stringArray(forKey: Key.untrackedAgents) ?? [])
        p.tracksClaude = defaults.object(forKey: Key.tracksClaude) as? Bool ?? true
        p.tracksCodex = defaults.object(forKey: Key.tracksCodex) as? Bool ?? true
        p.ringOrder = defaults.stringArray(forKey: Key.ringOrder) ?? []
        p.usageRing = value(Key.usageRing, p.usageRing)
        p.usageLine = value(Key.usageLine, p.usageLine)
        p.usageChoices = defaults.dictionary(forKey: Key.usageChoices) as? [String: String] ?? [:]
        p.hiddenUsage = Set(defaults.stringArray(forKey: Key.hiddenUsage) ?? [])
        p.alongFraction = defaults.object(forKey: Key.along) as? Double ?? 0.5
        p.autoDeliver = defaults.object(forKey: Key.autoDeliver) as? Bool ?? true
        p.waitIdleSeconds = max(0, defaults.object(forKey: Key.waitIdle) as? Int ?? 3)
        p.keepDays = max(0, defaults.object(forKey: Key.keepDays) as? Int ?? 30)
        p.maxPicturesMB = max(10, defaults.object(forKey: Key.maxPicturesMB) as? Int ?? 200)
        return p
    }

    /// Writes every setting that differs from `old` (so two writers rarely collide).
    public func save(over old: SidebarPreferences, to defaults: UserDefaults? = UserDefaults(suiteName: domain)) {
        guard let defaults else { return }
        if edge != old.edge { defaults.set(edge.rawValue, forKey: Key.edge) }
        if size != old.size { defaults.set(size.rawValue, forKey: Key.size) }
        if visibility != old.visibility { defaults.set(visibility.rawValue, forKey: Key.visibility) }
        if barShape != old.barShape { defaults.set(barShape.rawValue, forKey: Key.barShape) }
        if content != old.content { defaults.set(content.rawValue, forKey: Key.content) }
        if showProjects != old.showProjects { defaults.set(showProjects, forKey: Key.showProjects) }
        if projectNames != old.projectNames { defaults.set(projectNames, forKey: Key.projectNames) }
        if sidebarScreen != old.sidebarScreen { defaults.set(sidebarScreen, forKey: Key.sidebarScreen) }
        if ringMode != old.ringMode { defaults.set(ringMode.rawValue, forKey: Key.ringMode) }
        if maxTerminals != old.maxTerminals { defaults.set(maxTerminals, forKey: Key.maxTerminals) }
        if minTerminals != old.minTerminals { defaults.set(minTerminals, forKey: Key.minTerminals) }
        if hiddenTerminals != old.hiddenTerminals { defaults.set(Array(hiddenTerminals).sorted(), forKey: Key.hiddenTerminals) }
        if hiddenWorktrees != old.hiddenWorktrees { defaults.set(Array(hiddenWorktrees).sorted(), forKey: Key.hiddenWorktrees) }
        if untrackedAgents != old.untrackedAgents { defaults.set(Array(untrackedAgents).sorted(), forKey: Key.untrackedAgents) }
        if tracksClaude != old.tracksClaude { defaults.set(tracksClaude, forKey: Key.tracksClaude) }
        if tracksCodex != old.tracksCodex { defaults.set(tracksCodex, forKey: Key.tracksCodex) }
        if ringOrder != old.ringOrder { defaults.set(ringOrder, forKey: Key.ringOrder) }
        if usageRing != old.usageRing { defaults.set(usageRing.rawValue, forKey: Key.usageRing) }
        if usageLine != old.usageLine { defaults.set(usageLine.rawValue, forKey: Key.usageLine) }
        if usageChoices != old.usageChoices { defaults.set(usageChoices, forKey: Key.usageChoices) }
        if hiddenUsage != old.hiddenUsage { defaults.set(Array(hiddenUsage).sorted(), forKey: Key.hiddenUsage) }
        if alongFraction != old.alongFraction { defaults.set(alongFraction, forKey: Key.along) }
        if autoDeliver != old.autoDeliver { defaults.set(autoDeliver, forKey: Key.autoDeliver) }
        if waitIdleSeconds != old.waitIdleSeconds { defaults.set(waitIdleSeconds, forKey: Key.waitIdle) }
        if keepDays != old.keepDays { defaults.set(keepDays, forKey: Key.keepDays) }
        if maxPicturesMB != old.maxPicturesMB { defaults.set(maxPicturesMB, forKey: Key.maxPicturesMB) }
        defaults.synchronize()
    }
}
