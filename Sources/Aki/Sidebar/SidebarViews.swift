// Visual language from Codenotch's NotchRootView, ProviderRing, SettingsHandle and
// TooltipCard (MIT, Copyright (c) 2026 Vinz, https://github.com/vinzdg/codenotch).

import AkiCore
import AppKit
import SwiftUI

/// Text colour for a surface that isn't Aki's own (Settings stays dark in the light
/// theme): nil, the theme's.
private struct AkiPrimaryKey: EnvironmentKey { static let defaultValue: Color? = nil }
extension EnvironmentValues {
    var akiPrimary: Color? {
        get { self[AkiPrimaryKey.self] }
        set { self[AkiPrimaryKey.self] = newValue }
    }
}

enum AkiPalette {
    // The brand (brand/tokens.json): paper, ink and one red, #FF3B1F, only on what
    // marks something. No gradients, no neon. Night is the dark surface.
    /// The theme and accent in effect (read inside views, so they redraw on change).
    @MainActor private static var dark: Bool { Preferences.shared.isDark }
    @MainActor static var red: Color {
        let p = Preferences.shared
        _ = p.macAccentTick  // redraw when the Mac's accent changes
        return p.accent.color
    }
    static let redPress = Color(red: 226 / 255, green: 48 / 255, blue: 15 / 255)  // #E2300F
    static let paperFixed = Color(red: 243 / 255, green: 239 / 255, blue: 230 / 255)  // #F3EFE6
    static let inkFixed = Color(red: 20 / 255, green: 20 / 255, blue: 20 / 255)       // #141414
    /// Text and icons on Aki's surfaces (paper on night, ink on paper).
    @MainActor static var fg: Color { dark ? paperFixed : inkFixed }
    /// Aki's surfaces (night, or paper in light).
    @MainActor static var bg: Color { dark ? Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255) : paperFixed }
    @MainActor static var paper: Color { fg }
    @MainActor static var night: Color { bg }
    @MainActor static var night2: Color { dark ? Color(red: 28 / 255, green: 28 / 255, blue: 28 / 255) : Color(red: 234 / 255, green: 228 / 255, blue: 215 / 255) }
    @MainActor static var nightLine: Color { dark ? Color(red: 42 / 255, green: 42 / 255, blue: 42 / 255) : Color(red: 221 / 255, green: 214 / 255, blue: 200 / 255) }
    @MainActor static var nightInk2: Color { dark ? Color(red: 163 / 255, green: 158 / 255, blue: 147 / 255) : Color(red: 94 / 255, green: 90 / 255, blue: 82 / 255) }

    @MainActor static var inkTop: Color { bg }
    @MainActor static var inkBottom: Color { bg }
    @MainActor static var ink: LinearGradient { LinearGradient(colors: [inkTop, inkBottom], startPoint: .top, endPoint: .bottom) }
    @MainActor static var card: Color { bg }
    /// Kept for places that want one flat colour (orb arc, hit-testable fills).
    @MainActor static var body: Color { bg }
    @MainActor static var ringTrack: Color { fg.opacity(dark ? 0.19 : 0.16) }
    @MainActor static var textPrimary: Color { fg }
    @MainActor static var textSecondary: Color { nightInk2 }
    @MainActor static var glassTextSecondary: Color { fg.opacity(0.76) }
    static let glassDim = Color.black.opacity(0.35)
    static let darkGlassDim = Color.black.opacity(0.6)
    /// Aki's accent: the brand red, flat. (Named "aurora" from the first look; every
    /// former gradient is now this one red, so nothing glows in neon any more.)
    @MainActor static var aurora: [Color] { [red, red, red, red] }
    @MainActor static var auroraLinear: Color { red }
    @MainActor static var auroraDiagonal: Color { red }
    @MainActor static var auroraAngular: Color { red }
    /// Aki's session colours: earthy tones that sit beside the paper, ink and the
    /// pointer's red without glowing (no neon). The red itself is kept for the
    /// selected one, so none of these is red.
    static let sessionHues: [Color] = [
        Color(red: 111 / 255, green: 147 / 255, blue: 189 / 255),  // slate #6F93BD
        Color(red: 217 / 255, green: 164 / 255, blue: 65 / 255),  // ochre #D9A441
        Color(red: 143 / 255, green: 174 / 255, blue: 134 / 255),  // sage #8FAE86
        Color(red: 165 / 255, green: 135 / 255, blue: 176 / 255),  // plum #A587B0
        Color(red: 201 / 255, green: 123 / 255, blue: 92 / 255),  // clay #C97B5C
        Color(red: 95 / 255, green: 163 / 255, blue: 160 / 255),  // teal #5FA3A0
        Color(red: 207 / 255, green: 142 / 255, blue: 152 / 255),  // rose #CF8E98
        Color(red: 169 / 255, green: 163 / 255, blue: 94 / 255),  // olive #A9A35E
        Color(red: 205 / 255, green: 185 / 255, blue: 143 / 255),  // sand #CDB98F
        Color(red: 140 / 255, green: 135 / 255, blue: 124 / 255),  // warm grey #8C877C
    ]
    /// One steady hue per project, from the same tones.
    static let projectHues: [Color] = sessionHues

    static func hue(number: Int?) -> Color {
        guard let number, number > 0 else { return Color.white.opacity(0.6) }
        return sessionHues[(number - 1) % sessionHues.count]
    }

    static func hue(for key: String) -> Color {
        // FNV-1a: stable across launches (Swift's hashValue is not).
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return projectHues[Int(hash % UInt64(projectHues.count))]
    }
    /// A hairline rim on dark surfaces.
    @MainActor static var rim: Color { nightLine }
}

enum CardType {
    static let title = Font.system(size: 13.7, weight: .semibold)
    static let body = Font.system(size: 9.5, weight: .regular)
    static let bodyStrong = Font.system(size: 9.5, weight: .semibold)
}

/// Everything inside the fixed-size panel. Opening, closing, the card and the orb
/// are animated here; the window itself never moves on hover.
struct SidebarRoot: View {
    static let space = "akiPanel"
    static let debugTargets = ProcessInfo.processInfo.environment["AKI_DEBUG_TARGETS"] == "1"
    let model: SidebarModel
    var openSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var preferences: Preferences { model.preferences }

    /// Where each project's name goes along the bar, and how wide it may be: over
    /// its group, pushed apart from its neighbours when they'd touch, and cut short
    /// ("LEG…") only when the bar has no room at all.
    private func nameSpots(_ groups: [(first: Int, last: Int, label: String, key: String)], _ layout: SidebarLayout)
        -> [(center: CGFloat, width: CGFloat)]
    {
        let gap = 6 * layout.scale
        // The capsule's width: dot + letters (heavy, 11 pt, tracked) + padding.
        func natural(_ label: String) -> CGFloat { (CGFloat(label.count) * 8.2 + 34) * layout.scale }
        var spots = groups.map { g -> (center: CGFloat, width: CGFloat) in
            ((layout.cellAlongCenter(g.first) + layout.cellAlongCenter(g.last)) / 2,
             natural(model.projectLabel(g.key)))
        }
        // The first name starts after the projects eye (it sits before the first ring)…
        if let first = spots.first {
            let minCenter = layout.cellAlongCenter(0) - 28 * layout.scale + gap + first.width / 2
            if first.center < minCenter { spots[0].center = minCenter }
        }
        // …push right where two would overlap…
        for i in spots.indices.dropFirst() {
            let minCenter = spots[i - 1].center + spots[i - 1].width / 2 + gap + spots[i].width / 2
            if spots[i].center < minCenter { spots[i].center = minCenter }
        }
        // …then back left from the bar's end, shrinking only if they still don't fit.
        if let lastGroup = groups.last {
            let end = layout.cellAlongCenter(lastGroup.last) + layout.step / 2 + 30 * layout.scale
            for i in spots.indices.reversed() {
                let maxCenter = (i == spots.count - 1 ? end : spots[i + 1].center - spots[i + 1].width / 2 - gap) - spots[i].width / 2
                if spots[i].center > maxCenter { spots[i].center = maxCenter }
            }
            for i in spots.indices.dropFirst() {
                let room = (spots[i].center - spots[i].width / 2) - (spots[i - 1].center + spots[i - 1].width / 2) - gap
                if room < 0 {
                    // Share the overlap: both get narrower around their centres.
                    spots[i - 1].width += room
                    spots[i].width += room
                    spots[i - 1].center += room / 2
                    spots[i].center -= room / 2
                }
            }
        }
        // Squeezed back over the eye: they all narrow alike (never under the capsule's
        // own minimum) and line up from the eye on.
        let eyeLimit = layout.cellAlongCenter(0) - 28 * layout.scale + gap
        if let first = spots.first, let lastGroup = groups.last, first.center - first.width / 2 < eyeLimit {
            let end = layout.cellAlongCenter(lastGroup.last) + layout.step / 2 + 30 * layout.scale
            let minWidth = 30 * layout.scale
            let gaps = gap * CGFloat(spots.count - 1)
            // Those that reach the minimum keep it; the rest share what's left.
            let room = max(end - eyeLimit - gaps, 0)
            var atMin = Set<Int>()
            var factor: CGFloat = 1
            for _ in spots.indices {
                let free = spots.indices.filter { !atMin.contains($0) }.reduce(0) { $0 + spots[$1].width }
                factor = min(1, max(room - CGFloat(atMin.count) * minWidth, 0) / max(free, 1))
                let more = Set(spots.indices.filter { !atMin.contains($0) && spots[$0].width * factor < minWidth })
                if more.isEmpty { break }
                atMin.formUnion(more)
            }
            var x = eyeLimit
            for i in spots.indices {
                spots[i].width = atMin.contains(i) ? minWidth : spots[i].width * factor
                spots[i].center = x + spots[i].width / 2
                x += spots[i].width + gap
            }
        }
        return spots
    }

    /// Runs of rings from one project (the +N ring and others left out).
    private func projectGroups(_ rings: [Ring]) -> [(first: Int, last: Int, label: String, key: String)] {
        var groups: [(first: Int, last: Int, key: String)] = []
        for (i, ring) in rings.enumerated() {
            guard case .terminal(let t) = ring else { continue }
            let key = model.projectKey(of: t)
            if let last = groups.last, last.key == key, last.last == i - 1 {
                groups[groups.count - 1].last = i
            } else {
                groups.append((i, i, key))
            }
        }
        return groups.map { ($0.first, $0.last, model.projectLabel($0.key), $0.key) }
    }

    /// From a ring's place back to the pill's middle (where it comes out of).
    private func emergeOffset(_ index: Int, _ layout: SidebarLayout, share: CGFloat = 0.9) -> CGSize {
        let pill = layout.bodyRect(expanded: false)
        let cell = layout.cellCenter(index)
        return CGSize(width: (pill.midX - cell.x) * share, height: (pill.midY - cell.y) * share)
    }

    private func cornerLabel(_ layout: SidebarLayout) -> (String, CGPoint)? {
        if model.markButtonHovered, preferences.showSessions { return ("\(L10n.t("Mark the screen"))  \(L10n.mark)", layout.markOrbCenter) }
        if model.eyeHovered, let eye = model.targets["projects-eye"] {
            return (L10n.t(preferences.showProjects ? "Hide projects" : "Show projects"), CGPoint(x: eye.midX, y: eye.midY))
        }
        if model.historyButtonHovered { return ("\(L10n.t("History"))  \(L10n.history)", layout.historyOrbCenter) }
        if model.orbHovered { return (L10n.t("Settings"), layout.orbCenter) }
        if model.hideButtonHovered {
            return (L10n.t(preferences.visibility == .alwaysShow ? "Kept open · click to let go" : "Keep open"), layout.hideOrbCenter)
        }
        return nil
    }

