<p align="center">
  <a href="https://useaki.vercel.app">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="brand/logos/aki-logotipo-claro.svg">
      <img src="brand/logos/aki-logotipo.svg" width="200" alt="aki">
    </picture>
  </a>
</p>

<h3 align="center">The sidebar for your AI agents.</h3>

<p align="center">
  Point at anything on your Mac — a button, a line in the terminal, a whole area — say what should change,<br>
  and Claude Code, Codex or your agent of choice gets it in the right session. Or just ⌘V the crop anywhere.<br>
  See every Claude Code and Codex session (terminal, Claude app or Codex app) and which one needs you,<br>
  and how much of Claude's and Codex's weekly limit you've used. Use any part, or all of it.
</p>

<p align="center">
  <a href="https://useaki.vercel.app"><b>Website</b></a> ·
  <a href="#install"><b>Download</b></a> ·
  <a href="#how-it-works"><b>How it works</b></a> ·
  <a href="#shortcuts"><b>Shortcuts</b></a> ·
  <a href="https://x.com/muprataviera"><b>X</b></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-141414?style=flat-square&logo=apple&logoColor=F3EFE6" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-native-141414?style=flat-square" alt="Apple Silicon">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/muriloprataviera/aki?style=flat-square&color=FF3B1F&label=version" alt="Latest version"></a>
  <a href="../../actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/muriloprataviera/aki/ci.yml?branch=main&style=flat-square&label=CI" alt="CI"></a>
  <img src="https://img.shields.io/badge/Claude%20Code%20%C2%B7%20Codex%20%C2%B7%20Gemini%20%C2%B7%20opencode-works%20with-141414?style=flat-square" alt="Works with Claude Code, Codex, Gemini, opencode">
  <a href="https://x.com/muprataviera"><img src="https://img.shields.io/badge/follow-@muprataviera-141414?style=flat-square&logo=x" alt="Follow on X"></a>
</p>

<p align="center">
  <a href="https://useaki.vercel.app"><img src="docs/images/mark-element.gif" width="860" alt="Aki outlining an element in Chrome and writing a note for the agent"></a>
</p>

---

## Why

Telling an agent *what* to change is the slow part: take a screenshot, paste it, describe where to look, switch to the right terminal, hope it finds the element. Aki turns that into **point, say it, send**. The agent receives the exact element (selector, text, HTML, even the React source file), your note, and a crop only when a picture actually helps — so it spends tokens on the fix, not on guessing.

The other question while several agents run is *how am I doing this week?* The same sidebar answers it: how much of Claude's and Codex's weekly limit is gone, today's tokens and what they'd cost, and whether you're ahead of the pace — without another app.

**Use it your way.** On the first launch Aki asks how you'll use it: **only your week** (the limits and what today cost; no permissions at all), **only pointing**, or **both**. Change it any time in Appearance → Use Aki for.

## How it works

| | | |
|:-:|:-:|:-:|
| **1 · Point** | **2 · Say it** | **3 · Send** |
| <kbd>⇧⌘A</kbd>, then click an element, drag an area or hold <kbd>⌥</kbd> for lines of text. | Write what should change. Queue as many marks as you like; edit or drop any of them. | <kbd>⌘⏎</kbd>. Aki types the request into that session's terminal; the agent reads it over MCP and marks each one done. |

<table>
  <tr>
    <td width="50%"><img src="docs/images/mark-area.gif" alt="Dragging to mark an area"><br><b>Mark an area.</b> Drag over anything — a chart, a broken layout, a whole panel.</td>
    <td width="50%"><img src="docs/images/any-app.gif" alt="Marking in Finder and a terminal"><br><b>Any app.</b> Finder, Figma, Xcode, a terminal error. If it's on screen, it can be marked.</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/queue-send.gif" alt="Queue sent to the right session"><br><b>Queue &amp; send.</b> Marks wait in a queue; one send hands them all to the right session.</td>
    <td width="50%"><img src="docs/images/agent-reads.gif" alt="The agent reading the marks"><br><b>What your agent reads.</b> The page, the element, your note and a crop. It fixes each one and resolves it.</td>
  </tr>
</table>

