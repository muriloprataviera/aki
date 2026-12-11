import Foundation

/// The sidebar as a system without SwiftUI draws it: shapes, texts and icons at their
/// places in the panel (origin top-left, y down), worked out entirely here. A shell
/// draws each kind of shape and nothing else: what the bar shows, where and in which
/// colour is decided once, for every system.
public struct SidebarScene: Codable, Equatable, Sendable {
    /// The panel on the screen (screen coordinates, y down).
    public var frame: SceneRect
    public var expanded: Bool
    /// Where the pointer counts (the rest of the panel lets clicks through), panel coordinates.
    public var input: [SceneRect]
    public var shapes: [SceneShape]
    /// The hovered or pinned ring's card.
    public var card: SceneCard?
    /// The pointer's look over the bar: "default", "pointer", "grab", "grabbing",
    /// "resize-nwse", "resize-nesw".
    public var cursor: String
    /// Hidden altogether (Settings → Show → Hidden, or while marking).
    public var hidden: Bool
    /// Marking is on ("Only my week" turns it off, its shortcut included).
    public var marking: Bool
    /// The top bar pin's menu (SidebarSession.pinMenu).
    public var pinMenu: [SidebarMenuItem]?
    /// The sessions in the bar's order with their number and colour, for marking: a mark
    /// takes its ring's colour, and Tab walks them as the rings go.
    public var sessions: [SceneSession]?

    public init(frame: SceneRect, expanded: Bool, input: [SceneRect], shapes: [SceneShape], card: SceneCard?,
                cursor: String = "default", hidden: Bool = false, marking: Bool = true) {
        self.frame = frame
        self.expanded = expanded
        self.input = input
        self.shapes = shapes
        self.card = card
        self.cursor = cursor
        self.hidden = hidden
        self.marking = marking
    }
}

public struct SceneRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }

    public init(_ r: CGRect) { self.init(x: r.minX, y: r.minY, w: r.width, h: r.height) }
}

/// One run of text in one style.
public struct SceneSpan: Codable, Equatable, Sendable {
    public var text: String
    public var size: Double
    /// 400 regular, 600 semibold, 700 bold, 800 heavy.
    public var weight: Int
    public var color: RGBA
    /// Extra space between letters (points).
    public var tracking: Double?
    /// Figures of one width (counts that change).
    public var mono: Bool?

    public init(_ text: String, size: Double, weight: Int = 400, color: RGBA, tracking: Double? = nil, mono: Bool? = nil) {
        self.text = text
        self.size = size
        self.weight = weight
        self.color = color
        self.tracking = tracking
        self.mono = mono
    }
}

/// What moves by itself (the shell runs it; nothing is sent per frame).
public struct SceneMotion: Codable, Equatable, Sendable {
    /// One full turn every `spin` seconds, around the shape's pivot.
    public var spin: Double?
    /// Opacity from `high` to `low` and back over `period` seconds.
    public var breathe: [Double]?
    /// An arc running out between two times (seconds since 1970): full at the first, gone
    /// at the second (the wait before marks go by themselves).
    public var drain: [Double]?
    /// Comes in growing from small with a bounce (a ✓ popping on a ring).
    public var pop: Bool?

    public static func spin(_ period: Double) -> SceneMotion { SceneMotion(spin: period, breathe: nil) }
    public static func drain(_ start: Date, _ end: Date) -> SceneMotion {
        SceneMotion(drain: [start.timeIntervalSince1970, end.timeIntervalSince1970])
    }
    public static let pop = SceneMotion(pop: true)
    public static func breathe(low: Double, high: Double, period: Double) -> SceneMotion {
        SceneMotion(spin: nil, breathe: [low, high, period])
    }
}

public struct SceneShadow: Codable, Equatable, Sendable {
    public var color: RGBA
    public var radius: Double
    public var y: Double?
}