    var body: some View {
        let rings = model.rings
        // The controller's scale (shrunk to fit the screen), so what's drawn is what's clicked.
        let layout = SidebarLayout(count: rings.count, edge: preferences.edge,
                                   scale: model.layoutScale ?? preferences.size.scale * SidebarLayout.density(rings: rings.count),
                                   labeled: preferences.ringMode == .terminals, card: preferences.barShape == .card)
        let size = layout.panelSize
        let shapeRect = layout.bodyRect(expanded: model.expanded)
        let surface = preferences.surface.effective
        let _ = preferences.language  // re-render when the language changes

        // One outline for the body and its colour, so both morph together. The card
        // stays a card all the way down (a hair off the edge), so nothing swaps mid-way.
        let outline = EdgeShape(
            edge: preferences.edge,
            cornerRadius: model.expanded ? layout.corner : SidebarLayout.pillDepth * layout.scale / 2,
            curlRadius: model.expanded ? layout.curl : 6 * layout.scale,
            floating: preferences.barShape == .card ? (model.expanded ? 6 * layout.scale : 0.01) : 0)

        ZStack(alignment: .topLeading) {
            SurfaceFill(shape: outline, surface: surface)
                .frame(width: shapeRect.width, height: shapeRect.height)
                .position(x: shapeRect.midX, y: shapeRect.midY)

            // Folded, the pill wears Aki's colours instead of black: gone at once
            // when it opens, back only once it has shrunk.
            outline
                .fill(LinearGradient(colors: AkiPalette.aurora,
                                     startPoint: preferences.edge.isVertical ? .top : .leading,
                                     endPoint: preferences.edge.isVertical ? .bottom : .trailing))
                .frame(width: shapeRect.width, height: shapeRect.height)
                .position(x: shapeRect.midX, y: shapeRect.midY)
                .opacity(model.expanded ? 0 : 1)
                .animation(model.expanded ? nil : .easeOut(duration: 0.2).delay(0.12), value: model.expanded)
                .allowsHitTesting(false)

            // Folded with marks saved in the queue: their count on the pill.
            if !model.expanded && model.queuedMarks > 0 {
                Text("\(model.queuedMarks)")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(AkiPalette.bg)
                    .frame(minWidth: 15, minHeight: 15)
                    .background(Circle().fill(AkiPalette.fg))
                    .overlay(Circle().strokeBorder(AkiPalette.bg.opacity(0.6), lineWidth: 1))
                    .position(x: shapeRect.maxX - 4, y: shapeRect.minY + 2)
                    .help("\(model.queuedMarks) \(L10n.t("marks saved in the queue"))")
                    .transition(.scale.combined(with: .opacity))
            }

            // Folded: a sliver of aurora inside the pill when marks are waiting.
            if !model.expanded && rings.contains(where: { $0.pending > 0 }) {
                let vertical = preferences.edge.isVertical
                Capsule()
                    .fill(AkiPalette.fg)
                    .frame(width: vertical ? 3 : 34 * layout.scale, height: vertical ? 34 * layout.scale : 3)
                    .position(x: shapeRect.midX, y: shapeRect.midY)
                    .transition(.opacity)
            }

            if model.expanded {
                if rings.isEmpty && model.loaded {
                    EmptyCell(scale: layout.scale)
                        .position(layout.cellCenter(0))
                        .transition(.opacity)
                } else {
                    ForEach(Array(rings.enumerated()), id: \.element.id) { index, ring in
                        let inDraggedProject: Bool = {
                            guard let project = model.draggingProject, case .terminal(let t) = ring else { return false }
                            return model.projectKey(of: t) == project.key
                        }()
                        let isDragged = inDraggedProject || (model.dragging.map { "terminal:" + $0.id == ring.id } ?? false)
                        let dragged = isDragged ? (inDraggedProject ? model.draggingProject?.offset : model.dragging?.offset) ?? 0 : 0
                        RingCell(model: model, ring: ring, scale: layout.scale, hovered: model.hovered == index,
                                 pinned: model.pinned == index)
                            .scaleEffect(isDragged ? 1.12 : 1)
                            .shadow(color: .black.opacity(isDragged ? 0.5 : 0), radius: 8, y: 3)
                            .zIndex(isDragged ? 1 : 0)
                            // The others slide to make room as soon as you drag.
                            .position(layout.cellCenter(isDragged ? index : model.displayIndex(of: index, step: layout.step)))
                            .offset(x: preferences.edge.isVertical ? 0 : dragged,
                                    y: preferences.edge.isVertical ? dragged : 0)
                            .animation(isDragged ? nil : .spring(response: 0.28, dampingFraction: 0.82),
                                       value: model.displayIndex(of: index, step: layout.step))
                            // In: out of the pill, travelling with the body as it opens. Out:
                            // back toward the pill, quickly, before the body closes over them.
                            .transition(.asymmetric(
                                insertion: .modifier(
                                    active: Emerge(offset: emergeOffset(index, layout, share: 1), scale: 0.2, opacity: 0),
                                    identity: Emerge(offset: .zero, scale: 1, opacity: 1)),
                                removal: .modifier(
                                    active: Emerge(offset: .zero, scale: 0.8, opacity: 0),
                                    identity: Emerge(offset: .zero, scale: 1, opacity: 1))
                                    .animation(.easeIn(duration: 0.08))))
                            .animation(reduceMotion ? nil : Motion.fromMiddle(index, of: rings.count), value: model.expanded)
                    }
                }
            }

            // Mark the screen: the settings orb mirrored onto the start of the body.
            Group {
                if layout.card {
                    CardOrb(symbol: "viewfinder", hovered: model.markButtonHovered, spins: 0)
                } else {
                    SettingsOrb(isHovered: model.markButtonHovered, edge: layout.notchEdge,
                                arcRadius: NotchLayout.orbArcRadius, reversed: true, symbol: "viewfinder")
                }
            }
                .scaleEffect(layout.scale)
                .position(layout.markOrbCenter)
                .zIndex(6)
                .opacity(model.expanded && preferences.showSessions && (!layout.card || model.cornerEnd == 0) ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: model.expanded)
                .animation(.easeOut(duration: 0.15), value: model.cornerEnd)
                .allowsHitTesting(false)

            // Projects: a name over each group of rings, a hairline between groups.
            if model.settled, preferences.showProjects {
                let groups = projectGroups(rings)
                if groups.count > 1 {
                    let spots = nameSpots(groups, layout)
                    ForEach(Array(groups.enumerated()), id: \.offset) { i, g in
                        // While one project is dragged by its name, only that name shows, riding along.
                        let carried = model.draggingProject?.key == g.key
                        let along = carried ? model.draggingProject?.offset ?? 0 : 0
                        ProjectName(model: model, key: g.key, label: g.label, scale: layout.scale, maxWidth: spots[i].width)
                            .clickTarget("project|" + g.key)
                            .scaleEffect(carried ? 1.08 : 1)
                            .shadow(color: .black.opacity(carried ? 0.5 : 0), radius: 8, y: 3)
                            // High enough to clear the grip's dots when they rise.
                            .position(layout.alongPoint(spots[i].center, out: 30 * layout.scale))
                            .offset(x: preferences.edge.isVertical ? 0 : along, y: preferences.edge.isVertical ? along : 0)
                            .opacity(model.draggingProject == nil || carried ? 1 : 0)
                            .zIndex(carried ? 2 : 0)
                            .transition(.opacity)
                        if i > 0, model.draggingProject == nil {
                            let between = (layout.cellAlongCenter(g.first - 1) + layout.cellAlongCenter(g.first)) / 2
                            Capsule()
                                .fill(AkiPalette.fg.opacity(0.18))
                                .frame(width: preferences.edge.isVertical ? 26 * layout.scale : 1.5,
                                       height: preferences.edge.isVertical ? 1.5 : 26 * layout.scale)
                                .position(layout.midPoint(between))
                                .allowsHitTesting(false)
                                .transition(.opacity)
                        }
                    }
                }
            }

            // A hairline between the sessions and the limits rings.
            if model.settled, model.draggingProject == nil,
                let first = rings.firstIndex(where: { if case .usage = $0 { return true } else { return false } }), first > 0 {
                let between = (layout.cellAlongCenter(first - 1) + layout.cellAlongCenter(first)) / 2
                Capsule()
                    .fill(AkiPalette.fg.opacity(0.18))
                    .frame(width: preferences.edge.isVertical ? 26 * layout.scale : 1.5,
                           height: preferences.edge.isVertical ? 1.5 : 26 * layout.scale)
                    .position(layout.midPoint(between))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            // The eye over the bar's start, before the first name (the "+N" card
            // opens over the far end): projects' names on or off.
            if model.settled, rings.count > 1, preferences.showSessions {
                let along = layout.cellAlongCenter(0) - 40 * layout.scale
                // Small and quiet: just the eye with a thin rim in Aki's colours (the label
                // on hover says what it does). Off: eye crossed out, plain rim.
                Image(systemName: preferences.showProjects ? "eye" : "eye.slash")
                    .font(.system(size: 9 * layout.scale, weight: .bold))
                    .foregroundStyle(AkiPalette.fg.opacity(model.eyeHovered ? 1 : 0.75))
                    .frame(width: 20 * layout.scale, height: 20 * layout.scale)
                    .background(Circle().fill(AkiPalette.bg.opacity(0.9)))
                    .overlay(Circle().strokeBorder(preferences.showProjects || model.eyeHovered ? AnyShapeStyle(AkiPalette.auroraAngular)
                                                   : AnyShapeStyle(AkiPalette.fg.opacity(0.2)), lineWidth: 1))
                    .scaleEffect(model.eyeHovered ? 1.1 : 1)
                    .animation(.spring(response: 0.2, dampingFraction: 0.6), value: model.eyeHovered)
                    .clickTarget("projects-eye")
                    .position(layout.alongPoint(along, out: 30 * layout.scale))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            // At rest each corner shows only a quarter arc, hugging it: there's a
            // button here. At that end, the arcs give way to the buttons.
            if layout.card {
                ForEach(0..<4, id: \.self) { i in
                    let start = i < 2, outer = i % 2 == 0
                    let corner = layout.cardCorner(start: start, outer: outer)
                    CornerArc(trimStart: CornerArc.trim(edge: preferences.edge, toward: layout.towardEdge, start: start, outer: outer),
                              // At that end: thicker and a little further out, besides the colour.
                              radius: corner.radius + (model.cornerEnd == (start ? 0 : 1) ? 7 : 5) * layout.scale,
                              width: (model.cornerEnd == (start ? 0 : 1) ? 5 : 3) * layout.scale,
                              lit: model.pointerInside)
                        .position(corner.center)
                        .opacity(model.settled ? 1 : 0)
                        .animation(.easeOut(duration: 0.2), value: model.pointerInside)
                        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: model.cornerEnd)
                        .animation(model.settled ? .easeOut(duration: 0.25) : nil, value: model.settled)
                        .allowsHitTesting(false)
                }
            }

            // The card's other two corners: History and Hide.
            if layout.card {
                CardOrb(symbol: "clock.arrow.circlepath", hovered: model.historyButtonHovered, spins: 0)
                    .scaleEffect(layout.scale)
                    .position(layout.historyOrbCenter)
                    .zIndex(6)
                    .opacity(model.expanded && model.cornerEnd == 0 ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: model.cornerEnd)
                    .allowsHitTesting(false)
                PinOrb(pinned: preferences.visibility == .alwaysShow, hovered: model.hideButtonHovered)
                    .scaleEffect(layout.scale)
                    .position(layout.hideOrbCenter)
                    .zIndex(6)
                    .opacity(model.expanded && model.cornerEnd == 1 ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: model.cornerEnd)
                    .allowsHitTesting(false)
            }

            // What a corner button does, beside it while hovered.
            if model.expanded, let (label, center) = cornerLabel(layout) {
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(AkiPalette.fg)
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Capsule().fill(AkiPalette.bg.opacity(0.92)))
                    .overlay(Capsule().strokeBorder(AkiPalette.fg.opacity(0.18), lineWidth: 1))
                    .fixedSize()
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                    // Beside the button, out past the end of the bar (above it on a side edge),
                    // so it never covers the other button of that end.
                    .frame(width: 220, alignment: preferences.edge.isVertical ? .center
                           : (center.x < layout.panelSize.width / 2 ? .trailing : .leading))
                    .position(preferences.edge.isVertical
                              ? CGPoint(x: center.x - layout.towardEdge.dx * 40 * layout.scale, y: center.y)
                              : CGPoint(x: center.x + (center.x < layout.panelSize.width / 2 ? -1 : 1) * (110 + 24 * layout.scale),
                                        y: center.y))
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .zIndex(20)
            }

            // A new version, like Orca: click it, it downloads right in the pill, and
            // Aki restarts on the new version by itself.
            if model.update != .idle {
                // On a side edge the pill sits close to the screen's border: longer messages
                // wrap onto two lines instead of running off it.
                UpdatePill(state: model.update, hot: model.hoveredTarget == "update|now", scale: layout.scale,
                           maxWidth: preferences.edge.isVertical ? 150 * layout.scale : nil)
                    .clickTarget("update|now")
                    .position(layout.updatePillCenter(expanded: model.expanded))
                    .transition(.scale.combined(with: .opacity))
            }
            // The drag handle: dots along the bar's far side, inside the body.
            if model.expanded {
                // Under the pointer it rises out of the bar, like a tab, to be grabbed.
                let lift: CGFloat = model.gripHovered ? 14 * layout.scale : 0
                // Size, like a window: a handle in the far corner, shown with the pointer on the bar.
                // Always there, only faded in and out: shown and hidden with a transition, a
                // pointer going back and forth fast cut the fade midway and could leave it invisible.
                do {
                    let shown = model.pointerInside || model.resizing || model.resizeHovered
                    let c = layout.resizeCenter
                    let lit = model.resizeHovered || model.resizing
                    Image(systemName: layout.resizeDirection.dx * layout.resizeDirection.dy < 0
                          ? "arrow.down.left.and.arrow.up.right" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11 * layout.scale, weight: .heavy))
                        .foregroundStyle(lit ? AkiPalette.bg : AkiPalette.paper)
                        .frame(width: 22 * layout.scale, height: 22 * layout.scale)
                        .background(Circle().fill(lit ? AkiPalette.paper : AkiPalette.night2))
                        .overlay(Circle().strokeBorder(lit ? Color.clear : AkiPalette.nightLine, lineWidth: 1))
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .scaleEffect(lit ? 1.1 : 1)
                        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: lit)
                        .position(c)
                        .opacity(shown ? 1 : 0)
                        .animation(.easeOut(duration: 0.15), value: shown)
                        .allowsHitTesting(false)
                }
                GripDots(vertical: preferences.edge.isVertical, hovered: model.gripHovered, scale: layout.scale)
                    .position(x: layout.gripCenter.x - layout.towardEdge.dx * lift,
                              y: layout.gripCenter.y - layout.towardEdge.dy * lift)
                    .animation(.spring(response: 0.28, dampingFraction: 0.62), value: model.gripHovered)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            Group {
                if layout.card {
                    CardOrb(symbol: "gearshape.fill", hovered: model.orbHovered, spins: model.settingsSpins)
                } else {
                    SettingsOrb(isHovered: model.orbHovered, edge: layout.notchEdge,
                                arcRadius: NotchLayout.orbArcRadius, spins: model.settingsSpins)
                }
            }
                .scaleEffect(layout.scale)
                .position(layout.orbCenter)
                .zIndex(6)
                .opacity(model.expanded && (!layout.card || model.cornerEnd == 1) ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: model.expanded)
                .animation(.easeOut(duration: 0.15), value: model.cornerEnd)

            if model.settled, model.jumping == nil, let index = model.hovered ?? model.pinned, index < rings.count {
                let slot = layout.cardSlot(index)
                RingCard(model: model, ring: rings[index], direction: layout.tailDirection, surface: surface)
                    .clickTarget("card")
                    .frame(width: slot.width, height: slot.height, alignment: cardAlignment)
                    .position(x: slot.midX, y: slot.midY)
                    // Opens with a little grow; on folding it goes at once (no grey ghost).
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: unitAnchor)),
                        removal: .opacity.animation(model.expanded ? .easeOut(duration: 0.15) : .easeOut(duration: 0.06))))
                    .id(rings[index].id)
            }
            // Drawn last, over the card and everything else. "Opening in Orca…": a pill beside the launching ring, away from the
            // screen edge so it's never squeezed against it.
            if model.expanded, let jumping = model.jumping,
                let index = rings.firstIndex(where: { $0.id == "terminal:" + jumping.id })
            {
                let center = layout.cellCenter(index)
                let away = (layout.depth / 2 + 26) * 1
                let point = CGPoint(x: center.x - layout.towardEdge.dx * away, y: center.y - layout.towardEdge.dy * away)
                let hue: Color = {
                    if case .terminal(let t) = rings[index] { return model.hue(of: t) }
                    return .white
                }()
                HStack(spacing: 5) {
                    Circle().fill(hue).frame(width: 6, height: 6)
                    Text(L10n.t("Opening…"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AkiPalette.fg)
                        .fixedSize()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(AkiPalette.bg))
                .overlay(Capsule().strokeBorder(hue.opacity(0.8), lineWidth: 1))
                .shadow(color: hue.opacity(0.5), radius: 8)
                .position(point)
                .zIndex(10)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .overlay(alignment: .topLeading) {
            // `AKI_DEBUG_TARGETS=1` outlines what the controller thinks is clickable.
            if Self.debugTargets {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(model.targets.keys.sorted()), id: \.self) { key in
                        let r = model.targets[key]!
                        Rectangle().stroke(key.hasPrefix("eye") ? Color.red : Color.green, lineWidth: 1)
                            .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                    }
                    if let r = model.targets["card"] {
                        Rectangle().stroke(Color.yellow, lineWidth: 1)
                            .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(ClickTargetsKey.self) { targets in
            MainActor.assumeIsolated { model.targets = targets }
        }
        .animation(reduceMotion ? nil : (model.expanded ? Motion.unfold : Motion.fold), value: model.expanded)
        .animation(Motion.glide, value: model.hovered ?? model.pinned)
        .animation(Motion.hover, value: model.orbHovered)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: model.jumping?.id)
        // The glass and the system's own colours in the theme Aki draws in (forced dark,
        // a light Mac got black glass under ink text: unreadable).
        .environment(\.colorScheme, preferences.isDark ? .dark : .light)
        .environment(\.notchSurfaceStyle, NotchSurfaceStyle(rawValue: preferences.surface.rawValue) ?? .solid)
    }

    static let gripDivide = Animation.timingCurve(0.35, 0, 0.25, 1, duration: 0.42).delay(0.02)
    static let gripHover = Animation.spring(response: 0.22, dampingFraction: 0.55)
    static let gripReturn = Animation.easeIn(duration: 0.2)

    /// The card hugs the side of its slot that faces the body.
    private var cardAlignment: Alignment {
        switch preferences.edge {
        case .right: .trailing
        case .left: .leading
        case .bottom: .bottom
        case .top: .top
        }
    }

    private var unitAnchor: UnitPoint {
        switch preferences.edge {
        case .right: .trailing
        case .left: .leading
        case .bottom: .bottom
        case .top: .top
        }
    }
}


/// Aki's ink, Liquid Glass tinted with it, or glass over a dark ink base,
/// clipped to a shape, with a faint aurora glow inside like the app icon.
struct SurfaceFill<S: Shape>: View {
    let shape: S
    let surface: SurfaceStyle

    var body: some View {
        ZStack {
            switch surface {
            case .solid:
                shape.fill(AkiPalette.ink)
            case .glass:
                if #available(macOS 26.0, *) {
                    // Glass morphs on its own clock and trails the opening; a dark
                    // layer under it follows the shape exactly.
                    shape.fill(AkiPalette.ink).opacity(0.85)
                    Color.clear.glassEffect(.regular, in: shape)
                } else {
                    shape.fill(AkiPalette.ink)
                }
            case .darkGlass:
                if #available(macOS 26.0, *) {
                    Color.clear.glassEffect(.clear, in: shape).background(shape.fill(AkiPalette.darkGlassDim))
                } else {
                    shape.fill(AkiPalette.ink)
                }
            }
        }
    }
}

