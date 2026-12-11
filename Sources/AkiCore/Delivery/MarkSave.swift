import Foundation

/// Saving marks made by a shell that isn't Swift (Linux's GNOME extension): it sends
/// only what it saw (where, what app, the crop it took, the words, which session),
/// and the core writes each mark exactly as the Mac app does.
public enum MarkSave {
    /// One mark as a shell saw it.
    public struct Request: Codable, Sendable, Equatable {
        public struct Rect: Codable, Sendable, Equatable {
            public var x, y, width, height: Double
            public var screen: Int = 0

            public init(x: Double, y: Double, width: Double, height: Double, screen: Int = 0) {
                (self.x, self.y, self.width, self.height, self.screen) = (x, y, width, height, screen)
            }
        }
        public struct App: Codable, Sendable, Equatable {
            public var name: String?
            /// The app's id on that system (a desktop file id on Linux).
            public var id: String?
            public var window: String?

            public init(name: String?, id: String?, window: String?) {
                (self.name, self.id, self.window) = (name, id, window)
            }
        }
        public var comment: String
        /// "point" or "area".
        public var kind: String
        public var number: Int?
        public var rect: Rect
        public var app: App?
        public var url: String?
        /// The words the mark covers, when the shell read them.
        public var text: String?
        /// A JPEG the shell cropped; moved into the mark's own folder.
        public var crop: String?
        /// The session it goes to (`AgentTerminal.id`).
        public var destination: String

        public init(comment: String, kind: String, number: Int?, rect: Rect, app: App?, url: String?, text: String?,
                    crop: String?, destination: String) {
            (self.comment, self.kind, self.number, self.rect, self.app) = (comment, kind, number, rect, app)
            (self.url, self.text, self.crop, self.destination) = (url, text, crop, destination)
        }
    }

    public struct Result: Codable, Sendable, Equatable {
        /// Saved marks' ids.
        public var saved: [String] = []
        /// Requests not saved (their index): the session is gone, or the disk refused.
        public var failed: [Int] = []
        /// The sessions they went to.
        public var sessions: [String] = []

        public init() {}
    }

    /// The fields the Mac app writes for a mark, from what a shell saw.
    public static func fields(_ request: Request, id: String, batch: String, terminal: AgentTerminal,
                              source: String) -> [String: JSONValue] {
        var fields: [String: JSONValue] = [
            "id": .string(id), "comment": .string(request.comment), "status": "pending",
            "kind": .string(request.kind == "point" ? "point" : "area"), "batch_id": .string(batch),
            "source": .string(source),
            "rect": [
                "x": .number(request.rect.x), "y": .number(request.rect.y),
                "width": .number(request.rect.width), "height": .number(request.rect.height),
                "screen": .number(Double(request.rect.screen)),
            ],
        ]
        if let number = request.number { fields["number"] = .number(Double(number)) }
        var app: [String: JSONValue] = [:]
        if let name = request.app?.name, !name.isEmpty { app["name"] = .string(name) }
        if let appID = request.app?.id, !appID.isEmpty { app["id"] = .string(appID) }
        if let window = request.app?.window, !window.isEmpty { app["window"] = .string(window) }
        if !app.isEmpty { fields["app"] = .object(app) }
        if let url = request.url, !url.isEmpty { fields["url"] = .string(url) }
        if let text = request.text, !text.isEmpty { fields["selected_text"] = .string(String(text.prefix(4000))) }
        fields["session_id"] = .string(terminal.id)
        fields["worktree"] = .string(terminal.worktree)
        fields["agent"] = .string(terminal.agent.rawValue)
        fields["session_name"] = .string(terminal.name)
        fields["terminal_app"] = terminal.orcaHandle != nil ? ["name": "Orca"] : .null
        return fields
    }