<p align="center"><i>Want to try it without installing? The <a href="https://useaki.vercel.app">website</a> lets you mark the page itself.</i></p>

## Features

| | |
|---|---|
| 🎯 **Exact elements in Chrome, no extension** | Aki asks the page what's under the pointer: the element, a unique CSS selector, its text and HTML, the React component's source in dev builds. Works in Chrome, Brave, Edge, Arc and Vivaldi. |
| ⌨️ **Walk the screen with the keyboard** | <kbd>↑</kbd> <kbd>↓</kbd> <kbd>←</kbd> <kbd>→</kbd> move to the next thing above, below or beside, about the same size; <kbd>⇧</kbd> with the arrows adds the next one (the opposite arrow takes it back out); <kbd>⌘↑</kbd> takes what holds it, <kbd>⌘↓</kbd> goes back inside — even a CSS `::after` arrow; <kbd>⏎</kbd> marks it. |
| 🖥️ **Any app** | Elsewhere it uses macOS Accessibility: buttons, rows, tabs, the browser's own bar, floating panels. Areas and points work everywhere. |
| 📝 **Text first, pictures when they help** | Each mark carries the text it covers; a small crop goes along only when what you marked is visual. You can switch either on or off. |
| 🧭 **The right terminal, by itself** | A page on `localhost:3000` belongs to a worktree; Aki finds the session running it. Otherwise it goes to the session you picked. |
| ➕ **Start a session from the mark** | No terminal open yet? **+ New** on the marking card opens Claude or Codex in a new Orca tab, or a new conversation in the Claude or Codex app, in the project you pick — with your marks as its first message. |
| ⏱️ **Your agent wakes up** | Seconds after you stop, Aki types the request into the session's tab — and never glues it to something you were typing there. |
| 🟠 **One ring per session** | A sidebar on the screen edge shows every Claude Code / Codex session, grouped by project, with its state, context used, your 5-hour and weekly limits, and what's waiting. |
| 📊 **Your week at a glance** | A ring each for Claude and Codex with the share of the weekly limit used and today's tokens and cost at API prices. Hover for the 5-hour window, when each renews, the pace, today's share of the week, the last 7 days and the projects that used most. Want only that? Choose **Only my week** — no permissions needed. `aki usage` prints it in the terminal. |
| 🧹 **Screenshots piling up** | Every screenshot taken to show an agent is still on your Mac. Settings → Storage counts the ones on the Desktop, in Downloads and in your screenshot folder, and moves those older than 7, 30 or 90 days to the Trash in one click — nothing is deleted for good. |
| 📬 **Sent, then done** | A countdown on the session's ring until the request goes in; a ✓ when the agent has resolved every mark. |
| 🕘 **History** | <kbd>⇧⌘H</kbd> lists every mark with its size. Tick several (shift-click ticks a whole run) to send them to one session, mark them done or delete them at once; done marks clean themselves up. |
| ⚙️ **Yours to set** | Light or dark, Aki's red or your Mac's accent, four sizes, shortcuts you choose, nine languages (English, Português, Español, Français, Deutsch, 日本語, 中文, 한국어, Italiano). |
| 🔄 **Updates by itself** | Signed updates with an optional beta channel. |

## Works with

