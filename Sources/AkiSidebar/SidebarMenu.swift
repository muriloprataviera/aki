import AkiCore
import AkiText
import Foundation

/// One line of the bar's right-click menu: a header, a separator, a choice (its click
/// does `action`, a key `SidebarSession.perform` knows), or a submenu.
public struct SidebarMenuItem: Codable, Equatable, Sendable {
    public var title: String?
    public var action: String?
    public var checked: Bool?
    public var header: Bool?
    public var separator: Bool?
    public var submenu: [SidebarMenuItem]?
    /// The shortcut, shown at the line's end.
    public var keys: String?

    public static func header(_ title: String) -> SidebarMenuItem { SidebarMenuItem(title: title, header: true) }
    public static let separator = SidebarMenuItem(separator: true)
    public static func item(_ title: String, _ action: String, checked: Bool? = nil, keys: String? = nil) -> SidebarMenuItem {
        SidebarMenuItem(title: title, action: action, checked: checked, keys: keys)
    }
    public static func sub(_ title: String, _ items: [SidebarMenuItem]) -> SidebarMenuItem {
        SidebarMenuItem(title: title, submenu: items)
    }
}

extension SidebarSession {
    /// The right-click menu at `point` (panel coordinates).
    func menu(at point: CGPoint, screen: [Double]) -> SidebarAction {
        // On a ring only when the bar is open (the folded pill: Aki's own items).
        let open = expanded
        // The menu takes over: an open card steps aside.
        pointerOff()
        let layout = SidebarComposer.layout(rings: currentRings.count, preferences: inputs.preferences,
                                            screen: inputs.screen, workArea: inputs.workArea)
        var items: [SidebarMenuItem] = []
        let index = open ? layout.cellIndex(at: point) : nil
        if let index, index < currentRings.count, case .terminal(let t) = currentRings[index] {
            // On a session's ring: only what you can do with that session; the rest in a submenu.
            items.append(.header(t.name))
            items.append(.item(L10n.t("Send marks here"), "term|" + t.id, checked: inputs.destination == t.id))
            items.append(.item(L10n.t("Open in terminal"), "open|" + t.id))
            let project = SidebarProjects.key(of: t)
            let label = SidebarProjects.label(project, given: inputs.preferences.projectNames, worktree: t.worktree)
            items.append(.item("\(L10n.t("Rename project")) “\(label)”…", "rename|" + project))
            items.append(.item(L10n.t("Hide this session"), "hide|" + t.id))
            items.append(.item(L10n.t("Open the folder"), "folder|" + t.id))
            items.append(.item(L10n.t("Copy Path"), "copy|" + t.id))
            let sub = moveTargets(t)
            if t.pending > 0, !sub.isEmpty {
                items.append(.sub("\(L10n.t("Move marks to")) (\(t.pending))", sub))
            }
            if t.pending > 0 {
                items.append(.item("\(L10n.t("Mark as Resolved")) (\(t.pending))", "resolve|" + t.id))
            }
            items.append(.separator)
            items.append(.sub("Aki", general()))
        } else if let index, index < currentRings.count, case .usage(let limits) = currentRings[index] {
            // On a limits ring: what it shows, the line under it, and turning it off.
            let p = inputs.preferences, agent = limits.agent
            items.append(.header(agent.displayName))
            items.append(.header(L10n.t("In the ring")))
            let offered = UsageRings.offered(for: limits)
            let shown = UsageRings.main(p.usageRing(for: agent), of: limits)
            for metric in offered where metric.isShare {
                items.append(.item(metric.title, "usagering|\(agent.rawValue)|\(metric.rawValue)", checked: shown == metric))
            }
            items.append(.header(L10n.t("Under the ring")))
            for metric in offered {
                items.append(.item(metric.title, "usageline|\(agent.rawValue)|\(metric.rawValue)", checked: p.usageLine(for: agent) == metric))
            }
            items.append(.separator)
            items.append(.item(L10n.t("Hide this ring"), "hideusage|" + agent.rawValue))
            items.append(.separator)
            items.append(.item(L10n.t("Search again"), "search"))
            items.append(.item(L10n.t("What Aki found…"), "found"))
            items.append(.separator)
            items.append(.sub("Aki", general()))
        } else {
            items.append(.header("Aki"))
            items += general()
        }
        return SidebarAction("menu", menu: items, at: screen)
    }