// MARK: Cells

/// One cell: the ring, and for a terminal its name in small type under it.
struct RingCell: View {
    let model: SidebarModel
    let ring: Ring
    let scale: CGFloat
    let hovered: Bool
    let pinned: Bool

    var body: some View {
        VStack(spacing: SidebarLayout.labelGap * scale) {
            ringView
                // (No crops of waiting marks by the ring: they read as a stray window icon.
                // The number says how many wait; the card shows them.)
                .overlay(alignment: .topTrailing) {
                    if ring.pending > 0 {
                        // Your requests this AI hasn't finished yet, in words: "1 to do".
                        HStack(spacing: 2.5 * scale) {
                            PinMark(size: 9 * scale, bobbing: false)
                            Text("\(ring.pending) " + L10n.t("to do"))
                                .font(.system(size: 8.5 * scale, weight: .bold).monospacedDigit())
                                .foregroundStyle(AkiPalette.fg)
                                .fixedSize()
                        }
                        .padding(.leading, 3 * scale).padding(.trailing, 5 * scale)
                        .frame(height: 15 * scale)
                        .background(Capsule().fill(AkiPalette.bg))
                        .overlay(Capsule().strokeBorder(AkiPalette.fg.opacity(0.3), lineWidth: 1))
                        .offset(x: 14 * scale, y: -6 * scale)
                        .zIndex(2)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .background {
                    if !isHiddenButton {
                        Circle()
                            .fill(AkiPalette.fg.opacity(hovered || pinned ? 0.10 : 0))
                            .padding(-6 * scale)
                    }
                }
                .overlay {
                    // Counting down to the send: an arc that runs out around the ring.
                    if case .terminal(let t) = ring, let wait = model.deliverAt[t.id] {
                        Countdown(start: wait.start, end: wait.end) { left in
                            Circle().trim(from: 0, to: left)
                                .stroke(AkiPalette.fg, style: StrokeStyle(lineWidth: 2.5 * scale, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .padding(-10 * scale)
                        }
                        .allowsHitTesting(false)
                    }
                    // The agent finished every mark: a ✓ pops on the ring.
                    if case .terminal(let t) = ring, model.finished.contains(t.id) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18 * scale, weight: .bold))
                            .foregroundStyle(.white, Color.green)
                            .shadow(color: .green.opacity(0.7), radius: 8)
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.5), value: model.finished)
                .overlay {
                    if isDestination {
                        // (The whole cell is framed, with "destination" and the pin: see below.)
                        EmptyView()
                    } else if pinned {
                        Circle().strokeBorder(AkiPalette.fg.opacity(0.4), lineWidth: 1).padding(-6 * scale)
                    }
                }
                .scaleEffect(launching ? 1.3 : justReceived ? 1.22 : hovered ? (isDestination ? 1.16 : 1.08) : isDestination ? 1.1 : 1)
                .shadow(color: justReceived || launching ? receivedGlow : .clear, radius: launching ? 16 : 10)
                .animation(.spring(response: 0.25, dampingFraction: 0.5), value: launching)
                .animation(.spring(response: 0.22, dampingFraction: 0.55), value: hovered)
                .animation(.spring(response: 0.35, dampingFraction: 0.45), value: justReceived)
            if case .hidden = ring {
                Text(L10n.t("hidden sessions, short"))
                    .font(.system(size: SidebarLayout.labelFont * scale, weight: .semibold))
                    .foregroundStyle(AkiPalette.textSecondary)
                    .frame(width: (SidebarLayout.ring + 22) * scale, height: SidebarLayout.labelHeight * scale)
            }
            // (Rings by agent leave no room for labels: there the card says it.)
            if case .usage(let limits) = ring, model.preferences.ringMode == .terminals {
                // What the ring shows in big, and the line you chose under it (right-click
                // the ring to change either; the card has the rest).
                let main = UsageRing.main(model.preferences.usageRing(for: limits.agent), of: limits)
                let big = UsageRing.value(main, of: limits)
                let line = model.preferences.usageLine(for: limits.agent)
                // (Redrawn each minute: the time left runs down with no new report.)
                TimelineView(.everyMinute) { _ in
                    let small = UsageRing.line(line, of: limits)
                    VStack(spacing: 0) {
                        Text(big.map { "\($0)%" } ?? "–")
                            .font(.system(size: (SidebarLayout.labelFont + 1) * scale, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(UsageRing.tint(main, big ?? 0))
                        Text(small?.text ?? main.short)
                            .font(.system(size: 7.5 * scale, weight: .bold).monospacedDigit())
                            .tracking(0.4 * scale)
                            .foregroundStyle(small?.color ?? AkiPalette.textSecondary)
                    }
                }
                .lineLimit(1)
                .frame(width: (SidebarLayout.ring + 22) * scale, height: SidebarLayout.labelHeight * scale)
            }
            if case .searching = ring {
                Text(L10n.t("looking…"))
                    .font(.system(size: SidebarLayout.labelFont * scale, weight: .semibold))
                    .foregroundStyle(AkiPalette.textSecondary)
                    .lineLimit(1)
                    .frame(width: (SidebarLayout.ring + 22) * scale, height: SidebarLayout.labelHeight * scale)
            }
            if case .more = ring {
                Text(L10n.t("more terminals"))
                    .font(.system(size: SidebarLayout.labelFont * scale, weight: .semibold))
                    .foregroundStyle(AkiPalette.textSecondary)
                    .lineLimit(1)
                    .frame(width: (SidebarLayout.ring + 22) * scale, height: SidebarLayout.labelHeight * scale)
            }
            if case .terminal(let terminal) = ring {
                VStack(spacing: 1 * scale) {
                    // Its number first (⌘1–⌘9 picks it while marking), then the name.
                    (Text(model.number(of: terminal.id).map { "\($0) " } ?? "")
                        .font(.system(size: SidebarLayout.labelFont * scale, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundColor(AkiPalette.textPrimary)
                        + Text(terminal.name))
                        .font(.system(size: SidebarLayout.labelFont * scale, weight: isDestination ? .heavy : .bold))
                        .foregroundStyle(isDestination || hovered ? AkiPalette.textPrimary : AkiPalette.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    // What it's doing, in a word (red only when it waits for you).
                    Text(stateWord(terminal.state).uppercased())
                        .font(.system(size: 7.5 * scale, weight: .bold))
                        .tracking(0.4 * scale)
                        .foregroundStyle(terminal.state == .waiting ? AkiPalette.red
                                         : terminal.state == .idle ? AkiPalette.textSecondary.opacity(0.7) : AkiPalette.textSecondary)
                        .lineLimit(1)
                }
                .frame(width: (SidebarLayout.ring + 22) * scale, height: SidebarLayout.labelHeight * scale)
            }
        }
        // The destination: the whole cell framed in paper, "destination" and Aki's pin on top.
        .overlay {
            if isDestination {
                RoundedRectangle(cornerRadius: 12 * scale, style: .continuous)
                    .strokeBorder(AkiPalette.fg.opacity(0.9), lineWidth: 1.5 * scale)
                    .padding(-5 * scale)
                    .overlay(alignment: .top) {
                        HStack(spacing: 3 * scale) {
                            PinMark(size: 10 * scale, bobbing: false)
                            Text(L10n.t("destination").uppercased())
                                .font(.system(size: 7.5 * scale, weight: .heavy)).tracking(0.5 * scale)
                                .foregroundStyle(AkiPalette.bg)
                                .fixedSize()
                        }
                        .padding(.leading, 3 * scale).padding(.trailing, 6 * scale)
                        .frame(height: 13 * scale)
                        .background(Capsule().fill(AkiPalette.fg))
                        .offset(y: -11 * scale)
                    }
                    .allowsHitTesting(false)
            }
        }
    }

    private func stateWord(_ state: AgentTerminal.State) -> String {
        switch state {
        case .waiting: L10n.t("waiting for you")
        case .working: L10n.t("working")
        case .shell: L10n.t("running a command")
        case .listening: L10n.t("listening")
        case .idle: L10n.t("idle")
        }
    }

    private var isDestination: Bool {
        if case .terminal(let terminal) = ring { return model.selectedTerminal == terminal.id }
        return false
    }

    private var launching: Bool {
        if case .terminal(let terminal) = ring { return model.jumping?.id == terminal.id }
        return false
    }

    private var isHiddenButton: Bool {
        if case .hidden = ring { return true }
        return false
    }

    private var justReceived: Bool {
        if case .terminal(let terminal) = ring { return model.flashed.contains(terminal.id) }
        return false
    }

    private var receivedGlow: Color {
        if case .terminal(let terminal) = ring {
            return model.hue(of: terminal).opacity(0.9)
        }
        return .clear
    }

    @ViewBuilder private var ringView: some View {
        switch ring {
        case .agent(let group):
            RingView(agent: group.agent, pending: group.pending, working: group.working, listening: group.listening,
                     dim: group.sessions.isEmpty && group.hidden.isEmpty, scale: scale)
        case .terminal(let terminal):
            RingView(agent: terminal.agent, pending: terminal.pending,
                     working: terminal.state == .working || terminal.state == .shell,
                     listening: terminal.state == .listening, dim: false, scale: scale,
                     waiting: terminal.state == .waiting, appIcon: model.appIcon(of: terminal),
                     brandCenter: true)
        case .hidden(let sessions):
            // A small button, not a ring: it's the way back to hidden sessions.
            HStack(spacing: 4 * scale) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 10 * scale, weight: .semibold))
                Text("\(sessions.count)")
                    .font(.system(size: 11 * scale, weight: .bold, design: .rounded).monospacedDigit())
            }
            .foregroundStyle(hovered || pinned ? AkiPalette.textPrimary : AkiPalette.textSecondary)
            .padding(.horizontal, 8 * scale)
            .frame(height: 22 * scale)
            .background(Capsule().fill(AkiPalette.fg.opacity(hovered || pinned ? 0.16 : 0.08)))
            .overlay(Capsule().strokeBorder(AkiPalette.ringTrack, lineWidth: 1))
            .frame(width: SidebarLayout.ring * scale, height: SidebarLayout.ring * scale)
        case .more(let sessions):
            // A drawer, not a session: a quiet dashed outline and the count, never a
            // state colour (a stale "waiting" in there would read as a session's ring).
            ZStack {
                Circle().strokeBorder(AkiPalette.ringTrack, style: StrokeStyle(lineWidth: 1.5 * scale, dash: [2.5 * scale, 3 * scale]))
                    .padding(4 * scale)
                Text("+\(sessions.count)")
                    .font(.system(size: 12 * scale, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(hovered || pinned ? AkiPalette.textPrimary : AkiPalette.textSecondary)
            }
            .frame(width: SidebarLayout.ring * scale, height: SidebarLayout.ring * scale)
        case .searching:
            // A dashed ring turning, like the "+N" drawer filling.
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
                Circle().trim(from: 0, to: 0.7)
                    .stroke(AkiPalette.textSecondary, style: StrokeStyle(lineWidth: 1.5 * scale, lineCap: .round, dash: [2.5 * scale, 3 * scale]))
                    .padding(4 * scale)
                    .rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2 * 360))
            }
            .frame(width: SidebarLayout.ring * scale, height: SidebarLayout.ring * scale)
        case .usage(let limits):
            UsageRing(limits: limits, scale: scale, metric: UsageRing.main(model.preferences.usageRing(for: limits.agent), of: limits),
                      active: model.headlessBusy.contains(limits.agent)
                        || model.terminals.contains { $0.agent == limits.agent && $0.state == .working })
        }
    }
}

/// An AI account's weekly limit: the share used as an arc, the AI's symbol inside.
struct UsageRing: View {
    let limits: UsageLimits
    let scale: CGFloat

    /// How full the limit is, in Codenotch's bands: green under half, yellow to 70%,
    /// orange to 90%, then Aki's red.
    static func tint(_ percent: Int, hovered: Bool = false) -> Color {
        switch percent {
        case ..<50: Color(red: 0, green: 0.88, blue: 0.48)       // #00E07A
        case ..<70: Color(red: 0.95, green: 0.9, blue: 0)        // #F2E600
        case ..<90: Color(red: 1, green: 0.55, blue: 0)          // #FF8C00
        default: AkiPalette.red
        }
    }

    /// The pace is fine up to 100% (on track for an even week), so it gets its own bands.
    static func tint(_ metric: UsageMetric, _ percent: Int) -> Color {
        guard metric == .today else { return tint(percent) }
        switch percent {
        case ..<90: return tint(0)
        case ...100: return tint(50)
        case ...120: return tint(70)
        default: return tint(100)
        }
    }

    /// How much of `metric` is used, in percent (today's share can pass 100).
    static func value(_ metric: UsageMetric, of limits: UsageLimits) -> Int? {
        switch metric {
        case .week: limits.week?.percent
        case .fiveHour: limits.fiveHour?.percent
        case .month: limits.month?.percent
        case .today: limits.week.flatMap { DayShare(week: $0) }.map { Int(($0.used * 100).rounded()) }
        case .fiveHourLeft, .weekLeft, .none: nil
        }
    }

    /// What this AI reports, so its menu offers only that (all of them before it reports).
    static func offered(for limits: UsageLimits) -> [UsageMetric] {
        let found = UsageMetric.allCases.filter { $0 == .none || value($0, of: limits) != nil || line($0, of: limits) != nil }
        return found.count > 1 ? found : UsageMetric.allCases
    }

    /// The share the ring fills: the one chosen, or the first this AI reports
    /// (Codex on some plans has no 5-hour window, on others only a month).
    static func main(_ chosen: UsageMetric, of limits: UsageLimits) -> UsageMetric {
        if chosen.isShare, value(chosen, of: limits) != nil { return chosen }
        return [UsageMetric.week, .month, .fiveHour].first { value($0, of: limits) != nil } ?? .week
    }

    /// The line under the ring: "5H 13%", "5H 1h47", "WEEK 3d 4h" (nil: just the ring's name).
    static func line(_ metric: UsageMetric, of limits: UsageLimits) -> (text: String, color: Color)? {
        switch metric {
        case .none: return nil
        case .fiveHourLeft, .weekLeft:
            let limit = metric == .fiveHourLeft ? limits.fiveHour : limits.week
            guard let limit, let resets = limit.resets else { return nil }
            return ("\(metric.short) \(left(until: resets))", tint(limit.percent))
        default:
            return value(metric, of: limits).map { ("\(metric.short) \($0)%", tint(metric, $0)) }
        }
    }

    /// How long until `date`, short: "47 min", "1h47", "3d 4h".
    static func left(until date: Date, now: Date = Date()) -> String {
        let minutes = max(0, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 24 * 60 { return "\(minutes / 60)h\(String(format: "%02d", minutes % 60))" }
        return "\(minutes / (24 * 60))d \(minutes % (24 * 60) / 60)h"
    }

    var metric: UsageMetric = .week
    /// A session of this AI is working: its symbol turns, like the agent's own spinner.
    var active = false

    var body: some View {
        let shown = Self.value(metric, of: limits) ?? 0
        let percent = CGFloat(min(max(shown, 0), 100)) / 100
        ZStack {
            Circle().strokeBorder(AkiPalette.ringTrack, lineWidth: SidebarLayout.trackStroke * scale)
            Circle()
                .inset(by: SidebarLayout.trackStroke * scale / 2)
                .trim(from: 0, to: percent)
                .stroke(Self.tint(metric, shown), style: StrokeStyle(lineWidth: SidebarLayout.progressStroke * scale, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.4), value: percent)
            // One turn in ~4 s while in use (turned by Core Animation); still otherwise.
            if active {
                SpinningGlyph(agent: limits.agent, size: SidebarLayout.glyph * scale * 0.85, color: limits.agent.working)
            } else {
                AgentGlyphView(agent: limits.agent, size: SidebarLayout.glyph * scale * 0.85)
                    .foregroundStyle(AkiPalette.fg.opacity(0.85))
            }
        }
        .frame(width: SidebarLayout.ring * scale, height: SidebarLayout.ring * scale)
    }
}

/// The card behind a limits ring, after Codenotch's: each window with when it
/// renews, a bar and the pace; today's share of the week; tokens and their
/// API-price cost today and this week, day by day; the projects that used most.
struct UsageCard: View {
    let model: SidebarModel
    let limits: UsageLimits
    let direction: TailDirection
    let surface: SurfaceStyle

    private var secondary: Color { surface == .solid ? AkiPalette.textSecondary : AkiPalette.glassTextSecondary }
    private var spend: TokenSpend? { model.spend[limits.agent.rawValue] }


    var body: some View {
        TooltipShell(direction: direction, surface: surface) {
            // As much as the card's room holds, like Codenotch: the limits always, then the
            // week's models and projects, then all time, each only if it fits whole (a card
            // taller than its room was cut at the top). The link to the rest always shows.
            FitColumn(maxHeight: SidebarLayout.cardMaxHeight - 2 * SidebarLayout.cardPadding - 6, spacing: 7.5) {
                VStack(alignment: .leading, spacing: 7.5) {
                    HStack(spacing: 6) {
                        AgentGlyphView(agent: limits.agent, size: 14).foregroundStyle(AkiPalette.fg)
                        Text(limits.agent.displayName).font(CardType.title).foregroundStyle(AkiPalette.textPrimary)
                        Spacer(minLength: 4)
                        if limits.updated > .distantPast {
                            Text(limits.updated.formatted(.relative(presentation: .named))).font(CardType.body).foregroundStyle(secondary)
                        }
                    }
                    limitsPage
                }
                UsageDetails(model: model, agent: limits.agent, secondary: secondary, part: .week)
                UsageDetails(model: model, agent: limits.agent, secondary: secondary, part: .allTime)
                // The rest (models, projects, all time) lives in Settings → Usage.
                let key = "usagedetails|" + limits.agent.rawValue
                VStack(alignment: .leading, spacing: 7.5) {
                Hairline()
                HStack(spacing: 4) {
                    Text(L10n.t("Models, projects and all time"))
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.right")
                }
                .font(CardType.bodyStrong)
                .foregroundStyle(model.hoveredTarget == key ? AkiPalette.textPrimary : secondary)
                .padding(.horizontal, 4).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(AkiPalette.fg.opacity(model.hoveredTarget == key ? 0.08 : 0)))
                .clickTarget(key)
                }
            }
        }
    }

    @ViewBuilder private var limitsPage: some View {
        if limits.week == nil, limits.fiveHour == nil, limits.month == nil {
            Text(L10n.t(limits.agent == .claude
                ? "Its numbers show once Claude reports them: send a message in the Claude app or Claude Code."
                : "Its numbers show once Codex reports them: send a message in Codex."))
                .font(CardType.body).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        }
        if let week = limits.week {
            LimitBlock(title: L10n.t("Week"), limit: week, length: 7 * 24 * 3600, secondary: secondary)
        }
        if let five = limits.fiveHour {
            LimitBlock(title: L10n.t("5-hour session"), limit: five, length: 5 * 3600, secondary: secondary)
        }
        if let month = limits.month {
            LimitBlock(title: L10n.t("Month"), limit: month, length: 30 * 24 * 3600, secondary: secondary)
        }
        ResetsRow(model: model, agent: limits.agent, secondary: secondary)
        if let week = limits.week, let today = DayShare(week: week) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(L10n.t("Pace")).font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary)
                    Spacer(minLength: 4)
                    Text(TerminalCard.renews(today.ends)).font(CardType.body).foregroundStyle(secondary)
                }
                LimitBar(fraction: today.used, secondary: secondary, metric: .today)
                Text("\(Int((today.used * 100).rounded()))% \(L10n.t("of an even week's pace so far (under 100% is on track)"))")
                    .font(CardType.body).foregroundStyle(today.used > 1 ? AkiPalette.red : secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        if let spend {
            Hairline()
            SplitRow(L10n.t("Today"), "\(TokenSpend.short(spend.today.tokens)) \(L10n.t("tokens")) · \(TokenSpend.money(spend.today.cost))", secondary)
            SplitRow(L10n.t("This week"), "\(TokenSpend.short(spend.week.tokens)) \(L10n.t("tokens")) · \(TokenSpend.money(spend.week.cost))", secondary)
            SpendBars(days: spend.days, secondary: secondary)
        }
    }

}

/// A column that keeps its first and last views and, in between, each one in order
/// while the total fits `maxHeight`; one that doesn't fit is left out with all after
/// it (placed off the panel, at no size).
struct FitColumn: Layout {
    let maxHeight: CGFloat
    let spacing: CGFloat

    private func shown(_ subviews: Subviews, width: CGFloat?) -> (count: Int, heights: [CGFloat]) {
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        guard heights.count > 2 else { return (heights.count, heights) }
        var total = heights[0] + spacing + heights[heights.count - 1]
        var count = 1
        for height in heights[1..<(heights.count - 1)] {
            // An empty part (nothing to show yet) takes no room or spacing.
            guard height > 0 else { count += 1; continue }
            guard total + spacing + height <= maxHeight else { break }
            total += spacing + height
            count += 1
        }
        return (count, heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (count, heights) = shown(subviews, width: proposal.width)
        let kept = Array(heights.prefix(count)) + (count < heights.count ? [heights[heights.count - 1]] : [])
        let visible = kept.filter { $0 > 0 }
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: width, height: visible.reduce(0, +) + spacing * CGFloat(max(visible.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (count, heights) = shown(subviews, width: bounds.width)
        var y = bounds.minY
        for (index, subview) in subviews.enumerated() {
            let keep = index < count || index == subviews.count - 1
            guard keep, heights[index] > 0 else {
                subview.place(at: CGPoint(x: -10_000, y: -10_000), proposal: .zero)
                continue
            }
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: heights[index]))
            y += heights[index] + spacing
        }
    }
}

/// What a limits card leaves to Settings: the week's models and projects, and all time.
struct UsageDetails: View {
    let model: SidebarModel
    let agent: AgentSession.Agent
    let secondary: Color
    var part: Part = .all
    @Environment(\.akiPrimary) private var primaryOverride

    enum Part { case week, allTime, all }

    private var spend: TokenSpend? { model.spend[agent.rawValue] }

    /// Worktrees of one project summed under its name, as the sidebar groups them.
    private var projects: [(label: String, share: Double, cost: Double)] {
        var sums: [String: (share: Double, cost: Double)] = [:]
        for project in spend?.projects ?? [] {
            let label = project.path.isEmpty ? L10n.t("Other") : model.projectLabel(model.projectKey(ofWorktree: project.path))
            sums[label, default: (0, 0)].share += project.share
            sums[label, default: (0, 0)].cost += project.total.cost
        }
        return sums.map { ($0.key, $0.value.share, $0.value.cost) }.sorted { $0.share > $1.share }
    }

    var body: some View {
        // Rows closer than the card's blocks, as Codenotch keeps its lists.
        VStack(alignment: .leading, spacing: 5) {
            if part != .allTime { weekPage }
            if part != .week { allTimePage }
        }
    }

    @ViewBuilder private var weekPage: some View {
        if let spend {
            if !spend.models.isEmpty {
                Hairline()
                Text(L10n.t("Models this week")).font(CardType.bodyStrong).foregroundStyle((primaryOverride ?? AkiPalette.textPrimary))
                ForEach(spend.models.prefix(4), id: \.name) { model in
                    ShareRow(label: TokenSpend.modelName(model.name), share: model.share, cost: model.total.cost, secondary: secondary)
                }
                // Codex says how hard it was asked to think.
                if !spend.efforts.isEmpty {
                    SplitRow(L10n.t("Effort"), spend.efforts.prefix(3).map { "\($0.name) \(Int(($0.share * 100).rounded()))%" }.joined(separator: " · "), secondary)
                }
            }
            if !projects.isEmpty {
                Hairline()
                Text(L10n.t("Used most this week")).font(CardType.bodyStrong).foregroundStyle((primaryOverride ?? AkiPalette.textPrimary))
                ForEach(projects.prefix(4), id: \.label) { project in
                    ShareRow(label: project.label, share: project.share, cost: project.cost, secondary: secondary)
                }
            }
            Text(L10n.t("$ at API prices, an estimate: your plan is a flat fee."))
                .font(CardType.body).foregroundStyle(secondary.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Hairline()
            Text(L10n.t("Counting tokens…")).font(CardType.body).foregroundStyle(secondary)
        }
    }

    /// Since the start: OpenAI's own numbers when you turned them on (Codex), else the logs on this Mac.
    @ViewBuilder private var allTimePage: some View {
        // OpenAI's numbers only when its profile answered; else the logs on this Mac.
        let account = agent == .codex ? model.codexAccount.flatMap { $0.hasStats ? $0 : nil } : nil
        let figures = allTimeFigures(account)
        if !figures.isEmpty {
            Hairline()
            Text(L10n.t("All time")).font(CardType.bodyStrong).foregroundStyle((primaryOverride ?? AkiPalette.textPrimary))
            // Three to a row: a figure big, what it is under it.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .leading), count: 3), alignment: .leading, spacing: 6) {
                ForEach(figures, id: \.label) { figure in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(figure.value).font(CardType.bodyStrong).foregroundStyle((primaryOverride ?? AkiPalette.textPrimary)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(figure.label).font(CardType.body).foregroundStyle(secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
            }
            if let account, !account.invocations.isEmpty {
                SplitRow(L10n.t("Called most"), account.invocations.prefix(2).map { "\($0.name) \($0.count)" }.joined(separator: " · "), secondary)
                    .font(CardType.body).lineLimit(1)
            }
            let remote = account.map { $0.weeks.suffix(16).map { ($0.start, $0.tokens) } } ?? []
            let weeks = remote.count > 1 ? remote : spend?.weeks.map { ($0.start, $0.total.tokens) } ?? []
            if weeks.count > 1 { WeekBars(weeks: weeks, secondary: secondary) }
            Text(L10n.t(account != nil ? "From OpenAI, for your whole account."
                : model.ledgerBackfilling ? "Reading your older logs…" : "From the logs on this Mac."))
                .font(CardType.body).foregroundStyle(secondary.opacity(0.8))
        }
    }

    /// OpenAI's own numbers when you turned them on (Codex), else the logs on this Mac.
    private func allTimeFigures(_ account: CodexAccount?) -> [(value: String, label: String)] {
        var figures: [(value: String, label: String)] = []
        if let account {
            if let streak = account.streak { figures.append(("\(streak) · \(account.longestStreak ?? streak)", L10n.t("In a row") + " · " + L10n.t("best"))) }
            if let busiest = account.busiestDay { figures.append((TokenSpend.short(busiest), L10n.t("Busiest day"))) }
            if let lifetime = account.lifetimeTokens { figures.append((TokenSpend.short(lifetime), L10n.t("Total"))) }
            if let threads = account.threads { figures.append(("\(threads)", L10n.t("chats"))) }
            if let longest = account.longestTurn, longest >= 60 { figures.append((UsageRing.left(until: Date().addingTimeInterval(longest)), L10n.t("Longest task"))) }
        } else if let spend {
            if spend.streak > 0 { figures.append(("\(spend.streak) · \(spend.longestStreak)", L10n.t("In a row") + " · " + L10n.t("best"))) }
            if let busiest = spend.busiest {
                figures.append((TokenSpend.short(busiest.total.tokens),
                                L10n.t("Busiest day") + " · " + busiest.start.formatted(.dateTime.day().month(.twoDigits).locale(L10n.locale))))
            }
        }
        // The resets come with the limits (`/usage`), even when the profile didn't answer.
        if agent == .codex, let saved = model.codexAccount?.resetsSaved { figures.append(("\(saved)", L10n.t("Limit resets saved"))) }
        // Each label once (the grid tells them apart by it).
        var seen = Set<String>()
        return figures.filter { seen.insert($0.label).inserted }
    }
}

/// A name, its part of the week and its $ (a project, a model).
struct ShareRow: View {
    let label: String
    let share: Double
    let cost: Double
    let secondary: Color
    @Environment(\.akiPrimary) private var primary

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(CardType.body).foregroundStyle(primary ?? AkiPalette.textPrimary)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text("\(Int((share * 100).rounded()))%").font(CardType.body).foregroundStyle(secondary).monospacedDigit()
            Text(TokenSpend.money(cost)).font(CardType.body).foregroundStyle(secondary).monospacedDigit()
                .frame(minWidth: 38, alignment: .trailing)
        }
    }
}

/// OpenAI's numbers for your Codex account, or the offer to show them (off until you
/// click: it's the one thing Aki asks a server).
struct CodexAccountSection: View {
    let model: SidebarModel
    let secondary: Color

    var body: some View {
        if !model.preferences.codexAccount {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t("More from Codex")).font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary)
                Text(L10n.t("Limit resets saved, all-time numbers, what you call most. Aki asks OpenAI with the sign-in Codex keeps on this Mac."))
                    .font(CardType.body).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
                // (The card takes clicks by target, like its other lines.)
                let key = "codexaccount|on"
                Text(L10n.t("Show"))
                    .font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Capsule().fill(AkiPalette.fg.opacity(model.hoveredTarget == key ? 0.24 : 0.14)))
                    .clickTarget(key)
            }
        } else if let failure = model.codexAccountFailure {
            Text(L10n.t(failure == .notSignedIn ? "Codex isn't signed in to a ChatGPT account on this Mac."
                : failure == .expired ? "Codex's sign-in needs renewing: open Codex once." : "OpenAI didn't answer; Aki tries again in 10 minutes."))
                .font(CardType.body).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            Text(L10n.t("Asking OpenAI…")).font(CardType.body).foregroundStyle(secondary)
        }
    }
}

