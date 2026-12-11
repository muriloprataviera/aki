import AkiCore
import AkiText
import Foundation

/// Everything the bar shows comes from here: the data (sessions, limits, settings) and
/// what the pointer is doing.
/// A send's state on its button (the Mac's).
public enum DeliveryState: String, Codable, Sendable { case sending, sent, pasted, held, failed }

/// A wait before marks go by themselves.
public struct DeliverWindow: Equatable, Sendable {
    public var start: Date
    public var end: Date
    public init(start: Date, end: Date) { self.start = start; self.end = end }
}

public struct SidebarInputs: Sendable {
    public var terminals: [AgentTerminal] = []
    public var usage: [UsageLimits] = []
    public var preferences = SidebarPreferences()
    /// The destination: where marks go.
    public var destination: String?
    /// Marks saved in the queue, waiting to be sent.
    public var queuedMarks = 0
    /// Marking covers the screen: the bar steps aside.
    public var marking = false
    /// The first look for sessions isn't done yet.
    public var searching = false
    /// AIs busy with no terminal of their own (their limits ring's mark turns).
    public var headlessBusy: Set<AgentSession.Agent> = []
    /// Claude Code's own numbers by session (its context, the account's limits).
    public var claudeStatus: [String: ClaudeStatus] = [:]
    /// Tokens and their $ by AI (the limits cards' lower part).
    public var spend: [String: TokenSpend] = [:]
    /// What each session has been sent so far (all its marks, done or not).
    public var sent: [String: SentTotal] = [:]
    /// Every open session by folder (the "by agent" rings group them).
    public var sessions: [AgentSession] = []
    /// How each session's last send went, shown on its send button a few seconds.
    public var delivery: [String: DeliveryState] = [:]
    /// Sessions whose marks go by themselves soon: the wait's start and end.
    public var deliverAt: [String: DeliverWindow] = [:]
    /// Sessions in an AI's own app (the Claude or Codex app), not a terminal.
    public var viaApp: Set<String> = []
    /// The first look for sessions is done (before it, the bar stays a pill).
    public var loaded = false
    /// The screen the bar sits on and the part of it windows may use (screen
    /// coordinates, y down): the bar sits beside a dock or panel kept on its edge.
    public var screen = SceneRect(x: 0, y: 0, w: 1920, h: 1080)
    public var workArea = SceneRect(x: 0, y: 0, w: 1920, h: 1080)
    /// Every display, as the shell lists them (the main one first); the bar takes the one
    /// in its settings, else the first.
    public var monitors: [SidebarMonitor] = [] {
        didSet { place() }
    }

    /// The bar's screen: the chosen display's (when it's there), else the main one.
    public mutating func place() {
        guard let monitor = monitors.first(where: { $0.id == preferences.sidebarScreen }) ?? monitors.first else { return }
        screen = monitor.screen
        workArea = monitor.work
    }

    /// Every session of a tracked AI: those on the bar first, then the rest by name (for
    /// moving marks anywhere).
    public var allTerminals: [AgentTerminal] {
        let visible = selection.visible
        let ids = Set(visible.map(\.id))
        let rest = terminals.filter { !ids.contains($0.id) && preferences.ringSettings.tracks($0.agent) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return visible + rest
    }
    /// The keys that open marking and the History, as the shell shows them.
    public var markKeys = "⇧ Super A"
    public var historyKeys: String?
    public var now = Date()

    public init() {}

    public var selection: RingSelection {
        RingSelection(terminals: terminals, settings: preferences.ringSettings, selected: destination, now: now)
    }

    /// One group per tracked agent, Claude first, even with no terminal open (its ring is
    /// then dimmed); others only once they're running.
    public var groups: [AgentGroup] {
        var result: [AgentGroup] = []
        for agent in AgentSession.Agent.allCases {
            guard preferences.ringSettings.tracks(agent) else { continue }
            let mine = sessions.filter { $0.agents.contains(agent) }
            if mine.isEmpty && agent != .claude && agent != .codex { continue }
            let hidden = mine.filter { preferences.hiddenWorktrees.contains($0.worktree) }
            let shown = mine.filter { !preferences.hiddenWorktrees.contains($0.worktree) }
            result.append(AgentGroup(agent: agent, sessions: shown, hidden: hidden))
        }
        return result
    }

    /// The bar's rings, per the "Rings" setting (sessions, then the limits).
    public func rings(_ selection: RingSelection) -> [Ring] {
        let sessions = preferences.ringMode == .terminals ? selection.sessionRings : groups.map(Ring.agent)
        let usageRings: [Ring] = {
            guard preferences.showUsage else { return [] }
            let tracked = usage.filter { preferences.tracks($0.agent) }
            let shown = tracked.filter { !preferences.hiddenUsage.contains($0.agent.rawValue) }
            // With only the week on, the sidebar never goes empty (its menu brings them back).
            return (shown.isEmpty && !preferences.showSessions ? tracked : shown).map(Ring.usage)
        }()
        return (preferences.showSessions ? sessions + (searching ? [.searching] : []) : []) + usageRings
    }
}

/// A display: its id and name, the whole screen and the part windows may use.
public struct SidebarMonitor: Equatable, Sendable {
    public var id: String
    public var name: String
    public var screen: SceneRect
    public var work: SceneRect
    public init(id: String, name: String, screen: SceneRect, work: SceneRect) {
        self.id = id
        self.name = name
        self.screen = screen
        self.work = work
    }
}

/// What a session has been sent: pictures and data, and how many marks.
public struct SentTotal: Equatable, Sendable {
    public var bytes: Int
    public var marks: Int
    public init(bytes: Int, marks: Int) {
        self.bytes = bytes
        self.marks = marks
    }
}

/// What the pointer is doing over the bar (see `SidebarSession`).
public struct SidebarPointer: Equatable, Sendable {
    public enum Orb: String, Sendable { case mark, history, keep, settings, eye, grip, resize }

    public var expanded = false
    /// The ring under the pointer, and the one whose card is pinned by a click.
    public var hovered: Int?
    public var pinned: Int?
    /// Which end of the bar the pointer is at (0 start, 1 end): its two buttons show.
    public var cornerEnd: Int?
    public var orb: Orb?
    public var inside = false
    /// A card action under the pointer (its key).
    public var target: String?
    /// The bar is being moved by its grip, or resized.
    public var dragging = false
    public var resizing = false
    /// Sessions that just received marks (their rings pulse), whose agent just finished
    /// every mark (a ✓ pops on them), and the one being opened ("Opening…").
    public var flashed: Set<String> = []
    public var finished: Set<String> = []
    public var jumping: String?
    /// A ring, or a project with all its rings (by its name), being dragged to a new place:
    /// its id (the ring's, or "project:" and the project's key) and how far along the bar.
    public var reorder: Reorder?
    public struct Reorder: Equatable, Sendable {
        public var id: String
        public var offset: Double
        public var project: Bool { id.hasPrefix("project:") }
        public init(id: String, offset: Double) {
            self.id = id
            self.offset = offset
        }
    }