    /// The bar's own items, the same on every menu.
    /// Where a session's queue can go: every other session, numbered as on the rings.
    func moveTargets(_ t: AgentTerminal) -> [SidebarMenuItem] {
        let others = inputs.allTerminals.filter { $0.id != t.id }
        let selection = inputs.selection
        var sub: [SidebarMenuItem] = []
        for (i, other) in others.enumerated() {
            let number = selection.number(of: other.id)
            if number == nil, i > 0, selection.number(of: others[i - 1].id) != nil { sub.append(.separator) }
            let title = number.map { "\($0)  \(other.name)" } ?? "\(other.name) — \(URL(filePath: other.worktree).lastPathComponent)"
            sub.append(.item(title, "move|\(t.id)|\(other.id)"))
        }
        return sub
    }

    /// The top bar's pin (the Mac's menu bar item): mark, History, the bar as it is, Settings, quit.
    /// The marks waiting in the marking's queue are the shell's: it adds its own line.
    public func pinMenu() -> [SidebarMenuItem] {
        let p = inputs.preferences
        var items: [SidebarMenuItem] = []
        if p.showSessions { items.append(.item(L10n.t("Mark the screen"), "mark", keys: inputs.markKeys)) }
        items.append(.item(L10n.t("History"), "history|", keys: inputs.historyKeys))
        items.append(.separator)
        if p.visibility == .hidden {
            items.append(.item(L10n.t("Show the sidebar"), "showbar"))
        } else {
            items.append(.item(L10n.t("Keep the sidebar open"), "keep", checked: p.visibility == .alwaysShow))
            items.append(.item(L10n.t("Hide the sidebar"), "hidebar"))
        }
        items.append(.separator)
        items.append(.item(L10n.t("Settings…"), "settings"))
        items.append(.separator)
        items.append(.item(L10n.t("Quit Aki"), "quit"))
        return items
    }

    func general() -> [SidebarMenuItem] {
        let p = inputs.preferences
        var items: [SidebarMenuItem] = []
        let hidden = inputs.terminals.filter { p.hiddenTerminals.contains($0.id) }
        if !hidden.isEmpty {
            items.append(.sub(L10n.t("Hidden sessions"), hidden.map { .item($0.name, "unhide|" + $0.id) } + [.separator, .item(L10n.t("Show all"), "unhideall")]))
            items.append(.separator)
        }
        // Limits rings turned off: each one back.
        for raw in p.hiddenUsage.sorted() {
            guard let agent = AgentSession.Agent(rawValue: raw) else { continue }
            items.append(.item(String(format: L10n.t("Show the %@ limits ring"), agent.displayName), "showusage|" + raw))
        }
        if !p.hiddenUsage.isEmpty { items.append(.separator) }
        items.append(.item(L10n.t("Keep open"), "keep", checked: p.visibility == .alwaysShow))
        // More than one display: which one the bar lives on.
        if inputs.monitors.count > 1 {
            let current = inputs.monitors.first { $0.id == p.sidebarScreen } ?? inputs.monitors.first
            items.append(.sub(L10n.t("Screen"), inputs.monitors.enumerated().map { i, m in
                let twin = inputs.monitors.filter { $0.name == m.name }.count > 1
                return .item(twin ? "\(m.name) (\(i + 1))" : m.name, "screen|" + m.id, checked: m.id == current?.id)
            }))
        }
        items.append(.item(L10n.t("Show projects"), "projects", checked: p.showProjects))
        items.append(.item(L10n.t("Hide the sidebar"), "hidebar"))
        items.append(.separator)
        items.append(.item(L10n.t("Refresh now"), "refresh"))
        items.append(.item(L10n.t("History"), "history|", keys: inputs.historyKeys))
        items.append(.item(L10n.t("Settings…"), "settings"))
        items.append(.separator)
        items.append(.item(L10n.t("Quit Aki"), "quit"))
        return items
    }
}