/// The limit resets: Codex's used from here (after a yes), Claude's on claude.ai.
struct ResetsRow: View {
    let model: SidebarModel
    let agent: AgentSession.Agent
    let secondary: Color

    var body: some View {
        let saved = agent == .codex && model.preferences.codexAccount ? model.codexAccount?.resetsSaved : nil
        if agent == .claude || saved != nil {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(L10n.t("Limit resets")).font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary)
                    if let saved { Text("\(saved)").font(CardType.body).foregroundStyle(secondary).monospacedDigit() }
                    Spacer(minLength: 4)
                    if agent == .claude || (saved ?? 0) > 0 {
                        let key = "reset|" + agent.rawValue
                        HStack(spacing: 3) {
                            Text(model.resetting && agent == .codex ? L10n.t("Resetting…")
                                 : L10n.t(agent == .codex ? "Use one…" : "Reset in Claude"))
                            if agent == .claude { Image(systemName: "arrow.up.right") }
                        }
                        .font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(AkiPalette.fg.opacity(model.hoveredTarget == key ? 0.24 : 0.14)))
                        .clickTarget(key)
                    }
                }
                if agent == .codex, let note = model.resetNote {
                    Text(note).font(CardType.body).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Tokens week by week (the oldest first), small bars with no labels.
struct WeekBars: View {
    let weeks: [(start: Date, tokens: Int)]
    let secondary: Color

    var body: some View {
        let most = max(weeks.map(\.tokens).max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { i, week in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(i == weeks.count - 1 ? AnyShapeStyle(AkiPalette.auroraDiagonal) : AnyShapeStyle(secondary.opacity(0.7)))
                        .frame(height: max(2, 26 * CGFloat(week.tokens) / CGFloat(most)))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 26, alignment: .bottom)
            Text(L10n.t("Tokens per week")).font(CardType.body).foregroundStyle(secondary.opacity(0.8))
        }
    }
}

/// One limit window: its name and when it renews, a bar, then used, left and the pace.
struct LimitBlock: View {
    let title: String
    let limit: ClaudeStatus.Limit
    /// How long the window is (for the pace).
    let length: TimeInterval
    let secondary: Color

    /// Points above (+) or below (−) an even pace: used share minus time gone.
    private var pace: Double? {
        guard let resets = limit.resets else { return nil }
        let left = resets.timeIntervalSinceNow
        guard left > 0 else { return nil }
        let gone = 1 - min(left / length, 1)
        return (Double(min(limit.percent, 100)) / 100 - gone) * 100
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary)
                Spacer(minLength: 4)
                if let resets = limit.resets {
                    Text(TerminalCard.renews(resets)).font(CardType.body).foregroundStyle(secondary)
                }
            }
            LimitBar(fraction: Double(limit.percent) / 100, secondary: secondary)
            HStack(spacing: 0) {
                Text("\(limit.percent)% \(L10n.t("used")) · \(max(0, 100 - limit.percent))% \(L10n.t("left"))")
                    .foregroundStyle(AkiPalette.textPrimary)
                if let pace, abs(pace) >= 1 {
                    Text(" · \(Int(abs(pace).rounded()))% " + L10n.t(pace > 0 ? "over the pace" : "under the pace"))
                        .foregroundStyle(pace > 0 ? AkiPalette.red : secondary)
                }
            }
            .font(CardType.body).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

struct LimitBar: View {
    let fraction: Double
    let secondary: Color
    var metric: UsageMetric = .week

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(AkiPalette.fg.opacity(0.1))
                Capsule().fill(UsageRing.tint(metric, Int((fraction * 100).rounded())))
                    .frame(width: max(4, geo.size.width * CGFloat(min(max(fraction, 0), 1))))
            }
        }
        .frame(height: 4)
    }
}