    public init() {}
}

/// Builds the scene: every shape the bar shows right now.
public enum SidebarComposer {
    /// The layout for these rings on this screen: shrunk to fit when it wouldn't.
    public static func layout(rings: Int, preferences p: SidebarPreferences, screen: SceneRect, workArea: SceneRect) -> SidebarLayout {
        let scale = p.size.scale * SidebarLayout.density(rings: rings)
        var layout = SidebarLayout(count: rings, edge: p.edge, scale: scale, labeled: p.ringMode == .terminals, card: p.barShape == .card)
        let room = (p.edge.isVertical ? workArea.h : screen.w) * 0.94
        if layout.bodyLength > room {
            layout = SidebarLayout(count: rings, edge: p.edge, scale: scale * room / layout.bodyLength,
                                   labeled: p.ringMode == .terminals, card: p.barShape == .card)
        }
        return layout
    }

    /// Where the panel sits on the screen (y down): on its edge, `alongFraction` of the
    /// way along, beside a dock or panel kept on that edge.
    public static func frame(_ layout: SidebarLayout, preferences p: SidebarPreferences, screen full: SceneRect, workArea visible: SceneRect) -> SceneRect {
        let size = layout.panelSize
        let bleed = Double(SidebarLayout.bleed)
        let left = visible.x - full.x > 10 ? visible.x : full.x
        let right = (full.x + full.w) - (visible.x + visible.w) > 10 ? visible.x + visible.w : full.x + full.w
        let top = visible.y - full.y > 10 ? visible.y : full.y
        let bottom = (full.y + full.h) - (visible.y + visible.h) > 10 ? visible.y + visible.h : full.y + full.h
        let half = Double(layout.bodyLength) / 2
        func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { lo <= hi ? min(max(v, lo), hi) : (lo + hi) / 2 }
        switch p.edge {
        case .left, .right:
            let center = clamp(visible.y + visible.h * p.alongFraction, visible.y + half, visible.y + visible.h - half)
            let x = p.edge == .right ? right - Double(size.width) + bleed : left - bleed
            return SceneRect(x: x, y: center - Double(size.height) / 2, w: Double(size.width), h: Double(size.height))
        case .top, .bottom:
            let center = clamp(full.x + full.w * p.alongFraction, full.x + half, full.x + full.w - half)
            let y = p.edge == .bottom ? bottom - Double(size.height) + bleed : top - bleed
            return SceneRect(x: center - Double(size.width) / 2, y: y, w: Double(size.width), h: Double(size.height))
        }
    }

    public static func stateWord(_ state: AgentTerminal.State) -> String {
        switch state {
        case .waiting: L10n.t("waiting for you")
        case .working: L10n.t("working")
        case .shell: L10n.t("running a command")
        case .listening: L10n.t("listening")
        case .idle: L10n.t("idle")
        }
    }

    /// While a ring or a project is dragged: the rings it carries and where each ring sits
    /// (its slot), the others making room; `to` is the order to keep on release.
    public static func reorderSlots(_ rings: [Ring], _ reorder: SidebarPointer.Reorder, step: Double)
        -> (carried: Set<Int>, display: [Int], order: [String]?)
    {
        var display = Array(rings.indices)
        let terminals = rings.indices.filter { if case .terminal = rings[$0] { return true } else { return false } }
        if reorder.project {
            let key = String(reorder.id.dropFirst("project:".count))
            let runs = SidebarProjects.runs(rings)
            guard let dragged = runs.first(where: { $0.key == key }), let first = runs.first?.indices.first else {
                return ([], display, nil)
            }
            // It goes past a neighbour once its middle crosses the neighbour's.
            func middle(_ indices: [Int]) -> Double { Double(indices.first! + indices.last!) / 2 }
            let moved = middle(dragged.indices) + reorder.offset / max(step, 1)
            var order = runs.filter { $0.key != key }
            order.insert(dragged, at: order.filter { middle($0.indices) < moved }.count)
            var next = first
            for run in order {
                for (n, index) in run.indices.enumerated() { display[index] = next + n }
                next += run.indices.count
            }
            let ids = order.flatMap { run in run.indices.compactMap { i -> String? in
                if case .terminal(let t) = rings[i] { return t.id } else { return nil } } }
            return (Set(dragged.indices), display, ids)
        }
        guard let from = rings.firstIndex(where: { $0.id == reorder.id }) else { return ([], display, nil) }
        let to = min(max(from + Int((reorder.offset / max(step, 1)).rounded()), terminals.first ?? from), terminals.last ?? from)
        for i in rings.indices where i != from {
            if from < to, i > from, i <= to { display[i] = i - 1 }
            if from > to, i >= to, i < from { display[i] = i + 1 }
        }
        var ids = terminals.compactMap { i -> String? in if case .terminal(let t) = rings[i] { return t.id } else { return nil } }
        if case .terminal(let t) = rings[from], let at = ids.firstIndex(of: t.id) {
            ids.remove(at: at)
            ids.insert(t.id, at: min(max(to - (terminals.first ?? 0), 0), ids.count))
        }
        return ([from], display, ids)
    }

    /// What the corner button under the pointer does, beside it.
    public static func cornerLabel(_ pointer: SidebarPointer, _ inputs: SidebarInputs) -> String? {
        switch pointer.orb {
        case .mark: inputs.preferences.showSessions ? "\(L10n.t("Mark the screen"))  \(inputs.markKeys)" : nil
        case .eye: L10n.t(inputs.preferences.showProjects ? "Hide projects" : "Show projects")
        case .history: [L10n.t("History"), inputs.historyKeys].compactMap { $0 }.joined(separator: "  ")
        case .settings: L10n.t("Settings")
        case .keep: L10n.t(inputs.preferences.visibility == .alwaysShow ? "Kept open · click to let go" : "Keep open")
        case .grip, .resize, nil: nil
        }
    }

    // MARK: The scene

    /// How far a card slides along the bar to stay 8 px inside the screen (0 when it fits);
    /// never so far its tail leaves it. `height`: needed beside a side edge.
    public static func cardShift(_ direction: TailDirection, anchor: CGPoint, width: Double, height: Double?,
                                 frame: SceneRect, screen: SceneRect) -> Double {
        let margin = 8.0, keep = Double(SidebarLayout.cardRadius + SidebarLayout.tailWidth / 2)
        switch direction {
        case .up, .down:
            let left = frame.x + Double(anchor.x) - width / 2
            let fitted = min(max(left, screen.x + margin), screen.x + screen.w - width - margin)
            return min(max(fitted - left, -(width / 2 - keep)), width / 2 - keep)
        case .leading, .trailing:
            guard let height else { return 0 }
            let top = frame.y + Double(anchor.y) - height / 2
            let fitted = min(max(top, screen.y + margin), screen.y + screen.h - height - margin)
            return min(max(fitted - top, -(height / 2 - keep)), height / 2 - keep)
        }
    }