    /// Saves each request as a mark for its session, with its crop in the mark's folder.
    /// A request whose session is gone, or whose crop can't be kept, isn't saved.
    public static func save(_ requests: [Request], terminals: [AgentTerminal], store: AnnotationStore,
                            home: AkiHome = .default, source: String = "linux") async -> Result {
        let batch = "batch_\(Int(Date().timeIntervalSince1970 * 1000))"
        var result = Result()
        for (index, request) in requests.enumerated() {
            // Never redirected silently when its session closed.
            guard let terminal = terminals.first(where: { $0.id == request.destination }) else {
                result.failed.append(index)
                continue
            }
            let id = "aki_\(Int(Date().timeIntervalSince1970 * 1000))_\(UUID().uuidString.prefix(8).lowercased())"
            var fields = fields(request, id: id, batch: batch, terminal: terminal, source: source)
            let folder = MarkFolder.make(for: id, home: home)
            if let crop = request.crop {
                let file = folder?.appending(path: "crop.jpg")
                if let file, (try? FileManager.default.moveItem(at: URL(filePath: crop), to: file)) != nil {
                    fields["image_path"] = .string(file.path)
                } else {
                    // The crop was taken and couldn't be kept: not sent without it.
                    if let folder { try? FileManager.default.removeItem(at: folder) }
                    result.failed.append(index)
                    continue
                }
            }
            if let saved = try? await store.upsert(Annotation(fields)) {
                if let folder { MarkFolder.writeRecord(of: saved, in: folder) }
                result.saved.append(id)
                if !result.sessions.contains(terminal.id) { result.sessions.append(terminal.id) }
            } else {
                // Not saved: the crop goes back where the shell left it, for its next try.
                if let crop = request.crop, let kept = fields["image_path"]?.string {
                    try? FileManager.default.moveItem(at: URL(filePath: kept), to: URL(filePath: crop))
                }
                if let folder { try? FileManager.default.removeItem(at: folder) }
                result.failed.append(index)
            }
        }
        return result
    }

    /// Where a delivery got to: the sessions it reached, and those held because their
    /// agent is asking you something (an Enter typed there would answer it).
    public struct Delivery: Sendable, Equatable {
        public var reached: [String] = []
        public var held: [String] = []
        /// Not typed: no tab found for it, or the typing broke off.
        public var failed: [String] = []

        public init() {}
    }