/// The week split in seven equal days from its start: today's allowance so far
/// (n/7) and how much of it is used (Codenotch's "daily pace").
struct DayShare {
    let used: Double
    let ends: Date

    init?(week: ClaudeStatus.Limit, now: Date = Date()) {
        guard let resets = week.resets else { return nil }
        let day: TimeInterval = 24 * 3600
        let start = resets.addingTimeInterval(-7 * day)
        let gone = min(max(now.timeIntervalSince(start), 0), 7 * day)
        let index = min(6, Int(gone / day))
        used = (Double(week.percent) / 100) / (Double(index + 1) / 7)
        ends = index == 6 ? resets : start.addingTimeInterval(Double(index + 1) * day)
    }
}

/// Tokens per day over the last 7, as small bars (today last), with the day's initial.
struct SpendBars: View {
    let days: [TokenSpend.Day]
    let secondary: Color

    var body: some View {
        let most = max(days.map(\.total.tokens).max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i == days.count - 1 ? AnyShapeStyle(AkiPalette.auroraDiagonal) : AnyShapeStyle(secondary.opacity(0.7)))
                        .frame(height: max(2, 26 * CGFloat(day.total.tokens) / CGFloat(most)))
                    Text(Self.initial(day.start)).font(.system(size: 7.5, weight: .semibold)).foregroundStyle(secondary)
                }
                .frame(maxWidth: .infinity)
                .help("\(TokenSpend.short(day.total.tokens)) · \(TokenSpend.money(day.total.cost))")
            }
        }
        .frame(height: 38, alignment: .bottom)
    }

    static func initial(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = L10n.locale
        format.setLocalizedDateFormatFromTemplate("EEEEE")
        return format.string(from: date)
    }
}

/// Six dots, the handle you drag the sidebar by: brighter and a little bigger
/// under the pointer.
struct GripDots: View {
    let vertical: Bool
    let hovered: Bool
    let scale: CGFloat
    /// The dots' colour (the marking's cards are always dark: white there).
    var tint: Color = AkiPalette.fg
    /// The dark pill behind them under the pointer.
    var backdrop: Color = AkiPalette.bg

    var body: some View {
        let dot = 3.4 * scale * (hovered ? 1.2 : 1)
        let grid = Grid(horizontalSpacing: 4.5 * scale, verticalSpacing: 4 * scale) {
            ForEach(0..<(vertical ? 3 : 2), id: \.self) { _ in
                GridRow {
                    ForEach(0..<(vertical ? 2 : 3), id: \.self) { _ in
                        Circle().fill(tint.opacity(hovered ? 1 : 0.5)).frame(width: dot, height: dot)
                    }
                }
            }
        }
        return grid
            .padding(.horizontal, 9 * scale)
            .padding(.vertical, 6 * scale)
            .background(Capsule().fill(hovered ? backdrop : Color.clear))
            .overlay(Capsule().strokeBorder(tint.opacity(hovered ? 0.35 : 0), lineWidth: 1))
            .shadow(color: .black.opacity(hovered ? 0.5 : 0), radius: 6, y: 2)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovered)
    }
}

/// A key as it looks on the keyboard, for showing shortcuts at a glance.
struct Keycap: View {
    let key: String
    var size: CGFloat = 9.5

    var body: some View {
        Text(key)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .foregroundStyle(AkiPalette.fg.opacity(0.9))
            .padding(.horizontal, 4)
            .frame(minWidth: size + 8, minHeight: size + 6)
            .background(RoundedRectangle(cornerRadius: 3.5).fill(AkiPalette.fg.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 3.5).strokeBorder(AkiPalette.fg.opacity(0.18), lineWidth: 0.6))
    }
}

/// Up to three thumbnails of queued marks, fanned like cards in a hand.
struct QueueStack: View {
    let paths: [String]
    let scale: CGFloat

    var body: some View {
        ZStack {
            ForEach(Array(paths.prefix(3).enumerated().reversed()), id: \.element) { index, path in
                Group {
                    if let image = NSImage(contentsOfFile: path) {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        AkiPalette.fg.opacity(0.2)
                    }
                }
                .frame(width: 18 * scale, height: 14 * scale)
                .clipShape(RoundedRectangle(cornerRadius: 2.5 * scale))
                .overlay(RoundedRectangle(cornerRadius: 2.5 * scale).strokeBorder(AkiPalette.fg.opacity(0.85), lineWidth: 1))
                .rotationEffect(.degrees(Double(index) * -9))
                .offset(x: CGFloat(index) * -3 * scale, y: CGFloat(index) * -2 * scale)
                .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: paths)
    }
}

/// Codenotch's ring with Aki's meaning: the aurora arc fills when marks are
/// waiting, spins while the agent works, breathes while `aki wait` listens.
struct RingView: View {
    let agent: AgentSession.Agent
    let pending: Int
    let working: Bool
    let listening: Bool
    let dim: Bool
    let scale: CGFloat
    /// For a terminal: its initials in the middle, its project hue on the track,
    /// and the agent as a small badge instead of the big mark.
    var monogram: String? = nil
    var hue: Color? = nil
    /// The agent is asking you something: the ring breathes in amber.
    var waiting = false
    /// The app the conversation runs in (Orca, Warp…), as a tiny badge.
    var appIcon: NSImage? = nil
    /// Shows the state without moving (the +N ring: it shouldn't blink).
    var calm = false
    /// A session's ring: the AI's symbol in the middle (in the brand's paper); the ring tells the state.
    var brandCenter = false

    private var progress: CGFloat { SidebarLayout.progressStroke * scale }
    private var track: CGFloat { SidebarLayout.trackStroke * scale }