    public static func scene(_ inputs: SidebarInputs, _ pointer: SidebarPointer, cardHeight: Double? = nil) -> SidebarScene {
        let p = inputs.preferences
        let selection = inputs.selection
        let rings = inputs.rings(selection)
        let layout = layout(rings: rings.count, preferences: p, screen: inputs.screen, workArea: inputs.workArea)
        let frame = frame(layout, preferences: p, screen: inputs.screen, workArea: inputs.workArea)
        // Marking folds it even when kept open.
        let expanded = pointer.expanded || (p.visibility == .alwaysShow && !inputs.marking)
        var b = Builder(layout: layout)
        // Marking keeps the bar folded (the session sees to it), it doesn't hide it.
        let hidden = p.visibility == .hidden

        b.body(expanded: expanded, pointer: pointer)
        if !expanded {
            b.folded(queued: inputs.queuedMarks, pending: rings.contains { $0.pending > 0 })
        } else {
            if rings.isEmpty, !inputs.searching, inputs.loaded {
                b.empty()
            }
            // Dragging: the dragged ring (or project) follows the pointer, a little bigger and
            // over the others, which slide to make room (the Mac's).
            let reorder = pointer.reorder.map { (r: $0, slots: reorderSlots(rings, $0, step: Double(layout.step))) }
            var lifted: [SceneShape] = []
            for (i, ring) in rings.enumerated() {
                let start = b.shapes.count
                b.ring(ring, index: i, inputs: inputs, selection: selection, pointer: pointer)
                guard let reorder else { continue }
                let carried = reorder.slots.carried.contains(i)
                let along = carried ? reorder.r.offset : Double(reorder.slots.display[i] - i) * Double(layout.step)
                b.slide(from: start, along: along, at: i, lift: carried)
                if carried {
                    lifted += b.shapes[start...]
                    b.shapes.removeSubrange(start...)
                }
            }
            b.shapes += lifted
            if pointer.reorder == nil { b.hairlines(rings, projects: p.showProjects) }
            // The eye shows with the projects off too: it's how they come back.
            if rings.count > 1, p.showSessions {
                b.eye(inputs: inputs, pointer: pointer)
                if p.showProjects { b.projects(rings, inputs: inputs, pointer: pointer) }
            }
            b.cornerArcs(pointer: pointer)
            b.orbs(inputs: inputs, pointer: pointer)
            if let label = cornerLabel(pointer, inputs), let orb = pointer.orb {
                b.cornerLabel(label, orb: orb)
            }
            b.grip(pointer: pointer)
            b.resize(pointer: pointer)
        }

        let index = pointer.hovered ?? pointer.pinned
        var card: SceneCard?
        if expanded, !pointer.dragging, let index, index < rings.count {
            card = SidebarCards.card(for: rings[index], index: index, layout: layout, inputs: inputs, selection: selection,
                                     pinned: pointer.pinned == index)
            if let c = card {
                card?.shift = cardShift(layout.tailDirection, anchor: CGPoint(x: c.anchor[0], y: c.anchor[1]), width: c.width,
                                        height: cardHeight, frame: frame, screen: inputs.screen)
            }
        }
        let input: [SceneRect] = expanded
            ? [SceneRect(layout.bodyRect(expanded: true).insetBy(dx: -16, dy: -16)), SceneRect(layout.wakeRect)]
                + b.orbRects.map(SceneRect.init) + b.projectRects.map(SceneRect.init)
                + [SceneRect(layout.gripRect), SceneRect(layout.resizeRect)]
            : [SceneRect(layout.wakeRect)]
        let cursor = pointer.resizing || pointer.orb == .resize
            ? (layout.resizeDirection.dx * layout.resizeDirection.dy < 0 ? "resize-nesw" : "resize-nwse")
            : pointer.dragging || pointer.reorder != nil ? "grabbing" : pointer.orb == .grip ? "grab" : pointer.orb != nil ? "pointer" : "default"
        return SidebarScene(frame: frame, expanded: expanded, input: input, shapes: b.shapes, card: card, cursor: cursor, hidden: hidden, marking: p.showSessions)
    }
}

// MARK: Drawing the parts

private struct Builder {
    let layout: SidebarLayout
    var shapes: [SceneShape] = []
    /// The corner buttons shown now, for the pointer.
    var projectRects: [CGRect] = []
    var orbRects: [CGRect] = []

    init(layout: SidebarLayout) { self.layout = layout }

    private var s: Double { Double(layout.scale) }
    private func px(_ v: Double) -> Double { v * s }

    mutating func add(_ shape: SceneShape) { shapes.append(shape) }

    /// The shapes from `start` on, slid `along` the bar (a ring making room, or dragged);
    /// lifted: a little bigger, with a shadow under it.
    mutating func slide(from start: Int, along: Double, at index: Int, lift: Bool) {
        let a = layout.alongPoint(layout.cellAlongCenter(index), out: 0)
        let b = layout.alongPoint(layout.cellAlongCenter(index) + along, out: 0)
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
        let c = layout.cellCenter(index)
        for n in start..<shapes.count {
            shapes[n].x += dx
            shapes[n].y += dy
            if let pivot = shapes[n].pivot { shapes[n].pivot = [pivot[0] + dx, pivot[1] + dy] }
            if lift {
                shapes[n].scale = (shapes[n].scale ?? 1) * 1.12
                shapes[n].pivot = shapes[n].pivot ?? [Double(c.x) + dx, Double(c.y) + dy]
            }
        }
        if lift, start < shapes.count {
            var shade = shape("reorder.shadow", .circle, Double(c.x) + dx, Double(c.y) + dy + 3) {
                $0.r = Double(SidebarLayout.ring) * layout.scale * 0.56
                $0.fill = SidebarLook.ink.opacity(0.01)
                $0.shadow = SceneShadow(color: SidebarLook.ink.opacity(0.5), radius: 8)
            }
            shade.z = shapes[start].z
            shapes.insert(shade, at: start)
        }
    }

    func shape(_ id: String, _ kind: SceneShape.Kind, _ x: Double, _ y: Double, _ edit: (inout SceneShape) -> Void) -> SceneShape {
        var shape = SceneShape(id: id, kind: kind, x: x, y: y)
        edit(&shape)
        return shape
    }

