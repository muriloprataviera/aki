import AkiCore
import AkiText
import Foundation

/// What the History window shows (the Mac's HistoryView), built once for every system:
/// the marks with everything their rows say, the filters' choices, where a mark can go.
/// A shell only lays it out with its own widgets, filters and searches it.
public struct HistoryFeed: Codable, Equatable, Sendable {
    public struct Mark: Codable, Equatable, Sendable {
        public var id: String
        public var comment: String
        public var done: Bool
        /// Its session's number on the bar, and that session's colour.
        public var number: Int?
        public var hue: RGBA
        /// Its picture on disk, when it still has one.
        public var image: String?
        public var agent: String?
        public var agentName: String?
        /// The session it went to (the session filter's key), its name and folder.
        public var session: String
        public var sessionName: String
        public var folder: String
        /// Its project (the project filter's key).
        public var worktree: String
        public var app: String?
        /// The app's icon, as the system names it (as on the bar's ring).
        public var appIcon: String?
        /// "#code · selector · host · 14:05 · 12 KB".
        public var details: String
        /// What the search looks in (lower case).
        public var search: String
        public var day: String
        public var dayTitle: String
        public var size: Int
        /// Already typed into its session, or read by its agent.
        public var delivered: Bool
        /// The open session it belongs to, when there is one, and whether Aki can type into it.
        public var terminal: String?
        public var canSend: Bool
        public var sendState: String?
    }

    /// A filter's choice: its key, what it says, how many marks.
    public struct Option: Codable, Equatable, Sendable {
        public var key: String
        public var title: String
        public var count: Int
        /// What the filter's button says once it's chosen (else the title).
        public var short: String?
    }