    var body: some View {
        ZStack {
            Circle().strokeBorder(hue.map { $0.opacity(0.6) } ?? AkiPalette.ringTrack, lineWidth: track)

            // The ring is the state, in Aki's colours: red when it waits for you (the one
            // thing that asks), a light arc turning slowly while it works, quiet otherwise.
            // The motion runs in Core Animation (`RingMotion`): no redraw of the sidebar.
            if waiting {
                if calm {
                    Circle()
                        .inset(by: track / 2)
                        .stroke(AkiPalette.red, style: StrokeStyle(lineWidth: progress + 1, lineCap: .round))
                        .opacity(0.8)
                } else {
                    RingMotion(kind: .breathe(low: 0.45, high: 1, period: 2.8), color: AkiPalette.red, lineWidth: progress + 1, inset: track / 2)
                }
            } else if working {
                // One turn in ~5 s: clearly running, calm enough to have on screen all day.
                if calm {
                    Circle()
                        .inset(by: track / 2)
                        .trim(from: 0, to: 0.28)
                        .stroke(agent.working, style: StrokeStyle(lineWidth: progress, lineCap: .round))
                        .shadow(color: agent.working.opacity(0.6), radius: 3 * scale)
                        .rotationEffect(.degrees(-90))
                } else {
                    RingMotion(kind: .turn(arc: 0.28, period: 5, glow: 3 * scale), color: agent.working, lineWidth: progress, inset: track / 2)
                }
            } else if pending > 0 {
                Circle()
                    .inset(by: track / 2)
                    .stroke(AkiPalette.fg.opacity(0.75), style: StrokeStyle(lineWidth: progress, lineCap: .round))
            } else if listening {
                if calm {
                    Circle()
                        .inset(by: track / 2)
                        .stroke(AkiPalette.fg, style: StrokeStyle(lineWidth: progress, lineCap: .round))
                        .opacity(0.2)
                } else {
                    RingMotion(kind: .breathe(low: 0.2, high: 0.7, period: 1.8), color: AkiPalette.fg, lineWidth: progress, inset: track / 2)
                }
            }

            if brandCenter {
                // The AI's symbol in the brand's paper, no colour of its own (Murilo, 06/10/2026).
                AgentGlyphView(agent: agent, size: SidebarLayout.glyph * scale)
                    .foregroundStyle(AkiPalette.fg)
            } else if let monogram {
                // An empty monogram draws only the ring's state (the +N ring uses it).
                Text(monogram)
                    .font(.system(size: 13 * scale, weight: .bold, design: .rounded))
                    .foregroundStyle(AkiPalette.fg)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .padding(.horizontal, 6 * scale)
            } else {
                AgentGlyphView(agent: agent, size: SidebarLayout.glyph * scale)
                    .foregroundStyle(AkiPalette.fg)
                    // No terminal open for this agent: still there, but quiet.
                    .opacity(dim ? 0.35 : 1)
            }
        }
        .frame(width: SidebarLayout.ring * scale, height: SidebarLayout.ring * scale)
        // Which agent runs here, in its own colours (Claude's orange ✳…), big enough to read.
        .overlay(alignment: .bottomTrailing) {
            if monogram?.isEmpty == false {
                AgentGlyphView(agent: agent, size: 11 * scale)
                    .foregroundStyle(agent.brand.glyph)
                    .frame(width: 18 * scale, height: 18 * scale)
                    .background(Circle().fill(agent.brand.fill))
                    .overlay(Circle().strokeBorder(AkiPalette.bg, lineWidth: 1.5 * scale))
                    .offset(x: 3 * scale, y: 3 * scale)
            }
        }
        // Where it runs (Orca, the Codex or Claude app, Terminal…), by that app's icon.
        .overlay(alignment: .bottomLeading) {
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 15 * scale, height: 15 * scale)
                    .shadow(color: .black.opacity(0.45), radius: 1.5 * scale)
                    .offset(x: -3 * scale, y: 3 * scale)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct EmptyCell: View {
    let scale: CGFloat

    var body: some View {
        Circle().strokeBorder(AkiPalette.ringTrack, lineWidth: SidebarLayout.trackStroke * scale)
            .overlay(Image(systemName: "sparkle").font(.system(size: 13 * scale, weight: .bold)).foregroundStyle(AkiPalette.textSecondary))
            .frame(width: SidebarLayout.ring * scale, height: SidebarLayout.ring * scale)
            .help(L10n.t("No agents running"))
    }
}

// MARK: Card

/// The card for whichever kind of ring is hovered.
struct RingCard: View {
    let model: SidebarModel
    let ring: Ring
    let direction: TailDirection
    let surface: SurfaceStyle

    var body: some View {
        switch ring {
        case .agent(let group): GroupCard(model: model, group: group, direction: direction, surface: surface)
        case .terminal(let terminal): TerminalCard(model: model, terminal: terminal, direction: direction, surface: surface)
        case .more(let terminals): MoreCard(model: model, terminals: terminals, direction: direction, surface: surface)
        case .hidden(let terminals):
            MoreCard(model: model, terminals: terminals, direction: direction, surface: surface, hidden: true)
        case .usage(let limits): UsageCard(model: model, limits: limits, direction: direction, surface: surface)
        case .searching:
            TooltipShell(direction: direction, surface: surface) {
                Text(L10n.t("Looking for your open sessions (terminals, the Claude and Codex apps)…"))
                    .font(CardType.body).foregroundStyle(AkiPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The card behind the "+N" ring: the conversations that didn't get a ring.
struct MoreCard: View {
    let model: SidebarModel
    let terminals: [AgentTerminal]
    let direction: TailDirection
    let surface: SurfaceStyle
    /// Listing the hidden ones: the eye brings each back.
    var hidden = false

    private var secondary: Color { surface == .solid ? AkiPalette.textSecondary : AkiPalette.glassTextSecondary }

    var body: some View {
        TooltipShell(direction: direction, surface: surface) {
            VStack(alignment: .leading, spacing: 7.5) {
                Text(hidden
                     ? "\(terminals.count) \(L10n.t(terminals.count == 1 ? "hidden session" : "hidden sessions"))"
                     : "\(terminals.count) \(L10n.t("more terminals"))")
                    .font(CardType.title).foregroundStyle(AkiPalette.textPrimary)
                if hidden {
                    Text(L10n.t("They're out of the sidebar. Show one to bring its ring back."))
                        .font(CardType.body).foregroundStyle(secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Hairline()
                // The quiet ones first; the ones you hid apart, under their own title,
                // so the "Show" on them doesn't look like it's missing on the rest.
                let byYou = hidden ? [] : terminals.filter { model.preferences.hiddenTerminals.contains($0.id) }
                let quiet = terminals.filter { t in !byYou.contains { $0.id == t.id } }
                // As many as the card and the screen have room for (the card can't scroll:
                // its rows are clicked by position); the rest are in the History's Sessions.
                // A row takes up to ~52 (a third line for a page's address); the title,
                // lines and links around them ~130 (~40 more with the note on hidden ones).
                let screen = NSScreen.screens.first { SidebarController.id(of: $0) == model.preferences.sidebarScreen } ?? NSScreen.screens.first
                let card = SidebarLayout.cardMaxHeight - 2 * SidebarLayout.cardPadding - (hidden ? 170 : 130)
                let room = max(3, min(Int(card / 52), Int(((screen?.visibleFrame.height ?? 800) - 220) / 48)))
                let shownQuiet = Array(quiet.prefix(room))
                let shownByYou = Array(byYou.prefix(max(0, room - shownQuiet.count)))
                let left = terminals.count - shownQuiet.count - shownByYou.count
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(shownQuiet) { terminal in
                        SessionLine(model: model, terminal: terminal, secondary: secondary, hidden: hidden)
                    }
                }
                if !shownByYou.isEmpty {
                    if !shownQuiet.isEmpty { Hairline() }
                    Text(L10n.t("Hidden sessions"))
                        .font(CardType.bodyStrong).foregroundStyle(secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(shownByYou) { terminal in
                            SessionLine(model: model, terminal: terminal, secondary: secondary, hidden: true)
                        }
                    }
                }
                if left > 0 {
                    Text(L10n.t("+{n} more").replacingOccurrences(of: "{n}", with: "\(left)"))
                        .font(CardType.body).foregroundStyle(secondary)
                }
                if hidden && terminals.count > 1 {
                    let key = "unhideall|all"
                    Text(L10n.t("Show all"))
                        .font(CardType.bodyStrong)
                        .foregroundStyle(model.hoveredTarget == key ? AkiPalette.textPrimary : secondary)
                        .padding(.horizontal, 4).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(AkiPalette.fg.opacity(model.hoveredTarget == key ? 0.08 : 0)))
                        .clickTarget(key)
                }
                // Every conversation of the week, open or closed: the History's Sessions.
                if !hidden {
                    let key = "history|@sessions"
                    Hairline()
                    Label(L10n.t("This week's sessions…"), systemImage: "clock.arrow.circlepath")
                        .font(CardType.bodyStrong)
                        .foregroundStyle(model.hoveredTarget == key ? AkiPalette.textPrimary : secondary)
                        .padding(.horizontal, 4).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(AkiPalette.fg.opacity(model.hoveredTarget == key ? 0.08 : 0)))
                        .clickTarget(key)
                }
            }
        }
    }
}

/// A session's state in a list, like its ring in small: a spinning arc while it
/// works, an amber pulse while it waits for you, an outline while `aki wait`
/// listens, a quiet dot when idle.
/// What's left of a wait (1 → 0), redrawn 15 times a second until it ends, then still
/// (the wait may stay on while the agent is busy: nothing to redraw then).
struct Countdown<Content: View>: View {
    let start: Date
    let end: Date
    @ViewBuilder let content: (CGFloat) -> Content
    @State private var over = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: over)) { context in
            let total = max(end.timeIntervalSince(start), 0.1)
            content(over ? 0 : min(max(end.timeIntervalSince(context.date) / total, 0), 1))
        }
        .task(id: end) {
            over = Date() >= end
            guard !over else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            if !Task.isCancelled { over = true }
        }
    }
}

struct LiveDot: View {
    let state: AgentTerminal.State
    let hue: Color

    var body: some View {
        // At 20 frames a second, and only while it moves (see RingView).
        let moving = state == .working || state == .shell || state == .waiting
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !moving)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            ZStack {
                switch state {
                case .working, .shell:
                    Circle().strokeBorder(hue.opacity(0.3), lineWidth: 1.6)
                    Circle()
                        .trim(from: 0, to: 0.3)
                        .stroke(hue, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                        .rotationEffect(.degrees(time.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360))
                case .waiting:
                    // Out from the dot and fading, once every 0.8 s.
                    let pulse = time.truncatingRemainder(dividingBy: 0.8) / 0.8
                    Circle()
                        .fill(AkiPalette.aurora[0].opacity(0.5))
                        .scaleEffect(0.7 + 1.3 * pulse)
                        .opacity(1 - pulse)
                    Circle().fill(AkiPalette.aurora[0]).padding(2)
                case .listening:
                    Circle().strokeBorder(hue, lineWidth: 1.5).padding(1)
                case .idle:
                    Circle().fill(hue.opacity(0.55)).padding(2)
                }
            }
        }
        .frame(width: 10, height: 10)
    }
}

/// One conversation in a list: its state, name and project. Click sends marks
/// there; the eye hides it from the sidebar.
struct SessionLine: View {
    let model: SidebarModel
    let terminal: AgentTerminal
    let secondary: Color
    var hidden = false

    private var rowKey: String { "term|" + terminal.id }
    private var eyeKey: String { "hide|" + terminal.id }

    /// The state worth reading at a glance; idle says nothing.
    private var activeState: String? {
        switch terminal.state {
        case .waiting: L10n.t("waiting for you")
        case .working: L10n.t("working")
        case .shell: L10n.t("running a command")
        case .listening, .idle: nil
        }
    }
    private var hovered: Bool { model.hoveredTarget == rowKey || model.hoveredTarget == eyeKey }
    private var selected: Bool { model.selectedTerminal == terminal.id }

    var body: some View {
        HStack(spacing: 8) {
            VStack(spacing: 4) {
                AgentGlyphView(agent: terminal.agent, size: 15)
                    .foregroundStyle(AkiPalette.textPrimary)
                LiveDot(state: terminal.state, hue: model.hue(of: terminal))
            }
            .frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(terminal.name)
                    .font(selected ? CardType.bodyStrong : CardType.body)
                    .foregroundStyle(AkiPalette.textPrimary)
                    .lineLimit(2).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                SessionIdentityView(identity: SessionIdentity(terminal: terminal), size: 10)
                    .font(CardType.body).foregroundStyle(secondary)
                if let state = activeState {
                    Text(state).font(CardType.body)
                        .foregroundStyle(terminal.state == .waiting ? AkiPalette.aurora[0] : secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if hidden {
                HStack(spacing: 3) {
                    Image(systemName: "eye").font(.system(size: 8, weight: .semibold))
                    Text(L10n.t("Show")).font(CardType.bodyStrong)
                }
                .foregroundStyle(model.hoveredTarget == eyeKey ? AkiPalette.bg : AkiPalette.textPrimary)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(Capsule().fill(AkiPalette.fg.opacity(model.hoveredTarget == eyeKey ? 0.95 : 0.14)))
                .fixedSize()
                .clickTarget(eyeKey)
            } else if hovered {
                Image(systemName: "eye.slash")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(model.hoveredTarget == eyeKey ? AkiPalette.textPrimary : secondary)
                    .frame(width: 24, height: 20)
                    .background(Capsule().fill(AkiPalette.fg.opacity(model.hoveredTarget == eyeKey ? 0.16 : 0)))
                    .clickTarget(eyeKey)
            }
            if selected {
                Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(AkiPalette.fg)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 5).fill(AkiPalette.fg.opacity(hovered ? 0.08 : 0)))
        .animation(.easeOut(duration: 0.12), value: hovered)
        .clickTarget(rowKey)
    }
}

/// The card beside a conversation's ring, like Orca's session list: what it's
/// called, where it runs, what it's doing, what the agent said last.
struct TerminalCard: View {
    let model: SidebarModel
    let terminal: AgentTerminal
    let direction: TailDirection
    let surface: SurfaceStyle

    private var secondary: Color { surface == .solid ? AkiPalette.textSecondary : AkiPalette.glassTextSecondary }
    private var sendKey: String { "term|" + terminal.id }
    private var hideKey: String { "hide|" + terminal.id }
    private var isDestination: Bool { model.selectedTerminal == terminal.id }

    var body: some View {
        let counts = model.counts(for: [terminal.worktree])

        TooltipShell(direction: direction, surface: surface) {
            VStack(alignment: .leading, spacing: 7.5) {
                if actionsFirst {
                    actions
                    Hairline()
                }
                HStack(alignment: .center, spacing: 6.4) {
                    // The agent in its own colours, as on the ring.
                    AgentGlyphView(agent: terminal.agent, size: 17)
                        .foregroundStyle(terminal.agent.brand.glyph)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(terminal.agent.brand.fill))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(terminal.name).font(CardType.title).foregroundStyle(AkiPalette.textPrimary)
                            .lineLimit(2)
                        Text(terminal.agent.displayName).font(CardType.bodyStrong)
                            .foregroundStyle(terminal.agent.brand.fill == .white ? secondary : terminal.agent.brand.fill)
                        Text([model.project(of: terminal), terminal.branch,
                              model.appName(of: terminal).map { "\(L10n.t("in")) \($0)" }]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(CardType.body).foregroundStyle(secondary).lineLimit(1)
                    }
                }
                Hairline()
                HStack(spacing: 6) {
                    Circle().fill(stateColor).frame(width: 6, height: 6)
                    Text(stateText).font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary)
                    Spacer(minLength: 0)
                    if let updated = terminal.updatedAt {
                        Text(updated, style: .relative).font(CardType.body).foregroundStyle(secondary)
                    }
                }
                // How much this session has been sent (pictures and data).
                if let sent = model.sentBySession[terminal.id], sent.marks > 0 {
                    SplitRow(L10n.t("Sent"), "\(ByteCountFormatter.string(fromByteCount: Int64(sent.bytes), countStyle: .file)) · \(sent.marks) \(L10n.t(sent.marks == 1 ? "mark" : "marks"))", secondary)
                }
                // Claude Code's own numbers: this session's context, the account's limits.
                if let status = model.claudeStatus[terminal.id], let context = status.contextPercent {
                    UsageRow(title: L10n.t("Context"), percent: context, detail: status.model?.replacingOccurrences(of: "Claude ", with: ""), secondary: secondary)
                }
                if let limits = model.accountLimits, terminal.agent == .claude {
                    if let five = limits.fiveHour {
                        UsageRow(title: "5h", percent: five.percent, detail: five.resets.map { Self.renews($0, short: true) }, secondary: secondary)
                    }
                    if let week = limits.week {
                        UsageRow(title: L10n.t("Week"), percent: week.percent, detail: week.resets.map { Self.renews($0, short: true) }, secondary: secondary)
                    }
                }
                if let message = terminal.lastMessage {
                    Text(message.replacingOccurrences(of: "**", with: ""))
                        .font(CardType.body)
                        .foregroundStyle(secondary)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // (An app's marks still open went without a confirmation: its send button stays.)
                if !terminal.pendingComments.isEmpty, terminal.undelivered == 0,
                    model.delivery[terminal.id] == nil, !model.viaApp(terminal)
                {
                    // Already with the agent: one line; the pointer on it shows what went.
                    Hairline()
                    queueLine
                } else if !terminal.pendingComments.isEmpty {
                    Hairline()
                    VStack(alignment: .leading, spacing: 4) {
                        SplitRow(L10n.t("Pending"), "\(terminal.pending)", secondary)
                        ForEach(Array(terminal.pendingComments.enumerated()), id: \.offset) { _, comment in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Circle().fill(AkiPalette.auroraLinear).frame(width: 5, height: 5)
                                Text(comment).font(CardType.body).foregroundStyle(AkiPalette.textPrimary).lineLimit(2)
                            }
                        }
                        deliverButton
                    }
                }
                if model.preferences.cardDetail == .full {
                    Hairline()
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(L10n.t("Today")) · \(model.project(of: terminal))").font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary)
                        SplitRow(L10n.t("Marks sent"), "\(counts.today.marks)", secondary)
                        SplitRow(L10n.t("Screenshots"), "\(counts.today.images)", secondary)
                        SplitRow(L10n.t("Resolved"), "\(counts.today.resolved)", secondary)
                        SplitRow(L10n.t("Pictures on disk"),
                                 ByteCountFormatter.string(fromByteCount: model.diskUsage.imageBytes, countStyle: .file), secondary)
                    }
                    Hairline()
                    VStack(alignment: .leading, spacing: 5) {
                        SplitRow(L10n.t("30 days"), "\(counts.daily.reduce(0, +)) \(L10n.t("marks"))", secondary)
                        DailyBars(values: counts.daily)
                    }
                }
                if !actionsFirst {
                    Hairline()
                    actions
                }
            }
        }
    }

    /// The actions go on the side of the card nearest its ring: first when the card
    /// hangs below the bar (top edge), last otherwise.
    /// When it renews, by the clock: "↻ 13:50 · 1h20" today, "↻ qui. 12:00 · 23h30"
    /// within a day, "↻ qui. 12:00" further off. `short` (a session card's narrow
    /// column): only how long within a day ("↻ 1h20").
    static func renews(_ date: Date, short: Bool = false) -> String {
        let format = DateFormatter()
        format.locale = L10n.locale
        format.setLocalizedDateFormatFromTemplate(Calendar.current.isDateInToday(date) ? "HH:mm" : "EEE HH:mm")
        let when = "↻ " + format.string(from: date)
        let left = max(0, Int(date.timeIntervalSinceNow / 60))
        guard left < 24 * 60 else { return when }
        // Within a day, how long too.
        let howLong = left >= 60 ? "\(left / 60)h\(String(format: "%02d", left % 60))" : "\(left) min"
        return short ? "↻ " + howLong : when + " · " + howLong
    }

    private var actionsFirst: Bool { direction == .down }

    /// "3 with the agent": the marks already handed over, always listed (newest three);
    /// a click opens them all in this session's History.
    private var queueLine: some View {
        let key = "queue|" + terminal.id
        let open = model.hoveredTarget == key
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full.fill").font(.system(size: 10, weight: .bold)).frame(width: 12)
                Text("\(terminal.pending) \(L10n.t("with the agent"))").font(CardType.bodyStrong)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(AkiPalette.textPrimary)
            ForEach(Array(terminal.pendingComments.enumerated()), id: \.offset) { _, comment in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle().fill(model.hue(of: terminal)).frame(width: 5, height: 5)
                    Text(comment).font(CardType.body).foregroundStyle(open ? AkiPalette.textPrimary : secondary).lineLimit(2)
                }
            }
        }
        .padding(.horizontal, 4).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 5).fill(AkiPalette.fg.opacity(open ? 0.08 : 0.04)))
        .animation(.easeOut(duration: 0.15), value: open)
        .clickTarget(key)
    }

    /// Types the request into the session's tab, so the agent starts on the marks.
    private var deliverButton: some View {
        let key = "deliver|" + terminal.id
        let hovered = model.hoveredTarget == key
        let state = model.delivery[terminal.id]
        let hue = model.hue(of: terminal)
        return HStack(spacing: 6) {
            Group {
                switch state {
                case .sending: ProgressView().controlSize(.mini)
                case .sent: Image(systemName: "checkmark.circle.fill")
                case .pasted: Image(systemName: "text.cursor")
                case .held: Image(systemName: "hand.raised.fill")
                case .failed: Image(systemName: "exclamationmark.triangle.fill")
                case nil: Image(systemName: "paperplane.fill")
                }
            }
            .font(.system(size: 10, weight: .bold))
            .frame(width: 12)
            Text(L10n.t(state == nil && model.deliverAt[terminal.id] != nil ? "Sending to the terminal in" : state == .sending ? "Sending…" : state == .sent ? "Sent to the terminal"
                        : state == .pasted ? "Left in its box: click to send"
                        : state == .held ? "It's asking you something: answer it first"
                        : state == .failed && model.viaApp(terminal) ? "Couldn't send it" : state == .failed ? "Couldn't find its tab" : "Send to the terminal now"))
                .font(CardType.bodyStrong)
            Spacer(minLength: 0)
            if state == nil, let wait = model.deliverAt[terminal.id] {
                // Counting down to the send: the seconds left, live.
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    let left = Int(wait.end.timeIntervalSince(context.date).rounded(.up))
                    // Past zero it waits for the agent to be free: dots instead of "0 s".
                    Text(left > 0 ? "\(left) s" : "…")
                        .font(CardType.bodyStrong).monospacedDigit()
                }
            } else if state == nil, model.preferences.autoDeliver {
                Text(model.preferences.waitLabel).font(CardType.body).opacity(0.8)
            }
        }
        .foregroundStyle(AkiPalette.fg)
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 6).fill(hue.opacity(hovered ? 1 : 0.8)))
        // The bar empties as the send gets closer.
        .overlay(alignment: .leading) {
            if state == nil, let wait = model.deliverAt[terminal.id] {
                Countdown(start: wait.start, end: wait.end) { left in
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 6).fill(AkiPalette.fg.opacity(0.18))
                            .frame(width: g.size.width * left)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .padding(.top, 3)
        .clickTarget(key)
        .help(model.preferences.autoDeliver
              ? "\(L10n.t("Send to the terminal by itself")): \(model.preferences.waitLabel)" : "")
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 3) {
            action("mark|" + terminal.id, icon: "viewfinder", title: L10n.t("Mark the screen for this"), keys: L10n.mark)
            action(sendKey, icon: isDestination ? "checkmark.circle.fill" : "scope",
                   title: L10n.t(isDestination ? "Marks go here" : "Send marks here"))
            action("history|" + terminal.id, icon: "clock.arrow.circlepath", title: L10n.t("History of this session"), keys: L10n.history)
            if terminal.pending > 0 {
                action("move|" + terminal.id, icon: "arrow.left.arrow.right", title: "\(L10n.t("Move marks to")) (\(terminal.pending))…")
            }
            action(hideKey, icon: "eye.slash", title: L10n.t("Hide this session"))
        }
    }

    private var stateText: String {
        switch terminal.state {
        case .waiting: L10n.t("waiting for you")
        case .working: L10n.t("working")
        case .shell: L10n.t("running a command")
        case .listening: L10n.t("listening")
        case .idle: L10n.t("idle")
        }
    }

    private var stateColor: Color {
        switch terminal.state {
        case .waiting: AkiPalette.red          // needs you: the one red
        case .working, .shell: AkiPalette.paper
        case .listening: AkiPalette.nightInk2
        case .idle: AkiPalette.ringTrack
        }
    }

    /// A clickable line in the card (handled by the controller, see `clickTarget`).
    private func action(_ key: String, icon: String, title: String, keys: String? = nil) -> some View {
        let hovered = model.hoveredTarget == key
        return HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 9, weight: .semibold)).frame(width: 12)
            Text(title).font(CardType.body)
            Spacer(minLength: 0)
            if let keys { Keycap(key: keys, size: 8.5) }
        }
        .foregroundStyle(hovered || (key == sendKey && isDestination) ? AkiPalette.textPrimary : secondary)
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 5).fill(AkiPalette.fg.opacity(hovered ? 0.08 : 0)))
        .animation(.easeOut(duration: 0.12), value: hovered)
        .clickTarget(key)
    }
}

