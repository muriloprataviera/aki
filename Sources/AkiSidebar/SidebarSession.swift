import AkiCore
import AkiText
import Foundation

/// Something the bar asks its shell to do (what only that system can: open marking,
/// a window, a menu at the pointer…).
public struct SidebarAction: Codable, Equatable, Sendable {
    /// "mark", "history", "settings", "open" (go to the session), "destination" (marks go
    /// there now), "deliver", "resolve", "menu", "copy", "folder", "refresh".
    public var action: String
    public var id: String?
    public var text: String?
    public var menu: [SidebarMenuItem]?
    /// Where (screen coordinates): a menu's place.
    public var at: [Double]?

    public init(_ action: String, id: String? = nil, text: String? = nil, menu: [SidebarMenuItem]? = nil, at: [Double]? = nil) {
        self.action = action
        self.id = id
        self.text = text
        self.menu = menu
        self.at = at
    }
}

/// The bar's behaviour under the pointer, the same on every system: when it opens and
/// folds, which ring's card shows, what each corner button and click does. A shell
/// passes the pointer (screen coordinates) and draws the scenes it gets back.
public final class SidebarSession {
    public private(set) var inputs: SidebarInputs
    public private(set) var pointer = SidebarPointer()
    /// Settings changed here (keep open, projects, a session hidden…): saved by the shell's host.
    public var onPreferences: ((SidebarPreferences, SidebarPreferences) -> Void)?

    /// Out of the bar this long, it folds; off a ring this long, its card goes; a
    /// pinned card lets go this long after the pointer leaves.
    static let foldGrace: TimeInterval = 1.5
    static let hoverGrace: TimeInterval = 0.6
    static let aimGrace: TimeInterval = 0.3
    static let pinnedGrace: TimeInterval = 3
    static let doubleClick: TimeInterval = 0.4

    private var foldAt: Date?
    private var unhoverAt: Date?
    private var pinLetGoAt: Date?
    private var aimAt: Date?
    private var aimFrom: CGPoint?
    private var cardSize: CGSize?
    /// Where the pointer was last (screen coordinates: the bar moves when its rings change).
    private var lastScreen: CGPoint?
    private var lastPoint: CGPoint? { lastScreen.map { CGPoint(x: $0.x - frame.x, y: $0.y - frame.y) } }
    /// The right-click menu is up: the rings under it don't open cards.
    public private(set) var menuOpen = false
    private var lastEdgeSwitch: Date?
    /// A press on the grip or the resize corner is under way (settings read from disk wait).
    public var pressing: Bool { press != nil || reorderPress != nil }
    /// A press on a session's ring or a project's name: dragged, it moves it.
    private var reorderPress: (screen: CGPoint, id: String)?
    /// The ring clicked last, by its session (its place can change between two clicks).
    private var lastClick: (key: String, at: Date)?
    private var lastCardClick: (key: String, at: Date)?
    private var jumpingUntil: Date?
    /// The pulse on rings that just received marks, and the fold after it.
    private var flashUntil: Date?
    private var flashFoldAt: Date?
    /// Each ✓'s end.
    private var finishedUntil: [String: Date] = [:]
    /// Where a press on the grip or the resize corner began (screen coordinates: the
    /// bar itself moves during the drag).
    private var press: (screen: CGPoint, orb: SidebarPointer.Orb?)?

    private var rings: [Ring] = []
    private var layout = SidebarLayout(count: 0, edge: .bottom, scale: 1)
    private var frame = SceneRect(x: 0, y: 0, w: 0, h: 0)
    private var selection: RingSelection

    public init(inputs: SidebarInputs) {
        self.inputs = inputs
        selection = inputs.selection
        relayout()
        if inputs.preferences.visibility == .alwaysShow { pointer.expanded = true }
    }

    /// Marks moved away from these sessions (until when it's known): emptied, not finished.
    private var movedFrom: [String: Date] = [:]

