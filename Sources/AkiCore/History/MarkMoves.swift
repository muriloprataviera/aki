import Foundation

/// A mark handed to another session (History's move and send-to): the Mac's
/// moveMark and copyMark, for every system.
public enum MarkMoves {
    /// Who a mark goes to, as written on it.
    static func identity(of target: AgentTerminal) -> [String: JSONValue] {
        ["agent": .string(target.agent.rawValue), "session_name": .string(target.name), "terminal_app": .null,
         "session_id": .string(target.id), "worktree": .string(target.worktree)]
    }

    /// One mark not sent yet to another session: it's that one's now, sent there like a
    /// fresh one.
    public static func move(_ id: String, to target: AgentTerminal, store: AnnotationStore) async {
        var fields = identity(of: target)
        fields["delivered_at"] = .null
        fields["read_at"] = .null
        // A send that failed or waited before was for the other session: this one starts clean.
        fields["delivery_failed"] = .null
        fields["delivery_typing"] = .null
        fields["delivery_held"] = .null
        fields["delivery_held_at"] = .null
        fields["delivery_by_hand"] = .null
        _ = try? await store.update(id, with: fields)
    }

    /// A mark that already went (or is done) goes again to another session as a new one:
    /// the original stays in History, under the session it was sent to.
    public static func copy(_ id: String, to target: AgentTerminal, store: AnnotationStore) async {
        guard let original = await store.get(id) else { return }
        var fields = original.fields
        for key in ["id", "created_at", "updated_at", "size_bytes", "delivered_at", "read_at", "image_path",
                    "resolved_at", "resolution", "delivery_failed", "delivery_typing", "delivery_held", "delivery_held_at",
                    "delivery_by_hand"] { fields[key] = nil }
        fields.merge(identity(of: target)) { _, new in new }
        fields["status"] = .string("pending")
        guard let copy = try? await store.upsert(Annotation(fields)) else { return }
        // Its own picture (the original's goes once that one is done).
        if let path = original["image_path"]?.string, FileManager.default.fileExists(atPath: path),
            let folder = MarkFolder.make(for: copy.id, created: MarkFolder.created(copy))
        {
            let ext = URL(filePath: path).pathExtension.isEmpty ? "jpg" : URL(filePath: path).pathExtension
            let file = folder.appending(path: "crop.\(ext)")
            if (try? FileManager.default.copyItem(at: URL(filePath: path), to: file)) != nil {
                _ = try? await store.update(copy.id, with: ["image_path": .string(file.path)])
            }
        }
    }

    /// Several marks to one session: each moves, or goes again as a copy when it already
    /// went or is done.
    public static func moveOrCopy(_ ids: [String], to target: AgentTerminal, store: AnnotationStore,
                                  home: AkiHome = .default) async {
        for id in ids {
            guard let first = await store.get(id) else { continue }
            // Decided with no send to its session under way, on the mark as it is then (one
            // that just went is copied, not moved).
            await MarkSave.whileNotSending(first["session_id"]?.string ?? "-", home: home) {
                guard let mark = await store.get(id) else { return }
                // (One the agent already read — `aki list`, MCP — went too: it stays under its session.)
                if mark.status == "completed" || mark["delivered_at"]?.string != nil || mark["read_at"]?.string != nil {
                    await copy(id, to: target, store: store)
                } else {
                    await move(id, to: target, store: store)
                }
            }
        }
    }
}

/// Bringing back a conversation from History's Sessions tab.
public enum SessionResume {
    /// The command that resumes it, from its own folder.
    public static func command(_ entry: SessionHistory.Entry) -> String {
        let quoted = "'" + entry.cwd.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "cd \(quoted) && " + (entry.agent == .codex ? "codex resume \(entry.id)" : "claude --resume \(entry.id)")
    }
}
