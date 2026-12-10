import Foundation

/// Wiring Aki into the user's agents and shell (Settings' Connect and Install): Aki's MCP
/// in Claude Code and Codex, and the short `aki` command in ~/.local/bin. Runs through a
/// login shell, so the user's PATH (where `claude` and `codex` live) applies.
public enum AgentSetup {
    /// Where agents install themselves besides the PATH (Claude Code's own installer
    /// puts `claude` in ~/.local/bin).
    static let paths = #"export PATH="$HOME/.local/bin:$HOME/.claude/local:/usr/local/bin:$PATH"; "#

    static func shell(_ command: String) -> Bool {
        // The user's own shell, as a terminal starts it (login and interactive), so what it
        // sets up (nvm, a zsh PATH…) finds `claude` and `codex` as the terminal does.
        // (Half a minute at most: a shell that asks something would never end.)
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/bash"
        return Command.succeeds(shell, ["-ilc", paths + command], timeout: 30)
    }

    /// Already wired (Connected / Installed).
    public static func isConnected(_ key: String) -> Bool {
        switch key {
        case "claude": shell("command -v claude >/dev/null && claude mcp get aki >/dev/null 2>&1")
        case "codex": shell("command -v codex >/dev/null && codex mcp get aki >/dev/null 2>&1")
        case "cli": FileManager.default.isExecutableFile(atPath: NSHomeDirectory() + "/.local/bin/aki")
        default: false
        }
    }

    /// Wires one: the agent's MCP points at `binary mcp`; the command links to `binary`.
    public static func run(_ key: String, binary: String) -> Bool {
        let quoted = "'" + binary.replacingOccurrences(of: "'", with: "'\\''") + "'"
        switch key {
        case "claude":
            return shell("command -v claude >/dev/null && { claude mcp remove --scope user aki >/dev/null 2>&1; claude mcp add --scope user aki -- \(quoted) mcp; }")
        case "codex":
            return shell("command -v codex >/dev/null && { codex mcp remove aki >/dev/null 2>&1; codex mcp add aki -- \(quoted) mcp; }")
        case "cli":
            let link = NSHomeDirectory() + "/.local/bin/aki"
            // Already the command itself (installed there): nothing to link.
            if URL(filePath: binary).resolvingSymlinksInPath().path == URL(filePath: link).resolvingSymlinksInPath().path {
                return FileManager.default.isExecutableFile(atPath: link)
            }
            return shell("mkdir -p \"$HOME/.local/bin\" && ln -sf \(quoted) \"$HOME/.local/bin/aki\"")
        default:
            return false
        }
    }
}
