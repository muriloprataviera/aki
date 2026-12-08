import AkiCLI
import Foundation

// Linux's `aki`: for now the command shared by every system (marks, MCP, the local
// server). The desktop shell (marking, the sidebar) comes on top of it.
await CLI.run(Array(CommandLine.arguments.dropFirst()))