    /// Marks just went to these sessions: the bar opens a moment and their rings pulse
    /// (the Mac's showDelivery).
    public func flash(_ ids: [String], now: Date = Date()) {
        guard inputs.preferences.visibility != .hidden, !ids.isEmpty else { return }
        pointer.flashed = Set(ids)
        pointer.expanded = true
        flashUntil = now.addingTimeInterval(1.4)
        flashFoldAt = now.addingTimeInterval(2.6)
    }

    /// The menu went away (picked from or dismissed).
    public func menuClosed() {
        menuOpen = false
        if let last = lastPoint { moved(last) }
    }

    // MARK: What the shell tells it

    /// New data (sessions, limits, settings, the screen…).
    public func update(_ change: (inout SidebarInputs) -> Void) {
        let before = rings.map(\.id)
        let pendingBefore = Dictionary(inputs.terminals.map { ($0.id, $0.pending) }, uniquingKeysWith: { a, _ in a })
        let keptBefore = inputs.preferences.visibility == .alwaysShow
        change(&inputs)
        // No longer always shown (from Settings), with the pointer away: it folds as when
        // the pointer leaves.
        if keptBefore, inputs.preferences.visibility != .alwaysShow, pointer.expanded,
           !pointer.inside, pointer.pinned == nil, foldAt == nil {
            foldAt = Date().addingTimeInterval(Self.foldGrace)
        }
        // Every mark of a session resolved by its agent: a ✓ on its ring for a moment.
        // (Not when they were moved elsewhere: the target gets them.)
        if inputs.loaded {
            let now = Date()
            for t in inputs.terminals where t.pending == 0 && (pendingBefore[t.id] ?? 0) > 0 && (movedFrom[t.id] ?? .distantPast) < now {
                pointer.finished.insert(t.id)
                finishedUntil[t.id] = now.addingTimeInterval(2.5)
            }
            movedFrom = movedFrom.filter { $0.value >= now }
        }
        inputs.place()
        relayout()
        // The rings moved: what's under the pointer is found again.
        if rings.map(\.id) != before {
            // The open card stays with its own ring wherever it went (gone with it, it closes).
            let ids = rings.map(\.id)
            func follow(_ index: Int?) -> Int? {
                guard let index, index < before.count else { return nil }
                return ids.firstIndex(of: before[index])
            }
            pointer.pinned = follow(pointer.pinned)
            pointer.hovered = follow(pointer.hovered)
            if let last = lastPoint { moved(last) }
        }
    }

    /// The pointer at (x, y) on the screen.
    public func pointerMoved(x: Double, y: Double, now: Date = Date()) {
        lastScreen = CGPoint(x: x, y: y)
        let point = CGPoint(x: x - frame.x, y: y - frame.y)
        if menuOpen { return }
        if let press, pointer.dragging || pointer.resizing || hypot(x - press.screen.x, y - press.screen.y) > 4 {
            drag(CGPoint(x: x, y: y))
            return
        }
        if let held = reorderPress, pointer.reorder != nil || hypot(x - held.screen.x, y - held.screen.y) > 5 {
            // Along the bar only; its card steps aside.
            let unit = layout.alongPoint(1, out: 0), zero = layout.alongPoint(0, out: 0)
            let offset = Double((CGFloat(x) - held.screen.x) * (unit.x - zero.x) + (CGFloat(y) - held.screen.y) * (unit.y - zero.y))
            pointer.reorder = SidebarPointer.Reorder(id: held.id, offset: offset)
            pointer.hovered = nil
            pointer.pinned = nil
            unhoverAt = nil
            pinLetGoAt = nil
            return
        }
        moved(point, now: now)
    }

    /// The pointer left the bar's reach altogether.
    public func pointerLeft(now: Date = Date()) {
        // Under an open menu the bar stays as it is.
        if menuOpen { return }
        lastScreen = nil
        pointer.orb = nil
        pointer.cornerEnd = nil
        pointer.inside = false
        if pointer.hovered != nil, pointer.pinned == nil, unhoverAt == nil { unhoverAt = now.addingTimeInterval(Self.hoverGrace) }
        away(now: now)
    }

    /// The card's size as the shell laid it out (without its tail).
    public func cardLaidOut(width: Double, height: Double) {
        cardSize = CGSize(width: width, height: height)
    }

