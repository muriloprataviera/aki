import Foundation

/// Typing a session's marks into its Orca tab: the words typed (the same on every
/// system) and, where the shell has nothing of its own, the typing itself.
public enum OrcaDelivery {
    /// What Aki types into the session when its marks go over: how many and what they're
    /// about (the agent starts knowing, and so do you, watching the terminal), how to read
    /// them, to open a picture only when it matters, and to close them all in one go.
    /// One line (a line break would send it early). `aki`: how to call the command there.
    /// `byCode`: always by the marks' codes (they're read by code from any session, even
    /// one Aki doesn't know yet), however many.
    public static func prompt(for terminal: AgentTerminal, aki: String, byCode: Bool = false) -> String {
        let count = max(terminal.undelivered, terminal.pending, 1)
        // In the commands, the id's whole random part (8, unique in practice); on screen
        // the short code people read (its first 6).
        let codes = terminal.pendingIDs.map { MarkFolder.folderName($0) }.filter { !$0.isEmpty }
        // What they're about (newest first, as the sidebar lists them), each with its code.
        let newestFirst = Array(terminal.pendingIDs.reversed())
        let about = terminal.pendingComments.enumerated().prefix(3).map { i, comment -> String in
            let code = i < newestFirst.count ? markCode(newestFirst[i]) : ""
            guard comment != "(no text)" else { return code }
            let line = comment.replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "`", with: "'").trimmingCharacters(in: .whitespaces)
            return (code.isEmpty ? "" : code + " ") + "“" + (line.count > 50 ? String(line.prefix(50)) + "…" : line) + "”"
        }.filter { !$0.isEmpty }.joined(separator: " · ")
        let marks = count == 1 ? "1 marca nova" : "\(count) marcas novas"
        // Which session it was meant for, and where the marks came from: a wrong one
        // shows at once, to you and to the agent.
        let session = terminal.name.replacingOccurrences(of: "`", with: "'")
        let places = terminal.pendingPlaces.prefix(2).joined(separator: ", ")
        let head = "📍 Aki → \(session): \(marks)" + (places.isEmpty ? "" : " (de \(places))")
            + (about.isEmpty ? "." : " — \(about).")
        // By code (no "#" in the command: a shell takes it as a comment): works pasted
        // into any terminal. Many marks: the session's list instead.
        // Codes only for Aki's own marks; one from elsewhere (the extension, the API):
        // the session's list, never a code that could name another mark.
        guard !codes.isEmpty, codes.count <= 8 || byCode, terminal.pendingIDs.allSatisfy({ $0.hasPrefix("aki_") }) else {
            return head + " Leia com `\(aki) list` (abra a foto só se o pedido for visual), resolva e feche com `\(aki) done <códigos>`."
                + " Se não forem para esta sessão, avise antes de mexer."
        }
        let list = codes.joined(separator: " ")
        return head + " Leia com `\(aki) show \(list)` (abra a foto só se o pedido for visual), resolva e feche com `\(aki) done \(list)`."
            + " Se não forem para esta sessão, avise antes de mexer."
    }

    /// The text in the input box of a rendered agent screen (the "❯" / "›" line between
    /// the rules, as Claude Code and Codex draw it), nil when it's empty.
    public static func draft(in lines: [String]) -> String? {
        let prompts: [Character] = ["❯", "›", ">"]
        // The last prompt line that sits right under a rule.
        guard let start = lines.indices.last(where: { i in
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            return i > 0 && line.first.map(prompts.contains) == true
                && lines[i - 1].trimmingCharacters(in: .whitespaces).hasPrefix("─")
        }) else { return nil }
        var text = String(lines[start].trimmingCharacters(in: .whitespaces).dropFirst())
        for line in lines[(start + 1)...] {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("─") { break }
            text += "\n" + line
        }
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Claude Code's grey suggestion when the box is empty.
        if typed.isEmpty || typed.hasPrefix("Try \"") { return nil }
        return typed
    }

    /// Orca's command line here. On Linux never a bare `orca`: that's GNOME's screen reader.
    public static var cli: String? {
        #if os(macOS)
        let candidates = ["/Applications/Orca.app/Contents/Resources/bin/orca"]
        #else
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates = [ProcessInfo.processInfo.environment["ORCA_CLI_COMMAND"], "\(home)/.config/orca/cli/bin/orca"].compactMap { $0 }
        for folder in (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/usr/bin").split(separator: ":") {
            candidates.append("\(folder)/orca-ide")
        }
        #endif
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// The session's own Orca tab: by the handle Orca put in its environment, and only
    /// while that tab is still in the session's folder. Never guessed by name.
    public static func tab(for terminal: AgentTerminal, cli: String) -> String? {
        guard let handle = terminal.orcaHandle,
              let data = Command.output(cli, ["terminal", "list", "--json", "--limit", "200"], timeout: 5),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tabs = (json["result"] as? [String: Any])?["terminals"] as? [[String: Any]]
        else { return nil }
        return tabs.first { tab in
            guard (tab["handle"] as? String) == handle, let path = tab["worktreePath"] as? String else { return false }
            return terminal.worktree == path || terminal.worktree.hasPrefix(path.hasSuffix("/") ? path : path + "/")
        }?["handle"] as? String
    }

    /// A new Orca tab in `folder` running `command`, brought forward. False without Orca
    /// or when Orca doesn't know that folder.
    public static func createTerminal(in folder: String, title: String?, command: String) -> Bool {
        guard let cli else { return false }
        var arguments = ["terminal", "create", "--worktree", "path:" + Worktree.root(of: folder), "--command", command, "--focus", "--json"]
        if let title, !title.isEmpty { arguments += ["--title", title] }
        guard let data = Command.output(cli, arguments, timeout: 10),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], json["error"] == nil
        else { return false }
        return true
    }

    /// Brings the session's Orca tab up (a double click on its ring). False when it has none.
    public static func show(_ terminal: AgentTerminal) -> Bool {
        guard let cli, let handle = tab(for: terminal, cli: cli) else { return false }
        return Command.output(cli, ["terminal", "switch", "--terminal", handle, "--json"], timeout: 5) != nil
    }

    /// Types the session's prompt (plus Enter) into its Orca tab. Something already
    /// written in its input box: ours goes after a blank line and both are sent together.
    /// False when the tab isn't found or Orca refuses.
    public static func deliver(to terminal: AgentTerminal, aki: String) -> Bool {
        attempt(to: terminal, aki: aki) == .sent
    }

    /// How a delivery went: `notFound` typed nothing (no Orca, no tab: safe to try again);
    /// `failed` may have typed part of it (never repeated by itself: it would type twice).
    public enum Outcome: Sendable, Equatable { case sent, notFound, failed }

    public static func attempt(to terminal: AgentTerminal, aki: String) -> Outcome {
        guard let cli, let handle = tab(for: terminal, cli: cli) else { return .notFound }
        return type(prompt(for: terminal, aki: aki), into: handle, cli: cli) ? .sent : .failed
    }

    private static func type(_ prompt: String, into handle: String, cli: String) -> Bool {
        func send(_ arguments: [String]) -> Bool {
            Command.output(cli, ["terminal", "send", "--terminal", handle] + arguments + ["--json"], timeout: 5) != nil
        }
        guard hasDraft(handle, cli: cli) else { return send(["--text", prompt, "--enter"]) }
        // The agent takes text after a blank line as a paste, which swallows an Enter
        // sent with it: the Enter goes on its own once the paste has landed.
        guard send(["--text", "\n\n" + prompt]) else { return false }
        Thread.sleep(forTimeInterval: 0.6)
        return send(["--text", "\r"])
    }

    static func hasDraft(_ handle: String, cli: String) -> Bool {
        guard let data = Command.output(cli, ["terminal", "read", "--terminal", handle, "--screen", "--json"], timeout: 5),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let lines = ((json["result"] as? [String: Any])?["terminal"] as? [String: Any])?["tail"] as? [String]
        else { return false }
        return draft(in: lines) != nil
    }
}