    /// Types each session's marks not delivered yet into its Orca tab and writes them
    /// down as delivered (as the Mac app does). A session asking you something is held:
    /// its marks are flagged and go once it stops asking (`deliverHeld`).
    /// `all`: every mark still open goes again, even those typed once (History's send again).
    public static func deliver(to sessions: [String], store: AnnotationStore, aki: String,
                               terminals known: [AgentTerminal]? = nil, home: AkiHome = .default, all: Bool = false,
                               byHand: Bool = true, only: Set<String>? = nil, retryFailed: Bool = false) async -> Delivery {
        let pending = await store.list(.init(status: "pending")).annotations
        let terminals = known ?? AgentSessions.terminals(pending: pending)
        var result = Delivery()
        for id in sessions {
            guard let terminal = terminals.first(where: { $0.id == id }) else { continue }
            // One delivery per session at a time, across processes (the watcher's held
            // marks and a new send can meet): the second sees the first's marks delivered.
            guard let lock = await SessionLock.acquire(id, home: home) else { continue }
            defer { lock.release() }
            let pending = await store.list(.init(status: "pending")).annotations
            // Not delivered and not read yet (a mark the agent already read is never typed again).
            // (Nor one whose typing broke off midway: it may be in the box already.)
            // (`retryFailed`: the card's send button tries again one whose typing broke off
            // before — you know whether it's in the box; nothing else ever repeats it.)
            // (Whose it is, as the ring counts it: its session, or, with none named, its worktree.)
            let candidates = pending.filter { ($0["session_id"]?.string ?? ($0["worktree"]?.string == terminal.worktree ? id : nil)) == id && (all || ($0["delivered_at"]?.string == nil
                && $0["read_at"]?.string == nil && (retryFailed || ($0["delivery_failed"] != .bool(true) && $0["delivery_typing"] != .bool(true))))) }
            // (`only`: just these marks — the held ones allowed to go — read again under the lock.)
            let open = only.map { only in candidates.filter { only.contains($0.id) } } ?? candidates
            let ids = open.map(\.id)
            guard !ids.isEmpty else { continue }
            // Held for later: a send of all of them (History's resend) keeps that intent, so the
            // ones that went before count as not sent yet and go when the session is free.
            // (When it was first held, or asked for again by hand: the half hour it's tried for
            // counts from then; the automatic tries after it don't move it.)
            let heldAt = JSONValue.string(ISO8601DateFormatter().string(from: Date()))
            func hold(_ mark: Annotation) -> [String: JSONValue] {
                // (Sent by hand: it goes once answered even with sending by itself off.)
                var fields: [String: JSONValue] = ["delivery_held": .bool(true)]
                if byHand { fields["delivery_by_hand"] = .bool(true) }
                // (One known only by its worktree becomes this session's: the held ones go back by session.)
                if mark["session_id"] == nil { fields["session_id"] = .string(id) }
                // (Asked for again by hand, it starts over; the automatic tries keep it.)
                if all || byHand || mark["delivery_held_at"]?.string == nil { fields["delivery_held_at"] = heldAt }
                if all { fields.merge(["delivered_at": .null, "read_at": .null, "delivery_failed": .null, "delivery_typing": .null]) { _, new in new } }
                if retryFailed { fields["delivery_failed"] = .null; fields["delivery_typing"] = .null }
                return fields
            }
            if terminal.state == .waiting {
                for mark in open { _ = try? await store.update(mark.id, with: hold(mark)) }
                result.held.append(id)
                continue
            }
            // The request names exactly the marks read under the lock (the ones recorded
            // as delivered below), whatever the session looked like before it.
            let going = open
            // Being typed: if Aki stops midway (the screen locks), it's never typed again by
            // itself — some of it may be in the box (as a typing that broke off).
            for mark in ids { _ = try? await store.update(mark, with: ["delivery_typing": .bool(true)]) }
            let outcome = OrcaDelivery.attempt(to: with(going, of: terminal), aki: aki)
            switch outcome {
            case .sent: break
            case .notFound:
                // Nothing typed (no Orca, no tab yet): tried again with the held ones.
                for mark in open {
                    var fields = hold(mark)
                    fields["delivery_typing"] = .null
                    _ = try? await store.update(mark.id, with: fields)
                }
                result.failed.append(id)
                continue
            case .failed:
                // Some of it may be in the box already: not repeated by itself.
                for mark in ids {
                    _ = try? await store.update(mark, with: ["delivery_held": .null, "delivery_failed": .bool(true), "delivery_typing": .null])
                }
                result.failed.append(id)
                continue
            }
            let now = ISO8601DateFormatter().string(from: Date())
            for mark in ids {
                _ = try? await store.update(mark, with: ["delivered_at": .string(now), "delivery_held": .null, "delivery_held_at": .null,
                                                         "delivery_by_hand": .null, "delivery_typing": .null])
            }
            result.reached.append(id)
        }
        return result
    }