    public func pressed(button: Int, x: Double, y: Double, now: Date = Date()) -> [SidebarAction] {
        let point = CGPoint(x: x - frame.x, y: y - frame.y)
        // A right click: the menu, the folded pill's too (Aki's own items).
        if button == 3 {
            menuOpen = true
            return [menu(at: point, screen: [x, y])]
        }
        guard expanded else { return [] }
        // A press left from before (its release never came): gone.
        press = nil
        reorderPress = nil
        pointer.reorder = nil
        pointer.dragging = false
        pointer.resizing = false
        moved(point, now: now)
        if button == 1, pointer.orb == .grip || pointer.orb == .resize {
            // Taking the bar: its card steps aside.
            if pointer.orb == .grip {
                pointer.pinned = nil
                pointer.hovered = nil
                unhoverAt = nil
                pinLetGoAt = nil
            }
            press = (CGPoint(x: x, y: y), pointer.orb)
            pressPrefs = inputs.preferences
            pressSize = nil
        } else if button == 1, pointer.orb == nil, !(cardRect?.contains(point) ?? false) {
            // A project's name (all its sessions) or a session's ring: held, they can be moved.
            if let key = projectName(at: point) {
                reorderPress = (CGPoint(x: x, y: y), "project:" + key)
            } else if let index = layout.cellIndex(at: point), index < rings.count, case .terminal = rings[index] {
                reorderPress = (CGPoint(x: x, y: y), rings[index].id)
            }
        }
        return []
    }

    public func released(button: Int, x: Double, y: Double, now: Date = Date()) -> [SidebarAction] {
        let point = CGPoint(x: x - frame.x, y: y - frame.y)
        if let press {
            self.press = nil
            let moved = hypot(x - press.screen.x, y - press.screen.y) > 4
            if pointer.dragging || pointer.resizing || moved {
                pointer.dragging = false
                pointer.resizing = false
                pressSize = nil
                if let old = pressPrefs, old != inputs.preferences { onPreferences?(inputs.preferences, old) }
                pressPrefs = nil
                self.moved(point, now: now)
                return []
            }
            // The grip pressed and let go in place: no click on what's under it.
            return []
        }
        if let held = reorderPress {
            reorderPress = nil
            if let reorder = pointer.reorder {
                pointer.reorder = nil
                if let order = SidebarComposer.reorderSlots(rings, reorder, step: Double(layout.step)).order {
                    var prefs = inputs.preferences
                    prefs.ringOrder = order + prefs.ringOrder.filter { !order.contains($0) }
                    save(prefs)
                }
                moved(point, now: now)
                return []
            }
            // A project's name clicked (not dragged): nothing more.
            if held.id.hasPrefix("project:") { return [] }
        }
        guard button == 1 else { return [] }
        return click(point, now: now)
    }

    /// The project whose name is under the point (with the names shown).
    private func projectName(at point: CGPoint) -> String? {
        guard inputs.preferences.showProjects, inputs.preferences.showSessions, rings.count > 1 else { return nil }
        let runs = SidebarProjects.runs(rings)
        guard runs.count > 1 else { return nil }
        let labels = runs.map { run in
            SidebarProjects.label(run.key, given: inputs.preferences.projectNames,
                                  worktree: inputs.terminals.first { SidebarProjects.key(of: $0) == run.key }?.worktree)
        }
        let spots = SidebarProjects.spots(runs.enumerated().map { (first: $0.element.indices.first!, last: $0.element.indices.last!, label: labels[$0.offset]) }, layout: layout)
        for (n, run) in runs.enumerated() {
            let c = layout.alongPoint(spots[n].center, out: 30 * layout.scale)
            let vertical = inputs.preferences.edge.isVertical
            let half = spots[n].width / 2, thick = 11 * layout.scale
            let box = vertical ? CGRect(x: c.x - thick, y: c.y - half, width: thick * 2, height: half * 2)
                : CGRect(x: c.x - half, y: c.y - thick, width: half * 2, height: thick * 2)
            if box.contains(point) { return run.key }
        }
        return nil
    }