/// The card beside a hovered ring: the agent, its terminals (click one to send
/// new marks there) and how much you've used Aki with them.
struct GroupCard: View {
    let model: SidebarModel
    let group: AgentGroup
    let direction: TailDirection
    let surface: SurfaceStyle

    private var secondary: Color { surface == .solid ? AkiPalette.textSecondary : AkiPalette.glassTextSecondary }

    var body: some View {
        let worktrees = Set(group.sessions.map(\.worktree))
        let counts = model.counts(for: worktrees)

        TooltipShell(direction: direction, surface: surface) {
            VStack(alignment: .leading, spacing: 7.5) {
                header
                Hairline()
                VStack(alignment: .leading, spacing: 3) {
                    if group.sessions.isEmpty && group.hidden.isEmpty {
                        Text(L10n.t("No terminals open right now.")).font(CardType.body).foregroundStyle(secondary)
                    }
                    ForEach(group.sessions.prefix(10)) { session in
                        TerminalRow(model: model, label: model.label(for: session), session: session,
                                    hidden: false, secondary: secondary)
                    }
                    if !group.hidden.isEmpty {
                        Text(L10n.t("Hidden terminals"))
                            .font(CardType.bodyStrong)
                            .foregroundStyle(secondary)
                            .padding(.top, 4)
                            .padding(.horizontal, 4)
                        ForEach(group.hidden) { session in
                            TerminalRow(model: model, label: model.label(for: session), session: session,
                                        hidden: true, secondary: secondary)
                        }
                    }
                }
                .animation(.snappy(duration: 0.25), value: group.hidden.map(\.worktree))
                if model.preferences.cardDetail == .full {
                    Hairline()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.t("Today")).font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary)
                        SplitRow(L10n.t("Marks sent"), "\(counts.today.marks)", secondary)
                        SplitRow(L10n.t("Screenshots"), "\(counts.today.images)", secondary)
                        SplitRow(L10n.t("Resolved"), "\(counts.today.resolved)", secondary)
                    }
                    Hairline()
                    VStack(alignment: .leading, spacing: 5) {
                        SplitRow(L10n.t("30 days"), "\(counts.daily.reduce(0, +)) \(L10n.t("marks"))", secondary)
                        DailyBars(values: counts.daily)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 6.4) {
            AgentGlyphView(agent: group.agent, size: 22).foregroundStyle(AkiPalette.fg)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(group.agent.displayName).font(CardType.title).foregroundStyle(AkiPalette.textPrimary)
                    Spacer(minLength: 8)
                    if group.pending > 0 {
                        Text("\(group.pending) \(L10n.t("pending"))")
                            .font(CardType.bodyStrong)
                            .foregroundStyle(AkiPalette.auroraLinear)
                    }
                }
                let count = group.sessions.count
                Text("\(count) \(L10n.t(count == 1 ? "terminal" : "terminals"))")
                    .font(CardType.body)
                    .foregroundStyle(secondary)
            }
        }
    }
}

/// One terminal in the card. The panel never takes focus, so SwiftUI buttons and
/// hover don't fire here: the controller reads the pointer itself and these rows
/// only report where they are (`clickTarget`) and draw the hover it tells them.
struct TerminalRow: View {
    let model: SidebarModel
    let label: String
    let session: AgentSession
    let hidden: Bool
    let secondary: Color

    private var rowKey: String { "row|" + session.worktree }
    private var eyeKey: String { "eye|" + session.worktree }
    private var hovered: Bool { model.hoveredTarget == rowKey || model.hoveredTarget == eyeKey }
    private var selected: Bool { !hidden && model.selected == session.worktree }

    var body: some View {
        HStack(spacing: 6) {
            StatusDot(session: session)
            Text(label)
                .font(selected ? CardType.bodyStrong : CardType.body)
                .foregroundStyle(hidden ? secondary : AkiPalette.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            if hovered || hidden {
                Image(systemName: hidden ? "eye" : "eye.slash")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(model.hoveredTarget == eyeKey ? AkiPalette.textPrimary : secondary)
                    .frame(width: 24, height: 16)
                    .background(Capsule().fill(AkiPalette.fg.opacity(model.hoveredTarget == eyeKey ? 0.16 : 0)))
                    .contentShape(Rectangle())
                    .clickTarget(eyeKey)
            } else {
                Text(status)
                    .font(CardType.body)
                    .foregroundStyle(session.pending > 0 ? AnyShapeStyle(AkiPalette.auroraLinear) : AnyShapeStyle(secondary))
                    .lineLimit(1)
            }
            if selected {
                Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(AkiPalette.fg)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5).fill(AkiPalette.fg.opacity(hovered && !hidden ? 0.08 : 0)))
        .animation(.easeOut(duration: 0.12), value: hovered)
        .clickTarget(rowKey)
    }

    private var status: String {
        if session.pending > 0 { return "\(session.pending) \(L10n.t("pending"))" }
        if session.working { return L10n.t("working") }
        if session.listening { return L10n.t("listening") }
        return session.branch ?? L10n.t("idle")
    }
}

/// Where clickable parts of the panel are, in the panel's own coordinates.
struct ClickTargetsKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Reports this view's frame as a click/hover target named `key`.
    func clickTarget(_ key: String) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: ClickTargetsKey.self, value: [key: proxy.frame(in: .named(SidebarRoot.space))])
        })
    }
}

struct StatusDot: View {
    let session: AgentSession

    var body: some View {
        Group {
            if session.pending > 0 {
                Circle().fill(AkiPalette.auroraLinear)
            } else if session.working || session.listening {
                Circle().strokeBorder(AkiPalette.auroraLinear, lineWidth: 1.5)
            } else {
                Circle().fill(AkiPalette.ringTrack)
            }
        }
        .frame(width: 6, height: 6)
    }
}

struct SplitRow: View {
    let leading: String
    let trailing: String
    let secondary: Color
    @Environment(\.akiPrimary) private var primary

    init(_ leading: String, _ trailing: String, _ secondary: Color) {
        self.leading = leading
        self.trailing = trailing
        self.secondary = secondary
    }

    var body: some View {
        HStack(spacing: 7.5) {
            Text(leading).foregroundStyle(primary ?? AkiPalette.textPrimary)
            Spacer(minLength: 0)
            Text(trailing).foregroundStyle(secondary)
        }
        .font(CardType.body)
        .lineLimit(1)
    }
}

struct Hairline: View {
    @Environment(\.akiPrimary) private var primary

    var body: some View {
        Rectangle().fill(primary.map { $0.opacity(0.16) } ?? AkiPalette.ringTrack).frame(height: 0.94)
    }
}

/// Marks per day, oldest on the left, like Codenotch's 30-day token chart.
struct DailyBars: View {
    let values: [Int]

    var body: some View {
        let peak = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                RoundedRectangle(cornerRadius: 1)
                    .fill(value > 0 ? AnyShapeStyle(AkiPalette.auroraLinear) : AnyShapeStyle(AkiPalette.ringTrack))
                    .frame(height: value > 0 ? max(3, 34 * CGFloat(value) / CGFloat(peak)) : 1.5)
            }
        }
        .frame(height: 34, alignment: .bottom)
    }
}

// MARK: Card chrome

/// Codenotch's speech-bubble tail: shoulders leave the card tangent to its edge,
/// so card and tail read as one moulded silhouette.
struct TooltipTail: Shape {
    let direction: TailDirection

    func path(in rect: CGRect) -> Path {
        let (tip, a, b, aShoulder, aTip, bTip, bShoulder):
            (CGPoint, CGPoint, CGPoint, CGPoint, CGPoint, CGPoint, CGPoint)
        switch direction {
        case .leading:  // card on the left, tip to the right
            tip = CGPoint(x: rect.maxX, y: rect.midY)
            (a, b) = (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.minX, y: rect.maxY))
            aShoulder = CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.25)
            aTip = CGPoint(x: rect.maxX - rect.width * 0.42, y: rect.midY - rect.height * 0.12)
            bTip = CGPoint(x: rect.maxX - rect.width * 0.42, y: rect.midY + rect.height * 0.12)
            bShoulder = CGPoint(x: rect.minX, y: rect.maxY - rect.height * 0.25)
        case .trailing:  // card on the right, tip to the left
            tip = CGPoint(x: rect.minX, y: rect.midY)
            (a, b) = (CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY))
            aShoulder = CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.25)
            aTip = CGPoint(x: rect.minX + rect.width * 0.42, y: rect.midY - rect.height * 0.12)
            bTip = CGPoint(x: rect.minX + rect.width * 0.42, y: rect.midY + rect.height * 0.12)
            bShoulder = CGPoint(x: rect.maxX, y: rect.maxY - rect.height * 0.25)
        case .down:  // card below, tip upward
            tip = CGPoint(x: rect.midX, y: rect.minY)
            (a, b) = (CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY))
            aShoulder = CGPoint(x: rect.minX + rect.width * 0.25, y: rect.maxY)
            aTip = CGPoint(x: rect.midX - rect.width * 0.12, y: rect.minY + rect.height * 0.42)
            bTip = CGPoint(x: rect.midX + rect.width * 0.12, y: rect.minY + rect.height * 0.42)
            bShoulder = CGPoint(x: rect.maxX - rect.width * 0.25, y: rect.maxY)
        case .up:  // card above, tip downward
            tip = CGPoint(x: rect.midX, y: rect.maxY)
            (a, b) = (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY))
            aShoulder = CGPoint(x: rect.minX + rect.width * 0.25, y: rect.minY)
            aTip = CGPoint(x: rect.midX - rect.width * 0.12, y: rect.maxY - rect.height * 0.42)
            bTip = CGPoint(x: rect.midX + rect.width * 0.12, y: rect.maxY - rect.height * 0.42)
            bShoulder = CGPoint(x: rect.maxX - rect.width * 0.25, y: rect.minY)
        }
        var path = Path()
        path.move(to: a)
        path.addCurve(to: tip, control1: aShoulder, control2: aTip)
        path.addCurve(to: b, control1: bTip, control2: bShoulder)
        path.closeSubpath()
        return path
    }

    static func size(for direction: TailDirection) -> CGSize {
        switch direction {
        case .leading, .trailing: CGSize(width: SidebarLayout.tailLength, height: SidebarLayout.tailWidth)
        case .up, .down: CGSize(width: SidebarLayout.tailWidth, height: SidebarLayout.tailLength)
        }
    }
}