    // The body: a card with four round corners floating a little off the edge (folded,
    // a small pill in Aki's red).
    mutating func body(expanded: Bool, pointer: SidebarPointer) {
        var r = layout.bodyRect(expanded: expanded)
        if layout.card {
            // The card stops short of the curls at both ends (the corner arcs sit there).
            let curl = expanded ? Double(layout.curl) : 6 * s
            if layout.edge.isVertical { r = r.insetBy(dx: 0, dy: curl) } else { r = r.insetBy(dx: curl, dy: 0) }
            // Floats 6 off the edge when open (a hair when folded, so nothing swaps mid-way).
            let float = expanded ? px(6) : 0.01
            switch layout.edge {
            case .bottom: r.size.height -= float
            case .top: r.origin.y += float; r.size.height -= float
            case .left: r.origin.x += float; r.size.width -= float
            case .right: r.size.width -= float
            }
        }
        let radius = min(expanded ? Double(layout.corner) : Double(SidebarLayout.pillDepth) * s / 2, r.width / 2, r.height / 2)
        add(shape("body", .rect, r.minX, r.minY) {
            $0.w = r.width
            $0.h = r.height
            $0.r = radius
            $0.fill = expanded ? SidebarLook.ink : SidebarLook.red
        })
    }

    mutating func folded(queued: Int, pending: Bool) {
        let rect = layout.bodyRect(expanded: false)
        // A sliver of paper inside the pill when marks are waiting.
        if pending {
            let vertical = layout.edge.isVertical
            add(shape("sliver", .rect, rect.midX - (vertical ? 1.5 : px(17)), rect.midY - (vertical ? px(17) : 1.5)) {
                $0.w = vertical ? 3 : px(34)
                $0.h = vertical ? px(34) : 3
                $0.r = 1.5
                $0.fill = SidebarLook.paper
            })
        }
        // Marks saved in the queue: their count on the pill.
        if queued > 0 {
            add(shape("queue", .pill, rect.maxX - 4, rect.minY + 2) {
                $0.anchor = "center"
                $0.spans = [SceneSpan("\(queued)", size: 9, weight: 800, color: SidebarLook.ink)]
                $0.fill = SidebarLook.paper
                $0.stroke = SidebarLook.ink.opacity(0.6)
                $0.lineWidth = 1
                $0.padding = [4, 4, 15]
                $0.z = 3
            })
        }
    }

    mutating func empty() {
        let c = layout.cellCenter(0)
        add(shape("empty", .circle, c.x, c.y) {
            $0.r = Double(SidebarLayout.ring - SidebarLayout.trackStroke) * s / 2
            $0.stroke = SidebarLook.ringTrack
            $0.lineWidth = Double(SidebarLayout.trackStroke) * s
        })
        add(shape("empty.icon", .icon, c.x, c.y) {
            $0.icon = "sparkle"
            $0.size = px(13)
            $0.color = SidebarLook.secondary
        })
    }

    /// The ring's centre: the top of the cell's stack, its labels under it.
    func ringCenter(_ index: Int) -> CGPoint {
        let c = layout.cellCenter(index)
        let ring = SidebarLayout.ring * layout.scale
        let stack = ring + (layout.labeled ? (SidebarLayout.labelGap + SidebarLayout.labelHeight) * layout.scale : 0)
        return CGPoint(x: c.x, y: c.y - stack / 2 + ring / 2)
    }