    /// A session marks can be sent to (numbered as on the bar, then the rest).
    public struct Target: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var numbered: Bool
    }

    public var marks: [Mark] = []
    public var agents: [Option] = []
    public var apps: [Option] = []
    public var projects: [Option] = []
    public var sessions: [Option] = []
    public var targets: [Target] = []
    public var counts: [String: Int] = [:]
    /// The footer: how long done marks stay, what was sent, the pictures on disk now.
    public var footer: String = ""
    public var sent: String = ""

    public init() {}

    static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

    /// Local time of a mark's ISO date.
    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return full.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    /// "Today", "Yesterday", or the day itself.
    public static func dayTitle(_ day: String, now: Date = Date()) -> String {
        if day == AnnotationStore.dayKey(now) { return L10n.t("Today") }
        if day == AnnotationStore.dayKey(now.addingTimeInterval(-24 * 3600)) { return L10n.t("Yesterday") }
        return day
    }

    public static func build(annotations: [Annotation], terminals: [AgentTerminal], selection: RingSelection,
                             delivery: [String: DeliveryState] = [:], keepDays: Int = 30, disk: DiskUsage? = nil,
                             now: Date = Date()) -> HistoryFeed {
        var feed = HistoryFeed()
        let sorted = annotations.sorted { ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "") }.prefix(400)
        let time = DateFormatter()
        time.locale = L10n.locale
        time.timeStyle = .short
        time.dateStyle = .none
        var totalBytes: Int64 = 0
        for a in sorted {
            let sessionKey = a["session_id"]?.string ?? a["worktree"]?.string ?? "-"
            let live = terminals.first { $0.id == a["session_id"]?.string }
            let worktree = a["worktree"]?.string ?? live?.worktree ?? ""
            let folder = worktree.isEmpty ? "" : URL(filePath: worktree).lastPathComponent
            let name = live?.name ?? a["session_name"]?.string ?? (folder.isEmpty ? L10n.t("closed session") : folder)
            let agent = live?.agent ?? a.destinationAgent
            let app = a["terminal_app"]?.object?["name"]?.string ?? live?.hostApp
            let size = a["size_bytes"]?.double.map(Int.init) ?? AnnotationStore.sizeInBytes(a)
            totalBytes += Int64(size)
            let created = date(a["created_at"]?.string)
            let host = a["url"]?.string.flatMap { URL(string: $0)?.host } ?? a["app"]?.object?["name"]?.string
            let details = [markCode(a.id), a["selector"]?.string, host, created.map { time.string(from: $0) },
                           bytes(Int64(size))].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            let number = live.flatMap { selection.number(of: $0.id) }
            let comment = a["comment"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? L10n.t("(no comment)")
            let search = [comment, a["selected_text"]?.string, a["url"]?.string, a["selector"]?.string,
                          a["element_context"]?.object?["text"]?.string, name].compactMap { $0 }.joined(separator: "\n").lowercased()
            let day = created.map { AnnotationStore.dayKey($0) } ?? AnnotationStore.dayKey(now)
            feed.marks.append(Mark(
                id: a.id, comment: comment, done: a.status == "completed", number: number,
                hue: number.map { SidebarLook.hue(number: $0) } ?? SidebarLook.paper.opacity(0.6),
                image: a.status == "completed" ? nil : AnnotationImage.file(for: a)?.path,
                agent: agent?.rawValue, agentName: agent?.displayName, session: sessionKey, sessionName: name,
                folder: folder, worktree: worktree, app: app, appIcon: live?.orcaHandle != nil ? "orca" : nil, details: details, search: search, day: day, dayTitle: dayTitle(day, now: now),
                size: size, delivered: a["delivered_at"]?.string != nil || a["read_at"]?.string != nil,
                terminal: live?.id, canSend: live?.orcaHandle != nil, sendState: live.flatMap { delivery[$0.id]?.rawValue }))
        }
        // The filters' choices, with their counts.
        func options(_ key: (Mark) -> String?, title: (Mark) -> String, order: ([Option]) -> [Option]) -> [Option] {
            var seen: [String: Option] = [:]
            for m in feed.marks {
                guard let k = key(m) else { continue }
                seen[k, default: Option(key: k, title: title(m), count: 0, short: nil)].count += 1
            }
            return order(Array(seen.values))
        }
        let agentOrder = AgentSession.Agent.allCases.map(\.rawValue)
        feed.agents = options({ $0.agent }, title: { $0.agentName ?? "" }) { list in
            list.sorted { (agentOrder.firstIndex(of: $0.key) ?? 99) < (agentOrder.firstIndex(of: $1.key) ?? 99) }
        }
        feed.apps = options({ $0.app }, title: { $0.app ?? "" }) { $0.sorted { $0.count > $1.count } }
        feed.projects = options({ $0.worktree.isEmpty ? nil : $0.worktree }, title: { $0.folder }) { $0.sorted { $0.count > $1.count } }
        var sizes: [String: Int] = [:]
        for m in feed.marks { sizes[m.session, default: 0] += m.size }
        let numbers = Dictionary(feed.marks.map { ($0.session, $0.number ?? 99) }, uniquingKeysWith: { a, _ in a })
        feed.sessions = options({ $0.session }, title: { m in
            (m.number.map { "\($0)  " } ?? "") + m.sessionName
        }) { list in
            list.map { o in
                var o = o
                o.short = feed.marks.first { $0.session == o.key }?.sessionName
                o.title += "  ·  " + bytes(Int64(sizes[o.key] ?? 0))
                return o
            }
                .sorted { (numbers[$0.key] ?? 99, $0.title) < (numbers[$1.key] ?? 99, $1.title) }
        }
        // Where a mark can go: the numbered sessions, then the rest.
        let visible = selection.visible
        let rest = terminals.filter { t in !visible.contains { $0.id == t.id } }
        feed.targets = visible.map { t in
            Target(id: t.id, title: "\(selection.number(of: t.id).map(String.init) ?? "·")  \(t.agent.displayName) · \(t.name)"
                + (t.hostApp.map { " — \($0)" } ?? ""), numbered: true)
        } + rest.map { Target(id: $0.id, title: "\($0.agent.displayName) · \($0.name) — \(URL(filePath: $0.worktree).lastPathComponent)", numbered: false) }
        feed.counts = ["pending": feed.marks.filter { !$0.done }.count, "resolved": feed.marks.filter(\.done).count, "all": feed.marks.count]
        feed.footer = keepDays > 0 ? "\(L10n.t("Done marks are deleted after")) \(keepDays) \(L10n.t("days"))" : ""
        feed.sent = "\(L10n.t("Sent")): \(bytes(totalBytes))" + (disk.map { " · \(L10n.t(SidebarCards.onMac ? "on this Mac now" : "on this computer now")): \(bytes($0.imageBytes))" } ?? "")
        return feed
    }
}

/// History's Sessions tab: the last week's conversations, open or closed.
public struct HistorySessions: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var id: String
        public var agent: String
        public var title: String
        public var subtitle: String
        public var day: String
        public var dayTitle: String
        public var search: String
        /// The open session it is, when it's open ("Open now"); else it can be resumed.
        public var open: String?
    }

    public var entries: [Entry] = []

    public static func build(_ recent: [SessionHistory.Entry], terminals: [AgentTerminal], codexOpen: [String: String] = [:],
                             now: Date = Date()) -> HistorySessions {
        var result = HistorySessions()
        for e in recent {
            let folder = URL(filePath: e.cwd).lastPathComponent
            let title = e.title.flatMap { $0.isEmpty ? nil : $0 } ?? folder
            let day = AnnotationStore.dayKey(e.updated)
            let open = terminals.first { $0.id == e.id }?.id ?? codexOpen[e.id]
            result.entries.append(Entry(id: e.id, agent: e.agent.rawValue, title: title,
                                        subtitle: "\(folder) · \(SidebarCards.ago(e.updated, now: now))",
                                        day: day, dayTitle: HistoryFeed.dayTitle(day, now: now),
                                        search: (title + "\n" + e.cwd).lowercased(), open: open))
        }
        return result
    }
}
