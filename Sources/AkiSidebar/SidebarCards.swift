import AkiCore
import AkiText
import Foundation

/// What a ring's card says: a session's, the "+N" drawer's, an AI's limits.
public enum SidebarCards {
    static let title = 13.7
    static let body = 9.5

    static func text(_ s: String, _ color: RGBA = SidebarLook.secondary, size: Double = body, weight: Int = 400, mono: Bool = false) -> SceneSpan {
        SceneSpan(s, size: size, weight: weight, color: color, mono: mono ? true : nil)
    }

    static func block(_ kind: CardBlock.Kind, _ edit: (inout CardBlock) -> Void = { _ in }) -> CardBlock {
        var b = CardBlock(kind)
        edit(&b)
        return b
    }

    static func card(for ring: Ring, index: Int, layout: SidebarLayout, inputs: SidebarInputs, selection: RingSelection,
                     pinned: Bool) -> SceneCard? {
        let blocks: [CardBlock]
        switch ring {
        case .terminal(let t): blocks = terminal(t, inputs: inputs, actionsFirst: layout.tailDirection == .down)
        case .more(let sessions): blocks = more(sessions, inputs: inputs, selection: selection, hidden: false)
        case .hidden(let sessions): blocks = more(sessions, inputs: inputs, selection: selection, hidden: true)
        case .usage(let limits): blocks = usage(limits, inputs: inputs)
        case .searching:
            blocks = [block(.paragraph) {
                $0.spans = [text(L10n.t("Looking for your open sessions (terminals, the Claude and Codex apps)…"), SidebarLook.paper)]
                $0.maxLines = 4
            }]
        case .agent(let group): blocks = agentGroup(group, inputs: inputs)
        }
        let style = CardStyle()
        // Lines of one list sit closer than the card's sections (the Mac's inner stacks).
        var spaced = blocks
        for i in spaced.indices.dropFirst() {
            let (before, now) = (spaced[i - 1].kind, spaced[i].kind)
            switch (before, now) {
            case (.action, .action): spaced[i].gap = style.actionSpacing
            case (.item, .item) where spaced[i].lines != nil: spaced[i].gap = style.actionSpacing
            case (.row, .item), (.item, .item), (.action, .item), (.title, .item): spaced[i].gap = style.itemSpacing
            // The send button sits a little apart from the list above it.
            case (.item, .button): spaced[i].gap = style.itemSpacing + 3
            // A limit: its title, bar and line close together.
            case (.row, .bar), (.bar, .paragraph): spaced[i].gap = 3
            default: break
            }
        }

        let slot = layout.cardSlot(index)
        let anchor: [Double] = switch layout.tailDirection {
        case .up: [slot.midX, slot.maxY]
        case .down: [slot.midX, slot.minY]
        case .leading: [slot.maxX, slot.midY]
        case .trailing: [slot.minX, slot.midY]
        }
        let side: String = switch layout.tailDirection {
        case .up: "up"
        case .down: "down"
        case .leading: "left"
        case .trailing: "right"
        }
        var card = SceneCard(id: ring.id, anchor: anchor, side: side, width: Double(SidebarLayout.cardWidth), blocks: spaced, pinned: pinned)
        // Only the usage card is cut to its room (the Mac's FitColumn); the others grow.
        if case .usage = ring { card.maxHeight = Double(SidebarLayout.cardMaxHeight) - 6 }
        return card
    }

    /// The Mac says so by name; elsewhere, "this computer".
    #if os(macOS)
    static let onMac = true
    #else
    static let onMac = false
    #endif