/// Card and tail as one outline, so glass gets a single rim with no seam.
struct TooltipSilhouette: Shape {
    let direction: TailDirection

    func path(in rect: CGRect) -> Path {
        let tail = TooltipTail.size(for: direction)
        let card: CGRect
        let tailRect: CGRect
        switch direction {
        case .leading:
            card = CGRect(x: rect.minX, y: rect.minY, width: rect.width - tail.width, height: rect.height)
            tailRect = CGRect(x: card.maxX, y: rect.midY - tail.height / 2, width: tail.width, height: tail.height)
        case .trailing:
            tailRect = CGRect(x: rect.minX, y: rect.midY - tail.height / 2, width: tail.width, height: tail.height)
            card = CGRect(x: rect.minX + tail.width, y: rect.minY, width: rect.width - tail.width, height: rect.height)
        case .down:
            tailRect = CGRect(x: rect.midX - tail.width / 2, y: rect.minY, width: tail.width, height: tail.height)
            card = CGRect(x: rect.minX, y: rect.minY + tail.height, width: rect.width, height: rect.height - tail.height)
        case .up:
            card = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - tail.height)
            tailRect = CGRect(x: rect.midX - tail.width / 2, y: card.maxY, width: tail.width, height: tail.height)
        }
        return RoundedRectangle(cornerRadius: SidebarLayout.cardRadius, style: .circular).path(in: card)
            .union(TooltipTail(direction: direction).path(in: tailRect))
    }
}

/// Fixed-width card with Codenotch's padding and corner, the tail welded on.
struct TooltipShell<Content: View>: View {
    let direction: TailDirection
    let surface: SurfaceStyle
    @ViewBuilder let content: Content

    var body: some View {
        let tail = TooltipTail.size(for: direction)
        stack(tail: tail)
            .background {
                let silhouette = TooltipSilhouette(direction: direction)
                switch surface {
                case .solid:
                    silhouette.fill(AkiPalette.card)
                case .glass, .darkGlass:
                    SurfaceFill(shape: silhouette, surface: surface)
                        .background(silhouette.fill(surface == .glass ? AkiPalette.glassDim : AkiPalette.darkGlassDim))
                }
            }
    }

    @ViewBuilder private func stack(tail: CGSize) -> some View {
        let card = content
            .padding(SidebarLayout.cardPadding)
            .frame(width: SidebarLayout.cardWidth, alignment: .topLeading)
        let spacer = Color.clear.frame(width: tail.width, height: tail.height)
        switch direction {
        case .leading: HStack(spacing: 0) { card; spacer }
        case .trailing: HStack(spacing: 0) { spacer; card }
        case .down: VStack(spacing: 0) { spacer; card }
        case .up: VStack(spacing: 0) { card; spacer }
        }
    }
}

/// A session's number on its ring and in the marking picker.
struct NumberBadge: View {
    let number: Int
    let size: CGFloat

    var body: some View {
        Text("\(number)")
            .font(.system(size: size * 0.66, weight: .heavy, design: .rounded).monospacedDigit())
            .foregroundStyle(AkiPalette.bg)
            .frame(minWidth: size, minHeight: size)
            .background(Circle().fill(AkiPalette.fg))
            .overlay(Circle().strokeBorder(AkiPalette.bg.opacity(0.5), lineWidth: 0.5))
    }
}

/// The end buttons of the 4-corner card: a small dark disc with its symbol,
/// lit in Aki's colours under the pointer.
struct CardOrb: View {
    let symbol: String
    let hovered: Bool
    let spins: Int
    /// On (Keep open): drawn in Aki's colours even at rest.
    var lit = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(AkiPalette.fg.opacity(hovered || lit ? 1 : 0.85))
            .rotationEffect(.degrees(Double(spins) * 90))
            .animation(.spring(response: 0.4, dampingFraction: 0.6), value: spins)
            .frame(width: 36, height: 36)
            // Under the pointer it fills with Aki's colours.
            .background(Circle().fill(hovered ? AnyShapeStyle(AkiPalette.auroraDiagonal) : AnyShapeStyle(AkiPalette.bg.opacity(0.92))))
            .overlay(Circle().strokeBorder(lit && !hovered ? AnyShapeStyle(AkiPalette.auroraAngular) : AnyShapeStyle(AkiPalette.fg.opacity(hovered ? 0.35 : 0.18)),
                                           lineWidth: lit && !hovered ? 2 : 1))
            .shadow(color: hovered ? AkiPalette.aurora[2].opacity(0.8) : .clear, radius: 9)
            .scaleEffect(hovered ? 1.18 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: hovered)
    }
}

/// Keep open. Pinned: the pin stands up, filled, on Aki's red. Loose: it lies
/// tilted and hollow on the bar's colour. Under the pointer it previews the click
/// (a slashed pin to let go, a standing one to pin).
struct PinOrb: View {
    let pinned: Bool
    let hovered: Bool

    var body: some View {
        let symbol = hovered ? (pinned ? "pin.slash" : "pin.fill") : (pinned ? "pin.fill" : "pin")
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(pinned ? AkiPalette.paperFixed : AkiPalette.fg.opacity(hovered ? 1 : 0.7))
            .rotationEffect(.degrees(pinned || hovered ? 0 : 45))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 36, height: 36)
            .background(Circle().fill(pinned ? AnyShapeStyle(AkiPalette.red) : AnyShapeStyle(AkiPalette.bg.opacity(0.92))))
            .overlay(Circle().strokeBorder(pinned ? AnyShapeStyle(Color.clear)
                                           : AnyShapeStyle(AkiPalette.fg.opacity(hovered ? 0.5 : 0.22)),
                                           style: StrokeStyle(lineWidth: 1.2, dash: pinned ? [] : [3, 3])))
            .shadow(color: pinned ? AkiPalette.red.opacity(0.55) : .clear, radius: 8)
            .scaleEffect(hovered ? 1.15 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: pinned)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: hovered)
    }
}

/// A quarter of a circle hugging one of the card's corners: the hint that a
/// button lives there.
struct CornerArc: View {
    let trimStart: CGFloat
    var radius: CGFloat = 9
    var width: CGFloat = 2.5
    var lit = false

    var body: some View {
        Circle()
            .trim(from: trimStart, to: trimStart + 0.25)
            .stroke(lit ? AnyShapeStyle(AkiPalette.auroraDiagonal) : AnyShapeStyle(AkiPalette.bg),
                    style: StrokeStyle(lineWidth: width, lineCap: .round))
            .frame(width: 2 * radius, height: 2 * radius)
    }

    /// Which quarter faces the corner: away along the bar at its end, and away
    /// from (outer) or toward (inner) the screen edge. Trim 0 is three o'clock,
    /// running clockwise with y down.
    static func trim(edge: SidebarEdge, toward: CGVector, start: Bool, outer: Bool) -> CGFloat {
        let along = edge.isVertical ? CGVector(dx: 0, dy: 1) : CGVector(dx: 1, dy: 0)
        let a: CGFloat = start ? -1 : 1, d: CGFloat = outer ? -1 : 1
        let dx = along.dx * a + toward.dx * d, dy = along.dy * a + toward.dy * d
        switch (dx > 0, dy > 0) {
        case (true, true): return 0
        case (false, true): return 0.25
        case (false, false): return 0.5
        case (true, false): return 0.75
        }
    }
}

/// Where a ring is on its way out of (or back into) the pill.
struct Emerge: ViewModifier {
    let offset: CGSize
    let scale: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.scaleEffect(scale).offset(offset).opacity(opacity)
    }
}

/// One usage line in a session's card: name, a thin bar in Aki's colours, the
/// percentage and a note (model, when it renews).
struct UsageRow: View {
    let title: String
    let percent: Int
    let detail: String?
    let secondary: Color

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(CardType.body).foregroundStyle(secondary).frame(width: 46, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(AkiPalette.fg.opacity(0.1))
                    Capsule().fill(percent >= 85 ? AnyShapeStyle(AkiPalette.aurora[0]) : AnyShapeStyle(AkiPalette.auroraDiagonal))
                        .frame(width: geo.size.width * CGFloat(min(max(percent, 0), 100)) / 100)
                }
            }
            .frame(height: 4)
            Text("\(percent)%").font(CardType.bodyStrong).foregroundStyle(AkiPalette.textPrimary).monospacedDigit()
                .frame(width: 32, alignment: .trailing)
            // Same width on every row, so the bars line up.
            Text(detail ?? "").font(CardType.body).foregroundStyle(secondary).lineLimit(1)
                .frame(width: 58, alignment: .leading)
        }
    }
}

/// A project's name over its rings: hover shows a pencil (it can be renamed),
/// double-click turns it into a field right there.
struct ProjectName: View {
    @Bindable var model: SidebarModel
    let key: String
    let label: String
    let scale: CGFloat
    /// No wider than this (the name gets "…"), so neighbours never overlap.
    var maxWidth: CGFloat = .infinity
    @FocusState private var focused: Bool

    private var hovered: Bool { model.hoveredProject == key }
    private var editing: Bool { model.editingProject == key }

    var body: some View {
        HStack(spacing: 4 * scale) {
            if editing {
                TextField("", text: $model.projectDraft)
                    .textFieldStyle(.plain)
                    // Bigger while you type, so the name is easy to read and edit.
                    .font(.system(size: 15 * scale, weight: .heavy))
                    .foregroundStyle(AkiPalette.fg)
                    .frame(width: max(110, CGFloat(model.projectDraft.count) * 11.5) * scale)
                    .focused($focused)
                    .onSubmit { model.commitProjectName() }
                    .onExitCommand { model.editingProject = nil }
                    .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true } }
            } else {
                Circle().fill(model.projectHue(key)).frame(width: 6 * scale, height: 6 * scale)
                Text(label)
                    .font(.system(size: 11 * scale, weight: .heavy))
                    .tracking(0.6)
                    .foregroundStyle(AkiPalette.fg.opacity(hovered ? 1 : 0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if hovered {
                    Image(systemName: "pencil").font(.system(size: 9 * scale, weight: .bold))
                        .foregroundStyle(AkiPalette.fg.opacity(0.8))
                        .transition(.opacity.combined(with: .scale))
                }
            }
        }
        .padding(.horizontal, (editing ? 12 : 8) * scale).frame(height: (editing ? 30 : 20) * scale)
        .frame(maxWidth: editing ? nil : max(maxWidth, 30 * scale))
        .background(Capsule().fill(AkiPalette.bg.opacity(0.9)))
        .overlay(Capsule().strokeBorder(editing || hovered ? AnyShapeStyle(AkiPalette.auroraDiagonal) : AnyShapeStyle(model.projectHue(key)),
                                        lineWidth: editing || hovered ? 1.2 : 1))
        .fixedSize(horizontal: editing || maxWidth == .infinity, vertical: true)
        .help(L10n.t("Click to rename · drag to move the project"))
        .shadow(color: editing ? AkiPalette.aurora[2].opacity(0.5) : .clear, radius: 10)
        .animation(.easeOut(duration: 0.15), value: hovered)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: editing)
    }
}

/// The update pill: what to do (red), how far the download is (a bar filling up),
/// and short messages (up to date, updated, couldn't).
struct UpdatePill: View {
    let state: UpdateState
    let hot: Bool
    let scale: CGFloat
    /// Narrow places (a side edge): the words wrap within this.
    var maxWidth: CGFloat? = nil

    private var clickable: Bool {
        switch state {
        case .available, .upToDate, .failed: true
        default: false
        }
    }

    private var icon: String { state.icon }
    private var text: String { state.text }

    /// Finished (updated, or nothing newer): the moment the check hops.
    private var done: Bool {
        switch state {
        case .updated, .upToDate: true
        default: false
        }
    }

    /// Red asks for you; dark is Aki at work or telling you something.
    private var asks: Bool { if case .available = state { true } else { false } }

    var body: some View {
        HStack(spacing: 5) {
            Group {
                if done {
                    PinMark(size: 14 * scale, bobbing: false)  // done: the pin itself hops
                } else {
                    Image(systemName: icon).font(.system(size: 11 * scale, weight: .bold))
                        .symbolEffect(.pulse, isActive: { if case .installing = state { true } else { false } }())
                }
            }
                // Done: the check hops, once.
                .phaseAnimator([0.0, -7.0, 0.0, -2.5, 0.0], trigger: done) { view, hop in
                    view.offset(y: hop * scale)
                } animation: { _ in .spring(response: 0.22, dampingFraction: 0.55) }
            // The percentage rolls like a counter instead of fading over itself.
            Text(text).font(.system(size: 11 * scale, weight: .semibold)).monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(maxWidth == nil ? 1 : 2)
                .fixedSize(horizontal: maxWidth == nil, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10 * scale).padding(.vertical, 4 * scale)
        .frame(minHeight: 24 * scale)
        .frame(maxWidth: maxWidth)
        .background {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 12 * scale, style: .continuous).fill(asks ? AkiPalette.red.opacity(hot ? 1 : 0.92) : Color(white: 0.12).opacity(0.96))
                // The download filling the pill from the left.
                if case .downloading(_, let fraction) = state {
                    GeometryReader { box in
                        let width = max(box.size.height, box.size.width * (fraction ?? 0.04))
                        RoundedRectangle(cornerRadius: 12 * scale, style: .continuous).fill(AkiPalette.red)
                            .frame(width: width)
                            .animation(.easeOut(duration: 0.2), value: fraction)
                    }
                }
                if case .installing = state { RoundedRectangle(cornerRadius: 12 * scale, style: .continuous).fill(AkiPalette.red) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12 * scale, style: .continuous))
        }
        .overlay(alignment: .leading) {
            // Over the pill, unclipped: the pin riding the download's tip.
            if case .downloading(_, let fraction) = state {
                GeometryReader { box in
                    let width = max(box.size.height, box.size.width * (fraction ?? 0.04))
                    PinMark(size: 15 * scale, bobbing: true)
                        .position(x: width - 2 * scale, y: -4 * scale)
                        .animation(.easeOut(duration: 0.2), value: fraction)
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 12 * scale, style: .continuous).strokeBorder(Color.white.opacity(asks ? 0 : 0.18), lineWidth: 1))
        .shadow(color: AkiPalette.red.opacity(asks ? 0.45 : 0.2), radius: hot && clickable ? 10 : 6)
        .scaleEffect(hot && clickable ? 1.05 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hot)
        .animation(.easeOut(duration: 0.2), value: state)
        .fixedSize(horizontal: maxWidth == nil, vertical: true)
    }
}

/// Aki's pin (the brand's speech-bubble pin, as the marking pointer draws it):
/// bobbing while something loads.
struct PinMark: View {
    let size: CGFloat
    let bobbing: Bool
    @State private var up = false

    var body: some View {
        Image(nsImage: AkiCursor.pin.image)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .offset(y: bobbing && up ? -2.5 : 0)
            .onAppear {
                guard bobbing else { return }
                withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { up = true }
            }
    }
}