public struct SceneShape: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// A circle at (x, y), radius `r`: filled and/or stroked (`dash` for a dashed rim).
        case circle
        /// Part of a circle's rim, from `from` to `to` degrees (0 at three o'clock, clockwise).
        case arc
        /// A box at (x, y), w × h, corner radius `r`.
        case rect
        /// Text (`spans`) in the box at (x, y), w × h, aligned by `align`, cut with "…".
        case text
        /// An agent's mark (`agent`), `size` wide, centred on (x, y).
        case glyph
        /// One of Aki's icons (`icon`), `size` wide, centred on (x, y).
        case icon
        /// A capsule sized to its contents (an icon, then `spans`), placed by `anchor`
        /// at (x, y): "center", "top", "topRight", "right", "left".
        case pill
        /// An app's icon (`app`: "orca", "terminal"…), `size` wide, centred on (x, y).
        case app
    }

    public var id: String
    public var kind: Kind
    public var x: Double
    public var y: Double
    public var w: Double?
    /// A capsule's widest: it fits its text up to this, then cuts it.
    public var maxW: Double?
    public var h: Double?
    public var r: Double?
    public var from: Double?
    public var to: Double?
    public var fill: RGBA?
    public var stroke: RGBA?
    public var lineWidth: Double?
    public var dash: [Double]?
    public var spans: [SceneSpan]?
    public var align: String?
    public var anchor: String?
    public var size: Double?
    public var agent: String?
    public var icon: String?
    public var app: String?
    /// The colour of an icon or glyph (a pill's icon too).
    public var color: RGBA?
    public var opacity: Double?
    /// Scale and rotation (degrees) about `pivot` (default: the shape's centre).
    public var scale: Double?
    public var rotate: Double?
    public var pivot: [Double]?
    public var motion: SceneMotion?
    public var shadow: SceneShadow?
    /// A pill's padding (leading, trailing), its height and the gap after its icon.
    public var padding: [Double]?
    public var spacing: Double?
    /// Drawn over the others with a higher `z`.
    public var z: Int?

    public init(id: String, kind: Kind, x: Double, y: Double) {
        self.id = id
        self.kind = kind
        self.x = x
        self.y = y
    }
}

/// A ring's card: blocks stacked top to bottom, `width` wide, its tail's tip at
/// `anchor` (panel coordinates), hanging toward `side`.
public struct SceneCard: Codable, Equatable, Sendable {
    public var id: String
    public var anchor: [Double]
    /// Where the card sits from the bar: "up", "down", "left", "right".
    public var side: String
    public var width: Double
    public var blocks: [CardBlock]
    /// Pinned (clicked): it stays until a click elsewhere.
    public var pinned: Bool
    /// The card's own measures: padding, corner, the tail (across, out) and the gap
    /// between the blocks, its fill and its rim. A shell draws them as given.
    public var padding: Double = Double(SidebarLayout.cardPadding)
    public var radius: Double = Double(SidebarLayout.cardRadius)
    public var tail: [Double] = [Double(SidebarLayout.tailWidth), Double(SidebarLayout.tailLength)]
    public var spacing: Double = 7.5
    public var fill: RGBA = SidebarLook.ink.opacity(0.97)
    public var rim: RGBA = SidebarLook.nightLine.opacity(0)
    /// The highest it gets; past it, the blocks at the end are left out (nil: never cut).
    public var maxHeight: Double?
    /// How far the card is slid along the bar to stay on the screen (its tail stays at `anchor`).
    public var shift: Double = 0
    public var style = CardStyle()
}