    /// "now", "4 min", "2 h", "3 d".
    public static func ago(_ date: Date, now: Date = Date()) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 1 { return L10n.t("now") }
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 60 * 24 { return "\(minutes / 60) h" }
        return "\(minutes / 60 / 24) d"
    }

    /// When it renews, by the clock: "↻ 13:50 · 1h20" today, "↻ qui. 12:00 · 23h30"
    /// within a day, "↻ qui. 12:00" further off; `short`: only how long within a day.
    public static func renews(_ date: Date, short: Bool = false, now: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = L10n.locale
        format.setLocalizedDateFormatFromTemplate(Calendar.current.isDateInToday(date) ? "HH:mm" : "EEE HH:mm")
        let when = "↻ " + format.string(from: date)
        let left = max(0, Int(date.timeIntervalSince(now) / 60))
        guard left < 24 * 60 else { return when }
        let howLong = left >= 60 ? "\(left / 60)h\(String(format: "%02d", left % 60))" : "\(left) min"
        return short ? "↻ " + howLong : when + " · " + howLong
    }

    static func stateColor(_ state: AgentTerminal.State) -> RGBA {
        switch state {
        case .waiting: SidebarLook.red
        case .working, .shell: SidebarLook.paper
        case .listening: SidebarLook.secondary
        case .idle: SidebarLook.ringTrack
        }
    }

    // MARK: A session

    static func terminal(_ t: AgentTerminal, inputs: SidebarInputs, actionsFirst: Bool) -> [CardBlock] {
        let brand = SidebarLook.brand(t.agent)
        let destination = inputs.destination == t.id
        var blocks: [CardBlock] = []
        let actions = sessionActions(t, destination: destination, inputs: inputs)
        if actionsFirst { blocks += actions + [block(.hairline)] }
        let project = URL(filePath: t.worktree).lastPathComponent
            .replacingOccurrences(of: #"^\d+[_\-. ]+"#, with: "", options: .regularExpression)
        blocks.append(block(.header) {
            $0.agent = t.agent.rawValue
            $0.fill = brand.fill
            $0.glyph = brand.glyph
            $0.lines = [
                [text(t.name, SidebarLook.paper, size: title, weight: 600)],
                [text(t.agent.displayName, brand.fill == SidebarLook.white ? SidebarLook.secondary : brand.fill, weight: 600)],
                [text([project, t.branch, t.orcaHandle != nil ? "\(L10n.t("in")) Orca" : nil].compactMap { $0 }.joined(separator: " · "))],
            ]
        })
        blocks.append(block(.hairline))
        blocks.append(block(.row) {
            $0.color = stateColor(t.state)
            $0.spans = [text(SidebarComposer.stateWord(t.state), SidebarLook.paper, weight: 600)]
            $0.trailing = t.updatedAt.map { [text(ago($0, now: inputs.now))] }
        })
        // How much this session has been sent (pictures and data).
        if let sent = inputs.sent[t.id], sent.marks > 0 {
            blocks.append(block(.row) {
                $0.spans = [text(L10n.t("Sent"), SidebarLook.paper)]
                $0.trailing = [text("\(ByteCountFormatter.string(fromByteCount: Int64(sent.bytes), countStyle: .file)) · \(sent.marks) \(L10n.t(sent.marks == 1 ? "mark" : "marks"))")]
            })
        }
        // Claude Code's own numbers: this session's context, the account's limits.
        func meter(_ title: String, _ percent: Int, _ detail: String?) -> CardBlock {
            block(.meter) {
                $0.spans = [text(title)]
                $0.value = Double(min(max(percent, 0), 100)) / 100
                $0.color = SidebarLook.red
                $0.trailing = [text("\(percent)%", SidebarLook.paper, weight: 600)]
                $0.detail = [text(detail ?? "")]
            }
        }
        if let status = inputs.claudeStatus[t.id], let context = status.contextPercent {
            blocks.append(meter(L10n.t("Context"), context, status.model?.replacingOccurrences(of: "Claude ", with: "")))
        }
        if t.agent == .claude, let limits = ClaudeStatus.latestLimits(in: inputs.claudeStatus) {
            if let five = limits.fiveHour {
                blocks.append(meter("5h", five.percent, five.resets.map { renews($0, short: true, now: inputs.now) }))
            }
            if let week = limits.week {
                blocks.append(meter(L10n.t("Week"), week.percent, week.resets.map { renews($0, short: true, now: inputs.now) }))
            }
        }
        if let message = t.lastMessage {
            blocks.append(block(.paragraph) {
                $0.spans = [text(message.replacingOccurrences(of: "**", with: ""))]
                $0.maxLines = 4
            })
        }
        if !t.pendingComments.isEmpty {
            blocks.append(block(.hairline))
            // (An app's marks still open went without a confirmation: its send button stays.)
            if t.undelivered == 0, inputs.delivery[t.id] == nil, !inputs.viaApp.contains(t.id) {
                // Already with the agent: one box; a click opens them in its History.
                blocks.append(block(.queue) {
                    $0.icon = "tray.full"
                    $0.trailingIcon = "chevron.right"
                    $0.spans = [text("\(t.pending) \(L10n.t("with the agent"))", SidebarLook.paper, weight: 600)]
                    $0.lines = t.pendingComments.map { [text($0)] }
                    $0.color = inputs.selection.number(of: t.id).map { SidebarLook.hue(number: $0) } ?? SidebarLook.hue(for: t.id)
                    $0.action = "queue|" + t.id
                })
            } else {
                blocks.append(block(.row) {
                    $0.spans = [text(L10n.t("Pending"), SidebarLook.paper)]
                    $0.trailing = [text("\(t.pending)")]
                })
                for comment in t.pendingComments {
                    blocks.append(block(.item) {
                        $0.color = SidebarLook.red
                        $0.spans = [text(comment, SidebarLook.paper)]
                        $0.maxLines = 2
                    })
                }
                blocks.append(deliverButton(t, inputs: inputs))
            }
        }
        if !actionsFirst { blocks += [block(.hairline)] + actions }
        return blocks
    }

    /// Types the request into the session's tab: its state while it goes, or the wait
    /// before it goes by itself (the Mac's deliverButton).
    static func deliverButton(_ t: AgentTerminal, inputs: SidebarInputs) -> CardBlock {
        block(.button) {
            let state = inputs.delivery[t.id]
            let wait = state == nil ? inputs.deliverAt[t.id] : nil
            $0.icon = switch state {
            case .sending: "spinner"
            case .sent: "checkmark.circle.fill"
            case .pasted: "text.cursor"
            case .held: "hand.raised.fill"
            case .failed: "exclamationmark.triangle.fill"
            case nil: "send"
            }
            let words = switch state {
            case nil where wait != nil: "Sending to the terminal in"
            case .sending: "Sending…"
            case .sent: "Sent to the terminal"
            case .pasted: "Left in its box: click to send"
            case .held: "It's asking you something: answer it first"
            case .failed where inputs.viaApp.contains(t.id): "Couldn't send it"
            case .failed: "Couldn't find its tab"
            default: "Send to the terminal now"
            }
            $0.spans = [text(L10n.t(words), SidebarLook.paper, weight: 600)]
            if let wait {
                $0.countdown = [wait.start.timeIntervalSince1970, wait.end.timeIntervalSince1970]
            } else if state == nil, inputs.preferences.autoDeliver {
                $0.trailing = [text(inputs.preferences.waitLabel, SidebarLook.paper.opacity(0.8))]
            }
            $0.fill = inputs.selection.number(of: t.id).map { SidebarLook.hue(number: $0) } ?? SidebarLook.hue(for: t.id)
            $0.action = "deliver|" + t.id
            $0.keep = true
        }
    }

    static func sessionActions(_ t: AgentTerminal, destination: Bool, inputs: SidebarInputs) -> [CardBlock] {
        var list: [CardBlock] = [
            block(.action) {
                $0.icon = "viewfinder"
                $0.spans = [text(L10n.t("Mark the screen for this"))]
                $0.keys = inputs.markKeys
                $0.action = "mark|" + t.id
            },
            block(.action) {
                $0.icon = destination ? "checkmark.circle.fill" : "scope"
                $0.spans = [text(L10n.t(destination ? "Marks go here" : "Send marks here"), destination ? SidebarLook.paper : SidebarLook.secondary)]
                $0.action = "term|" + t.id
            },
            block(.action) {
                $0.icon = "history"
                $0.spans = [text(L10n.t("History of this session"))]
                $0.keys = inputs.historyKeys
                $0.action = "history|" + t.id
            },
        ]
        if t.pending > 0 {
            list.append(block(.action) {
                $0.icon = "arrow.left.arrow.right"
                $0.spans = [text("\(L10n.t("Move marks to")) (\(t.pending))…")]
                $0.action = "move|" + t.id
            })
        }
        list.append(block(.action) {
            $0.icon = "eye.slash"
            $0.spans = [text(L10n.t("Hide this session"))]
            $0.action = "hide|" + t.id
        })
        // (The card never cuts its actions: what's above them goes first.)
        for i in list.indices { list[i].keep = true }
        return list
    }

    // MARK: The "+N" drawer

    static func more(_ sessions: [AgentTerminal], inputs: SidebarInputs, selection: RingSelection, hidden: Bool) -> [CardBlock] {
        var blocks: [CardBlock] = [
            block(.paragraph) {
                $0.spans = [text(hidden
                    ? "\(sessions.count) \(L10n.t(sessions.count == 1 ? "hidden session" : "hidden sessions"))"
                    : "\(sessions.count) \(L10n.t("more terminals"))", SidebarLook.paper, size: title, weight: 600)]
            },
        ]
        if hidden {
            blocks.append(block(.paragraph) {
                $0.spans = [text(L10n.t("They're out of the sidebar. Show one to bring its ring back."))]
                $0.maxLines = 3
            })
        }
        blocks.append(block(.hairline))
        // The quiet ones first; the ones you hid apart, under their own title. As many as
        // the card and the screen have room for (a row ~52, a screen row ~48).
        let byYou = hidden ? [] : sessions.filter { inputs.preferences.hiddenTerminals.contains($0.id) }
        let quiet = sessions.filter { t in !byYou.contains { $0.id == t.id } }
        let card = Double(SidebarLayout.cardMaxHeight) - 2 * Double(SidebarLayout.cardPadding) - (hidden ? 170 : 130)
        let screenRows = inputs.workArea.h > 0 ? Int((inputs.workArea.h - 220) / 48) : Int.max
        let room = max(3, min(Int(card / 52), screenRows))
        let shownQuiet = Array(quiet.prefix(room))
        let shownByYou = Array(byYou.prefix(max(0, room - shownQuiet.count)))
        blocks += shownQuiet.map { session($0, inputs: inputs, selection: selection, hidden: hidden) }
        if !shownByYou.isEmpty {
            if !shownQuiet.isEmpty { blocks.append(block(.hairline)) }
            blocks.append(block(.title) { $0.spans = [text(L10n.t("Hidden sessions"), weight: 600)] })
            blocks += shownByYou.map { session($0, inputs: inputs, selection: selection, hidden: true) }
        }
        let left = sessions.count - shownQuiet.count - shownByYou.count
        if left > 0 {
            blocks.append(block(.paragraph) { $0.spans = [text(L10n.t("+{n} more").replacingOccurrences(of: "{n}", with: "\(left)"))] })
        }
        if hidden, sessions.count > 1 {
            blocks.append(block(.action) {
                $0.spans = [text(L10n.t("Show all"), weight: 600)]
                $0.action = "unhideall|all"
            })
        }
        if !hidden {
            blocks.append(block(.hairline))
            blocks.append(block(.action) {
                $0.icon = "history"
                $0.spans = [text(L10n.t("This week's sessions…"), weight: 600)]
                $0.action = "history|@sessions"
                $0.keep = true
            })
        }
        return blocks
    }

    /// A session's line in the "+N" list (the Mac's SessionLine): its name (bold when marks
    /// go there), the agent and where it runs, and what it's doing when it's busy.
    static func session(_ t: AgentTerminal, inputs: SidebarInputs, selection: RingSelection, hidden: Bool) -> CardBlock {
        block(.item) {
            let destination = inputs.destination == t.id
            $0.agent = t.agent.rawValue
            $0.live = t.state.rawValue
            $0.color = selection.number(of: t.id).map { SidebarLook.hue(number: $0) } ?? SidebarLook.hue(for: t.id)
            var lines: [[SceneSpan]] = [
                [text(t.name, SidebarLook.paper, weight: destination ? 600 : 400)],
                [text([t.agent.displayName, t.hostApp.map { "\(L10n.t("in")) \($0)" }].compactMap { $0 }.joined(separator: " · "))],
            ]
            // The state worth reading at a glance; idle says nothing.
            switch t.state {
            case .waiting: lines.append([text(SidebarComposer.stateWord(t.state), SidebarLook.red)])
            case .working, .shell: lines.append([text(SidebarComposer.stateWord(t.state))])
            case .listening, .idle: break
            }
            $0.lines = lines
            // The line picks it as the destination, hidden or not; its eye hides or shows it.
            $0.action = "term|" + t.id
            $0.secondAction = "hide|" + t.id
            $0.trailingIcon = hidden ? "eye" : "eye.slash"
            $0.trailingText = hidden ? [text(L10n.t("Show"), SidebarLook.paper, weight: 600)] : nil
            $0.chosen = destination ? true : nil
        }
    }

    // MARK: An AI's limits

    /// The week's projects, worktrees of one project summed under its name (as the bar groups them).
    static func projectShares(_ spend: TokenSpend, names: [String: String]) -> [(key: String, value: (share: Double, cost: Double))] {
        var sums: [String: (share: Double, cost: Double)] = [:]
        for project in spend.projects {
            let label = project.path.isEmpty ? L10n.t("Other")
                : SidebarProjects.label(SidebarProjects.key(ofWorktree: project.path), given: names, worktree: project.path)
            sums[label, default: (0, 0)].share += project.share
            sums[label, default: (0, 0)].cost += project.total.cost
        }
        return sums.sorted { $0.value.share > $1.value.share }
    }

    /// All time's figures: the streak and the busiest day (value, label).
    static func allTimeFigures(_ spend: TokenSpend) -> [[String]] {
        var figures: [[String]] = []
        if spend.streak > 0 { figures.append(["\(spend.streak) · \(spend.longestStreak)", L10n.t("In a row") + " · " + L10n.t("best")]) }
        if let busiest = spend.busiest {
            let day = DateFormatter()
            day.locale = L10n.locale
            day.setLocalizedDateFormatFromTemplate("ddMM")
            figures.append([TokenSpend.short(busiest.total.tokens), L10n.t("Busiest day") + " · " + day.string(from: busiest.start)])
        }
        return figures
    }

    static func usage(_ limits: UsageLimits, inputs: SidebarInputs) -> [CardBlock] {
        let now = inputs.now
        var blocks: [CardBlock] = [block(.header) {
            $0.agent = limits.agent.rawValue
            $0.glyph = SidebarLook.paper
            $0.lines = [[text(limits.agent.displayName, SidebarLook.paper, size: title, weight: 600)]]
            $0.trailing = limits.updated > .distantPast ? [text(ago(limits.updated, now: now))] : nil
            $0.small = true
        }]
        if limits.week == nil, limits.fiveHour == nil, limits.month == nil {
            blocks.append(block(.paragraph) {
                $0.spans = [text(L10n.t(limits.agent == .claude
                    ? "Its numbers show once Claude reports them: send a message in the Claude app or Claude Code."
                    : "Its numbers show once Codex reports them: send a message in Codex."))]
                $0.maxLines = 3
            })
        }
        func limitBlock(_ title: String, _ limit: ClaudeStatus.Limit, length: TimeInterval) {
            blocks.append(block(.row) {
                $0.spans = [text(title, SidebarLook.paper, weight: 600)]
                $0.trailing = limit.resets.map { [text(renews($0, now: now))] }
            })
            blocks.append(block(.bar) {
                $0.value = Double(limit.percent) / 100
                $0.color = SidebarLook.band(limit.percent)
            })
            var line = [text("\(limit.percent)% \(L10n.t("used")) · \(max(0, 100 - limit.percent))% \(L10n.t("left"))", SidebarLook.paper)]
            if let resets = limit.resets, resets.timeIntervalSince(now) > 0 {
                let gone = 1 - min(resets.timeIntervalSince(now) / length, 1)
                let pace = (Double(min(limit.percent, 100)) / 100 - gone) * 100
                if abs(pace) >= 1 {
                    line.append(text(" · \(Int(abs(pace).rounded()))% " + L10n.t(pace > 0 ? "over the pace" : "under the pace"),
                                     pace > 0 ? SidebarLook.red : SidebarLook.secondary))
                }
            }
            blocks.append(block(.paragraph) {
                $0.spans = line
                $0.maxLines = 1
            })
        }
        if let week = limits.week { limitBlock(L10n.t("Week"), week, length: 7 * 24 * 3600) }
        if let five = limits.fiveHour { limitBlock(L10n.t("5-hour session"), five, length: 5 * 3600) }
        if let month = limits.month { limitBlock(L10n.t("Month"), month, length: 30 * 24 * 3600) }
        // Claude's resets live on claude.ai.
        if limits.agent == .claude {
            blocks.append(block(.row) {
                $0.spans = [text(L10n.t("Limit resets"), SidebarLook.paper, weight: 600)]
                $0.trailingText = [text(L10n.t("Reset in Claude"), SidebarLook.paper, weight: 600)]
                $0.trailingIcon = "arrow.up.right"
                $0.action = "reset|claude"
            })
        }
        if let week = limits.week, let pace = UsageLimits.pace(of: week, now: now), let resets = week.resets {
            // Today's allowance so far ends at the end of today's seventh of the week.
            let day: TimeInterval = 24 * 3600
            let start = resets.addingTimeInterval(-7 * day)
            let index = min(6, Int(min(max(now.timeIntervalSince(start), 0), 7 * day) / day))
            let ends = index == 6 ? resets : start.addingTimeInterval(Double(index + 1) * day)
            blocks.append(block(.row) {
                $0.spans = [text(L10n.t("Pace"), SidebarLook.paper, weight: 600)]
                $0.trailing = [text(renews(ends, now: now))]
            })
            blocks.append(block(.bar) {
                $0.value = Double(pace) / 100
                $0.color = SidebarLook.band(.today, pace)
            })
            blocks.append(block(.paragraph) {
                $0.spans = [text("\(pace)% \(L10n.t("of an even week's pace so far (under 100% is on track)"))",
                                 pace > 100 ? SidebarLook.red : SidebarLook.secondary)]
                $0.maxLines = 1
            })
        }
        let spend = inputs.spend[limits.agent.rawValue]
        if let spend {
            blocks.append(block(.hairline))
            blocks.append(block(.row) {
                $0.spans = [text(L10n.t("Today"), SidebarLook.paper)]
                $0.trailing = [text("\(TokenSpend.short(spend.today.tokens)) \(L10n.t("tokens")) · \(TokenSpend.money(spend.today.cost))")]
            })
            blocks.append(block(.row) {
                $0.spans = [text(L10n.t("This week"), SidebarLook.paper)]
                $0.trailing = [text("\(TokenSpend.short(spend.week.tokens)) \(L10n.t("tokens")) · \(TokenSpend.money(spend.week.cost))")]
            })
            let initial = DateFormatter()
            initial.locale = L10n.locale
            initial.setLocalizedDateFormatFromTemplate("EEEEE")
            blocks.append(block(.chart) {
                $0.values = spend.days.map { Double($0.total.tokens) }
                $0.labels = spend.days.map { initial.string(from: $0.start) }
                $0.value = 26
            })
        }
        // As much as the room holds (what's above always): the week's models and projects,
        // then all time. The link to the rest always shows.
        var week: [CardBlock] = []
        if let spend {
            func share(_ label: String, _ share: Double, _ cost: Double) -> CardBlock {
                block(.row) {
                    $0.spans = [text(label, SidebarLook.paper)]
                    $0.columns = [[text("\(Int((share * 100).rounded()))%", mono: true)], [text(TokenSpend.money(cost), mono: true)]]
                    $0.columnWidth = 38
                    $0.middle = true
                }
            }
            if !spend.models.isEmpty {
                week.append(block(.hairline))
                week.append(block(.title) { $0.spans = [text(L10n.t("Models this week"), SidebarLook.paper, weight: 600)] })
                for m in spend.models.prefix(4) { week.append(share(TokenSpend.modelName(m.name), m.share, m.total.cost)) }
                if !spend.efforts.isEmpty {
                    week.append(block(.row) {
                        $0.spans = [text(L10n.t("Effort"), SidebarLook.paper)]
                        $0.trailing = [text(spend.efforts.prefix(3).map { "\($0.name) \(Int(($0.share * 100).rounded()))%" }.joined(separator: " · "))]
                        $0.gap = 5
                    })
                }
            }
            let projects = projectShares(spend, names: inputs.preferences.projectNames)
            if !projects.isEmpty {
                week.append(block(.hairline))
                week.append(block(.title) { $0.spans = [text(L10n.t("Used most this week"), SidebarLook.paper, weight: 600)] })
                for p in projects.prefix(4) { week.append(share(p.key, p.value.share, p.value.cost)) }
            }
            week.append(block(.paragraph) {
                $0.spans = [text(L10n.t("$ at API prices, an estimate: your plan is a flat fee."), SidebarLook.secondary.opacity(0.8))]
                $0.maxLines = 3
                $0.gap = 5
            })
        } else {
            week.append(block(.hairline))
            week.append(block(.paragraph) { $0.spans = [text(L10n.t("Counting tokens…"))] })
        }
        var allTime: [CardBlock] = []
        if let spend {
            let figures = allTimeFigures(spend)
            if !figures.isEmpty {
                allTime.append(block(.hairline))
                allTime.append(block(.title) { $0.spans = [text(L10n.t("All time"), SidebarLook.paper, weight: 600)] })
                allTime.append(block(.figures) { $0.figures = figures; $0.gap = 5 })
                if spend.weeks.count > 1 {
                    allTime.append(block(.chart) {
                        $0.values = spend.weeks.map { Double($0.total.tokens) }
                        $0.value = 26
                        $0.gap = 5
                    })
                    allTime.append(block(.paragraph) {
                        $0.spans = [text(L10n.t("Tokens per week"), SidebarLook.secondary.opacity(0.8))]
                        $0.gap = 2
                    })
                }
                allTime.append(block(.paragraph) {
                    $0.spans = [text(L10n.t(SidebarCards.onMac ? "From the logs on this Mac." : "From the logs on this computer."), SidebarLook.secondary.opacity(0.8))]
                    $0.gap = 5
                })
            }
        }
        // The limits part is always kept; the week's part and all time only whole.
        for i in blocks.indices { blocks[i].keep = true }
        blocks.append(block(.hairline) { $0.keep = true })
        blocks.append(block(.action) {
            $0.spans = [text(L10n.t("Models, projects and all time"), SidebarLook.secondary, weight: 600)]
            $0.trailingIcon = "arrow.up.right"
            $0.action = "usagedetails|" + limits.agent.rawValue
            $0.keep = true
        })
        // The week's part and all time are one stack at 5 apart (the Mac's), after the card's spacing.
        // Each part is its own stack, 5 apart inside (the Mac's UsageDetails).
        func tight(_ part: [CardBlock]) -> [CardBlock] {
            part.enumerated().map { i, b in var b = b; if i > 0 { b.gap = 5 }; return b }
        }
        return Array(blocks.dropLast(2)) + groupTag(tight(week), "week") + groupTag(tight(allTime), "all") + Array(blocks.suffix(2))
    }

    /// The "by agent" ring's card: its folders, each with its state (the Mac's GroupCard).
    static func agentGroup(_ group: AgentGroup, inputs: SidebarInputs) -> [CardBlock] {
        let count = group.sessions.count
        var blocks: [CardBlock] = [block(.header) {
            $0.agent = group.agent.rawValue
            $0.glyph = SidebarLook.paper
            $0.small = true
            $0.value = 22  // its mark's size (the Mac's 22 pt)
            $0.lines = [[text(group.agent.displayName, SidebarLook.paper, size: title, weight: 600)],
                        [text("\(count) \(L10n.t(count == 1 ? "terminal" : "terminals"))")]]
            $0.trailing = group.pending > 0 ? [text("\(group.pending) \(L10n.t("pending"))", SidebarLook.red, weight: 600)] : nil
        }, block(.hairline)]
        if group.sessions.isEmpty && group.hidden.isEmpty {
            blocks.append(block(.paragraph) { $0.spans = [text(L10n.t("No terminals open right now."))] })
        }
        // The folder whose session gets the marks.
        let chosen = inputs.terminals.first { $0.id == inputs.destination }?.worktree
        func shortName(_ name: String) -> String {
            let trimmed = name.replacingOccurrences(of: #"^\d+[_\-. ]+"#, with: "", options: .regularExpression)
            return trimmed.isEmpty ? name : trimmed
        }
        func row(_ s: AgentSession, hidden: Bool) -> CardBlock {
            let base = shortName(s.name)
            let clash = inputs.sessions.contains { $0.worktree != s.worktree && shortName($0.name) == base }
            let label = clash ? s.branch.map { "\(base) · \($0)" } ?? base : base
            let selected = !hidden && chosen == s.worktree
            let status = s.pending > 0 ? "\(s.pending) \(L10n.t("pending"))" : s.working ? L10n.t("working")
                : s.listening ? L10n.t("listening") : s.branch ?? L10n.t("idle")
            return block(.item) {
                $0.color = s.pending > 0 ? SidebarLook.red : s.working || s.listening ? SidebarLook.red : SidebarLook.ringTrack
                $0.hollow = s.pending == 0 && (s.working || s.listening) ? true : nil
                $0.spans = [text(label, hidden ? SidebarLook.secondary : SidebarLook.paper, weight: selected ? 600 : 400)]
                $0.middle = true
                // The line picks the folder; its eye (with the pointer on it, or when it's
                // hidden) hides or shows it.
                $0.action = "row|\(group.agent.rawValue)|\(s.worktree)"
                $0.secondAction = "eye|" + s.worktree
                $0.trailingIcon = hidden ? "eye" : "eye.slash"
                if !hidden { $0.trailing = [text(status, s.pending > 0 ? SidebarLook.red : SidebarLook.secondary)] }
                $0.chosen = selected ? true : nil
                $0.gap = 3
            }
        }
        for s in group.sessions.prefix(10) { blocks.append(row(s, hidden: false)) }
        if !group.hidden.isEmpty {
            blocks.append(block(.title) { $0.spans = [text(L10n.t("Hidden terminals"), SidebarLook.secondary, weight: 600)] })
            for s in group.hidden { blocks.append(row(s, hidden: true)) }
        }
        return blocks
    }

    /// Blocks that only show together (the card drops them all or none).
    private static func groupTag(_ list: [CardBlock], _ group: String) -> [CardBlock] {
        list.map { var b = $0; b.group = group; return b }
    }
}