    /// Held marks whose session has stopped asking: delivered now. (Called on each look
    /// at the sessions, by `aki terminals --watch`.)
    /// `auto`: sending by itself is on (off, only the ones sent by hand go).
    public static func deliverHeld(store: AnnotationStore, terminals: [AgentTerminal], aki: String, auto: Bool = true) async -> [String] {
        // Tried for half an hour at most (as the Mac waits for an answer); then the
        // History's send is the way.
        let since = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-30 * 60))
        let held = await store.list(.init(status: "pending")).annotations
            .filter { $0["delivery_held"] == .bool(true) && $0["delivered_at"]?.string == nil && $0["read_at"]?.string == nil
                && ($0["delivery_held_at"]?.string ?? $0["created_at"]?.string ?? "") >= since
                && (auto || $0["delivery_by_hand"] == .bool(true)) }
        let ready = Set(held.compactMap { $0["session_id"]?.string }).filter { id in
            terminals.contains { $0.id == id && $0.state != .waiting }
        }
        guard !ready.isEmpty else { return [] }
        // Only the held marks allowed to go, and as the automatic tries they are (one asked for
        // by hand stays so; one that wasn't doesn't become so).
        return await deliver(to: ready.sorted(), store: store, aki: aki, terminals: terminals,
                             byHand: false, only: Set(held.map(\.id))).reached
    }

    /// The session with exactly these marks as its pending ones (oldest first by id,
    /// newest first by comment, as the sessions' scan lists them).
    static func with(_ marks: [Annotation], of terminal: AgentTerminal) -> AgentTerminal {
        var t = terminal
        let oldestFirst = marks.sorted { ($0["created_at"]?.string ?? "") < ($1["created_at"]?.string ?? "") }
        t.pendingIDs = oldestFirst.map(\.id)
        t.pendingComments = oldestFirst.reversed().map { $0["comment"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "(no text)" }
        t.pending = marks.count
        t.undelivered = marks.count
        return t
    }

    /// The session as its request should name it: only these marks (the ones going now),
    /// never those an earlier request already brought.
    public static func only(_ ids: [String], of terminal: AgentTerminal) -> AgentTerminal {
        var t = terminal
        let keep = Set(ids)
        let newestFirst = Array(terminal.pendingIDs.reversed())
        t.pendingComments = terminal.pendingComments.enumerated()
            .filter { i, _ in i < newestFirst.count && keep.contains(newestFirst[i]) }.map(\.element)
        t.pendingIDs = terminal.pendingIDs.filter(keep.contains)
        t.pending = t.pendingIDs.count
        t.undelivered = t.pendingIDs.count
        return t
    }
}

/// An exclusive lock on a file in ~/.aki, one per session, held while its marks are
/// delivered (released when the process ends, whatever happens).
extension MarkSave {
    /// `body` once no send to `session` is under way (and none starts meanwhile): a mark
    /// moved off it is never then recorded as delivered by a send that only reached it.
    public static func whileNotSending<T>(_ session: String, home: AkiHome = .default, _ body: () async -> T) async -> T {
        let lock = await SessionLock.acquire(session, home: home)
        defer { lock?.release() }
        return await body()
    }
}

final class SessionLock {
    private let fd: Int32

    private init?(_ session: String, home: AkiHome, _ unused: Void) {
        let folder = home.url.appending(path: "locks")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = session.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
        fd = open(folder.appending(path: "deliver-\(String(name)).lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return nil }
    }

    /// Held once the session's other send or move is over. Waited for by trying again
    /// every 50 ms, never by blocking a thread (the one holding it may need that thread
    /// to finish and let go).
    static func acquire(_ session: String, home: AkiHome) async -> SessionLock? {
        guard let lock = SessionLock(session, home: home, ()) else { return nil }
        while flock(lock.fd, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else {
                close(lock.fd)
                return nil
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return lock
    }

    func release() {
        flock(fd, LOCK_UN)
        close(fd)
    }
}

extension AgentTerminal {
    /// A session as a shell or a check names it (the rest as for a session just found).
    public init(id: String, agent: AgentSession.Agent, name: String, worktree: String, pid: Int32 = 0,
                pendingIDs: [String] = [], pendingComments: [String] = [], pendingPlaces: [String] = [],
                orcaHandle: String? = nil, state: State = .idle) {
        self.init(id: id, agent: agent, pid: pid, name: name, named: true, worktree: worktree, branch: nil,
                  state: state, lastMessage: nil, pending: pendingIDs.count, pendingComments: pendingComments,
                  pendingIDs: pendingIDs, pendingPlaces: pendingPlaces, updatedAt: nil, orcaHandle: orcaHandle)
    }
}