    mutating func ring(_ ring: Ring, index i: Int, inputs: SidebarInputs, selection: RingSelection, pointer: SidebarPointer) {
        let c = ringCenter(i)
        let id = ring.id
        let hovered = pointer.hovered == i
        let pinned = pointer.pinned == i
        let ringSize = Double(SidebarLayout.ring) * s
        let track = Double(SidebarLayout.trackStroke) * s
        let progress = Double(SidebarLayout.progressStroke) * s
        let inner = ringSize / 2 - track / 2
        var destination = false, flashed = false, launching = false
        if case .terminal(let t) = ring {
            destination = inputs.destination == t.id
            flashed = pointer.flashed.contains(t.id)
            launching = pointer.jumping == t.id
        }
        // Opening it, or marks just in: bigger for a beat, glowing in its colour.
        let scale = launching ? 1.3 : flashed ? 1.22 : hovered ? (destination ? 1.16 : 1.08) : destination ? 1.1 : 1
        let pivot = [Double(c.x), Double(c.y)]
        func scaled(_ shape: SceneShape) -> SceneShape {
            var shape = shape
            shape.scale = scale
            shape.pivot = pivot
            return shape
        }

        // Hovered or pinned: a soft halo behind it (not behind the hidden-sessions button).
        var isHidden = false
        if case .hidden = ring { isHidden = true }
        if hovered || pinned, !isHidden {
            add(scaled(shape(id + ".halo", .circle, c.x, c.y) {
                $0.r = ringSize / 2 + px(6)
                $0.fill = SidebarLook.paper.opacity(0.10)
            }))
        }

        switch ring {
        case .more(let sessions):
            // A drawer, not a session: a quiet dashed outline and the count.
            add(scaled(shape(id + ".track", .circle, c.x, c.y) {
                $0.r = ringSize / 2 - px(4) - px(0.75)
                $0.stroke = SidebarLook.ringTrack
                $0.lineWidth = px(1.5)
                $0.dash = [px(2.5), px(3)]
            }))
            add(scaled(shape(id + ".count", .text, c.x - ringSize / 2, c.y - ringSize / 2) {
                $0.w = ringSize
                $0.h = ringSize
                $0.align = "center"
                $0.spans = [SceneSpan("+\(sessions.count)", size: px(12), weight: 600,
                                      color: hovered || pinned ? SidebarLook.paper : SidebarLook.secondary, mono: true)]
            }))
            label(i, [[SceneSpan(L10n.t("more terminals"), size: Double(SidebarLayout.labelFont) * s, weight: 600, color: SidebarLook.secondary)]])
            let pending = sessions.reduce(0) { $0 + $1.pending }
            if pending > 0 { toDo(pending, id: id, c: c, scaled: scaled) }
        case .searching:
            add(scaled(shape(id + ".track", .arc, c.x, c.y) {
                $0.r = ringSize / 2 - px(4)
                $0.from = 0
                $0.to = 252
                $0.stroke = SidebarLook.secondary
                $0.lineWidth = px(1.5)
                $0.dash = [px(2.5), px(3)]
                $0.motion = .spin(1.2)
            }))
            label(i, [[SceneSpan(L10n.t("looking…"), size: Double(SidebarLayout.labelFont) * s, weight: 600, color: SidebarLook.secondary)]])
        case .usage(let limits):
            let metric = UsageRings.main(inputs.preferences.usageRing(for: limits.agent), of: limits)
            let shown = UsageRings.value(metric, of: limits, now: inputs.now) ?? 0
            add(scaled(shape(id + ".track", .circle, c.x, c.y) {
                $0.r = inner
                $0.stroke = SidebarLook.ringTrack
                $0.lineWidth = track
            }))
            let share = Double(min(max(shown, 0), 100)) / 100
            if share > 0 {
                add(scaled(shape(id + ".arc", .arc, c.x, c.y) {
                    $0.r = inner
                    $0.from = -90
                    $0.to = -90 + share * 360
                    $0.stroke = SidebarLook.band(metric, shown)
                    $0.lineWidth = progress
                }))
            }
            let active = inputs.headlessBusy.contains(limits.agent)
                || inputs.terminals.contains { $0.agent == limits.agent && $0.state == .working }
            add(scaled(shape(id + ".glyph", .glyph, c.x, c.y) {
                $0.agent = limits.agent.rawValue
                $0.size = Double(SidebarLayout.glyph) * s * 0.85
                $0.color = active ? SidebarLook.working(limits.agent) : SidebarLook.paper.opacity(0.85)
                if active { $0.motion = .spin(4) }
            }))
            if inputs.preferences.ringMode == .terminals {
                let big = UsageRings.value(metric, of: limits, now: inputs.now)
                let small = UsageRings.line(inputs.preferences.usageLine(for: limits.agent), of: limits, now: inputs.now)
                label(i, [
                    [SceneSpan(big.map { "\($0)%" } ?? "–", size: Double(SidebarLayout.labelFont + 1) * s, weight: 800,
                               color: SidebarLook.band(metric, big ?? 0), mono: true)],
                    [SceneSpan(small?.text ?? metric.short, size: px(7.5), weight: 700, color: small?.color ?? SidebarLook.secondary,
                               tracking: px(0.4), mono: true)],
                ], spacing: 0)
            }
        case .terminal(let t):
            if flashed || launching {
                let hue = selection.number(of: t.id).map { SidebarLook.hue(number: $0) } ?? SidebarLook.hue(for: t.id)
                add(scaled(shape(id + ".glow", .circle, c.x, c.y) {
                    // A glow around the ring's edge (the Mac's coloured shadow), its middle dark.
                    $0.r = ringSize / 2 - track / 2
                    $0.stroke = hue.opacity(0.9)
                    $0.lineWidth = track
                    $0.shadow = SceneShadow(color: hue.opacity(0.9), radius: launching ? 16 : 10)
                    // Over the bar's body, under the ring (the Mac's coloured shadow).
                    $0.z = 0
                }))
            }
            terminalRing(t, id: id, c: c, inner: inner, track: track, progress: progress, scaled: scaled)
            // Counting down to the send: an arc that runs out around the ring.
            if let wait = inputs.deliverAt[t.id] {
                add(scaled(shape(id + ".countdown", .arc, c.x, c.y) {
                    $0.r = ringSize / 2 + px(10)
                    $0.from = -90
                    $0.to = 270
                    $0.stroke = SidebarLook.paper
                    $0.lineWidth = px(2.5)
                    $0.motion = .drain(wait.start, wait.end)
                }))
            }
            // The agent finished every mark: a ✓ pops on the ring.
            if pointer.finished.contains(t.id) {
                add(shape(id + ".finished", .icon, c.x, c.y) {
                    $0.icon = "checkmark.done"
                    $0.size = px(18) * 1.15
                    $0.motion = .pop
                    $0.z = 3
                })
            }
            // "Opening…": a pill beside it, away from the screen's edge.
            if launching {
                let hue = selection.number(of: t.id).map { SidebarLook.hue(number: $0) } ?? SidebarLook.hue(for: t.id)
                let cell = layout.cellCenter(i)
                let away = Double(layout.depth) / 2 + px(26)
                add(shape(id + ".opening", .pill, cell.x - layout.towardEdge.dx * away, cell.y - layout.towardEdge.dy * away) {
                    $0.anchor = "center"
                    $0.icon = "dot"
                    $0.color = hue
                    $0.size = px(6)
                    $0.spans = [SceneSpan(L10n.t("Opening…"), size: px(11), weight: 600, color: SidebarLook.paper)]
                    $0.fill = SidebarLook.ink
                    $0.stroke = hue.opacity(0.8)
                    $0.lineWidth = 1
                    $0.shadow = SceneShadow(color: hue.opacity(0.5), radius: 8)
                    $0.padding = [px(4), px(8), px(19)]
                    $0.spacing = px(5)
                    $0.z = 10
                })
            }
            if t.pending > 0 { toDo(t.pending, id: id, c: c, scaled: scaled) }
            let number = selection.number(of: t.id).map { "\($0) " } ?? ""
            let size = Double(SidebarLayout.labelFont) * s
            let nameColor = destination || hovered ? SidebarLook.paper : SidebarLook.secondary
            let stateColor = t.state == .waiting ? SidebarLook.red : t.state == .idle ? SidebarLook.secondary.opacity(0.7) : SidebarLook.secondary
            label(i, [
                [SceneSpan(number, size: size, weight: 800, color: SidebarLook.paper, mono: true),
                 SceneSpan(t.name, size: size, weight: destination ? 800 : 700, color: nameColor)],
                [SceneSpan(SidebarComposer.stateWord(t.state).uppercased(), size: px(7.5), weight: 700, color: stateColor, tracking: px(0.4))],
            ])
            if destination { destinationFrame(i, id: id) }
        case .agent(let group):
            add(scaled(shape(id + ".track", .circle, c.x, c.y) {
                $0.r = inner
                $0.stroke = SidebarLook.ringTrack
                $0.lineWidth = track
            }))
            stateRim(id: id, c: c, inner: inner, progress: progress, agent: group.agent, waiting: false,
                     working: group.sessions.contains { $0.working }, pending: group.pending,
                     listening: group.sessions.contains { $0.listening }, scaled: scaled)
            add(scaled(shape(id + ".glyph", .glyph, c.x, c.y) {
                $0.agent = group.agent.rawValue
                $0.size = Double(SidebarLayout.glyph) * s
                $0.color = SidebarLook.paper
                $0.opacity = group.sessions.isEmpty && group.hidden.isEmpty ? 0.35 : 1
            }))
            if group.pending > 0 { toDo(group.pending, id: id, c: c, scaled: scaled) }
        case .hidden(let sessions):
            label(i, [[SceneSpan(L10n.t("hidden sessions, short"), size: Double(SidebarLayout.labelFont) * s, weight: 600, color: SidebarLook.secondary)]])
            add(shape(id + ".pill", .pill, c.x, c.y) {
                $0.anchor = "center"
                $0.icon = "eye.slash"
                $0.color = hovered || pinned ? SidebarLook.paper : SidebarLook.secondary
                $0.spans = [SceneSpan("\(sessions.count)", size: px(11), weight: 700, color: hovered || pinned ? SidebarLook.paper : SidebarLook.secondary, mono: true)]
                $0.fill = SidebarLook.paper.opacity(hovered || pinned ? 0.16 : 0.08)
                $0.stroke = SidebarLook.ringTrack
                $0.lineWidth = 1
                $0.padding = [px(8), px(8), px(22)]
                $0.spacing = px(4)
                $0.size = px(10)
            })
        }
        // A card opened by a click: a thin rim says which ring it belongs to.
        if pinned, !destination, !isHidden {
            add(scaled(shape(id + ".pinned", .circle, c.x, c.y) {
                $0.r = ringSize / 2 + px(6) - 0.5
                $0.stroke = SidebarLook.paper.opacity(0.4)
                $0.lineWidth = 1
            }))
        }
    }