    /// A card's action, clicked in the card (its key).
    /// `fromCard`: clicked in the open card, which then stays (so you see what the click did).
    public func perform(_ key: String, fromCard: Bool = false, now: Date = Date()) -> [SidebarAction] {
        if fromCard, pointer.pinned == nil { pointer.pinned = pointer.hovered }
        let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
        let verb = parts[0], arg = parts.count > 1 ? parts[1] : ""
        let terminal = inputs.terminals.first { $0.id == arg }
        var prefs = inputs.preferences
        defer { save(prefs) }
        switch verb {
        case "mark":
            // Marking for it: it's where the marks go.
            fold()
            guard let terminal else { return [SidebarAction("mark")] }
            inputs.destination = terminal.id
            relayout()
            return [SidebarAction("destination", id: terminal.id), SidebarAction("mark", id: terminal.id)]
        case "term":
            // Twice on a session's line: go to its terminal.
            let twice = lastCardClick.map { $0.key == key && now.timeIntervalSince($0.at) < Self.doubleClick } ?? false
            lastCardClick = twice ? nil : (key, now)
            guard let terminal else { return [] }
            if twice {
                pointer.pinned = nil
                pointer.hovered = nil
                if prefs.visibility != .alwaysShow { fold() }
                return [SidebarAction("open", id: terminal.id)]
            }
            inputs.destination = terminal.id
            relayout()
            return [SidebarAction("destination", id: terminal.id)]
        case "history", "queue":
            pointer.pinned = nil
            pointer.hovered = nil
            return [SidebarAction("history", id: arg.isEmpty ? nil : arg)]
        case "hide":
            if prefs.hiddenTerminals.contains(arg) { prefs.hiddenTerminals.remove(arg) } else { prefs.hiddenTerminals.insert(arg) }
            pointer.pinned = nil
            pointer.hovered = nil
        case "unhide":
            prefs.hiddenTerminals.remove(arg)
        case "unhideall":
            prefs.hiddenTerminals = []
        case "deliver":
            return [SidebarAction("deliver", id: arg)]
        case "resolve":
            return [SidebarAction("resolve", id: arg)]
        case "open":
            fold()
            return [SidebarAction("open", id: arg)]
        case "copy":
            return [SidebarAction("copy", text: terminal?.worktree)]
        case "folder":
            return [SidebarAction("folder", text: terminal?.worktree)]
        case "keep":
            prefs.visibility = prefs.visibility == .alwaysShow ? .onHover : .alwaysShow
            // Under the pointer it stays open either way (it folds once you leave).
            pointer.expanded = true
        case "projects":
            prefs.showProjects.toggle()
        case "hidebar":
            prefs.visibility = .hidden
        case "showbar":
            prefs.visibility = .onHover
        case "usagering", "usageline":
            let bits = arg.split(separator: "|").map(String.init)
            if bits.count == 2 { prefs.usageChoices["\(bits[0]).\(verb == "usagering" ? "ring" : "line")"] = bits[1] }
        case "hideusage":
            prefs.hiddenUsage.insert(arg)
            pointer.pinned = nil
            pointer.hovered = nil
        case "showusage":
            prefs.hiddenUsage.remove(arg)
        case "settings":
            return [SidebarAction("settings")]
        case "rename":
            // The shell asks for the name (its own field), then sends "projectname".
            return [SidebarAction("rename", id: arg, text: SidebarProjects.label(arg, given: prefs.projectNames,
                worktree: inputs.terminals.first { SidebarProjects.key(of: $0) == arg }?.worktree))]
        case "projectname":
            let parts = arg.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2 else { return [] }
            let name = parts[1].trimmingCharacters(in: .whitespaces)
            if name.isEmpty { prefs.projectNames[parts[0]] = nil } else { prefs.projectNames[parts[0]] = name }
        case "screen":
            prefs.sidebarScreen = arg
        case "row":
            // A folder in the "by agent" card: its session (of that AI) gets the marks.
            let parts = arg.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return [] }
            // (A hidden folder isn't chosen from here.)
            if prefs.hiddenWorktrees.contains(parts[1]) { return [] }
            let match = inputs.terminals.filter { $0.worktree == parts[1] }
            guard let t = match.first(where: { $0.agent.rawValue == parts[0] }) ?? match.first else { return [] }
            inputs.destination = t.id
            relayout()
            return [SidebarAction("destination", id: t.id)]
        case "eye":
            // A folder hidden from the "by agent" rings, or back.
            if prefs.hiddenWorktrees.contains(arg) { prefs.hiddenWorktrees.remove(arg) } else { prefs.hiddenWorktrees.insert(arg) }
        case "found":
            return [SidebarAction("settings", id: "agents")]
        case "quit":
            return [SidebarAction("quit")]
        case "move":
            // From its card ("Move marks to (2)…"): where to, in a menu at the pointer.
            if !arg.contains("|") {
                guard let t = inputs.terminals.first(where: { $0.id == arg }) else { return [] }
                let targets = moveTargets(t)
                guard !targets.isEmpty else { return [] }
                menuOpen = true
                return [SidebarAction("menu", menu: targets,
                                      at: lastScreen.map { [Double($0.x), Double($0.y)] })]
            }
            // Its marks to another session (the core moves them; the rings follow).
            if let source = arg.split(separator: "|").first { movedFrom[String(source)] = Date().addingTimeInterval(15) }
            return [SidebarAction("move", id: arg)]
        case "usagedetails":
            // The rest (models, projects, all time) lives in Settings → Usage.
            return [SidebarAction("settings", id: "usage")]
        case "reset":
            // Claude's resets are on claude.ai.
            return [SidebarAction("url", id: "https://claude.ai/settings/usage")]
        case "refresh":
            return [SidebarAction("refresh")]
        case "search":
            // "Search again": everything looked at now, the limits too.
            return [SidebarAction("search")]
        default:
            break
        }
        return []
    }

    /// Time passing: a fold, a card going, a pinned card letting go.
    public func tick(now: Date = Date()) {
        if let at = unhoverAt, now >= at {
            unhoverAt = nil
            if pointer.pinned == nil || pointer.pinned != pointer.hovered { pointer.hovered = pointer.pinned }
        }
        if let at = aimAt, now >= at {
            aimAt = nil
            aimFrom = nil
            if let last = lastPoint { moved(last, now: now) }
        }
        if let at = pinLetGoAt, now >= at {
            pinLetGoAt = nil
            pointer.pinned = nil
            pointer.hovered = nil
            away(now: now)
        }
        if let at = foldAt, now >= at {
            foldAt = nil
            fold()
        }
        if let at = jumpingUntil, now >= at {
            jumpingUntil = nil
            pointer.jumping = nil
            if inputs.preferences.visibility != .alwaysShow { fold() }
        }
        if let at = flashUntil, now >= at {
            flashUntil = nil
            pointer.flashed = []
        }
        if let at = flashFoldAt, now >= at {
            flashFoldAt = nil
            // Folds back unless you came to it meanwhile.
            if !pointer.inside, pointer.pinned == nil, inputs.preferences.visibility != .alwaysShow { fold() }
        }
        for (id, at) in finishedUntil where now >= at {
            finishedUntil[id] = nil
            pointer.finished.remove(id)
        }
    }

    /// When `tick` has something to do next.
    public var nextDeadline: Date? {
        ([unhoverAt, aimAt, pinLetGoAt, foldAt, jumpingUntil, flashUntil, flashFoldAt] + finishedUntil.values.map { Optional($0) })
            .compactMap { $0 }.min()
    }

    public var scene: SidebarScene {
        var scene = SidebarComposer.scene(inputs, effectivePointer, cardHeight: cardSize.map { Double($0.height) })
        scene.pinMenu = pinMenu()
        let selection = inputs.selection
        scene.sessions = inputs.terminals.enumerated()
            .map { (index: $0.offset, terminal: $0.element, number: selection.number(of: $0.element.id)) }
            .sorted { ($0.number ?? Int.max, $0.index) < ($1.number ?? Int.max, $1.index) }
            .map { SceneSession(id: $0.terminal.id, number: $0.number,
                                hue: $0.number.map { SidebarLook.hue(number: $0) } ?? SidebarLook.hue(for: $0.terminal.id)) }
        return scene
    }

    /// Kept open: the bar is up even with the pointer away.
    private var effectivePointer: SidebarPointer {
        var p = pointer
        if inputs.preferences.visibility == .alwaysShow { p.expanded = true }
        if inputs.marking { p.expanded = false }
        return p
    }

    // MARK: Inside

    private func relayout() {
        selection = inputs.selection
        rings = inputs.rings(selection)
        layout = SidebarComposer.layout(rings: rings.count, preferences: inputs.preferences, screen: inputs.screen, workArea: inputs.workArea)
        frame = SidebarComposer.frame(layout, preferences: inputs.preferences, screen: inputs.screen, workArea: inputs.workArea)
    }

    private func save(_ prefs: SidebarPreferences) {
        guard prefs != inputs.preferences else { return }
        let old = inputs.preferences
        inputs.preferences = prefs
        relayout()
        onPreferences?(prefs, old)
    }

    private func fold() {
        pointer.expanded = false
        pointer.hovered = nil
        pointer.pinned = nil
        pointer.orb = nil
        pointer.cornerEnd = nil
        pointer.inside = false
        unhoverAt = nil
        aimAt = nil
        aimFrom = nil
        pinLetGoAt = nil
    }

    var expanded: Bool { effectivePointer.expanded }

    var currentRings: [Ring] { rings }

    func pointerOff() {
        pointer.pinned = nil
        pointer.hovered = nil
    }

    /// The open card's frame in the panel, its tail and the gap to the bar included.
    private var cardRect: CGRect? {
        guard let index = pointer.hovered ?? pointer.pinned, index < rings.count, let size = cardSize else { return nil }
        let slot = layout.cardSlot(index)
        let tail = SidebarLayout.tailLength, reach = SidebarLayout.tailGap + 4
        // Slid as the scene slides it to stay on the screen.
        let anchor = CGPoint(x: slot.midX, y: slot.midY)
        let shift = CGFloat(SidebarComposer.cardShift(layout.tailDirection, anchor: anchor, width: Double(size.width),
                                                      height: Double(size.height), frame: frame, screen: inputs.screen))
        switch layout.tailDirection {
        case .up: return CGRect(x: slot.midX - size.width / 2 + shift, y: slot.maxY - tail - size.height, width: size.width, height: size.height + tail + reach)
        case .down: return CGRect(x: slot.midX - size.width / 2 + shift, y: slot.minY - reach, width: size.width, height: size.height + tail + reach)
        case .leading: return CGRect(x: slot.maxX - tail - size.width, y: slot.midY - size.height / 2 + shift, width: size.width + tail + reach, height: size.height)
        case .trailing: return CGRect(x: slot.minX - reach, y: slot.midY - size.height / 2 + shift, width: size.width + tail + reach, height: size.height)
        }
    }

    private func moved(_ point: CGPoint, now: Date = Date()) {
        if !expanded {
            // (A pill until the first look at the sessions is done.)
            if layout.wakeRect.contains(point), !inputs.marking, inputs.loaded, inputs.preferences.visibility != .hidden {
                pointer.expanded = true
                foldAt = nil
            }
            return
        }
        let overResize = layout.resizeRect.contains(point)
        let overCard = !overResize && (cardRect?.contains(point) ?? false)
        let towardCard = pointer.hovered != nil && !layout.gripCoreRect.contains(point)
            && (overCard || layout.cellIndex(at: point) != nil || headingToCard(point))
        let overGrip = !overResize && !towardCard && layout.gripRect.contains(point)
        let overMark = inputs.preferences.showSessions && !overCard && layout.markOrbRect.contains(point)
        let overHistory = layout.card && !overCard && layout.historyOrbRect.contains(point)
        let overKeep = layout.card && !overCard && layout.hideOrbRect.contains(point)
        let overSettings = !overCard && layout.orbRect.contains(point)
        let eye = layout.alongPoint(layout.cellAlongCenter(0) - 40 * layout.scale, out: 30 * layout.scale)
        let showsEye = inputs.preferences.showSessions && rings.count > 1
        let overEye = showsEye && hypot(point.x - eye.x, point.y - eye.y) < 13 * layout.scale
        let end: Int? = !layout.card || overCard ? nil
            : layout.endZone(start: true).contains(point) ? 0 : layout.endZone(start: false).contains(point) ? 1 : nil
        pointer.cornerEnd = end
        pointer.orb = overResize ? .resize : overMark ? .mark : overHistory ? .history : overKeep ? .keep
            : overSettings ? .settings : overEye ? .eye : overGrip ? .grip : nil

        let inside = layout.bodyRect(expanded: true).insetBy(dx: -16, dy: -16).contains(point) || layout.wakeRect.contains(point)
            || overCard || pointer.orb != nil
            // (A project's name sits past the body: on it, or moving rings, the bar stays.)
            || reorderPress != nil || pointer.reorder != nil || projectName(at: point) != nil
        pointer.inside = inside
        // A card opened by a click: stays while you're around, goes 3 s after you leave.
        if pointer.pinned != nil, !inside {
            if pinLetGoAt == nil { pinLetGoAt = now.addingTimeInterval(Self.pinnedGrace) }
        } else {
            pinLetGoAt = nil
        }
        if inside || inputs.preferences.visibility == .alwaysShow || pointer.pinned != nil {
            foldAt = nil
        } else if foldAt == nil {
            foldAt = now.addingTimeInterval(Self.foldGrace)
        }

        // On the corner buttons or the grip, no card opens; the card wins over the rings under it.
        let index = rings.isEmpty || overCard || overMark || overGrip || overHistory || overKeep ? nil : layout.cellIndex(at: point)
        if let index, index < rings.count {
            unhoverAt = nil
            if pointer.hovered == index {
                aimFrom = point
                aimAt = nil
            } else if pointer.hovered != nil, headingToCard(point) {
                // On the way to the card: it stays, unless the pointer rests here.
                if aimAt == nil { aimAt = now.addingTimeInterval(Self.aimGrace) }
            } else {
                aimAt = nil
                pointer.hovered = index
                aimFrom = point
            }
        } else if overCard {
            aimAt = nil
            unhoverAt = nil
        } else if pointer.hovered != nil, unhoverAt == nil {
            unhoverAt = now.addingTimeInterval(Self.hoverGrace)
        }
    }

    private func away(now: Date) {
        if pointer.pinned != nil {
            if pinLetGoAt == nil { pinLetGoAt = now.addingTimeInterval(Self.pinnedGrace) }
        } else if inputs.preferences.visibility != .alwaysShow, foldAt == nil, pointer.expanded {
            foldAt = now.addingTimeInterval(Self.foldGrace)
        }
    }

    /// Whether the pointer is moving from its ring toward the open card: inside the
    /// triangle from where it left the ring to the card's far side.
    private func headingToCard(_ point: CGPoint) -> Bool {
        guard let start = aimFrom, let card = cardRect else { return false }
        let back = 28 * layout.scale
        let from = CGPoint(x: start.x + layout.towardEdge.dx * back, y: start.y + layout.towardEdge.dy * back)
        let (a, b): (CGPoint, CGPoint) = switch layout.edge {
        case .right: (CGPoint(x: card.minX, y: card.minY), CGPoint(x: card.minX, y: card.maxY))
        case .left: (CGPoint(x: card.maxX, y: card.minY), CGPoint(x: card.maxX, y: card.maxY))
        case .bottom: (CGPoint(x: card.minX, y: card.minY), CGPoint(x: card.maxX, y: card.minY))
        case .top: (CGPoint(x: card.minX, y: card.maxY), CGPoint(x: card.maxX, y: card.maxY))
        }
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        let s1 = side(from, a, point), s2 = side(a, b, point), s3 = side(b, from, point)
        return (s1 >= 0 && s2 >= 0 && s3 >= 0) || (s1 <= 0 && s2 <= 0 && s3 <= 0)
    }

    private func click(_ point: CGPoint, now: Date) -> [SidebarAction] {
        guard expanded else { return [] }
        if cardRect?.contains(point) ?? false { return [] }  // the card's own clicks come as `perform`
        switch pointer.orb {
        case .mark:
            fold()
            return [SidebarAction("mark")]
        case .history:
            return [SidebarAction("history")]
        case .keep:
            return perform("keep", now: now)
        case .eye:
            return perform("projects", now: now)
        case .settings:
            return [SidebarAction("settings")]
        case .grip, .resize, nil:
            break
        }
        guard let index = layout.cellIndex(at: point), index < rings.count else {
            // A click on the bar but off the card and the rings: the open card goes.
            if pointer.pinned != nil {
                pointer.pinned = nil
                pointer.hovered = nil
            }
            return []
        }
        let key: String = if case .terminal(let t) = rings[index] { t.id } else { "#\(index)" }
        let isDouble = lastClick.map { $0.key == key && now.timeIntervalSince($0.at) < Self.doubleClick } ?? false
        lastClick = isDouble ? nil : (key, now)
        if case .terminal(let terminal) = rings[index] {
            // Twice: go to it (its Orca tab).
            if isDouble {
                pointer.pinned = nil
                pointer.hovered = nil
                pointer.jumping = terminal.id
                jumpingUntil = now.addingTimeInterval(0.7)
                return [SidebarAction("open", id: terminal.id)]
            }
            // Once: it's where new marks go, and its card stays open.
            inputs.destination = terminal.id
            relayout()
            // (Choosing it can change the rings shown — one from the "+N" comes out: its card
            // is the one at its new place.)
            let place = rings.firstIndex { if case .terminal(let t) = $0 { t.id == terminal.id } else { false } } ?? index
            pointer.pinned = place
            pointer.hovered = place
            return [SidebarAction("destination", id: terminal.id)]
        }
        pointer.pinned = pointer.pinned == index ? nil : index
        pointer.hovered = index
        return []
    }

    /// Moving the bar by its grip (to another edge too) or resizing it by its corner.
    private func drag(_ screenPoint: CGPoint) {
        guard let press else { return }
        var prefs = inputs.preferences
        if press.orb == .resize {
            pointer.resizing = true
            let d = layout.resizeDirection
            let reach = (screenPoint.x - press.screen.x) * d.dx + (screenPoint.y - press.screen.y) * d.dy
            let all = SidebarSize.allCases
            let steps = Int((reach / 26).rounded())
            let from = all.firstIndex(of: pressSize ?? prefs.size) ?? 1
            if pressSize == nil { pressSize = prefs.size }
            prefs.size = all[min(max(from + steps, 0), all.count - 1)]
        } else {
            pointer.dragging = true
            // Where the pointer is on the screen: the nearest edge, and how far along it.
            let x = Double(screenPoint.x), y = Double(screenPoint.y)
            let s = inputs.screen
            let distances: [(SidebarEdge, Double)] = [(.left, x - s.x), (.right, s.x + s.w - x), (.top, y - s.y), (.bottom, s.y + s.h - y)]
            let nearest = distances.min { $0.1 < $1.1 }!.0
            // Hysteresis: another edge only when clearly nearer than the current one.
            let current = distances.first { $0.0 == prefs.edge }!.1
            let best = distances.first { $0.0 == nearest }!.1
            // …and not twice in a row (a pointer near a corner would flip it back and forth).
            if nearest != prefs.edge, current - best >= 60, Date().timeIntervalSince(lastEdgeSwitch ?? .distantPast) > 0.35 {
                prefs.edge = nearest
                lastEdgeSwitch = Date()
            }
            prefs.alongFraction = prefs.edge.isVertical
                ? min(max((y - inputs.workArea.y) / max(inputs.workArea.h, 1), 0), 1)
                : min(max((x - s.x) / max(s.w, 1), 0), 1)
        }
        if prefs != inputs.preferences {
            inputs.preferences = prefs
            relayout()
        }
    }

    private var pressSize: SidebarSize?
    private var pressPrefs: SidebarPreferences?
}
