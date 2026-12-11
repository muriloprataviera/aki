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
            // Watching: the store and the sends' states looked at each second (read again
            // only when they changed), the sessions every 15 s, the disk every minute; a line
            // only when something differs.
            let parent = getppid()
            var last = ""
            var stamp: Date?
            var sendStamp: Date?
            var all: [Annotation] = []
            var terminals: [AgentTerminal] = []
            var disk: DiskUsage?
            var scanned = Date.distantPast
            var measured = Date.distantPast
            func modified(_ url: URL) -> Date? {
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            }
            repeat {
                var changed = last.isEmpty
                let storeModified = modified(store.fileURL)
                if storeModified != stamp || last.isEmpty {
                    all = await store.list(.init()).annotations
                    stamp = storeModified
                    changed = true
                }
                let pending = all.filter { $0.status == "pending" }
                if Date().timeIntervalSince(scanned) >= 15 || changed {
                    terminals = Self.terminals(pending: pending)
                    scanned = Date()
                    changed = true
                }
                if Date().timeIntervalSince(measured) >= 60 {
                    disk = DiskUsage.measure(pending: pending)
                    measured = Date()
                    changed = true
                }
                let sendModified = modified(SendMailbox.statesURL())
                if sendModified != sendStamp {
                    sendStamp = sendModified
                    changed = true
                }
                if changed {
                    let line = Self.feed(all: all, terminals: terminals, disk: disk, domain: domain)
                    if line != last {
                        print(line)
                        fflush(stdout)
                        last = line
                    }
                }
                guard arguments.contains("--watch") else { return }
                try? await Task.sleep(for: .seconds(1))
            } while getppid() == parent
        case "sessions":
            let terminals = Self.terminals()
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

    /// The open sessions (a test's own under AKI_SIDEBAR_FIXTURE: none of this computer's).
    static func terminals(pending: [Annotation] = []) -> [AgentTerminal] {
        guard let path = ProcessInfo.processInfo.environment["AKI_SIDEBAR_FIXTURE"] else {
            return AgentSessions.terminals(pending: pending)
        }
        return (try? Data(contentsOf: URL(filePath: path))).flatMap { try? JSONDecoder().decode(SidebarHost.Fixture.self, from: $0) }?
            .terminals(now: Date()) ?? []
    }

    static var fixture: Bool { ProcessInfo.processInfo.environment["AKI_SIDEBAR_FIXTURE"] != nil }

    static func feed(all: [Annotation], terminals: [AgentTerminal], disk: DiskUsage?, domain: String) -> String {
        let prefs = SidebarPreferences.load(from: UserDefaults(suiteName: domain))
        // Numbered as the bar numbers them (its destination comes first when there are too many).
        let selected = SendMailbox.barRunning() ? SendMailbox.destination() : nil
        let selection = RingSelection(terminals: terminals, settings: prefs.ringSettings, selected: selected, now: Date())
        let keep = prefs.keepDays
        return encode(HistoryFeed.build(annotations: all, terminals: terminals, selection: selection,
                                        delivery: SendMailbox.barRunning() ? SendMailbox.states() : [:], keepDays: keep, disk: disk))
    }

    static func act(_ arguments: [String], store: AnnotationStore) async {
        guard let verb = arguments.first else { return }
        let rest = Array(arguments.dropFirst())
        switch verb {
        case "done":
            for id in rest { _ = try? await store.update(id, with: ["status": .string("completed")]) }
        case "delete":
            for id in rest { _ = try? await store.delete(id) }
        case "open" where fixture, "resume" where fixture:
            // A test: nothing reaches this computer's terminals; only what would be done.
            print("dry-run \(verb) \(rest.joined(separator: " "))")
        case "send":
            // To another session: each mark moves, or goes again as a copy when it already
            // went or is done; then the session gets them (after the usual wait).
            guard let target = rest.first, let terminal = Self.terminals().first(where: { $0.id == target }) else { return }
            await MarkMoves.moveOrCopy(Array(rest.dropFirst()), to: terminal, store: store)
            // (A test: never through the real bar either.)
            if fixture {
                print("dry-run deliver \(target)")
                return
            }
            // The bar's courier sends them after its wait (and its button counts down); with
            // sending by itself off, at once (asked by hand, they go all the same).
            let domain = ProcessInfo.processInfo.environment["AKI_PREFS_DOMAIN"] ?? SidebarPreferences.domain
            let auto = SidebarPreferences.load(from: UserDefaults(suiteName: domain)).autoDeliver
            if SendMailbox.barRunning(), SendMailbox.post(auto ? .init(later: [target]) : .init(now: [target])) { return }
            try? await Task.sleep(for: .seconds(3))
            _ = await MarkSave.deliver(to: [terminal.id], store: store, aki: selfCommand)
        case "resend":
            guard let id = rest.first else { return }
            if fixture {
                print("dry-run resend \(id)")
                return
            }
            if SendMailbox.barRunning(), SendMailbox.post(.init(now: [id], all: true)) {
                print("posted")
                return
            }
            let result = await MarkSave.deliver(to: [id], store: store, aki: selfCommand, all: true)
            print(result.reached.contains(id) ? "sent" : result.held.contains(id) ? "held" : "failed")
        case "open":
            // The bar brings its window up (Orca's tab, or any terminal); without a bar, Orca's tab.
            if fixture {
                print("dry-run open \(rest.first ?? "")")
                return
            }
            if let id = rest.first, SendMailbox.barRunning(), SendMailbox.post(.init(open: id)) {
                print("opened")
                return
            }
            guard let id = rest.first, let terminal = AgentSessions.terminals().first(where: { $0.id == id }) else { return }
            print(OrcaDelivery.show(terminal) ? "opened" : "failed")
        case "resume":
            // A closed conversation: a new Orca tab in its folder that resumes it; without
            // Orca, its command (the window puts it on the clipboard).
            guard let id = rest.first, let entry = SessionHistory.recent().first(where: { $0.id == id }) else { return }
            let command = SessionResume.command(entry)
            let program = entry.agent == .codex ? "codex" : "claude"
            // (Its own shell, interactive: where npm and nvm put the agents.)
            let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/sh"
            let installed = Command.succeeds(shell, ["-ilc", "command -v \(program) >/dev/null"], timeout: 10)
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