    private mutating func terminalRing(_ t: AgentTerminal, id: String, c: CGPoint, inner: Double, track: Double, progress: Double,
                                       scaled: (SceneShape) -> SceneShape) {
        add(scaled(shape(id + ".track", .circle, c.x, c.y) {
            $0.r = inner
            $0.stroke = SidebarLook.ringTrack
            $0.lineWidth = track
        }))
        stateRim(id: id, c: c, inner: inner, progress: progress, agent: t.agent, waiting: t.state == .waiting,
                 working: t.state == .working || t.state == .shell, pending: t.pending, listening: t.state == .listening, scaled: scaled)
        add(scaled(shape(id + ".glyph", .glyph, c.x, c.y) {
            $0.agent = t.agent.rawValue
            $0.size = Double(SidebarLayout.glyph) * s
            $0.color = SidebarLook.paper
        }))
        // Where it runs, by that app's icon at the ring's foot.
        if t.orcaHandle != nil {
            let half = Double(SidebarLayout.ring) * s / 2
            add(scaled(shape(id + ".app", .app, c.x - half + px(7.5) - px(3), c.y + half - px(7.5) + px(3)) {
                $0.app = "orca"
                $0.size = px(15)
                $0.shadow = SceneShadow(color: SidebarLook.black.opacity(0.45), radius: px(1.5))
            }))
        }
    }

    /// The ring is the state: red breathing when it waits for you, an arc turning slowly in
    /// the agent's colour while it works, a plain rim with marks to do, quiet otherwise.
    private mutating func stateRim(id: String, c: CGPoint, inner: Double, progress: Double, agent: AgentSession.Agent,
                                   waiting: Bool, working: Bool, pending: Int, listening: Bool,
                                   scaled: (SceneShape) -> SceneShape) {
        if waiting {
            add(scaled(shape(id + ".state", .circle, c.x, c.y) {
                $0.r = inner
                $0.stroke = SidebarLook.red
                $0.lineWidth = progress + 1
                $0.motion = .breathe(low: 0.45, high: 1, period: 2.8)
            }))
        } else if working {
            add(scaled(shape(id + ".state", .arc, c.x, c.y) {
                $0.r = inner
                $0.from = -90
                $0.to = -90 + 0.28 * 360
                $0.stroke = SidebarLook.working(agent)
                $0.lineWidth = progress
                $0.motion = .spin(5)
                $0.shadow = SceneShadow(color: SidebarLook.working(agent).opacity(0.6), radius: px(3))
            }))
        } else if pending > 0 {
            add(scaled(shape(id + ".state", .circle, c.x, c.y) {
                $0.r = inner
                $0.stroke = SidebarLook.paper.opacity(0.75)
                $0.lineWidth = progress
            }))
        } else if listening {
            add(scaled(shape(id + ".state", .circle, c.x, c.y) {
                $0.r = inner
                $0.stroke = SidebarLook.paper
                $0.lineWidth = progress
                $0.motion = .breathe(low: 0.2, high: 0.7, period: 1.8)
            }))
        }
    }

    /// "1 to do": your requests this AI hasn't finished yet, over the ring's top right.
    private mutating func toDo(_ count: Int, id: String, c: CGPoint, scaled: (SceneShape) -> SceneShape) {
        let half = Double(SidebarLayout.ring) * s / 2
        add(scaled(shape(id + ".todo", .pill, c.x + half + px(14), c.y - half - px(6)) {
            $0.anchor = "topRight"
            $0.icon = "aki.mark"
            $0.size = px(9)
            $0.spans = [SceneSpan("\(count) " + L10n.t("to do"), size: px(8.5), weight: 700, color: SidebarLook.paper, mono: true)]
            $0.fill = SidebarLook.ink
            $0.stroke = SidebarLook.paper.opacity(0.3)
            $0.lineWidth = 1
            $0.padding = [px(3), px(5), px(15)]
            $0.spacing = px(2.5)
            $0.z = 2
        }))
    }

    /// Two lines under a ring.
    private mutating func label(_ i: Int, _ lines: [[SceneSpan]], spacing: Double = 1) {
        let c = ringCenter(i)
        let width = Double(SidebarLayout.ring + 22) * s
        let height = Double(SidebarLayout.labelHeight) * s
        let top = c.y + Double(SidebarLayout.ring) * s / 2 + Double(SidebarLayout.labelGap) * s
        let lineHeight = (height - spacing * s) / Double(max(lines.count, 1))
        for (n, line) in lines.enumerated() {
            add(shape("ring\(i).label\(n)", .text, c.x - width / 2, top + Double(n) * (lineHeight + spacing * s)) {
                $0.w = width
                $0.h = lineHeight
                $0.align = "center"
                $0.spans = line
            })
        }
    }

    /// The destination: the whole cell framed in paper, "DESTINATION" and Aki's pin on top.
    private mutating func destinationFrame(_ i: Int, id: String) {
        let c = layout.cellCenter(i)
        let ring = Double(SidebarLayout.ring) * s
        let width = Double(SidebarLayout.ring + 22) * s
        let stack = ring + Double(SidebarLayout.labelGap + SidebarLayout.labelHeight) * s
        let w = max(ring, width) + px(10), h = (layout.labeled ? stack : ring) + px(10)
        add(shape(id + ".destination", .rect, c.x - w / 2, c.y - h / 2) {
            $0.w = w
            $0.h = h
            $0.r = px(12)
            $0.stroke = SidebarLook.paper.opacity(0.9)
            $0.lineWidth = px(1.5)
        })
        add(shape(id + ".destination.tag", .pill, c.x, c.y - h / 2 - px(11) + px(6.5)) {
            $0.anchor = "center"
            $0.icon = "aki.mark"
            $0.size = px(10)
            $0.spans = [SceneSpan(L10n.t("destination").uppercased(), size: px(7.5), weight: 800, color: SidebarLook.ink, tracking: px(0.5))]
            $0.fill = SidebarLook.paper
            $0.padding = [px(3), px(6), px(13)]
            $0.spacing = px(3)
            $0.z = 2
        })
    }

