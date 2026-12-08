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
                if let folder { try? FileManager.default.removeItem(at: folder) }
                result.failed.append(index)
            }
        }
        return result
    }

    /// Types each session's new marks into its Orca tab and writes them down as delivered
    /// (as the Mac app does). The sessions it reached.
    public static func deliver(to sessions: [String], store: AnnotationStore, aki: String) async -> [String] {
        let pending = await store.list(.init(status: "pending")).annotations
        let terminals = AgentSessions.terminals(pending: pending)
        var reached: [String] = []
        for id in sessions {
            guard let terminal = terminals.first(where: { $0.id == id }) else { continue }
            let ids = pending.filter { $0["session_id"]?.string == id && $0["delivered_at"]?.string == nil }.map(\.id)
            guard !ids.isEmpty, OrcaDelivery.deliver(to: terminal, aki: aki) else { continue }
            let now = ISO8601DateFormatter().string(from: Date())
            for mark in ids { _ = try? await store.update(mark, with: ["delivered_at": .string(now)]) }
            reached.append(id)
        }
        return reached
    }
}

extension AgentTerminal {
    /// A session as a shell or a check names it (the rest as for a session just found).
    public init(id: String, agent: AgentSession.Agent, name: String, worktree: String, pid: Int32 = 0,
                pendingIDs: [String] = [], pendingComments: [String] = [], pendingPlaces: [String] = [],
                orcaHandle: String? = nil) {
        self.init(id: id, agent: agent, pid: pid, name: name, named: true, worktree: worktree, branch: nil,
                  state: .idle, lastMessage: nil, pending: pendingIDs.count, pendingComments: pendingComments,
                  pendingIDs: pendingIDs, pendingPlaces: pendingPlaces, updatedAt: nil, orcaHandle: orcaHandle)
    }
}
