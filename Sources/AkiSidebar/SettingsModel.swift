import AkiCore
import AkiText
import Foundation

/// Aki's Settings window (the Mac's SettingsWindow), built once for every system: its
/// pages in order, each section and control with the setting it writes. A shell only
/// draws it with its own widgets and hands back what changed (`aki settings set|toggle|do`).
/// What a system can't honour is left out (its own section comes in its place) or shown
/// off with the reason, never silently doing nothing.
public struct SettingsModel: Codable, Equatable, Sendable {
    public struct Option: Codable, Equatable, Sendable {
        public var value: JSONValue
        public var title: String
        public var detail: String?
        /// Icons (the bar's own names) or a colour (swatches).
        public var icons: [String]?
        public var color: RGBA?
    }

    public enum Kind: String, Codable, Sendable {
        /// On or off (`key`, or `member` of the list in `key`: on = not in it).
        case toggle
        /// One of `options`, drawn as `style` (segmented, menu, cards, swatches).
        case choice
        /// A number from `min` to `max`.
        case stepper
        /// Runs `action` (`aki settings do <action>`).
        case button
        /// A line of text; `caption` is the small one under a setting.
        case text, caption
        /// A title and its value; with `action`, a button at its end.
        case value
        /// A numbered how-to line.
        case step
        /// A task to do once: done or not, why, and its button.
        case task
        /// A link (`url`).
        case link
        /// A keyboard shortcut (`key` in the system's own settings).
        case shortcut
        /// A row of share: title, %, value (the Usage page).
        case share
        /// Figures side by side.
        case figures
        /// Bars (`numbers`), oldest first.
        case bars
        /// A filled bar: `share` of it, `second` the part that is Aki's.
        case meter
    }

    public struct Item: Codable, Equatable, Sendable {
        public var kind: Kind
        public var id: String
        public var title: String?
        public var caption: String?
        public var key: String?
        public var member: String?
        public var value: JSONValue?
        public var display: String?
        public var options: [Option]?
        public var style: String?
        public var min: Int?
        public var max: Int?
        public var action: String?
        public var actionTitle: String?
        public var done: Bool?
        public var tone: String?
        public var icon: String?
        public var agent: String?
        public var url: String?
        public var share: Double?
        public var second: Double?
        public var numbers: [Double]?
        public var figures: [Option]?
        /// Off, and why.
        public var disabled: Bool?
        public var reason: String?
        /// Indented under the one before (a choice that only matters with it).
        public var nested: Bool?

        public init(_ kind: Kind, _ id: String, title: String? = nil) {
            self.kind = kind
            self.id = id
            self.title = title
        }
    }

    public struct Section: Codable, Equatable, Sendable {
        public var title: String?
        public var items: [Item]
    }