    /// Hairlines between project groups, and between the sessions and the limits.
    mutating func hairlines(_ rings: [Ring], projects: Bool) {
        var cuts: [Int] = []
        if let first = rings.firstIndex(where: { if case .usage = $0 { return true } else { return false } }), first > 0 { cuts.append(first) }
        if projects {
            let runs = SidebarProjects.runs(rings)
            if runs.count > 1 { cuts += runs.dropFirst().map { $0.indices[0] } }
        }
        for cut in Set(cuts) {
            let along = (layout.cellAlongCenter(cut - 1) + layout.cellAlongCenter(cut)) / 2
            let m = layout.midPoint(along)
            let vertical = layout.edge.isVertical
            let w = vertical ? px(26) : 1.5, h = vertical ? 1.5 : px(26)
            add(shape("hairline\(cut)", .rect, m.x - w / 2, m.y - h / 2) {
                $0.w = w
                $0.h = h
                $0.r = 0.75
                $0.fill = SidebarLook.paper.opacity(0.18)
            })
        }
    }

    /// The eye over the bar's start: projects' names on or off.
    mutating func eye(inputs: SidebarInputs, pointer: SidebarPointer) {
        let eyeAlong = layout.cellAlongCenter(0) - 40 * layout.scale
        let eye = layout.alongPoint(eyeAlong, out: 30 * layout.scale)
        let lit = pointer.orb == .eye
        add(shape("eye", .circle, eye.x, eye.y) {
            $0.r = px(10)
            $0.fill = SidebarLook.ink.opacity(0.9)
            $0.stroke = inputs.preferences.showProjects || lit ? SidebarLook.red : SidebarLook.paper.opacity(0.2)
            $0.lineWidth = 1
            $0.scale = lit ? 1.1 : 1
        })
        add(shape("eye.icon", .icon, eye.x, eye.y) {
            $0.icon = inputs.preferences.showProjects ? "eye" : "eye.slash"
            $0.size = px(9)
            $0.color = SidebarLook.paper.opacity(lit ? 1 : 0.75)
            $0.scale = lit ? 1.1 : 1
        })
        orbRects.append(CGRect(x: eye.x - px(12), y: eye.y - px(12), width: px(24), height: px(24)))
    }

    /// A name over each project's rings.
    mutating func projects(_ rings: [Ring], inputs: SidebarInputs, pointer: SidebarPointer) {
        let runs = SidebarProjects.runs(rings)
        guard runs.count > 1 else { return }
        // A ring dragged: the names step aside; a project dragged: only its name, carried along.
        if let reorder = pointer.reorder, !reorder.project { return }
        let labels = runs.map { run in
            SidebarProjects.label(run.key, given: inputs.preferences.projectNames,
                                  worktree: inputs.terminals.first { SidebarProjects.key(of: $0) == run.key }?.worktree)
        }
        let spots = SidebarProjects.spots(runs.enumerated().map { (first: $0.element.indices.first!, last: $0.element.indices.last!, label: labels[$0.offset]) }, layout: layout)
        // Each project its own colour, in the order the projects appear among all the
        // sessions shown (those in "+N" too).
        var order: [String] = []
        for t in inputs.selection.visible where !order.contains(SidebarProjects.key(of: t)) { order.append(SidebarProjects.key(of: t)) }
        for (n, run) in runs.enumerated() {
            var at = layout.alongPoint(spots[n].center, out: 30 * layout.scale)
            let hue = order.firstIndex(of: run.key).map { SidebarLook.sessionHues[$0 % SidebarLook.sessionHues.count] }
                ?? SidebarLook.white.opacity(0.6)
            // (Its name can be taken: it carries the project's sessions.)
            let half = spots[n].width / 2, thick = 11 * layout.scale
            projectRects.append(layout.edge.isVertical ? CGRect(x: at.x - thick, y: at.y - half, width: thick * 2, height: half * 2)
                : CGRect(x: at.x - half, y: at.y - thick, width: half * 2, height: thick * 2))
            if let reorder = pointer.reorder {
                guard reorder.id == "project:" + run.key else { continue }
                let moved = layout.alongPoint(spots[n].center + reorder.offset, out: 30 * layout.scale)
                at = moved
            }
            add(shape("project." + run.key, .pill, at.x, at.y) {
                $0.anchor = "center"
                $0.icon = "dot"
                $0.color = hue
                $0.size = px(6)
                $0.spans = [SceneSpan(labels[n], size: px(11), weight: 800, color: SidebarLook.paper.opacity(0.85), tracking: 0.6)]
                $0.fill = SidebarLook.ink.opacity(0.9)
                $0.stroke = hue
                $0.lineWidth = 1
                $0.padding = [px(8), px(8), px(20)]
                $0.spacing = px(4)
                // Fits its name, never wider than its sessions.
                $0.maxW = max(Double(spots[n].width), px(30))
            })
        }
    }

    /// At rest each corner shows a quarter arc hugging it: there's a button there. Lit
    /// red while the pointer is on the bar; at the end the pointer is at, thicker.
    mutating func cornerArcs(pointer: SidebarPointer) {
        guard layout.card else { return }
        let lit = pointer.inside || pointer.hovered != nil || pointer.cornerEnd != nil
        for start in [true, false] {
            for outer in [true, false] {
                let corner = layout.cardCorner(start: start, outer: outer)
                let here = pointer.cornerEnd == (start ? 0 : 1)
                // The quarter facing away from the card's middle (degrees, y down).
                let back = layout.backAlong, toward = layout.towardEdge
                let a: Double = start ? 1 : -1, d: Double = outer ? -1 : 1
                let dx = Double(back.dx) * a + Double(toward.dx) * d, dy = Double(back.dy) * a + Double(toward.dy) * d
                let from: Double = switch (dx > 0, dy > 0) {
                case (true, true): 0
                case (false, true): 90
                case (false, false): 180
                case (true, false): 270
                }
                add(shape("corner\(start ? 0 : 1)\(outer ? 0 : 1)", .arc, corner.center.x, corner.center.y) {
                    $0.r = Double(corner.radius) + px(here ? 7 : 5)
                    $0.from = from
                    $0.to = from + 90
                    $0.stroke = lit ? SidebarLook.red : SidebarLook.ink
                    $0.lineWidth = px(here ? 5 : 3)
                })
            }
        }
    }

    /// The four corner buttons: at the start Mark (away from the edge) and History, at
    /// the end Keep open (away from the edge) and Settings. Each end's two show while the
    /// pointer is at that end.
    mutating func orbs(inputs: SidebarInputs, pointer: SidebarPointer) {
        let kept = inputs.preferences.visibility == .alwaysShow
        if pointer.cornerEnd == 0 || !layout.card {
            if inputs.preferences.showSessions {
                orb("orb.mark", layout.markOrbCenter, icon: "viewfinder", hovered: pointer.orb == .mark)
            }
            if layout.card { orb("orb.history", layout.historyOrbCenter, icon: "history", hovered: pointer.orb == .history) }
        }
        if pointer.cornerEnd == 1 || !layout.card {
            if layout.card { pin(layout.hideOrbCenter, pinned: kept, hovered: pointer.orb == .keep) }
            orb("orb.settings", layout.orbCenter, icon: "gear", hovered: pointer.orb == .settings)
        }
    }