public struct CardBlock: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// The agent's badge, a title and lines under it.
        case header
        /// A thin line across.
        case hairline
        /// A dot of `color`, `spans`, and `trailing` at the right.
        case row
        /// Text over several lines (at most `lines`).
        case paragraph
        /// A section's small title.
        case title
        /// A button across the card; a click does `action`.
        case button
        /// A row you can click (a session in a list): a dot, the spans, the trailing text.
        case item
        /// A bar `value` full (0–1), in `color`.
        case bar
        /// A line you can click: an icon, the spans, a key at the right; does `action`.
        case action
        /// A share in a line: `spans` (the name, a fixed column), a thin bar `value` full,
        /// `trailing` (the percent, a fixed column), `detail` (a fixed column).
        case meter
        /// Small bars (`values`, the last in Aki's red), each with its `labels` letter
        /// under it when given; `value` is their height.
        case chart
        /// Figures three to a row: `figures` (big value, what it is under it).
        case figures
        /// Marks already with the agent, in one box: `icon` and `spans` with
        /// `trailingIcon`, then `lines` (each a comment with a dot of `color`); the box
        /// brightens under the pointer and its comments with it; `action` on a click.
        case queue
    }

    public var kind: Kind
    public var spans: [SceneSpan]?
    public var lines: [[SceneSpan]]?
    public var trailing: [SceneSpan]?
    public var detail: [SceneSpan]?
    public var values: [Double]?
    public var labels: [String]?
    public var figures: [[String]]?
    /// The dot is a ring, not filled (a session working or listening).
    public var hollow: Bool?
    /// Blocks of one group go together when the card runs out of room.
    public var group: String?
    public var color: RGBA?
    public var agent: String?
    public var fill: RGBA?
    public var glyph: RGBA?
    public var maxLines: Int?
    public var action: String?
    public var value: Double?
    /// The button is the main one (Aki's red) or a quiet one.
    public var primary: Bool?
    /// One of Aki's icons at the start, and one at the end.
    public var icon: String?
    public var trailingIcon: String?
    /// The shortcut shown as a key at the right.
    public var keys: String?
    /// A smaller header (the badge's mark alone, no disc).
    public var small: Bool?
    /// The space above this block (the card's `spacing` when nil).
    public var gap: Double?
    /// Kept when the card runs out of room (the blocks before it go first, from the end).
    public var keep: Bool?
    /// A little pill at the end of the line ("Show" on a hidden session).
    public var trailingText: [SceneSpan]?
    /// Figures at the end of a row in columns of their own, the last at least `columnWidth`
    /// wide (a share and its cost lined up from row to row).
    public var columns: [[SceneSpan]]?
    public var columnWidth: Double?
    /// The row's words shortened in the middle, not at the end (a long project name).
    public var middle: Bool?
    /// A wait running down on a button (seconds since 1970: start, end): the shell shows
    /// the seconds left, live, and empties a light bar with them ("…" past the end).
    public var countdown: [Double]?
    /// A second click target at the end of the line (an item's eye: hide or show it).
    public var secondAction: String?
    /// A session's line in a list: its agent's mark with a live dot under it for this
    /// state ("working", "waiting"…), in `color` (the Mac's LiveDot).
    public var live: String?
    /// The one marks go to: a check at the end.
    public var chosen: Bool?

    public init(_ kind: Kind) { self.kind = kind }
}

/// How a card's blocks are drawn (the Mac's TerminalCard, UsageCard…), the same for all.
public struct CardStyle: Codable, Equatable, Sendable {
    /// An action line: its icon's size and box, the gap after it, padding (across,
    /// down), corner, and the fill under the pointer; the gap between two actions.
    public var actionIcon: Double = 9
    public var actionIconBox: Double = 12
    public var actionGap: Double = 6
    public var actionPadding: [Double] = [4, 3]
    public var actionRadius: Double = 5
    public var actionSpacing: Double = 3
    public var hoverFill: RGBA = SidebarLook.paper.opacity(0.08)
    /// Text in the colour of what's under the pointer.
    public var hoverText: RGBA = SidebarLook.paper
    /// A key on the right (the shortcut).
    public var keySize: Double = 8.5
    public var keyFill: RGBA = SidebarLook.paper.opacity(0.12)
    public var keyText: RGBA = SidebarLook.paper.opacity(0.9)
    /// The card's own dark (words on a filled pill).
    public var ink: RGBA = SidebarLook.ink
    public var keyRim: RGBA = SidebarLook.paper.opacity(0.18)
    public var keyRadius: Double = 3.5
    /// The header's badge (an agent's disc) and, small, the mark alone.
    public var badge: Double = 28
    public var badgeGlyph: Double = 17
    public var smallGlyph: Double = 14
    public var headerGap: Double = 6.4
    /// A limit's bar: height and track.
    public var barHeight: Double = 4
    public var barTrack: RGBA = SidebarLook.paper.opacity(0.1)
    /// Quiet text and bars, Aki's red (a chart's last bar), the paper of small buttons.
    public var muted: RGBA = SidebarLook.secondary
    public var accent: RGBA = SidebarLook.red
    public var paper: RGBA = SidebarLook.paper
    public var figureSize: Double = 9.5
    /// A list item's dot, and the gap after it; between two items.
    public var dot: Double = 5
    public var dotGap: Double = 6
    public var itemSpacing: Double = 4
    /// A state row's dot.
    public var stateDot: Double = 6
    /// A button: padding (across, down), corner.
    public var buttonPadding: [Double] = [7, 0]
    public var buttonHeight: Double = 24
    public var buttonRadius: Double = 6
    /// A hairline's colour and thickness.
    public var hairline: RGBA = SidebarLook.ringTrack
    public var hairlineWidth: Double = 0.94
    /// A paragraph's line height (a multiple of its size).
    public var lineHeight: Double = 1.25

    public init() {}
}

/// A session as marking shows it: its ring's number and colour.
public struct SceneSession: Codable, Equatable, Sendable {
    public var id: String
    public var number: Int?
    public var hue: RGBA

    public init(id: String, number: Int?, hue: RGBA) {
        self.id = id
        self.number = number
        self.hue = hue
    }
}