    public struct Page: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var subtitle: String
        public var icon: String
        /// Drawn under the one before, only while it's open (Claude Code, Codex under Agents).
        public var child: Bool = false
        public var agent: String?
        public var badge: String?
        public var sections: [Section]
    }

    public var title: String
    public var pages: [Page]
    /// The rows under the pages (support, quit) and the version.
    public var footer: [Item]
    public var version: String
    public var first: String

    // MARK: What it's built from

    public struct Inputs: Sendable {
        public var preferences = SidebarPreferences()
        public var language: AppLanguage = .system
        /// The marking shortcut as shown ("⇧ Super A"), and the system's key for it.
        public var markKeys = ""
        public var historyKeys = ""
        public var terminals: [AgentTerminal] = []
        public var sessions: [AgentSession] = []
        public var limits: [UsageLimits] = []
        public var spend: [String: TokenSpend] = [:]
        public var disk: DiskUsage?
        public var screenshots: Screenshots?
        public var screenshotsDays = 30
        /// Whether each agent has Aki's MCP, and the `aki` command is installed.
        public var connected: [String: Bool] = [:]
        public var installed: [String: Bool] = [:]
        public var server: String?
        public var dataFolder = ""
        public var version = Aki.version
        public var onboarded = false
        public init() {}
    }

    /// Setting keys a shell may write (`aki settings set`), with what each holds.
    public static let writable: [String: String] = [
        SidebarPreferences.Key.visibility: "string", SidebarPreferences.Key.edge: "string",
        SidebarPreferences.Key.showProjects: "bool", SidebarPreferences.Key.content: "string",
        SidebarPreferences.Key.barShape: "string", SidebarPreferences.Key.size: "string",
        SidebarPreferences.Key.ringMode: "string", SidebarPreferences.Key.maxTerminals: "int",
        SidebarPreferences.Key.minTerminals: "int", SidebarPreferences.Key.along: "double",
        SidebarPreferences.Key.tracksClaude: "bool", SidebarPreferences.Key.tracksCodex: "bool",
        SidebarPreferences.Key.untrackedAgents: "set", SidebarPreferences.Key.hiddenWorktrees: "set",
        SidebarPreferences.Key.hiddenTerminals: "set", SidebarPreferences.Key.autoDeliver: "bool",
        SidebarPreferences.Key.waitIdle: "int", SidebarPreferences.Key.keepDays: "int",
        SidebarPreferences.Key.maxPicturesMB: "int", Keys.language: "string", Keys.screenshotsDays: "int",
    ]

    /// What a button may ask for: the core does these (`aki settings`, its stdin)…
    public static let coreActions: Set<String> = ["quit", "search", "recentre", "clean-pictures", "screenshots-scan", "screenshots-trash"]
    /// …and each system's window does these itself; `page:` and `connect:` take an argument.
    public static let windowActions: Set<String> = ["open-data"]
    public static let actionPrefixes = ["page:", "connect:"]

    public enum Keys {
        public static let language = "appLanguage"
        public static let screenshotsDays = "screenshotsDays"
        public static let onboarded = "onboarded"
    }

    // MARK: Building

    public static func build(_ inputs: Inputs) -> SettingsModel {
        let p = inputs.preferences
        var pages: [Page] = []
        pages.append(getStarted(inputs))
        pages.append(general(inputs))
        pages.append(appearance(p))
        pages.append(marking())
        pages.append(shortcuts(inputs))
        pages.append(agents(inputs))
        for agent in [AgentSession.Agent.claude, .codex] { pages.append(agentPage(agent, inputs)) }
        pages.append(usage(inputs))
        pages.append(terminals(inputs))
        pages.append(storage(inputs))
        var support = Item(.link, "support", title: L10n.t("Support Aki"))
        support.icon = "heart"
        support.url = "https://useaki.vercel.app/#support"
        var quit = Item(.button, "quit", title: L10n.t("Quit Aki"))
        quit.icon = "power"
        quit.action = "quit"
        return SettingsModel(title: L10n.t("Aki Settings"), pages: pages, footer: [support, quit],
                             version: "Aki " + prettyVersion(inputs.version), first: inputs.onboarded ? "agents" : "setup")
    }

    /// "0.2.0-beta.1" → "0.2 beta", "0.2.0-beta.3" → "0.2 beta 3".
    public static func prettyVersion(_ version: String) -> String {
        let parts = version.split(separator: "-", maxSplits: 1)
        var numbers = parts.first.map(String.init) ?? version
        if numbers.hasSuffix(".0") { numbers.removeLast(2) }
        guard parts.count > 1 else { return numbers }
        let tag = parts[1].split(separator: ".")
        let name = tag.first.map(String.init) ?? ""
        let n = tag.count > 1 ? Int(tag[1]) ?? 1 : 1
        return n > 1 ? "\(numbers) \(name) \(n)" : "\(numbers) \(name)"
    }

    static func caption(_ id: String, _ text: String) -> Item {
        var item = Item(.caption, id)
        item.caption = text
        return item
    }

    static func text(_ id: String, _ text: String) -> Item {
        var item = Item(.text, id)
        item.caption = text
        return item
    }

    static func choice<T: RawRepresentable & CaseIterable>(_ id: String, _ title: String, key: String, _ value: T,
                                                          style: String, title of: (T) -> String) -> Item where T.RawValue == String {
        var item = Item(.choice, id, title: title)
        item.key = key
        item.value = .string(value.rawValue)
        item.style = style
        item.options = T.allCases.map { Option(value: .string($0.rawValue), title: of($0)) }
        return item
    }

    static func toggle(_ id: String, _ title: String, key: String, _ on: Bool) -> Item {
        var item = Item(.toggle, id, title: title)
        item.key = key
        item.value = .bool(on)
        return item
    }

    /// Shown, but off here: nothing on this system reads it yet.
    static func off(_ item: Item, _ reason: String = L10n.t("Not on Linux yet.")) -> Item {
        var item = item
        item.disabled = true
        item.reason = reason
        return item
    }

    static func keys(_ text: String) -> Item {
        var item = Item(.value, "keys-" + text)
        item.display = text
        return item
    }

    // MARK: Pages

    static func getStarted(_ i: Inputs) -> Page {
        let p = i.preferences
        var sections: [Section] = []
        sections.append(Section(title: nil, items: [text("intro", p.showSessions
            ? L10n.t("No permission to give on Linux: the GNOME extension takes the pictures. Connect your agent and it's ready.")
            : L10n.t("Just your week: Aki only reads what Claude Code and Codex already keep on this computer, so it needs no permission."))]))
        var modes = Item(.choice, "mode", title: nil)
        modes.key = SidebarPreferences.Key.content
        modes.value = .string(p.content.rawValue)
        modes.style = "cards"
        modes.options = SidebarContent.allCases.map {
            Option(value: .string($0.rawValue), title: $0.title, detail: $0.detail, icons: $0.symbols)
        }
        sections.append(Section(title: L10n.t("How will you use Aki?"), items: [modes, caption("mode-note", L10n.t("You can change it any time in Appearance."))]))
        if p.showSessions {
            var lives = text("lives", L10n.t("Aki is always on: the bar at the edge of your screen and the pin in the top bar. Press {mark} to mark, {history} for the history."))
            lives.icon = "pin.fill"
            sections.append(Section(title: L10n.t("Where Aki lives"), items: [lives]))
            let agent = i.connected["claude"] == true || i.connected["codex"] == true
            var connect = Item(.task, "task-agent", title: L10n.t("To hand your marks to your agent"))
            connect.done = agent
            connect.caption = L10n.t("It's how agents get new tools. One click; conversations already open see it after a restart.")
            connect.display = L10n.t("Aki's MCP server in Claude Code or Codex")
            connect.action = "page:agents"
            connect.actionTitle = L10n.t("Open Agents")
            var command = Item(.task, "task-cli", title: L10n.t("To call Aki from any terminal, short"))
            command.done = i.installed["cli"] == true
            command.caption = L10n.t("Your agent runs `aki list` instead of the long path inside the app: shorter messages, fewer slips.")
            command.display = L10n.t("The aki command")
            command.action = "connect:cli"
            command.actionTitle = L10n.t(command.done == true ? "Installed" : "Install")
            sections.append(Section(title: L10n.t("Needed"), items: [connect, command]))
            sections.append(Section(title: L10n.t("Try it"), items: [text("try", L10n.t("Press {mark} anywhere, click something and write what should change. ⌘⏎ sends it to your agent.")
                .replacingOccurrences(of: "{mark}", with: i.markKeys).replacingOccurrences(of: "⌘⏎", with: SidebarCards.onMac ? "⌘⏎" : "Ctrl+Enter"))]))
        } else {
            sections.append(Section(title: L10n.t("Try it"), items: [text("try", L10n.t("Look at the edge of your screen: each ring is how much of the week's limit Claude or Codex has used. Hover it for today, the week and your projects."))]))
        }
        sections.append(screenshots(i, scanOnOpen: false))
        return Page(id: "setup", title: L10n.t("Get started"), subtitle: L10n.t("What Aki needs from your computer, and why."),
                    icon: "checklist", sections: sections)
    }

    static func general(_ i: Inputs) -> Page {
        var language = Item(.choice, "language", title: L10n.t("Language"))
        language.key = Keys.language
        language.value = .string(i.language.rawValue)
        language.style = "menu"
        language.options = AppLanguage.allCases.map { Option(value: .string($0.rawValue), title: $0.title) }
        var version = Item(.value, "version", title: L10n.t("Version"))
        version.display = "Aki " + prettyVersion(i.version)
        var about = Item(.value, "about", title: "Aki " + prettyVersion(i.version))
        about.icon = "aki.mark"
        about.caption = L10n.t("Point at anything on screen. Your coding agent reads it.")
        // The credits: one line, its links after it.
        var author = Item(.link, "author")
        author.caption = L10n.t("App designed and developed by") + " Murilo Prataviera"
        author.options = [("X", "https://x.com/muprataviera"), ("Instagram", "https://www.instagram.com/muriloprataviera"),
                          ("GitHub", "https://github.com/muriloprataviera")].map { Option(value: .string($0.1), title: $0.0) }
        return Page(id: "general", title: L10n.t("General"), subtitle: L10n.t("Startup, language and everything else."),
                    icon: "gearshape.fill", sections: [
                        Section(title: nil, items: [language, caption("language-note",
                            L10n.t("Aki's windows change now; the bar and its menus the next time you log in."))]),
                        Section(title: L10n.t("Updates"), items: [version]),
                        Section(title: L10n.t("About"), items: [about, author]),
                    ])
    }

    static func appearance(_ p: SidebarPreferences) -> Page {
        typealias K = SidebarPreferences.Key
        var items: [Item] = []
        items.append(choice("visibility", L10n.t("Show"), key: K.visibility, p.visibility, style: "segmented") { $0.title })
        let shown: String = switch p.visibility {
        case .alwaysShow: L10n.t("Always open, with every ring showing.")
        case .onHover: L10n.t("A thin pill until the pointer reaches it.")
        case .hidden: L10n.t("Out of sight. Open Aki again to bring Settings back.")
        }
        items.append(caption("visibility-note", shown))
        items.append(choice("edge", L10n.t("Edge"), key: K.edge, p.edge, style: "segmented") { $0.title })
        items.append(caption("edge-note", L10n.t("The screen edge the sidebar is pinned to.")))
        items.append(toggle("projects", L10n.t("Show projects"), key: K.showProjects, p.showProjects))
        items.append(caption("projects-note", L10n.t("Sessions of one project side by side, with its name over them.")))
        items.append(choice("content", L10n.t("Use Aki for"), key: K.content, p.content, style: "menu") { $0.title })
        items.append(caption("content-note", L10n.t("Your week: a ring for Claude and one for Codex with how much of the week's limit is used, today's tokens and their cost. Only my week turns marking off, shortcuts included.")))
        items.append(off(choice("theme", L10n.t("Theme"), key: "theme", AppTheme.dark, style: "segmented") { $0.title }))
        var accent = choice("accent", L10n.t("Accent color"), key: "accentColor", AccentChoice.aki, style: "swatches") { $0.title }
        accent.options = accent.options?.map { option in
            var option = option
            option.color = Self.accents[option.value.string ?? ""]
            return option
        }
        items.append(off(accent))
        items.append(caption("theme-note", L10n.t("Automatic follows the system's light or dark look. The accent marks what's chosen and what needs you; \"Aki\" is the brand's red.")))
        // (The flares' outline isn't drawn here yet: the card only, till it is.)
        items.append(off(choice("shape", L10n.t("Shape"), key: K.barShape, p.barShape, style: "segmented") { $0.title }))
        items.append(caption("shape-note", L10n.t("A card with four round corners, or flares that hug the screen edge.")))
        items.append(choice("size", L10n.t("Size"), key: K.size, p.size, style: "segmented") { $0.title })
        items.append(caption("size-note", L10n.t("Scales the rings and the bar together. The card keeps its size.")))
        items.append(choice("rings", L10n.t("Rings"), key: K.ringMode, p.ringMode, style: "segmented") { $0.title })
        items.append(caption("rings-note", L10n.t("One ring per terminal with its name, or one per agent.")))
        if p.ringMode == .terminals {
            var most = Item(.stepper, "max", title: L10n.t("Show at most"))
            most.key = K.maxTerminals
            most.value = .number(Double(p.maxTerminals))
            most.display = "\(p.maxTerminals)"
            (most.min, most.max) = (2, 12)
            items.append(most)
            items.append(caption("max-note", L10n.t("The busiest terminals get a ring; the rest are one hover away in the +N ring.")))
            var least = Item(.stepper, "min", title: L10n.t("Show at least"))
            least.key = K.minTerminals
            least.value = .number(Double(p.minTerminals))
            least.display = "\(p.minTerminals)"
            (least.min, least.max) = (0, Swift.min(6, p.maxTerminals))
            items.append(least)
            items.append(caption("min-note", L10n.t("Sessions you haven't sent anything to for five hours wait in +N. The ones used last stay in sight up to this number, so the sidebar isn't empty after a night.")))
        }
        items.append(off(choice("card", L10n.t("Card"), key: "cardDetail", CardDetail.compact, style: "segmented") { $0.title }))
        items.append(caption("card-note", L10n.t("What the card beside a ring shows.")))
        var recentre = Item(.button, "recentre", title: nil)
        recentre.caption = L10n.t("Drag the dots beside the settings button to slide the sidebar along its edge.")
        recentre.action = "recentre"
        recentre.actionTitle = L10n.t("Recentre")
        recentre.icon = "arrow.counterclockwise"
        items.append(recentre)
        return Page(id: "appearance", title: L10n.t("Appearance"), subtitle: L10n.t("How the sidebar looks and where it sits."),
                    icon: "paintbrush.fill", sections: [Section(title: L10n.t("Sidebar"), items: items)])
    }

    /// The swatches (as the Mac's system colours).
    static let accents: [String: RGBA] = [
        "aki": RGBA(255, 59, 31), "system": RGBA(53, 132, 228), "blue": RGBA(0, 122, 255), "purple": RGBA(175, 82, 222),
        "pink": RGBA(255, 45, 85), "red": RGBA(255, 59, 48), "orange": RGBA(255, 149, 0), "yellow": RGBA(255, 204, 0),
        "green": RGBA(52, 199, 89), "graphite": RGBA(142, 142, 147),
    ]

    static func marking() -> Page {
        let wayland = L10n.t("GNOME doesn't let an app see what's under the pointer: marking is always a picture of the screen, held still.")
        var items: [Item] = []
        items.append(off(choice("markMode", L10n.t("Under the pointer"), key: "markMode", MarkMode.picture, style: "segmented") { $0.title }, wayland))
        items.append(off(toggle("freeze", L10n.t("Freeze the screen while marking"), key: "freezeScreen", true), wayland))
        items.append(off(choice("markContent", L10n.t("Ticked on a new mark"), key: "markContent", MarkContent.image, style: "segmented") { $0.title }, wayland))
        return Page(id: "annotations", title: L10n.t("Marking"), subtitle: L10n.t("How marking works."), icon: "scope",
                    sections: [Section(title: L10n.t("Marking"), items: items)])
    }

    static func shortcuts(_ i: Inputs) -> Page {
        var mark = Item(.shortcut, "shortcut-mark", title: L10n.t("Mark the screen"))
        mark.key = "mark"
        mark.display = i.markKeys
        var history = Item(.shortcut, "shortcut-history", title: L10n.t("History"))
        history.key = "history"
        history.display = i.historyKeys
        let marking: [(String, String)] = [("Add to queue", "Enter"), ("Send now", "Ctrl+Enter"), ("Next session", "Tab"), ("Leave", "Esc")]
        return Page(id: "keyboard", title: L10n.t("Shortcuts"), subtitle: L10n.t("Aki's shortcuts in GNOME."), icon: "keyboard.fill",
                    sections: [
                        Section(title: L10n.t("Anywhere"), items: [mark, history,
                            caption("anywhere-note", L10n.t("They work in any app. Click one and press the new keys; esc cancels."))]),
                        Section(title: L10n.t("While marking"), items: marking.map { title, keys in
                            var row = Item(.value, "marking-" + title, title: L10n.t(title))
                            row.display = keys
                            return row
                        }),
                    ])
    }

    /// Send by itself, and after how long (Agents, each agent's page, Terminals).
    static func sending(_ p: SidebarPreferences, _ id: String) -> [Item] {
        var wait = Item(.stepper, id + "-wait", title: L10n.t("Wake the agent after"))
        wait.key = SidebarPreferences.Key.waitIdle
        wait.value = .number(Double(p.waitIdleSeconds))
        wait.display = p.waitLabel
        (wait.min, wait.max) = (0, 30)
        return [toggle(id + "-auto", L10n.t("Send to the terminal by itself"), key: SidebarPreferences.Key.autoDeliver, p.autoDeliver),
                wait,
                caption(id + "-auto-note", L10n.t("Types the request into the session's Orca tab when you stop marking (it waits while the agent is working).")),
                off(toggle(id + "-follow", L10n.t("Destination follows the Orca tab you click"), key: "followOrcaTab", false)),
                caption(id + "-follow-note", L10n.t("Click an agent's tab in Orca and new marks go to it. Other apps and tabs keep the destination."))]
    }

    static func connect(_ key: String, _ title: String, _ i: Inputs, action: String = "Connect") -> Item {
        let done = (key == "cli" ? i.installed[key] : i.connected[key]) == true
        var row = Item(.value, "connect-" + key, title: title)
        row.action = "connect:" + key
        row.actionTitle = L10n.t(done ? (key == "cli" ? "Installed" : "Reconnect") : action)
        row.done = done
        row.display = done ? L10n.t(key == "cli" ? "Installed" : "Connected") : nil
        row.tone = done ? "green" : nil
        return row
    }

    static func agents(_ i: Inputs) -> Page {
        let p = i.preferences
        var toggles: [Item] = AgentSession.Agent.allCases.map { agent in
            var row = toggle("track-" + agent.rawValue, agent.displayName, key: "", p.tracks(agent))
            row.agent = agent.rawValue
            switch agent {
            case .claude: row.key = SidebarPreferences.Key.tracksClaude
            case .codex: row.key = SidebarPreferences.Key.tracksCodex
            default:
                row.key = SidebarPreferences.Key.untrackedAgents
                row.member = agent.rawValue
            }
            return row
        }
        toggles.append(caption("agents-note", L10n.t("One ring per agent. Hover it to see its terminals; click it to keep the card open.")))
        var found: [Item] = []
        for agent in [AgentSession.Agent.claude, .codex] {
            let open = i.terminals.filter { $0.agent == agent }.count
            var row = Item(.value, "found-terminal-" + agent.rawValue, title: L10n.t(agent == .claude ? "Claude Code in a terminal" : "Codex in a terminal"))
            row.display = open > 0 ? L10n.t("{n} open").replacingOccurrences(of: "{n}", with: "\(open)") : L10n.t("None open")
            row.done = open > 0
            found.append(row)
            var limits = Item(.value, "found-limits-" + agent.rawValue, title: L10n.t(agent == .claude ? "Claude's limits" : "Codex's limits"))
            if let l = i.limits.first(where: { $0.agent == agent }), let week = l.week ?? l.fiveHour {
                limits.display = L10n.t(l.week != nil ? "{n}% of the week" : "{n}% of the 5-hour session")
                    .replacingOccurrences(of: "{n}", with: "\(week.percent)")
                limits.done = true
            } else {
                limits.display = L10n.t(agent == .claude ? "Not found yet: open the Claude app or Claude Code once." : "Not found yet: use Codex once.")
                limits.done = false
            }
            found.append(limits)
        }
        var search = Item(.button, "search", title: nil)
        search.action = "search"
        search.actionTitle = L10n.t("Search again")
        found.append(search)
        let connects: [Item] = [connect("claude", "Claude Code", i), connect("codex", "Codex", i),
                                connect("cli", L10n.t("Command `aki`"), i, action: "Install")]
            + sending(p, "agents")
            + [caption("connect-note", L10n.t("Adds Aki's MCP so the agent reads your marks. Conversations already open see it after a restart (/exit, then claude --resume)."))]
        return Page(id: "agents", title: L10n.t("Agents"), subtitle: L10n.t("Choose which coding agents the sidebar shows."),
                    icon: "person.crop.circle.fill", badge: "\((p.tracksClaude ? 1 : 0) + (p.tracksCodex ? 1 : 0))",
                    sections: [Section(title: L10n.t("Agents"), items: toggles),
                               Section(title: L10n.t("What Aki found"), items: found),
                               Section(title: L10n.t("Connect"), items: connects)])
    }

    static func agentPage(_ agent: AgentSession.Agent, _ i: Inputs) -> Page {
        let p = i.preferences
        var search = Item(.value, agent.rawValue + "-search", title: L10n.t("Search for sessions"))
        search.action = "search"
        search.actionTitle = L10n.t("Search again")
        var rows: [Item] = [search]
        let mine = i.sessions.filter { $0.agents.contains(agent) }
        if mine.isEmpty { rows.append(caption(agent.rawValue + "-none", L10n.t("No terminals open right now."))) }
        for session in mine {
            let name = SidebarProjects.label(SidebarProjects.key(ofWorktree: session.worktree), given: p.projectNames, worktree: session.worktree)
            var row = toggle(agent.rawValue + "-wt-" + session.worktree, name,
                             key: SidebarPreferences.Key.hiddenWorktrees, !p.hiddenWorktrees.contains(session.worktree))
            row.member = session.worktree
            row.caption = [session.branch, session.worktree].compactMap { $0 }.joined(separator: " · ")
            rows.append(row)
        }
        rows.append(caption(agent.rawValue + "-note", L10n.t("Switch a terminal off to leave it out of the sidebar.")))
        let connects = [connect(agent.rawValue, agent.displayName, i)] + sending(p, agent.rawValue)
            + [caption(agent.rawValue + "-connect-note", L10n.t("Adds Aki's MCP so the agent reads your marks."))]
        return Page(id: agent.rawValue, title: agent.displayName,
                    subtitle: L10n.t(agent == .claude ? "Claude Code's terminals and connection." : "Codex's terminals and connection."),
                    icon: "terminal", child: true, agent: agent.rawValue,
                    sections: [Section(title: L10n.t("Terminals"), items: rows), Section(title: L10n.t("Connect"), items: connects)])
    }

    static func usage(_ i: Inputs) -> Page {
        var sections: [Section] = []
        for agent in [AgentSession.Agent.claude, .codex] {
            let spend = i.spend[agent.rawValue]
            guard spend != nil || i.limits.contains(where: { $0.agent == agent }) else { continue }
            var items: [Item] = []
            if let spend, spend.week.tokens > 0 || !spend.models.isEmpty {
                items.append(text(agent.rawValue + "-models-title", L10n.t("Models this week")))
                for model in spend.models.prefix(4) {
                    items.append(share(agent.rawValue + "-model-" + model.name, TokenSpend.modelName(model.name), model.share, model.total.cost))
                }
                if !spend.efforts.isEmpty {
                    var effort = Item(.value, agent.rawValue + "-effort", title: L10n.t("Effort"))
                    effort.display = spend.efforts.prefix(3).map { "\($0.name) \(Int(($0.share * 100).rounded()))%" }.joined(separator: " · ")
                    items.append(effort)
                }
                let projects = SidebarCards.projectShares(spend, names: i.preferences.projectNames)
                if !projects.isEmpty {
                    items.append(text(agent.rawValue + "-projects-title", L10n.t("Used most this week")))
                    for project in projects.prefix(4) {
                        items.append(share(agent.rawValue + "-project-" + project.key, project.key, project.value.share, project.value.cost))
                    }
                }
                items.append(caption(agent.rawValue + "-cost-note", L10n.t("$ at API prices, an estimate: your plan is a flat fee.")))
                let figures = SidebarCards.allTimeFigures(spend)
                if !figures.isEmpty {
                    var all = Item(.figures, agent.rawValue + "-all", title: L10n.t("All time"))
                    all.figures = figures.map { Option(value: .string($0[0]), title: $0[1]) }
                    items.append(all)
                }
                if spend.weeks.count > 1 {
                    var bars = Item(.bars, agent.rawValue + "-weeks", title: L10n.t("Tokens per week"))
                    bars.numbers = spend.weeks.map { Double($0.total.tokens) }
                    items.append(bars)
                }
                items.append(caption(agent.rawValue + "-source", L10n.t(SidebarCards.onMac ? "From the logs on this Mac." : "From the logs on this computer.")))
            } else {
                items.append(caption(agent.rawValue + "-counting", L10n.t("Counting tokens…")))
            }
            if agent == .codex {
                items.append(off(toggle("codexAccount", L10n.t("More from Codex"), key: "codexAccount", false)))
                items.append(caption("codexAccount-note", L10n.t("Limit resets saved, all-time numbers and what you call most, asked of OpenAI with the sign-in Codex keeps on this computer. Off, Aki asks no server about your usage.")))
            }
            sections.append(Section(title: agent.displayName, items: items))
        }
        return Page(id: "usage", title: L10n.t("Usage"), subtitle: L10n.t("The models and projects of your week, and your numbers since the start."),
                    icon: "chart.bar.fill", sections: sections)
    }

    static func share(_ id: String, _ title: String, _ share: Double, _ cost: Double) -> Item {
        var row = Item(.share, id, title: title)
        row.share = share
        row.display = "\(Int((share * 100).rounded()))%"
        row.caption = String(format: "$%.2f", cost)
        return row
    }

    static func terminals(_ i: Inputs) -> Page {
        let steps = ["Aki finds every Claude Code / Codex session open in these apps and shows it as a ring in the sidebar.",
                     "Double-click a ring to jump to that session.",
                     "When you send marks, Aki types the request into the session (Orca). In other terminals the agent picks them up through the MCP or `aki wait`."]
        var how: [Item] = steps.enumerated().map { n, text in
            var step = Item(.step, "how-\(n)")
            step.value = .number(Double(n + 1))
            step.caption = L10n.t(text)
            return step
        }
        how.append(caption("orca-note", L10n.t("On Linux, Aki reaches sessions in Orca's tabs; in other terminals the agent reads marks itself.")))
        var open = Item(.value, "open-agents", title: L10n.t("Agent connection (MCP)"))
        open.action = "page:agents"
        open.actionTitle = L10n.t("Open Agents")
        return Page(id: "terminals", title: L10n.t("Terminals"),
                    subtitle: L10n.t("Where your agents run. Aki isn't a terminal: it connects to the ones you already use."),
                    icon: "macwindow.on.rectangle", sections: [
                        Section(title: L10n.t("How it works"), items: how),
                        Section(title: L10n.t("Sending to the agent"), items: sending(i.preferences, "terminals") + [open,
                            caption("open-agents-note", L10n.t("Connect Claude Code and Codex once in Agents, so they can read your marks."))]),
                    ])
    }

    static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

    static func screenshots(_ i: Inputs, scanOnOpen: Bool) -> Section {
        var items: [Item] = [text("shots-intro", L10n.t("Every screenshot you took to show someone, or an agent, is still on your computer. Aki looks on the Desktop, in Downloads and in your screenshot folder, and moves the old ones to the Trash (you can still get them back from there)."))]
        if let shots = i.screenshots {
            var found = Item(.value, "shots-found", title: L10n.t("Found"))
            found.display = "\(shots.files.count) · \(bytes(shots.bytes))"
            items.append(found)
            var days = Item(.choice, "shots-days", title: L10n.t("Older than"))
            days.key = Keys.screenshotsDays
            days.value = .number(Double(i.screenshotsDays))
            days.style = "menu"
            days.options = [7, 30, 90].map { Option(value: .number(Double($0)), title: "\($0) \(L10n.t("days"))") }
            items.append(days)
            let old = shots.older(than: i.screenshotsDays)
            var trash = Item(.value, "shots-old", title: L10n.t("Old ones"))
            trash.display = "\(old.count) · \(bytes(old.reduce(0) { $0 + $1.bytes }))"
            trash.action = "screenshots-trash"
            trash.actionTitle = L10n.t("Move to Trash")
            trash.disabled = old.isEmpty
            items.append(trash)
            var again = Item(.button, "shots-again")
            again.action = "screenshots-scan"
            again.actionTitle = L10n.t("Check again")
            items.append(again)
        } else {
            var check = Item(.button, "shots-check")
            check.action = "screenshots-scan"
            check.actionTitle = L10n.t("Check")
            items.append(check)
        }
        var note = text("shots-note", L10n.t("With Aki you don't need screenshots for your agent: mark it and send."))
        note.tone = "red"
        items.append(note)
        return Section(title: L10n.t("Screenshots piling up"), items: items)
    }

    static func storage(_ i: Inputs) -> Page {
        let p = i.preferences
        var disk: [Item] = []
        if let d = i.disk {
            var sent = Item(.value, "pictures", title: L10n.t("Pictures sent"))
            sent.display = "\(bytes(d.imageBytes)) · \(d.imageCount)"
            var free = Item(.value, "disk", title: L10n.t(SidebarCards.onMac ? "This Mac's disk" : "This computer's disk"))
            free.display = "\(bytes(d.diskFree)) \(L10n.t("free of")) \(bytes(d.diskTotal))"
            var meter = Item(.meter, "disk-meter")
            meter.share = d.diskTotal > 0 ? 1 - Double(d.diskFree) / Double(d.diskTotal) : 0
            meter.second = d.shareOfDisk
            var unused = Item(.value, "unused", title: L10n.t("No longer needed"))
            unused.display = "\(bytes(d.unusedBytes)) · \(d.unusedCount)"
            unused.action = "clean-pictures"
            unused.actionTitle = L10n.t("Delete")
            unused.disabled = d.unusedCount == 0
            disk = [sent, free, meter, unused]
        }
        disk.append(caption("unused-note", L10n.t("Pictures of marks already resolved or deleted. Aki deletes them by itself as the agent resolves; this clears what's left.")))
        var keep = Item(.choice, "keepDays", title: L10n.t("Keep done marks for"))
        keep.key = SidebarPreferences.Key.keepDays
        keep.value = .number(Double(p.keepDays))
        keep.style = "menu"
        keep.options = [7, 30, 90, 0].map { Option(value: .number(Double($0)), title: $0 == 0 ? L10n.t("forever") : "\($0) \(L10n.t("days"))") }
        var most = Item(.choice, "maxPictures", title: L10n.t("Pictures at most"))
        most.key = SidebarPreferences.Key.maxPicturesMB
        most.value = .number(Double(p.maxPicturesMB))
        most.style = "menu"
        most.options = [(100, "100 MB"), (200, "200 MB"), (500, "500 MB"), (1000, "1 GB")].map { Option(value: .number(Double($0.0)), title: $0.1) }
        disk += [keep, most, caption("keep-note", L10n.t("Pending marks always stay. Each mark has its folder, ~/.aki/marks/<day>/<code>/ (the picture and what was asked); pictures never pass the limit: the oldest no mark needs go first."))]
        var server = Item(.value, "server", title: L10n.t("Server"))
        server.display = i.server ?? L10n.t("Starting…")
        var folder = Item(.value, "folder", title: L10n.t("Data folder"))
        folder.action = "open-data"
        folder.actionTitle = L10n.t("Open")
        folder.url = i.dataFolder.isEmpty ? nil : URL(filePath: i.dataFolder).absoluteString
        return Page(id: "storage", title: L10n.t("Storage"), subtitle: L10n.t("Pictures, cleanup and where your data lives."),
                    icon: "internaldrive.fill", sections: [
                        Section(title: L10n.t("Disk space"), items: disk),
                        screenshots(i, scanOnOpen: true),
                        Section(title: L10n.t("Data"), items: [server, folder,
                            caption("data-note", L10n.t(SidebarCards.onMac ? "Everything stays on this Mac, in ~/.aki." : "Everything stays on this computer, in ~/.aki."))]),
                    ])
    }
}
