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

    public static func header(_ title: String) -> SidebarMenuItem { SidebarMenuItem(title: title, header: true) }
    public static let separator = SidebarMenuItem(separator: true)
    public static func item(_ title: String, _ action: String, checked: Bool? = nil) -> SidebarMenuItem {
        SidebarMenuItem(title: title, action: action, checked: checked)
    }
    public static func sub(_ title: String, _ items: [SidebarMenuItem]) -> SidebarMenuItem {
        SidebarMenuItem(title: title, submenu: items)
    }
}

extension SidebarSession {
    /// The right-click menu at `point` (panel coordinates).
    func menu(at point: CGPoint, screen: [Double]) -> SidebarAction {
        // The menu takes over: an open card steps aside.
        pointerOff()
        let layout = SidebarComposer.layout(rings: currentRings.count, preferences: inputs.preferences,
                                            screen: inputs.screen, workArea: inputs.workArea)
        var items: [SidebarMenuItem] = []
        let index = layout.cellIndex(at: point)
        if let index, index < currentRings.count, case .terminal(let t) = currentRings[index] {
            // On a session's ring: only what you can do with that session; the rest in a submenu.
            items.append(.header(t.name))
            items.append(.item(L10n.t("Send marks here"), "term|" + t.id, checked: inputs.destination == t.id))
            items.append(.item(L10n.t("Open in terminal"), "open|" + t.id))
            items.append(.item(L10n.t("Hide this session"), "hide|" + t.id))
            items.append(.item(L10n.t("Open the folder"), "folder|" + t.id))
            items.append(.item(L10n.t("Copy Path"), "copy|" + t.id))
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
            items.append(.item(L10n.t("Search again"), "refresh"))
            items.append(.separator)
            items.append(.sub("Aki", general()))
        } else {
            items.append(.header("Aki"))
            items += general()
        }
        return SidebarAction("menu", menu: items, at: screen)
    }

    /// The bar's own items, the same on every menu.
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
        items.append(.sub(L10n.t("Edge"), SidebarEdge.allCases.map { .item($0.title, "edge|" + $0.rawValue, checked: p.edge == $0) }))
        items.append(.item(L10n.t("Show projects"), "projects", checked: p.showProjects))
        items.append(.item(L10n.t("Hide the sidebar"), "hidebar"))
        items.append(.separator)
        items.append(.item(L10n.t("Refresh now"), "refresh"))
        items.append(.item([L10n.t("History"), inputs.historyKeys].compactMap { $0 }.joined(separator: "   "), "history|"))
        items.append(.item(L10n.t("Settings…"), "settings"))
        return items
    }
}
