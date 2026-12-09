import AkiCore
import AkiSidebar
import AkiText
import Foundation

/// `aki history`: History's data and actions for a window that isn't Swift.
///   feed [--watch]       the marks, as JSON (again every 3 s while it changes)
///   sessions             the last week's conversations, as JSON
///   do <verb> <args…>    done|delete <ids…>, send <session> <ids…> (move or copy),
///                        resend <session>, open <session>, resume <conversation>
enum HistoryHost {
    static func run(_ arguments: [String]) async {
        let env = ProcessInfo.processInfo.environment
        let domain = env["AKI_PREFS_DOMAIN"] ?? SidebarPreferences.domain
        let store = AnnotationStore(directory: AkiHome.default.url)
        switch arguments.first {
        case "feed":
            let parent = getppid()
            var last = ""
            repeat {
                let line = await feed(store: store, domain: domain)
                if line != last {
                    print(line)
                    fflush(stdout)
                    last = line
                }
                guard arguments.contains("--watch") else { return }
                try? await Task.sleep(for: .seconds(3))
            } while getppid() == parent
        case "sessions":
            let terminals = AgentSessions.terminals()
            // Codex in a terminal: its conversation is the log it has open.
            let codex = terminals.filter { $0.agent == .codex }
            let logs = CodexSessions.openLogs(of: codex.map(\.pid))
            var codexOpen: [String: String] = [:]
            for terminal in codex {
                for log in logs[terminal.pid] ?? [] {
                    let uuid = log.deletingPathExtension().lastPathComponent.split(separator: "-").suffix(5).joined(separator: "-")
                    codexOpen[uuid] = terminal.id
                }
            }
            let entries = HistorySessions.build(SessionHistory.recent(), terminals: terminals, codexOpen: codexOpen)
            print(encode(entries))
        case "do":
            await act(Array(arguments.dropFirst()), store: store)
        default:
            FileHandle.standardError.write(Data("usage: aki history feed [--watch] | sessions | do <verb> <args…>\n".utf8))
            exit(1)
        }
    }

    static func feed(store: AnnotationStore, domain: String) async -> String {
        let all = await store.list(.init()).annotations
        let pending = all.filter { $0.status == "pending" }
        let terminals = AgentSessions.terminals(pending: pending)
        let prefs = SidebarPreferences.load(from: UserDefaults(suiteName: domain))
        let selection = RingSelection(terminals: terminals, settings: prefs.ringSettings, selected: nil, now: Date())
        let keep = UserDefaults(suiteName: domain)?.object(forKey: "keepDays") as? Int ?? 30
        return encode(HistoryFeed.build(annotations: all, terminals: terminals, selection: selection,
                                        keepDays: keep, disk: DiskUsage.measure(pending: pending)))
    }

    static func act(_ arguments: [String], store: AnnotationStore) async {
        guard let verb = arguments.first else { return }
        let rest = Array(arguments.dropFirst())
        let now = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(Date())
        switch verb {
        case "done":
            for id in rest { _ = try? await store.update(id, with: ["status": .string("completed"), "resolved_at": .string(now)]) }
        case "delete":
            for id in rest { _ = try? await store.delete(id) }
        case "send":
            // To another session: each mark moves, or goes again as a copy when it already
            // went or is done; then the session gets them (after the usual wait).
            guard let target = rest.first, let terminal = AgentSessions.terminals().first(where: { $0.id == target }) else { return }
            await MarkMoves.moveOrCopy(Array(rest.dropFirst()), to: terminal, store: store)
            try? await Task.sleep(for: .seconds(3))
            _ = await MarkSave.deliver(to: [terminal.id], store: store, aki: selfCommand)
        case "resend":
            guard let id = rest.first else { return }
            let result = await MarkSave.deliver(to: [id], store: store, aki: selfCommand, all: true)
            print(result.reached.contains(id) ? "sent" : result.held.contains(id) ? "held" : "failed")
        case "open":
            guard let id = rest.first, let terminal = AgentSessions.terminals().first(where: { $0.id == id }) else { return }
            print(OrcaDelivery.show(terminal) ? "opened" : "failed")
        case "resume":
            // A closed conversation: a new Orca tab in its folder that resumes it; without
            // Orca, its command (the window puts it on the clipboard).
            guard let id = rest.first, let entry = SessionHistory.recent().first(where: { $0.id == id }) else { return }
            let command = SessionResume.command(entry)
            let program = entry.agent == .codex ? "codex" : "claude"
            let installed = Command.succeeds("/bin/sh", ["-lc", "command -v \(program) >/dev/null"], timeout: 10)
            let opened = installed && OrcaDelivery.createTerminal(in: entry.cwd, title: entry.title, command: command)
            print(encode(["result": opened ? "orca" : "copied", "command": command]))
        default:
            FileHandle.standardError.write(Data("unknown: \(verb)\n".utf8))
            exit(1)
        }
    }

    static func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }
}