**Agents:** Claude Code · Codex · Gemini CLI · Grok CLI · opencode · Cursor Agent — anything that can run a command or speak MCP.<br>
**Terminals:** Orca (Aki types straight into the session's tab), plus any terminal for reading marks.<br>
**Launchers:** Raycast, Alfred, Shortcuts and Spotlight through `aki://` links.

## Install

**One line** (about a minute — downloads the latest version, puts it in Applications and opens it):

```sh
curl -fsSL https://aki-updates.vercel.app/aki-install.sh | sh
```

Or by hand:

1. Download the latest **`Aki-x.y.z.dmg`** from [Releases](../../releases) (or the [website](https://useaki.vercel.app)) and drag **Aki** to Applications.
2. First launch only: macOS asks to confirm an app from the internet — **System Settings → Privacy & Security → Open Anyway**. (The one-line install skips this.) Updates install without asking again.
3. Aki opens **Get started**: pick how you'll use it, then each permission below, why it's needed, and a button that takes you straight there. Each turns green when it's given. **Only my week** skips them all.

Apple Silicon, macOS 14 or later.

### Permissions, and why

| To… | Aki needs | Why |
|---|---|---|
| See what you mark (crop it, read its text) | **Screen Recording** | macOS asks this of any app that looks at the screen. Nothing is recorded; marks stay on your Mac until you send them to your agent. |
| Point at buttons, rows and tabs in any app | **Accessibility** | It's how Mac apps describe their buttons and lists to other apps. |
| Hand your marks to Claude Code or Codex | **Aki's MCP server** in the agent (Settings → Agents → *Connect*) | It's how agents get new tools. Sessions already open see it after a restart. |
| Pick the exact element on a web page | In the browser: **View → Developer → Allow JavaScript from Apple Events**, then allow Aki to control it | Aki asks the page itself which element is under the pointer — no extension. |
| Count and clear old screenshots (optional) | Access to **Desktop** and **Downloads**, asked by macOS the first time you click *Check* | That's where screenshots land. Old ones go to the Trash, never deleted for good. |

### Anonymous notices (telemetry)

Aki sends no usage data and no crash reports. The one exception is two small, anonymous notices, so the maker knows how many people use Aki and on which version (what to fix first, when an old version can be retired):

| When | What is sent |
|---|---|
| Aki is installed (about two minutes after the first launch) | Aki's version, macOS version, chip, preferred language |
| Aki updates to a new version | the same, plus the version it updated from |

The download host (`aki-updates.vercel.app`, on Vercel) adds the approximate state or region and country (never the city). **No account, no identifier, no IP address kept, nothing you mark or type.** They're on by default and explained in **Get started**; turn them off there or in **Settings → General → Privacy** — when off, nothing is sent. The code is short and readable: [`Sources/Aki/App/InstallPing.swift`](Sources/Aki/App/InstallPing.swift). Details in the [privacy notice](https://useaki.vercel.app/privacy).

### Where Aki lives

Aki is always on: the **bar at the edge of your screen** and the **pin in the menu bar** (mark, history, sidebar, settings). It stays out of the Dock and ⌘Tab, and shows there while Settings or History is open. Search "Aki" in Spotlight to open Settings; want it in the Dock? **Settings → General → App icon**.

## Shortcuts

| Keys | |
|---|---|
| <kbd>⇧⌘A</kbd> | Mark the screen |
| <kbd>⇧⌘H</kbd> | History |
| <kbd>⏎</kbd> | Add the mark to the queue |
| <kbd>⌘⏎</kbd> | Send (with a queue: the whole queue — the card also offers *Only this one*) |
| <kbd>⇥</kbd> | Next session |
| <kbd>↑</kbd> <kbd>↓</kbd> <kbd>←</kbd> <kbd>→</kbd> | Move to the next thing on screen (above, below, beside) |
| <kbd>⇧</kbd> + arrows | Add the next one to what's outlined (the opposite arrow takes it back out) |
| <kbd>⌘↑</kbd> <kbd>⌘↓</kbd> | Bigger (what holds it) · smaller (back inside) |
| <kbd>⇧</kbd> held | Use the page below as is (click, hover, menus); let go to mark again |
| <kbd>⌘Z</kbd> | Undo the last mark |
| <kbd>Space</kbd> while dragging | Move the whole area |
| <kbd>⏎</kbd> | Mark what's outlined |
| <kbd>⌥</kbd> | Lines of text instead of elements |
| <kbd>esc</kbd> | Leave (the queue is kept) |

Both global shortcuts can be changed in **Settings → Shortcuts**.

### Raycast, Alfred, Spotlight

Aki answers four links: `aki://mark`, `aki://history`, `aki://settings`, `aki://sidebar`.

- **Raycast:** Settings → Shortcuts → *Add to Raycast* writes four script commands to `~/.aki/raycast`; add that folder once in Raycast (Extensions → + → Add Script Directory). Each command can get its own hotkey. The same scripts live in [`integrations/raycast`](integrations/raycast).
- **Alfred** or any launcher: open the link.
- **Spotlight:** make a Shortcut that opens `aki://mark`; it shows up in Spotlight by its name.

## How Aki finds the right session

```mermaid
flowchart LR
    A["You mark something<br/>(⇧⌘A)"] --> B{"A page on<br/>localhost?"}
    B -- yes --> C["Port → process (lsof)<br/>→ its folder → worktree"]
    B -- no --> D["The session you picked<br/>in the sidebar"]
    C --> E["Open sessions<br/>~/.claude/sessions · running codex"]
    D --> E
    E --> F["Mark saved in ~/.aki<br/>for that session"]
    F --> G["Aki types the request<br/>into its Orca tab"]
    G --> H["Agent reads it<br/>MCP read_annotations · aki list"]
    H --> I["Fixes it, marks it done<br/>aki done &lt;id&gt;"]
```

Sessions come from Claude Code's own registry (`~/.claude/sessions`) and from the agent processes running on your Mac, matched to a worktree by their folder. Each ring in the sidebar is one of them.

## What your agent reads

Through the MCP tools (`read_annotations`, `wait_for_annotations`, `get_annotation_image`, `resolve_annotation`) or the `aki` command:

```sh
aki list        # marks for this folder / session
aki wait        # wait until new marks arrive
aki done <id>   # mark one as done
aki terminals   # agent sessions Aki sees
```

```text
## aki_1791130541219_0a9c912d  (2026-10-04 16:15)
page:     http://localhost:3000/
app:      Google Chrome — Halo Pro
comment:  Center it and make it huge
kind:     element
element:  <h1> section.hero > h1.hero-title
text:     Halo Pro
file:     src/components/Hero.tsx:42
```

## Privacy

Everything you mark stays on your Mac, in `~/.aki`. Aki's local server listens on `127.0.0.1` only and checks every request's origin. The usage rings read only the token counts in Claude Code's and Codex's own logs on your Mac, never the conversations. Nothing is sent anywhere except the update check and the optional, anonymous notices described in [Anonymous notices](#anonymous-notices-telemetry).

## Build from source

Needs the Xcode Command Line Tools (Swift 6) — no Xcode project.

```sh
scripts/dev-cert.sh   # once: a local signing identity, so macOS keeps permissions across builds
scripts/install.sh    # build, sign, put in /Applications and open
swift run AkiChecks   # checks
python3 scripts/check-translations.py   # every language complete, no repeated text
```

On Linux (Swift 6.1+), the shared core and the `aki` command build today; the desktop app is Mac-only for now:

```sh
swift build           # the aki command: list, wait, done, mcp, serve…
swift run AkiChecks   # checks
```

How it's built: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) · how to help: [CONTRIBUTING.md](CONTRIBUTING.md) · what changed: [CHANGELOG.md](CHANGELOG.md) · security reports: [SECURITY.md](SECURITY.md).

<details>
<summary><b>FAQ</b></summary>

**Does it need a browser extension?** No. Chrome-based browsers answer through Apple Events (turn on *View → Developer → Allow JavaScript from Apple Events* once).

**Does it send screenshots to my agent?** Only when you mark something visual, and you can switch it off per mark. Text is the default: cheaper and more precise.

**Which terminal do I need?** Any, to read marks. Aki types the request into the session by itself in Orca and in the Claude and Codex apps; elsewhere the agent picks marks up with `aki wait` or when you ask.

**Do I need a session open first?** No. **+ New** opens one for the marks, in Orca or in the Claude or Codex app.

**Intel Macs?** Not yet.

</details>

## Credits

Aki builds on ideas and code from [Codenotch](https://github.com/vinzdg/codenotch), [Vibe Annotations](https://github.com/RaphaelRegnier/vibe-annotations) (MIT version), [Annotate](https://github.com/epilande/Annotate), [react-grab](https://github.com/aidenybai/react-grab) and [@medv/finder](https://github.com/antonmedv/finder), and updates with [Sparkle](https://sparkle-project.org). Their notices are in [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES).

## License

[Functional Source License 1.1](LICENSE) (FSL-1.1-ALv2) © 2026 Murilo Prataviera. Use it, read it, change it and send improvements — anything except building a product that competes with Aki. Each version becomes Apache-2.0 two years after its release. Made by [Murilo Prataviera](https://github.com/muriloprataviera) · [X](https://x.com/muprataviera) · [Instagram](https://www.instagram.com/muriloprataviera).