    private mutating func orb(_ id: String, _ c: CGPoint, icon: String, hovered: Bool) {
        let k = Double(layout.scale)
        add(shape(id, .circle, c.x, c.y) {
            $0.r = 18 * k
            $0.fill = hovered ? SidebarLook.red : SidebarLook.ink.opacity(0.92)
            $0.stroke = SidebarLook.paper.opacity(hovered ? 0.35 : 0.18)
            $0.lineWidth = 1
            $0.scale = hovered ? 1.18 : 1
            $0.shadow = hovered ? SceneShadow(color: SidebarLook.red.opacity(0.8), radius: 9) : nil
            $0.z = 6
        })
        add(shape(id + ".icon", .icon, c.x, c.y) {
            $0.icon = icon
            $0.size = 17 * k
            $0.color = SidebarLook.paper.opacity(hovered ? 1 : 0.85)
            $0.scale = hovered ? 1.18 : 1
            $0.pivot = [Double(c.x), Double(c.y)]
            $0.z = 6
        })
        orbRects.append(layout.cornerRect(c))
    }

    /// Keep open. Pinned: the pin stands up, filled, on Aki's red. Loose: it lies tilted
    /// and hollow on the bar's colour, a dashed rim. Under the pointer it previews the click.
    private mutating func pin(_ c: CGPoint, pinned: Bool, hovered: Bool) {
        let k = Double(layout.scale)
        add(shape("orb.keep", .circle, c.x, c.y) {
            $0.r = 18 * k
            $0.fill = pinned ? SidebarLook.red : SidebarLook.ink.opacity(0.92)
            $0.stroke = pinned ? nil : SidebarLook.paper.opacity(hovered ? 0.5 : 0.22)
            $0.lineWidth = 1.2
            $0.dash = pinned ? nil : [3, 3]
            $0.scale = hovered ? 1.15 : 1
            $0.shadow = pinned ? SceneShadow(color: SidebarLook.red.opacity(0.55), radius: 8) : nil
            $0.z = 6
        })
        add(shape("orb.keep.icon", .icon, c.x, c.y) {
            $0.icon = hovered ? (pinned ? "pin.slash" : "pin.fill") : (pinned ? "pin.fill" : "pin")
            $0.size = 16 * k
            $0.color = pinned ? SidebarLook.paper : SidebarLook.paper.opacity(hovered ? 1 : 0.7)
            $0.rotate = pinned || hovered ? 0 : 45
            $0.scale = hovered ? 1.15 : 1
            $0.pivot = [Double(c.x), Double(c.y)]
            $0.z = 6
        })
        orbRects.append(layout.cornerRect(c))
    }

    /// What a corner button does, beside it, out past the end of the bar.
    mutating func cornerLabel(_ text: String, orb: SidebarPointer.Orb) {
        let c: CGPoint = switch orb {
        case .mark: layout.markOrbCenter
        case .history: layout.historyOrbCenter
        case .keep: layout.hideOrbCenter
        case .settings: layout.orbCenter
        case .eye: layout.alongPoint(layout.cellAlongCenter(0) - 40 * layout.scale, out: 30 * layout.scale)
        case .grip, .resize: .zero
        }
        let vertical = layout.edge.isVertical
        let leftSide = c.x < layout.panelSize.width / 2
        let x = vertical ? c.x - Double(layout.towardEdge.dx) * px(40) : c.x + (leftSide ? -1 : 1) * px(24)
        add(shape("orb.label", .pill, x, c.y) {
            $0.anchor = vertical ? "center" : (leftSide ? "right" : "left")
            $0.spans = [SceneSpan(text, size: 10.5, weight: 600, color: SidebarLook.paper)]
            $0.fill = SidebarLook.ink.opacity(0.92)
            $0.stroke = SidebarLook.paper.opacity(0.18)
            $0.lineWidth = 1
            $0.padding = [8, 8, 22]
            $0.shadow = SceneShadow(color: SidebarLook.black.opacity(0.4), radius: 6, y: 2)
            $0.z = 20
        })
    }

    /// The drag handle: dots along the bar's far side; under the pointer it rises out of it.
    mutating func grip(pointer: SidebarPointer) {
        let hovered = pointer.orb == .grip || pointer.dragging
        let lift = hovered ? px(14) : 0
        let g = layout.gripCenter
        let c = CGPoint(x: g.x - layout.towardEdge.dx * lift, y: g.y - layout.towardEdge.dy * lift)
        let vertical = layout.edge.isVertical
        let dot = px(3.4) * (hovered ? 1.2 : 1)
        let cols = vertical ? 2 : 3, rows = vertical ? 3 : 2
        let gx = px(4.5) + dot, gy = px(4) + dot
        if hovered {
            let w = Double(cols - 1) * gx + dot + px(18), h = Double(rows - 1) * gy + dot + px(12)
            add(shape("grip.back", .rect, c.x - w / 2, c.y - h / 2) {
                $0.w = w
                $0.h = h
                $0.r = min(w, h) / 2
                $0.fill = SidebarLook.ink
                $0.stroke = SidebarLook.paper.opacity(0.35)
                $0.lineWidth = 1
                $0.shadow = SceneShadow(color: SidebarLook.black.opacity(0.5), radius: 6, y: 2)
            })
        }
        for row in 0..<rows {
            for col in 0..<cols {
                let x = c.x + (Double(col) - Double(cols - 1) / 2) * gx
                let y = c.y + (Double(row) - Double(rows - 1) / 2) * gy
                add(shape("grip\(row)\(col)", .circle, x, y) {
                    $0.r = dot / 2
                    $0.fill = SidebarLook.paper.opacity(hovered ? 1 : 0.5)
                })
            }
        }
    }

    /// Size, like a window: a handle in the far corner, shown with the pointer on the bar.
    mutating func resize(pointer: SidebarPointer) {
        let shown = pointer.inside || pointer.resizing || pointer.orb == .resize
        guard shown else { return }
        let lit = pointer.orb == .resize || pointer.resizing
        let c = layout.resizeCenter
        add(shape("resize", .circle, c.x, c.y) {
            $0.r = px(11)
            $0.fill = lit ? SidebarLook.paper : SidebarLook.night2
            $0.stroke = lit ? nil : SidebarLook.nightLine
            $0.lineWidth = 1
            $0.scale = lit ? 1.1 : 1
            $0.shadow = SceneShadow(color: SidebarLook.black.opacity(0.35), radius: 3, y: 1)
        })
        add(shape("resize.icon", .icon, c.x, c.y) {
            $0.icon = layout.resizeDirection.dx * layout.resizeDirection.dy < 0 ? "resize.nesw" : "resize.nwse"
            $0.size = px(11)
            $0.color = lit ? SidebarLook.ink : SidebarLook.paper
            $0.scale = lit ? 1.1 : 1
            $0.pivot = [Double(c.x), Double(c.y)]
        })
    }
}
