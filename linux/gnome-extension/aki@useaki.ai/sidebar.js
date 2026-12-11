// SPDX-License-Identifier: GPL-2.0-or-later
// The sidebar, drawn. Everything it shows and does comes from Aki's core, the same as
// on the Mac: `aki sidebar` gets the pointer and sends back the scene (rings, buttons,
// card, all with their measures and colours) and what to do. This file only draws the
// scene with Cairo, forwards the pointer, and does what only GNOME can (marking, a
// menu, the clipboard, a folder).

import Cairo from 'cairo';
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Pango from 'gi://Pango';
import PangoCairo from 'gi://PangoCairo';
import Shell from 'gi://Shell';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as ModalDialog from 'resource:///org/gnome/shell/ui/modalDialog.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

import {_, shortcutText} from './aki.js';
import {OPTICAL_SCALE, OUTLINES} from './glyphs.js';
import {drawIcon} from './icons.js';

/** Which outline draws each agent's mark (glyphs.js). */
const OUTLINE = {claude: 'claude', codex: 'openai', gemini: 'gemini', grok: 'grok', cursor: 'cursor', opencode: 'opencode'};

/** The cursors the core asks for, as GNOME names them. */
const CURSORS = {
    'default': ['DEFAULT'], 'pointer': ['POINTER'], 'grab': ['GRAB', 'MOVE'], 'grabbing': ['GRABBING', 'MOVE'],
    'resize-nwse': ['NWSE_RESIZE', 'SE_RESIZE'], 'resize-nesw': ['NESW_RESIZE', 'NE_RESIZE'],
};
// GNOME 48 and 49 (no Clutter cursor types yet): the window manager's own.
const META_CURSORS = {
    'default': ['DEFAULT'], 'pointer': ['POINTING_HAND'], 'grab': ['MOVE_OR_RESIZE_WINDOW'],
    'grabbing': ['DND_IN_DRAG', 'MOVE_OR_RESIZE_WINDOW'], 'resize-nwse': ['SE_RESIZE'], 'resize-nesw': ['NE_RESIZE'],
};

const PAPER = {r: 243, g: 239, b: 230, a: 1};
const RED = {r: 255, g: 59, b: 31, a: 1};

// MARK: Painting

function source(cr, c, alpha = 1) {
    cr.setSourceRGBA(c.r / 255, c.g / 255, c.b / 255, c.a * alpha);
}

function roundedRect(cr, x, y, w, h, r) {
    r = Math.max(0, Math.min(r, w / 2, h / 2));
    cr.newSubPath();
    cr.arc(x + w - r, y + r, r, -Math.PI / 2, 0);
    cr.arc(x + w - r, y + h - r, r, 0, Math.PI / 2);
    cr.arc(x + r, y + h - r, r, Math.PI / 2, Math.PI);
    cr.arc(x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
    cr.closePath();
}

function glyph(cr, agent, cx, cy, size) {
    const loops = OUTLINES[OUTLINE[agent] ?? 'claude'] ?? [];
    const k = size * (OPTICAL_SCALE[agent] ?? 1);
    cr.save();
    cr.translate(cx - k / 2, cy - k / 2);
    cr.setFillRule(Cairo.FillRule.EVEN_ODD);
    for (const loop of loops) {
        cr.moveTo(loop[0][0] * k, loop[0][1] * k);
        for (const [x, y] of loop.slice(1))
            cr.lineTo(x * k, y * k);
        cr.closePath();
    }
    cr.fill();
    cr.restore();
}

/** The system's interface font (its family only: sizes come from the scene). */
function uiFamily() {
    try {
        const name = new Gio.Settings({schema_id: 'org.gnome.desktop.interface'}).get_string('font-name');
        return Pango.FontDescription.from_string(name).get_family() ?? 'Sans';
    } catch (e) {
        return 'Sans';
    }
}
const FAMILY = uiFamily();

function hex(c) {
    const h = v => Math.round(v).toString(16).padStart(2, '0');
    return `#${h(c.r)}${h(c.g)}${h(c.b)}`;
}

/** Spans as Pango markup: each its size (pixels), weight, colour, tracking. */
function markup(spans, alpha = 1) {
    return (spans ?? []).map(s => {
        // (A span always comes with its colour; a measure-only one may not.)
        s = {size: 11, weight: 400, color: {r: 255, g: 255, b: 255, a: 1}, ...s};
        // Digits that keep their width (the Mac's monospacedDigit), in the UI font.
        const features = s.mono ? ' font_features="tnum=1"' : '';
        const tracking = s.tracking ? ` letter_spacing="${Math.round(s.tracking * Pango.SCALE)}"` : '';
        const a = Math.round(Math.max(0, Math.min(1, s.color.a * alpha)) * 100);
        return `<span font_desc="${FAMILY} ${s.size}px" weight="${s.weight}" foreground="${hex(s.color)}" fgalpha="${Math.max(a, 1)}%"${tracking}${features}>${GLib.markup_escape_text(s.text, -1)}</span>`;
    }).join('');
}

function textLayout(cr, spans, {width = -1, maxLines = 1, align = 'left', alpha = 1, middle = false} = {}) {
    const layout = PangoCairo.create_layout(cr);
    layout.set_markup(markup(spans, alpha), -1);
    if (width > 0)
        layout.set_width(Math.round(width * Pango.SCALE));
    layout.set_ellipsize(middle ? Pango.EllipsizeMode.MIDDLE : Pango.EllipsizeMode.END);
    if (maxLines > 1) {
        layout.set_wrap(Pango.WrapMode.WORD_CHAR);
        layout.set_height(-maxLines);
    } else {
        layout.set_height(-1);
    }
    layout.set_alignment({left: Pango.Alignment.LEFT, center: Pango.Alignment.CENTER, right: Pango.Alignment.RIGHT}[align] ?? Pango.Alignment.LEFT);
    return layout;
}

function layoutSize(layout) {
    const [, logical] = layout.get_pixel_extents();
    return [logical.width, logical.height];
}

function drawLayout(cr, layout, x, y) {
    cr.moveTo(x, y);
    PangoCairo.show_layout(cr, layout);
}

/** One shape of the scene (SceneShape in Aki's core), in panel coordinates. */
function paintShape(cr, s) {
    const alpha = s.opacity ?? 1;
    cr.save();
    if ((s.scale !== undefined && s.scale !== 1) || s.rotate) {
        const [px, py] = s.pivot ?? [s.x, s.y];
        cr.translate(px, py);
        if (s.rotate)
            cr.rotate(s.rotate * Math.PI / 180);
        if (s.scale !== undefined)
            cr.scale(s.scale, s.scale);
        cr.translate(-px, -py);
    }
    const finish = () => {
        if (s.shadow) {
            // Soft: rings of the outline, wider and fainter outwards.
            cr.save();
            cr.translate(0, s.shadow.y ?? 0);
            const steps = 6;
            for (let i = steps; i >= 1; i--) {
                cr.setLineWidth((s.lineWidth ?? 0) + 2 * s.shadow.radius * i / steps);
                source(cr, s.shadow.color, alpha * 0.14);
                cr.strokePreserve();
            }
            cr.restore();
        }
        if (s.fill) {
            source(cr, s.fill, alpha);
            if (s.stroke)
                cr.fillPreserve();
            else
                cr.fill();
        }
        if (s.stroke) {
            source(cr, s.stroke, alpha);
            cr.setLineWidth(s.lineWidth ?? 1);
            if (s.dash)
                cr.setDash(s.dash, 0);
            cr.stroke();
        }
        cr.newPath();
    };
    switch (s.kind) {
    case 'circle':
        cr.newSubPath();
        cr.arc(s.x, s.y, s.r, 0, Math.PI * 2);
        finish();
        break;
    case 'arc': {
        // (Running out with the clock: what's left of the wait.)
        let to = s.to;
        if (s.motion?.drain) {
            const [start, end] = s.motion.drain;
            const left = Math.max(0, Math.min(1, (end - Date.now() / 1000) / Math.max(0.1, end - start)));
            if (left <= 0)
                break;
            to = s.from + (s.to - s.from) * left;
        }
        cr.setLineCap(Cairo.LineCap.ROUND);
        cr.newSubPath();
        cr.arc(s.x, s.y, s.r, s.from * Math.PI / 180, to * Math.PI / 180);
        finish();
        break;
    }
    case 'rect':
        roundedRect(cr, s.x, s.y, s.w, s.h, s.r ?? 0);
        finish();
        break;
    case 'text': {
        const layout = textLayout(cr, s.spans, {width: s.w, align: s.align, alpha});
        const [, h] = layoutSize(layout);
        drawLayout(cr, layout, s.x, s.y + ((s.h ?? h) - h) / 2);
        break;
    }
    case 'glyph':
        source(cr, s.color, alpha);
        glyph(cr, s.agent, s.x, s.y, s.size);
        break;
    case 'icon':
        source(cr, s.color ?? PAPER, alpha);
        drawIcon(cr, s.icon, s.x, s.y, s.size);
        break;
    case 'pill':
        paintPill(cr, s, alpha);
        break;
    case 'app':
        // The app's own icon is an actor of its own (Sidebar._syncApps).
        break;
    }
    cr.restore();
}

/** A capsule sized to its contents (an icon, then the text), placed by its anchor. */
function pillBox(cr, s) {
    const [lead, trail, height] = s.padding ?? [6, 6, 16];
    const icon = s.icon ? (s.size ?? 0) + (s.spacing ?? 0) : 0;
    // A set width: the text is cut ("LEG…") to fit; a widest: it fits up to it.
    const most = s.w ?? s.maxW;
    const layout = textLayout(cr, s.spans, {width: most ? most - lead - trail - icon : -1});
    const [tw, th] = layoutSize(layout);
    const w = s.w ?? Math.min(lead + icon + tw + trail, s.maxW ?? Infinity);
    const h = height;
    const anchors = {
        center: [s.x - w / 2, s.y - h / 2], top: [s.x - w / 2, s.y], topRight: [s.x - w, s.y],
        right: [s.x - w, s.y - h / 2], left: [s.x, s.y - h / 2],
    };
    const [x, y] = anchors[s.anchor ?? 'center'] ?? anchors.center;
    return {x, y, w, h, layout, tw, th, icon};
}

function paintPill(cr, s, alpha) {
    const b = pillBox(cr, s);
    roundedRect(cr, b.x, b.y, b.w, b.h, b.h / 2);
    if (s.fill) {
        source(cr, s.fill, alpha);
        if (s.stroke)
            cr.fillPreserve();
        else
            cr.fill();
    }
    if (s.stroke) {
        source(cr, s.stroke, alpha);
        cr.setLineWidth(s.lineWidth ?? 1);
        cr.stroke();
    }
    cr.newPath();
    const content = b.icon + b.tw;
    let x = b.x + (b.w - content) / 2;
    if (s.icon) {
        source(cr, s.color ?? s.spans?.[0]?.color ?? PAPER, alpha);
        drawIcon(cr, s.icon, x + s.size / 2, b.y + b.h / 2, s.size);
        x += b.icon;
    }
    drawLayout(cr, b.layout, x, b.y + (b.h - b.th) / 2);
}

function area(paint) {
    const actor = new St.DrawingArea({reactive: false});
    actor.connect('repaint', a => {
        const cr = a.get_context();
        try {
            paint(cr, ...a.get_surface_size());
        } catch (e) {
            logError(e, 'Aki: painting the sidebar');
        } finally {
            cr.$dispose();
        }
    });
    return actor;
}

function reduceMotion() {
    return !St.Settings.get().enable_animations;
}

// MARK: The card (SceneCard): blocks stacked, with the tail welded on

/**
 * Lays the card's blocks out: each block's box, and the card's height. Too tall for the
 * card: blocks go from the end, but never one marked `keep` (the Mac's FitColumn).
 */
function layCard(cr, card) {
    const st = card.style;
    const inner = card.width - 2 * card.padding;
    const measured = card.blocks.map((b, i) => ({b, gap: i === 0 ? 0 : b.gap ?? card.spacing, h: blockHeight(cr, b, inner, st)}));
    const total = list => list.reduce((sum, m) => sum + m.gap + m.h, 0) + 2 * card.padding;
    let kept = measured;
    while (card.maxHeight != null && kept.length > 1 && total(kept) > card.maxHeight) {
        const drop = kept.findLastIndex((m, i) => i > 0 && !m.b.keep);
        if (drop < 0)
            break;
        // A group (the week's models and projects, all time) goes whole.
        const group = kept[drop].b.group;
        kept = kept.filter((m, i) => i !== drop && !(group && m.b.group === group));
    }
    let y = card.padding;
    const boxes = [];
    for (const [i, m] of kept.entries()) {
        y += i === 0 ? 0 : m.gap;
        boxes.push({block: m.b, x: card.padding, y, w: inner, h: m.h, second: secondZone(cr, m.b, inner, st)});
        y += m.h;
    }
    return {boxes, height: y + card.padding};
}

/** A session's line (the Mac's SessionLine): padding, its left column, what the end keeps. */
const LIVE = {pad: [4, 5], column: 20, gap: 8, lineGap: 3, eye: 24};

function liveEnd(cr, b) {
    const pill = b.trailingText ? layoutSize(textLayout(cr, b.trailingText))[0] + 22 + 4 : LIVE.eye;
    return pill + (b.chosen ? 12 : 0);
}

/** Where an item's second click target (its eye, its "Show") sits, from the box's left. */
function secondZone(cr, b, w, st) {
    if (!b.secondAction)
        return null;
    if (b.live) {
        const right = w - LIVE.pad[0] - (b.chosen ? 12 : 0);
        const width = b.trailingText ? layoutSize(textLayout(cr, b.trailingText))[0] + 22 : LIVE.eye;
        return [right - width, right];
    }
    const pad = b.action ? st.actionPadding : [0, 0];
    const right = w - pad[0] - (b.chosen ? 12 : 0);
    return [right - 24, right];
}

function itemParts(cr, b, w, st) {
    if (b.live) {
        const textW = w - 2 * LIVE.pad[0] - LIVE.column - LIVE.gap - liveEnd(cr, b);
        return (b.lines ?? []).map((spans, i) => textLayout(cr, spans, {width: textW, maxLines: i === 0 ? 2 : 1}));
    }
    const pad = b.action ? st.actionPadding : [0, 0];
    const trailing = b.trailing ? layoutSize(textLayout(cr, b.trailing))[0] + 8 + (b.trailingIcon ? 14 : 0) : 0;
    // (A line with an eye keeps room for its state or its eye, whichever is wider.)
    const end = b.secondAction ? Math.max(trailing, 24 + 6) + (b.chosen ? 12 : 0)
        : b.trailingText ? 60 : trailing || (b.trailingIcon ? 14 : 0);
    const textW = w - 2 * pad[0] - st.dot - st.dotGap - end;
    return b.lines ? b.lines.map(spans => textLayout(cr, spans, {width: textW}))
        : [textLayout(cr, b.spans, {width: textW, maxLines: b.maxLines ?? 1, middle: !!b.middle})];
}

/** The queue box's lines: its title, then each comment (two lines at most). */
function queueParts(cr, b, w, hovered = false) {
    const inner = w - 8;
    const title = textLayout(cr, b.spans, {width: inner - 18 - 12});
    const lines = (b.lines ?? []).map(spans => textLayout(cr, hovered ? spans.map(s => ({...s, color: PAPER})) : spans,
        {width: inner - 11, maxLines: 2}));
    return [title, ...lines];
}

/** Seconds left of a countdown [start, end] and how much of it is left (1 → 0). */
function countdownLeft(c) {
    const now = Date.now() / 1000;
    const secs = Math.ceil(c[1] - now);
    return {text: secs > 0 ? `${secs} s` : '…', fraction: Math.max(0, Math.min(1, (c[1] - now) / Math.max(0.001, c[1] - c[0])))};
}

function headerParts(cr, b, w, st, trailingW = 0) {
    const d = b.small ? b.value ?? st.smallGlyph : st.badge;
    const textW = w - d - st.headerGap - trailingW;
    return (b.lines ?? []).map((spans, i) => textLayout(cr, spans, {width: textW, maxLines: i === 0 ? 2 : 1}));
}

function trailingWidth(cr, b) {
    return b.trailing ? layoutSize(textLayout(cr, b.trailing))[0] + 6 : 0;
}

function blockHeight(cr, b, w, st) {
    switch (b.kind) {
    case 'header': {
        const tall = headerParts(cr, b, w, st, trailingWidth(cr, b)).reduce((sum, l) => sum + layoutSize(l)[1], 0);
        return Math.max(b.small ? b.value ?? st.smallGlyph : st.badge, tall);
    }
    case 'hairline':
        return st.hairlineWidth;
    case 'bar':
        return st.barHeight;
    case 'button':
        return st.buttonHeight;
    case 'queue':
        return queueParts(cr, b, w).reduce((sum, l) => sum + layoutSize(l)[1] + 4, -4) + 6;
    case 'action':
        return layoutSize(textLayout(cr, b.spans, {width: w - st.actionIconBox - st.actionGap}))[1] + 2 * st.actionPadding[1];
    case 'item': {
        if (b.live) {
            const parts = itemParts(cr, b, w, st);
            const text = parts.reduce((sum, l) => sum + layoutSize(l)[1], 0) + LIVE.lineGap * (parts.length - 1);
            return Math.max(text, 15 + 4 + 8) + 2 * LIVE.pad[1];
        }
        const pad = b.action ? st.actionPadding : [0, 0];
        return itemParts(cr, b, w, st).reduce((sum, l) => sum + layoutSize(l)[1], 0) + 2 * pad[1];
    }
    case 'title':
        return layoutSize(textLayout(cr, b.spans, {width: w}))[1] + 4;
    case 'row':
        return Math.max(layoutSize(textLayout(cr, b.spans, {width: w}))[1], b.trailingText ? 20 : 0);
    case 'meter':
        return layoutSize(textLayout(cr, b.spans, {width: w}))[1];
    case 'chart':
        return (b.value ?? 26) + (b.labels ? 12 : 0);
    case 'figures': {
        const rows = Math.ceil((b.figures ?? []).length / 3);
        const lh = layoutSize(textLayout(cr, [{text: 'X', size: st.figureSize, weight: 600, color: st.paper}]))[1];
        return rows * 2 * lh + (rows - 1) * 6;
    }
    default:  // paragraph
        return layoutSize(textLayout(cr, b.spans, {width: w, maxLines: b.maxLines ?? 1}))[1];
    }
}

/** A session's live dot (the Mac's LiveDot), 8 across: turning, pulsing or still. */
function liveDot(cr, state, hue, cx, cy) {
    const t = GLib.get_monotonic_time() / 1e6;
    const r = 4;
    if (state === 'working' || state === 'shell') {
        source(cr, hue, 0.3);
        cr.newSubPath();
        cr.arc(cx, cy, r - 0.8, 0, Math.PI * 2);
        cr.setLineWidth(1.6);
        cr.stroke();
        const a = (t % 0.9) / 0.9 * Math.PI * 2;
        source(cr, hue);
        cr.newSubPath();
        cr.arc(cx, cy, r - 0.8, a - Math.PI / 2, a - Math.PI / 2 + Math.PI * 2 * 0.3);
        cr.setLineCap(1);
        cr.stroke();
    } else if (state === 'waiting') {
        const pulse = (t % 0.8) / 0.8;
        source(cr, RED, 0.5 * (1 - pulse));
        cr.newSubPath();
        cr.arc(cx, cy, r * (0.7 + 1.3 * pulse), 0, Math.PI * 2);
        cr.fill();
        source(cr, RED);
        cr.newSubPath();
        cr.arc(cx, cy, r - 2, 0, Math.PI * 2);
        cr.fill();
    } else if (state === 'listening') {
        source(cr, hue);
        cr.newSubPath();
        cr.arc(cx, cy, r - 1.75, 0, Math.PI * 2);
        cr.setLineWidth(1.5);
        cr.stroke();
    } else {
        source(cr, hue, 0.55);
        cr.newSubPath();
        cr.arc(cx, cy, r - 2, 0, Math.PI * 2);
        cr.fill();
    }
}

function paintBlock(cr, box, st, hovered, target = null) {
    const {block: b, x, y, w, h} = box;
    const rowText = (spans, tx, ty, tw, opts = {}) => {
        const l = textLayout(cr, spans, {width: tw, ...opts});
        drawLayout(cr, l, tx, ty);
        return layoutSize(l);
    };
    const dot = (color, cx, cy, d) => {
        source(cr, color);
        cr.newSubPath();
        cr.arc(cx, cy, d / 2, 0, Math.PI * 2);
        cr.fill();
    };
    switch (b.kind) {
    case 'header': {
        const d = b.small ? b.value ?? st.smallGlyph : st.badge;
        if (!b.small && b.fill)
            dot(b.fill, x + d / 2, y + d / 2, d);
        source(cr, b.glyph ?? PAPER);
        glyph(cr, b.agent, x + d / 2, y + h / 2, b.small ? d : st.badgeGlyph);
        const trailingW = trailingWidth(cr, b);
        const parts = headerParts(cr, b, w, st, trailingW);
        const total = parts.reduce((sum, l) => sum + layoutSize(l)[1], 0);
        let ty = y + Math.max(0, (h - total) / 2);
        if (b.trailing) {
            // On the title's line when there are two (the Mac's "2 pending"), else in the middle.
            const l = textLayout(cr, b.trailing);
            const lh = layoutSize(l)[1];
            const at = parts.length > 1 ? ty + (layoutSize(parts[0])[1] - lh) / 2 : y + (d - lh) / 2;
            drawLayout(cr, l, x + w - trailingW + 6, at);
        }
        for (const l of parts) {
            drawLayout(cr, l, x + d + st.headerGap, ty);
            ty += layoutSize(l)[1];
        }
        break;
    }
    case 'hairline':
        source(cr, st.hairline);
        cr.rectangle(x, y, w, st.hairlineWidth);
        cr.fill();
        break;
    case 'bar':
        source(cr, st.barTrack);
        roundedRect(cr, x, y, w, h, h / 2);
        cr.fill();
        source(cr, b.color);
        roundedRect(cr, x, y, Math.max(h, w * Math.max(0, Math.min(1, b.value ?? 0))), h, h / 2);
        cr.fill();
        break;
    case 'row': {
        let tx = x;
        if (b.color) {
            dot(b.color, x + st.stateDot / 2, y + h / 2, st.stateDot);
            tx += st.stateDot + st.actionGap;
        }
        let trailingW = 0;
        if (b.trailingText) {
            // A small button at the right ("Reset in Claude ↗").
            const l = textLayout(cr, b.trailingText);
            const [tw, tlh] = layoutSize(l);
            const iconW = b.trailingIcon ? 11 : 0;
            const pw = tw + 16 + iconW, ph = 20;
            source(cr, st.paper, hovered ? 0.24 : 0.14);
            roundedRect(cr, x + w - pw, y + (h - ph) / 2, pw, ph, ph / 2);
            cr.fill();
            drawLayout(cr, l, x + w - pw + 8, y + (h - tlh) / 2);
            if (b.trailingIcon) {
                source(cr, st.paper);
                drawIcon(cr, b.trailingIcon, x + w - 8 - 4, y + h / 2, 8);
            }
            trailingW = pw;
        } else if (b.columns) {
            // Columns from the right, 6 apart, the last at least `columnWidth` (right-aligned).
            let right = x + w;
            b.columns.slice().reverse().forEach((spans, i) => {
                const l = textLayout(cr, spans);
                const [cw] = layoutSize(l);
                const colW = i === 0 ? Math.max(cw, b.columnWidth ?? 0) : cw;
                drawLayout(cr, l, right - cw, y);
                right -= colW + 6;
            });
            trailingW = x + w - right - 6 + 4;
        } else if (b.trailing) {
            const l = textLayout(cr, b.trailing);
            [trailingW] = layoutSize(l);
            drawLayout(cr, l, x + w - trailingW, y);
        }
        // (Beside a small button the words sit on its middle.)
        const [, sh] = layoutSize(textLayout(cr, b.spans));
        rowText(b.spans, tx, y + Math.max(0, (h - sh) / 2), w - (tx - x) - trailingW - (b.columns ? 0 : 6), {middle: !!b.middle});
        break;
    }
    case 'chart': {
        // Small bars, the last in Aki's red; a letter under each when given.
        const values = b.values ?? [];
        const most = Math.max(1, ...values);
        const barsH = b.value ?? 26;
        const gap = b.labels ? 4 : 2;
        const bw = (w - gap * (values.length - 1)) / Math.max(1, values.length);
        values.forEach((v, i) => {
            const bh = Math.max(2, barsH * v / most);
            const last = i === values.length - 1;
            source(cr, last ? st.accent : st.muted, last ? 1 : 0.7);
            roundedRect(cr, x + i * (bw + gap), y + barsH - bh, bw, bh, b.labels ? 2 : 1.5);
            cr.fill();
            if (b.labels) {
                const l = textLayout(cr, [{text: b.labels[i] ?? '', size: 7.5, weight: 600, color: st.muted}]);
                const [lw] = layoutSize(l);
                drawLayout(cr, l, x + i * (bw + gap) + (bw - lw) / 2, y + barsH + 2);
            }
        });
        break;
    }
    case 'figures': {
        // Three to a row: the figure big, what it is under it.
        const colW = (w - 12) / 3;
        (b.figures ?? []).forEach(([value, label], i) => {
            const cx = x + (i % 3) * (colW + 6);
            const vl = textLayout(cr, [{text: value, size: st.figureSize, weight: 600, color: st.paper, mono: true}], {width: colW});
            const [, vh] = layoutSize(vl);
            const cy = y + Math.floor(i / 3) * (2 * vh + 6);
            drawLayout(cr, vl, cx, cy);
            drawLayout(cr, textLayout(cr, [{text: label, size: st.figureSize, color: st.muted}], {width: colW}), cx, cy + vh);
        });
        break;
    }
    case 'meter': {
        // Name | bar | percent | detail, in columns, so the bars line up.
        rowText(b.spans, x, y, 46);
        const detailW = 58, percentW = 32, gap = 6;
        const barX = x + 46 + gap, barW = w - 46 - percentW - detailW - 3 * gap;
        const barY = y + h / 2 - st.barHeight / 2;
        source(cr, st.barTrack);
        roundedRect(cr, barX, barY, barW, st.barHeight, st.barHeight / 2);
        cr.fill();
        if ((b.value ?? 0) > 0) {
            source(cr, b.color);
            roundedRect(cr, barX, barY, Math.max(st.barHeight, barW * Math.min(1, b.value)), st.barHeight, st.barHeight / 2);
            cr.fill();
        }
        const pl = textLayout(cr, b.trailing ?? []);
        drawLayout(cr, pl, barX + barW + gap + percentW - layoutSize(pl)[0], y);
        if (b.detail)
            rowText(b.detail, x + w - detailW, y, detailW);
        break;
    }
    case 'action': {
        const [px, py] = st.actionPadding;
        if (hovered) {
            source(cr, st.hoverFill);
            roundedRect(cr, x - px, y, w + 2 * px, h, st.actionRadius);
            cr.fill();
        }
        const spans = hovered ? b.spans.map(s => ({...s, color: st.hoverText})) : b.spans;
        const color = spans[0]?.color ?? st.hoverText;
        const th = h - 2 * py;
        if (b.icon) {
            source(cr, color);
            drawIcon(cr, b.icon, x + st.actionIconBox / 2, y + py + th / 2, st.actionIcon);
        }
        let keysW = 0;
        if (b.keys) {
            const l = textLayout(cr, [{text: b.keys, size: st.keySize, weight: 600, color: st.keyText}]);
            const [kw, kh] = layoutSize(l);
            keysW = kw + 8;
            roundedRect(cr, x + w - keysW, y + py + (th - kh - 6) / 2, keysW, kh + 6, st.keyRadius);
            source(cr, st.keyFill);
            cr.fillPreserve();
            source(cr, st.keyRim);
            cr.setLineWidth(0.6);
            cr.stroke();
            drawLayout(cr, l, x + w - keysW + 4, y + py + (th - kh) / 2);
        }
        if (b.trailingIcon) {
            source(cr, color);
            drawIcon(cr, b.trailingIcon, x + w - 5, y + py + th / 2, 8);
            keysW += 12;
        }
        // (No icon: the words start at the edge, as the Mac's links do.)
        const lead = b.icon ? st.actionIconBox + st.actionGap : 0;
        rowText(spans, x + lead, y + py, w - lead - keysW - 4);
        break;
    }
    case 'item': {
        if (b.live) {
            paintLiveItem(cr, box, st, hovered, target);
            break;
        }
        const pad = b.action ? st.actionPadding : [0, 0];
        if (b.action && hovered) {
            source(cr, st.hoverFill);
            roundedRect(cr, x, y, w, h, st.actionRadius);
            cr.fill();
        }
        const parts = itemParts(cr, b, w, st);
        const firstH = layoutSize(parts[0])[1];
        if (b.agent && b.lines) {
            source(cr, b.color ?? PAPER);
            glyph(cr, b.agent, x + pad[0] + st.dot / 2 + 1, y + pad[1] + firstH / 2, st.dot + 4);
        } else if (b.color && b.hollow) {
            source(cr, b.color);
            cr.newSubPath();
            cr.arc(x + pad[0] + st.dot / 2, y + pad[1] + firstH / 2, st.dot / 2 - 0.75, 0, Math.PI * 2);
            cr.setLineWidth(1.5);
            cr.stroke();
        } else if (b.color) {
            dot(b.color, x + pad[0] + st.dot / 2, y + pad[1] + firstH / 2, st.dot);
        }
        const eye = b.secondAction && (hovered || !b.trailing);
        if (b.secondAction) {
            // Its eye: with the pointer on the line, or always when it's hidden; the
            // check of the chosen one after it.
            const right = x + w - pad[0] - (b.chosen ? 12 : 0);
            if (b.chosen) {
                source(cr, st.paper);
                drawIcon(cr, 'check', x + w - pad[0] - 4, y + h / 2, 8);
            }
            if (eye) {
                const onEye = hovered && target === b.secondAction;
                if (onEye) {
                    source(cr, st.paper, 0.16);
                    roundedRect(cr, right - 24, y + (h - 16) / 2, 24, 16, 8);
                    cr.fill();
                }
                source(cr, onEye ? st.paper : st.muted);
                drawIcon(cr, b.trailingIcon, right - 12, y + h / 2, 10);
            }
        }
        if (b.trailing && !eye) {
            // Its state at the right (and a check after it on the chosen one).
            const after = b.secondAction ? (b.chosen ? 12 : 0) : b.trailingIcon ? 14 : 0;
            const l = textLayout(cr, b.trailing);
            const [tw] = layoutSize(l);
            drawLayout(cr, l, x + w - pad[0] - after - tw, y + pad[1]);
            if (b.trailingIcon && !b.secondAction) {
                source(cr, st.paper);
                drawIcon(cr, b.trailingIcon, x + w - pad[0] - 5, y + pad[1] + firstH / 2, 8);
            }
        }
        let ty = y + pad[1];
        for (const l of parts) {
            drawLayout(cr, l, x + pad[0] + st.dot + st.dotGap, ty);
            ty += layoutSize(l)[1];
        }
        if (b.trailingText) {
            // A small pill ("Show"): its icon, then the word.
            const l = textLayout(cr, b.trailingText);
            const [tw, tlh] = layoutSize(l);
            const pw = tw + 22, ph = 20;
            source(cr, st.hoverText, hovered ? 0.22 : 0.14);
            roundedRect(cr, x + w - pad[0] - pw, y + (h - ph) / 2, pw, ph, ph / 2);
            cr.fill();
            source(cr, st.hoverText);
            if (b.trailingIcon)
                drawIcon(cr, b.trailingIcon, x + w - pad[0] - pw + 10, y + h / 2, 8);
            drawLayout(cr, l, x + w - pad[0] - pw + 17, y + (h - tlh) / 2);
        } else if (b.trailingIcon && !b.trailing && !b.secondAction) {
            source(cr, hovered ? st.hoverText : st.keyText);
            drawIcon(cr, b.trailingIcon, x + w - pad[0] - 6, y + h / 2, 10);
        }
        break;
    }
    case 'button': {
        source(cr, b.fill ?? {r: 255, g: 59, b: 31, a: 1}, hovered ? 1 : 0.8);
        roundedRect(cr, x, y, w, h, st.buttonRadius);
        cr.fill();
        const [, th] = layoutSize(textLayout(cr, b.spans));
        const px = st.buttonPadding[0];
        // At the right: the seconds left of the wait (live), or how long the wait is.
        const left = b.countdown ? countdownLeft(b.countdown) : null;
        if (left) {
            // The bar empties as the send gets closer.
            source(cr, PAPER, 0.18);
            roundedRect(cr, x, y, Math.max(0, w * left.fraction), h, st.buttonRadius);
            cr.fill();
        }
        const end = left ? [{...b.spans[0], text: left.text, mono: true}] : b.trailing;
        let endW = 0;
        if (end) {
            const l = textLayout(cr, end);
            const [ew, eh] = layoutSize(l);
            drawLayout(cr, l, x + w - px - ew, y + (h - eh) / 2);
            endW = ew + 6;
        }
        if (b.icon) {
            source(cr, b.spans?.[0]?.color ?? PAPER);
            drawIcon(cr, b.icon, x + px + st.actionIconBox / 2, y + h / 2, 10);
        }
        rowText(b.spans, x + px + (b.icon ? st.actionIconBox + st.actionGap : 0), y + (h - th) / 2,
            w - 2 * px - (b.icon ? st.actionIconBox + st.actionGap : 0) - endW);
        break;
    }
    case 'queue': {
        // One box: brighter under the pointer, its comments with it.
        source(cr, PAPER, hovered ? 0.08 : 0.04);
        roundedRect(cr, x, y, w, h, 5);
        cr.fill();
        const [title, ...lines] = queueParts(cr, b, w, hovered);
        let ty = y + 3;
        const [, tlh] = layoutSize(title);
        source(cr, b.spans?.[0]?.color ?? PAPER);
        drawIcon(cr, b.icon ?? 'tray.full', x + 4 + 6, ty + tlh / 2, 10);
        drawLayout(cr, title, x + 4 + 18, ty);
        if (b.trailingIcon) {
            source(cr, b.spans?.[0]?.color ?? PAPER);
            drawIcon(cr, b.trailingIcon, x + w - 4 - 4, ty + tlh / 2, 8);
        }
        ty += tlh + 4;
        for (const l of lines) {
            const [, lh] = layoutSize(l);
            const first = layoutSize(textLayout(cr, [{text: 'X', size: 11}]))[1];
            dot(b.color ?? PAPER, x + 4 + 2.5, ty + Math.min(lh, first) / 2, 5);
            drawLayout(cr, l, x + 4 + 11, ty);
            ty += lh + 4;
        }
        break;
    }
    case 'title':
        rowText(b.spans, x, y + 4, w);
        break;
    default:
        rowText(b.spans, x, y, w, {maxLines: b.maxLines ?? 1});
    }
}

function paintLiveItem(cr, box, st, hovered, target) {
    const {block: b, x, y, w, h} = box;
    const [px, py] = LIVE.pad;
    const onEye = hovered && target === b.secondAction;
    if (hovered) {
        source(cr, st.paper, 0.08);
        roundedRect(cr, x, y, w, h, 5);
        cr.fill();
    }
    // Its agent's mark, the live dot under it.
    const cx = x + px + LIVE.column / 2;
    source(cr, st.paper);
    glyph(cr, b.agent, cx, y + py + 7.5, 15);
    liveDot(cr, b.live, b.color ?? PAPER, cx, y + py + 15 + 4 + 4);
    let ty = y + py;
    const tx = x + px + LIVE.column + LIVE.gap;
    for (const l of itemParts(cr, b, w, st)) {
        drawLayout(cr, l, tx, ty);
        ty += layoutSize(l)[1] + LIVE.lineGap;
    }
    let right = x + w - px;
    if (b.chosen) {
        source(cr, st.paper);
        drawIcon(cr, 'check', right - 4, y + h / 2, 8);
        right -= 12;
    }
    if (b.trailingText) {
        // "Show": its eye and the word on a pill, filled under the pointer.
        const l = textLayout(cr, onEye ? b.trailingText.map(s => ({...s, color: st.ink})) : b.trailingText);
        const [tw, tlh] = layoutSize(l);
        const pw = tw + 22, ph = 20;
        source(cr, st.paper, onEye ? 0.95 : 0.14);
        roundedRect(cr, right - pw, y + (h - ph) / 2, pw, ph, ph / 2);
        cr.fill();
        source(cr, onEye ? (st.ink) : st.paper);
        drawIcon(cr, b.trailingIcon ?? 'eye', right - pw + 10, y + h / 2, 8);
        drawLayout(cr, l, right - pw + 17, y + (h - tlh) / 2);
    }
    if (!b.trailingText && hovered && b.trailingIcon) {
        // The eye shows with the pointer on the line.
        if (onEye) {
            source(cr, st.paper, 0.16);
            roundedRect(cr, right - LIVE.eye, y + (h - 20) / 2, LIVE.eye, 20, 10);
            cr.fill();
        }
        source(cr, onEye ? st.paper : st.muted);
        drawIcon(cr, b.trailingIcon, right - LIVE.eye / 2, y + h / 2, 10);
    }
}

/** Card and tail as one outline (the Mac's TooltipSilhouette), in the actor's space. */
function silhouette(cr, side, W, H, card) {
    const [across, out] = card.tail;
    // (A card slid to stay on the screen keeps its tail at the ring.)
    const sh = card.shift ?? 0;
    let cx = 0, cy = 0, t;
    switch (side) {
    case 'up':  // card above, tip down
        t = {x: W / 2 - across / 2 - sh, y: H, w: across, h: out};
        break;
    case 'down':
        cy = out;
        t = {x: W / 2 - across / 2 - sh, y: 0, w: across, h: out};
        break;
    case 'left':  // card on the left, tip right
        t = {x: W, y: H / 2 - across / 2 - sh, w: out, h: across};
        break;
    default:  // right
        cx = out;
        t = {x: 0, y: H / 2 - across / 2 - sh, w: out, h: across};
    }
    roundedRect(cr, cx, cy, W, H, card.radius);
    const pts = {
        up: [[t.x, t.y], [t.x + t.w * 0.25, t.y], [t.x + t.w * 0.38, t.y + t.h * 0.58], [t.x + t.w / 2, t.y + t.h],
            [t.x + t.w * 0.62, t.y + t.h * 0.58], [t.x + t.w * 0.75, t.y], [t.x + t.w, t.y]],
        down: [[t.x, t.y + t.h], [t.x + t.w * 0.25, t.y + t.h], [t.x + t.w * 0.38, t.y + t.h * 0.42], [t.x + t.w / 2, t.y],
            [t.x + t.w * 0.62, t.y + t.h * 0.42], [t.x + t.w * 0.75, t.y + t.h], [t.x + t.w, t.y + t.h]],
        left: [[t.x, t.y], [t.x, t.y + t.h * 0.25], [t.x + t.w * 0.58, t.y + t.h * 0.38], [t.x + t.w, t.y + t.h / 2],
            [t.x + t.w * 0.58, t.y + t.h * 0.62], [t.x, t.y + t.h * 0.75], [t.x, t.y + t.h]],
        right: [[t.x + t.w, t.y], [t.x + t.w, t.y + t.h * 0.25], [t.x + t.w * 0.42, t.y + t.h * 0.38], [t.x, t.y + t.h / 2],
            [t.x + t.w * 0.42, t.y + t.h * 0.62], [t.x + t.w, t.y + t.h * 0.75], [t.x + t.w, t.y + t.h]],
    }[side];
    cr.newSubPath();
    cr.moveTo(...pts[0]);
    cr.curveTo(...pts[1], ...pts[2], ...pts[3]);
    cr.curveTo(...pts[4], ...pts[5], ...pts[6]);
    cr.closePath();
}

// MARK: Sidebar

/** The window of a process or of the first of its parents that has one, to the front. */
export function raiseWindowOf(pid) {
    const windows = global.get_window_actors().map(a => a.meta_window);
    for (let p = pid, hops = 0; p > 1 && hops < 16; hops++) {
        const w = windows.find(win => win.get_pid() === p);
        if (w) {
            Main.activateWindow(w);
            return true;
        }
        try {
            const [, bytes] = GLib.file_get_contents(`/proc/${p}/stat`);
            const stat = new TextDecoder().decode(bytes);
            p = Number(stat.slice(stat.lastIndexOf(')') + 2).split(' ')[1]);
        } catch (e) {
            return false;
        }
    }
    return false;
}

/** A menu's lines from the core (SidebarMenuItem): headers, separators, submenus, ticks, keys. */
export function fillMenu(target, list, perform) {
    for (const item of list) {
        if (item.separator) {
            target.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        } else if (item.header) {
            const header = new PopupMenu.PopupMenuItem(item.title, {reactive: false, can_focus: false});
            header.label.add_style_class_name('aki-menu-header');
            target.addMenuItem(header);
        } else if (item.submenu) {
            const sub = new PopupMenu.PopupSubMenuMenuItem(item.title);
            fillMenu(sub.menu, item.submenu, perform);
            target.addMenuItem(sub);
        } else {
            const row = new PopupMenu.PopupMenuItem(item.title);
            if (item.checked !== undefined && item.checked !== null)
                row.setOrnament(item.checked ? PopupMenu.Ornament.CHECK : PopupMenu.Ornament.NONE);
            if (item.keys)
                row.add_child(new St.Label({text: item.keys, style_class: 'aki-menu-keys', x_expand: true, x_align: Clutter.ActorAlign.END}));
            row.connect('activate', () => perform(item.action));
            target.addMenuItem(row);
        }
    }
}

export class Sidebar {
    constructor(aki, marking, settings) {
        this._aki = aki;
        this._marking = marking;
        // Marking colours each session as its ring, and walks them in the bar's order.
        marking.sessionLook = () => this._scene?.sessions ?? [];
        // New marks wait their turn with the bar (the countdown on their send button).
        marking.deliverLater = ids => this._send({deliverLater: ids});
        this._settings = settings;
        this._scene = null;
        this._hits = [];
        this._hitKey = '';
        this._motion = new Map();
        this._apps = new Map();
        this._cardHover = null;
        this._cardOrigin = [0, 0];

        // The scene's frame: drawn, never in the way of a click (not reactive: only the `input` boxes take them).
        this._root = new St.Widget({name: 'aki-sidebar', reactive: false, layout_manager: new Clutter.FixedLayout()});
        Main.layoutManager.addTopChrome(this._root, {trackFullscreen: true});
        this._below = area(cr => this._paint(cr, s => (s.z ?? 0) <= 0 && !s.motion));
        this._root.add_child(this._below);
        this._moving = new St.Widget({layout_manager: new Clutter.FixedLayout()});
        this._root.add_child(this._moving);
        this._above = area(cr => this._paint(cr, s => (s.z ?? 0) > 0 && !s.motion));
        this._root.add_child(this._above);

        this._card = area((cr, w, h) => this._paintCard(cr, w, h));
        this._card.reactive = true;
        this._card.visible = false;
        Main.layoutManager.addTopChrome(this._card, {trackFullscreen: true});
        this._card.connect('motion-event', (_a, e) => this._cardPointer(...e.get_coords()));
        this._card.connect('leave-event', () => this._pointerGone());
        this._card.connect('button-press-event', (_a, e) => this._press(e));

        this._monitorsChanged = Main.layoutManager.connect('monitors-changed', () => this._sendScreen());
        this._workChanged = global.display.connect('workareas-changed', () => this._sendScreen());
        this._destinationChanged = settings.connect('changed::last-destination', () =>
            this._send({destination: settings.get_string('last-destination') || null}));
        this._shortcutChanged = settings.connect('changed', (s, key) => ['mark', 'history'].includes(key) && this._sendKeys());
        marking.onChange(() => {
            if (this._stopped)
                return;
            // Its picture is being taken: Aki steps out of it at once (the core's fold
            // would come a frame late); back, folded, once marking is up.
            this._capturing = marking.busy && !marking.isOpen;
            this._root.visible = !this._capturing && !(this._scene?.hidden ?? false);
            if (this._capturing)
                this._card.visible = false;
            const seen = `${marking.busy}|${marking.queue.length}`;
            if (seen === this._markingSeen)
                return;
            this._markingSeen = seen;
            this._send({marking: marking.busy, queue: marking.queue.length});
        });
        this._start();
    }

    destroy() {
        this._stopped = true;
        if (this._marking.deliverLater)
            this._marking.deliverLater = null;
        this._process?.force_exit();
        this._process = null;
        Main.layoutManager.disconnect(this._monitorsChanged);
        global.display.disconnect(this._workChanged);
        this._settings.disconnect(this._destinationChanged);
        this._settings.disconnect(this._shortcutChanged);
        if (this._polling)
            GLib.source_remove(this._polling);
        this._polling = 0;
        if (this._cardTicker)
            GLib.source_remove(this._cardTicker);
        this._cardTicker = 0;
        this._menu?.destroy();
        this._setCursor('default');
        for (const hit of this._hits)
            hit.destroy();
        this._card.destroy();
        this._root.destroy();
    }

    /** What a test can read of it. */
    state() {
        const s = this._scene;
        if (!s)
            return null;
        return {
            expanded: s.expanded, hidden: s.hidden, cursor: s.cursor, frame: s.frame, input: s.input,
            shapes: s.shapes.map(x => x.id), card: s.card ? {id: s.card.id, blocks: s.card.blocks.map(b => b.kind)} : null,
            cardBox: this._card.visible ? [this._card.x, this._card.y, this._card.width, this._card.height] : null,
            cardTargets: (this._cardBoxes ?? []).filter(b => b.block.action).flatMap(b => {
                const [ox, oy] = [this._card.x + this._cardOrigin[0] + b.x, this._card.y + this._cardOrigin[1] + b.y + b.h / 2];
                const line = {action: b.block.action, at: [Math.round(ox + b.w / 2), Math.round(oy)]};
                // (An eye at its end: its own target.)
                return b.second ? [line, {action: b.block.secondAction, at: [Math.round(ox + (b.second[0] + b.second[1]) / 2), Math.round(oy)]}] : [line];
            }),
            centers: Object.fromEntries(s.shapes.filter(x => ['circle', 'pill', 'icon'].includes(x.kind))
                .map(x => [x.id, [Math.round(s.frame.x + x.x), Math.round(s.frame.y + x.y)]])),
        };
    }

    // MARK: The core

    /** `aki sidebar`, for as long as the sidebar lives (started again if it goes). */
    _start() {
        const path = this._aki.path;
        if (!path || this._stopped)
            return;
        // A new process knows no card size yet: the next card's is sent again.
        this._sentCard = null;
        try {
            this._process = Gio.Subprocess.new([path, 'sidebar'],
                Gio.SubprocessFlags.STDIN_PIPE | Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        } catch (e) {
            logError(e, 'Aki: aki sidebar');
            return;
        }
        this._stdin = new Gio.DataOutputStream({base_stream: this._process.get_stdin_pipe(), close_base_stream: true});
        const lines = new Gio.DataInputStream({base_stream: this._process.get_stdout_pipe(), close_base_stream: true});
        this._markingSeen = null;
        this._sendScreen();
        this._sendKeys();
        this._send({destination: this._settings.get_string('last-destination') || null});
        this._send({marking: this._marking.busy, queue: this._marking.queue.length});
        const next = () => {
            lines.read_line_async(GLib.PRIORITY_DEFAULT, null, (stream, result) => {
                let line = null;
                try {
                    [line] = stream.read_line_finish_utf8(result);
                } catch (e) {
                    line = null;
                }
                if (line === null) {
                    // Gone (Aki updated, or it crashed): started again in a moment.
                    this._process = null;
                    this._stdin = null;
                    if (!this._stopped)
                        GLib.timeout_add_seconds(GLib.PRIORITY_LOW, 3, () => {
                            this._start();
                            return GLib.SOURCE_REMOVE;
                        });
                    return;
                }
                if (this._stopped)
                    return;
                try {
                    const message = JSON.parse(line);
                    if (message.scene)
                        this._show(message.scene);
                    if (message.do)
                        this._do(message.do);
                } catch (e) {
                    logError(e, 'Aki: a line from aki sidebar');
                }
                next();
            });
        };
        next();
    }

    _send(message) {
        if (!this._stdin)
            return;
        try {
            this._stdin.put_string(`${JSON.stringify(message)}\n`, null);
            this._stdin.flush(null);
        } catch (e) {
            // The core is going: it comes back by itself.
        }
    }

    /** Every display (the main one first): the core puts the bar on the one chosen. */
    _sendScreen() {
        const layout = Main.layoutManager;
        if (!layout.primaryMonitor)
            return;
        // Their names and connectors, as Settings → Displays shows them.
        const named = {};
        try {
            for (const m of global.backend.get_monitor_manager().get_monitors()) {
                const logical = m.get_logical_monitor?.();
                const r = logical?.get_layout?.();
                if (r)
                    named[`${r.x},${r.y}`] = {id: m.get_connector(), name: m.get_display_name()};
            }
        } catch (e) {
            // An older GNOME: numbered.
        }
        const order = [layout.primaryIndex, ...layout.monitors.map((_m, i) => i).filter(i => i !== layout.primaryIndex)];
        const monitors = order.map(i => {
            const m = layout.monitors[i];
            const work = layout.getWorkAreaForMonitor(i);
            const n = named[`${m.x},${m.y}`];
            return {
                id: n?.id ?? `monitor-${i}`, name: n?.name ?? `${_('Screen')} ${i + 1}`,
                screen: [m.x, m.y, m.width, m.height], work: [work.x, work.y, work.width, work.height],
            };
        });
        this._send({monitors});
    }

    /** Renaming a project: a small field over the screen; empty puts its own name back. */
    _rename(key, current) {
        const dialog = new ModalDialog.ModalDialog({destroyOnClose: true});
        dialog.contentLayout.add_child(new St.Label({text: _('Rename project'), style: 'font-weight: bold; padding-bottom: 8px;'}));
        const entry = new St.Entry({text: current ?? '', can_focus: true, style: 'min-width: 260px;'});
        dialog.contentLayout.add_child(entry);
        const save = () => {
            this.perform(`projectname|${key}|${entry.get_text()}`);
            dialog.close();
        };
        entry.clutter_text.connect('activate', save);
        dialog.setButtons([
            {label: _('Cancel'), action: () => dialog.close(), key: Clutter.KEY_Escape},
            {label: _('Save'), action: save, default: true},
        ]);
        dialog.open();
        entry.grab_key_focus();
        entry.clutter_text.set_selection(0, -1);
    }

    /** The shortcut as the cards show it ("⇧ Super A"). */
    _sendKeys() {
        this._send({keys: {mark: shortcutText(this._settings), history: shortcutText(this._settings, 'history')}});
    }

    /** The top bar pin's menu, as the core makes it. */
    pinMenu() {
        return this._scene?.pinMenu ?? [];
    }

    /** A card's or the menu's action, by its key (SidebarSession.perform). */
    perform(key) {
        this._send({perform: key});
    }

    // MARK: Drawing the scene

    _show(scene) {
        const before = this._scene;
        this._scene = scene;
        this.markingOff = scene.marking === false;
        // The top bar's menu again when it changed (GNOME won't open an empty one).
        if (JSON.stringify(scene.pinMenu) !== JSON.stringify(before?.pinMenu))
            this.onPinMenu?.();
        const f = scene.frame;
        this._root.set_position(Math.round(f.x), Math.round(f.y));
        this._root.set_size(Math.ceil(f.w), Math.ceil(f.h));
        for (const a of [this._below, this._above, this._moving])
            a.set_size(Math.ceil(f.w), Math.ceil(f.h));
        this._root.visible = !scene.hidden && !this._capturing;
        this._below.queue_repaint();
        this._above.queue_repaint();
        this._syncMotion(scene);
        this._syncApps(scene);
        this._syncHits(scene);
        this._showCard(scene.card, before?.card);
        this._setCursor(this._inside ? scene.cursor : 'default');
    }

    _paint(cr, which) {
        if (!this._scene)
            return;
        for (const s of this._scene.shapes.filter(which).sort((a, b) => (a.z ?? 0) - (b.z ?? 0)))
            paintShape(cr, s);
    }

    /** Shapes that move (a spinning arc, a breathing rim): an actor each, animated by Clutter. */
    _syncMotion(scene) {
        // Keyed without the hover scale: growing under the pointer only scales the actor,
        // so a spin or a breath doesn't start over.
        const still = s => JSON.stringify({...s, scale: undefined});
        const wanted = new Map(scene.shapes.filter(s => s.motion).map(s => [s.id, s]));
        for (const [id, entry] of this._motion) {
            const s = wanted.get(id);
            if (!s || still(s) !== entry.json) {
                if (entry.ticker)
                    GLib.source_remove(entry.ticker);
                entry.actor.destroy();
                this._motion.delete(id);
            } else if ((s.scale ?? 1) !== entry.scale) {
                entry.scale = s.scale ?? 1;
                entry.actor.ease({scale_x: entry.scale, scale_y: entry.scale, duration: 160, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
            }
        }
        for (const [id, full] of wanted) {
            if (this._motion.has(id))
                continue;
            const s = {...full, scale: undefined};
            const reach = (s.r ?? s.size ?? 10) + (s.lineWidth ?? 0) + (s.shadow?.radius ?? 0) + 4;
            const [px, py] = s.pivot ?? [s.x, s.y];
            const actor = area(cr => {
                cr.translate(reach - px, reach - py);
                paintShape(cr, s);
            });
            actor.set_position(Math.round(px - reach), Math.round(py - reach));
            actor.set_size(Math.ceil(reach * 2), Math.ceil(reach * 2));
            actor.set_pivot_point(0.5, 0.5);
            this._moving.add_child(actor);
            if (!reduceMotion()) {
                if (s.motion.spin) {
                    const t = new Clutter.PropertyTransition({property_name: 'rotation-angle-z', duration: Math.round(s.motion.spin * 1000), repeat_count: -1});
                    t.set_from(0);
                    t.set_to(360);
                    actor.add_transition('spin', t);
                }
                if (s.motion.breathe) {
                    const [low, high, period] = s.motion.breathe;
                    const t = new Clutter.PropertyTransition({property_name: 'opacity', duration: Math.round(period * 500), repeat_count: -1,
                        auto_reverse: true, progress_mode: Clutter.AnimationMode.EASE_IN_OUT_SINE});
                    t.set_from(Math.round(high * 255));
                    t.set_to(Math.round(low * 255));
                    actor.add_transition('breathe', t);
                }
            }
            const scale = full.scale ?? 1;
            actor.set_scale(scale, scale);
            const entry = {actor, json: still(full), scale, ticker: 0};
            if (s.motion.drain) {
                // Repainted 15 times a second until the wait is over.
                entry.ticker = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 66, () => {
                    actor.queue_repaint();
                    if (Date.now() / 1000 < s.motion.drain[1])
                        return GLib.SOURCE_CONTINUE;
                    entry.ticker = 0;
                    return GLib.SOURCE_REMOVE;
                });
            }
            if (s.motion.pop && !reduceMotion()) {
                actor.set_scale(0.3 * scale, 0.3 * scale);
                actor.opacity = 0;
                actor.ease({scale_x: scale, scale_y: scale, opacity: 255, duration: 350, mode: Clutter.AnimationMode.EASE_OUT_BACK});
            }
            this._motion.set(id, entry);
        }
    }

    /** Where a session runs: that app's own icon at its ring's foot. */
    _syncApps(scene) {
        const wanted = new Map(scene.shapes.filter(s => s.kind === 'app').map(s => [s.id, s]));
        for (const [id, icon] of this._apps) {
            if (!wanted.has(id)) {
                icon.destroy();
                this._apps.delete(id);
            }
        }
        for (const [id, s] of wanted) {
            let icon = this._apps.get(id);
            if (!icon) {
                // (The core's name; "orca.desktop" is GNOME's screen reader, the terminals app is orca-ide.)
                const app = (s.app === 'orca' ? ['orca-ide'] : [s.app])
                    .map(d => Shell.AppSystem.get_default().lookup_app(`${d}.desktop`)).find(Boolean);
                icon = new St.Icon({gicon: app?.get_icon() ?? Gio.ThemedIcon.new('utilities-terminal')});
                this._root.add_child(icon);
                this._apps.set(id, icon);
            }
            const k = s.scale ?? 1;
            const size = s.size * k;
            const [px, py] = s.pivot ?? [s.x, s.y];
            const x = px + (s.x - px) * k, y = py + (s.y - py) * k;
            icon.icon_size = Math.round(size);
            icon.set_position(Math.round(x - size / 2), Math.round(y - size / 2));
            this._root.set_child_above_sibling(icon, null);
        }
    }

    // MARK: The pointer

    /** Only the scene's `input` boxes take the pointer: the rest of the frame lets it through. */
    _syncHits(scene) {
        const rects = scene.hidden ? [] : scene.input;
        const key = JSON.stringify([scene.frame.x, scene.frame.y, rects.map(r => [r.x, r.y, r.w, r.h].map(Math.round))]);
        if (key === this._hitKey)
            return;
        this._hitKey = key;
        for (const hit of this._hits)
            hit.destroy();
        this._hits = rects.map(r => {
            const hit = new St.Widget({reactive: true, track_hover: true,
                x: Math.round(scene.frame.x + r.x), y: Math.round(scene.frame.y + r.y), width: Math.ceil(r.w), height: Math.ceil(r.h)});
            Main.layoutManager.addTopChrome(hit, {trackFullscreen: true});
            hit.connect('motion-event', (_a, e) => this._pointer(...e.get_coords()));
            hit.connect('enter-event', (_a, e) => this._pointer(...e.get_coords()));
            hit.connect('leave-event', () => this._pointerGone());
            hit.connect('button-press-event', (_a, e) => this._press(e));
            return hit;
        });
    }

    _pointer(x, y) {
        this._inside = true;
        this._send({move: [x, y]});
        if (this._scene)
            this._setCursor(this._scene.cursor);
        return Clutter.EVENT_PROPAGATE;
    }

    _over(x, y) {
        return [...this._hits, this._card].some(a => {
            if (!a.visible || !a.mapped)
                return false;
            const [ax, ay] = a.get_transformed_position();
            return x >= ax && y >= ay && x < ax + a.width && y < ay + a.height;
        });
    }

    /** Off one box: gone only if the pointer is in none of them (nor on the card). */
    _pointerGone() {
        GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            const [x, y] = global.get_pointer();
            if (!this._stopped && !this._polling && !this._over(x, y)) {
                this._inside = false;
                this._setCursor('default');
                this._send({leave: true});
            }
            return GLib.SOURCE_REMOVE;
        });
        return Clutter.EVENT_PROPAGATE;
    }

    /**
     * A press: the core gets it, then the pointer is followed (even off the bar: a drag
     * by the grip) until the button comes up.
     */
    _press(event) {
        const button = event.get_button();
        const [x, y] = event.get_coords();
        if (this._card.visible && this._onCard(x, y)) {
            if (button === 1) {
                const target = this._cardTarget(x, y);
                if (target)
                    this._send({perform: target, card: true});
            }
            return Clutter.EVENT_STOP;
        }
        this._send({press: [button, x, y]});
        if (this._polling)
            GLib.source_remove(this._polling);
        const mask = {1: Clutter.ModifierType.BUTTON1_MASK, 2: Clutter.ModifierType.BUTTON2_MASK, 3: Clutter.ModifierType.BUTTON3_MASK}[button] ??
            Clutter.ModifierType.BUTTON1_MASK;
        let last = [x, y];
        this._polling = GLib.timeout_add(GLib.PRIORITY_HIGH, 16, () => {
            const [px, py, mods] = global.get_pointer();
            if (px !== last[0] || py !== last[1]) {
                last = [px, py];
                this._send({move: [px, py]});
            }
            if (mods & mask)
                return GLib.SOURCE_CONTINUE;
            this._polling = 0;
            this._send({release: [button, px, py]});
            if (!this._over(px, py))
                this._pointerGone();
            return GLib.SOURCE_REMOVE;
        });
        return Clutter.EVENT_STOP;
    }

    /** A click as a test makes it (no real button to watch). */
    click(x, y, button = 1) {
        this._pointer(x, y);
        if (this._card.visible && this._onCard(x, y)) {
            const target = this._cardTarget(x, y);
            if (target)
                this._send({perform: target, card: true});
            return;
        }
        this._send({press: [button, x, y]});
        this._send({release: [button, x, y]});
    }

    move(x, y) {
        if (this._card.visible && this._onCard(x, y))
            this._cardPointer(x, y);
        else
            this._pointer(x, y);
    }

    leave() {
        this._inside = false;
        this._send({leave: true});
    }

    _setCursor(name) {
        if (name === this._cursor)
            return;
        this._cursor = name;
        try {
            if (Clutter.CursorType && global.stage.set_cursor_type) {
                // GNOME 50 on.
                const type = (CURSORS[name] ?? CURSORS.default).map(n => Clutter.CursorType[n]).find(t => t !== undefined);
                global.stage.set_cursor_type(type ?? Clutter.CursorType.DEFAULT);
            } else if (Meta.Cursor && global.display.set_cursor) {
                const type = (META_CURSORS[name] ?? META_CURSORS.default).map(n => Meta.Cursor[n]).find(t => t !== undefined);
                global.display.set_cursor(type ?? Meta.Cursor.DEFAULT);
            }
        } catch (e) {
            // (A cursor that can't be set never stops the bar.)
            logError(e, 'Aki cursor');
        }
    }

    // MARK: The card

    /** While a card shows a countdown or a spinner, it's repainted four times a second. */
    _tickCard() {
        const blocks = this._cardData?.blocks ?? [];
        // A live dot that moves at 20 frames a second (as the Mac's); a countdown at 4.
        const moving = !reduceMotion() && blocks.some(b => ['working', 'shell', 'waiting'].includes(b.live));
        const every = moving ? 50 : blocks.some(b => b.countdown || b.icon === 'spinner') ? 250 : 0;
        if (every === this._cardTickEvery)
            return;
        if (this._cardTicker)
            GLib.source_remove(this._cardTicker);
        this._cardTicker = 0;
        this._cardTickEvery = every;
        if (every) {
            this._cardTicker = GLib.timeout_add(GLib.PRIORITY_DEFAULT, every, () => {
                this._card?.queue_repaint();
                return GLib.SOURCE_CONTINUE;
            });
        }
    }

    _showCard(card, before) {
        this._showCardNow(card, before);
        this._tickCard();
    }

    _showCardNow(card, before) {
        if (!card || this._scene.hidden) {
            this._card.visible = false;
            this._cardData = null;
            this._cardBoxes = null;
            this._cardHover = null;
            return;
        }
        if (before?.id !== card.id)
            this._cardHover = null;
        this._cardData = card;
        // Measured to place it; drawn by its own repaint.
        const probe = new Cairo.ImageSurface(Cairo.Format.ARGB32, 1, 1);
        const cr = new Cairo.Context(probe);
        const {boxes, height} = layCard(cr, card);
        cr.$dispose();
        this._cardBoxes = boxes;
        if (this._cardHover)
            this._cardHover = boxes.find(b => b.block.action === this._cardHover.block.action) ?? null;
        const W = card.width, H = height;
        const out = card.tail[1];
        const vertical = card.side === 'up' || card.side === 'down';
        const aw = vertical ? W : W + out, ah = vertical ? H + out : H;
        const f = this._scene.frame;
        const [ax, ay] = [f.x + card.anchor[0], f.y + card.anchor[1]];
        // Slid to stay on the screen (the core says how far); the tail still points at its ring.
        const sh = card.shift ?? 0;
        const at = {up: [ax - W / 2 + sh, ay - ah], down: [ax - W / 2 + sh, ay], left: [ax - aw, ay - H / 2 + sh], right: [ax, ay - H / 2 + sh]}[card.side];
        this._cardOrigin = {down: [0, out], right: [out, 0]}[card.side] ?? [0, 0];
        this._card.set_position(Math.round(at[0]), Math.round(at[1]));
        this._card.set_size(Math.ceil(aw), Math.ceil(ah));
        this._card.queue_repaint();
        if (!this._card.visible) {
            this._card.visible = true;
            if (!reduceMotion()) {
                this._card.opacity = 0;
                this._card.ease({opacity: 255, duration: 140, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
            }
        }
        if (this._sentCard?.[0] !== W || this._sentCard?.[1] !== H) {
            this._sentCard = [W, H];
            this._send({card: [W, H]});
        }
    }

    _paintCard(cr, w, h) {
        const card = this._cardData;
        if (!card)
            return;
        const out = card.tail[1];
        const vertical = card.side === 'up' || card.side === 'down';
        silhouette(cr, card.side, vertical ? w : w - out, vertical ? h - out : h, card);
        source(cr, card.fill);
        cr.fillPreserve();
        source(cr, card.rim);
        cr.setLineWidth(1);
        cr.stroke();
        cr.translate(...this._cardOrigin);
        for (const box of this._cardBoxes ?? [])
            paintBlock(cr, box, card.style, !!box.block.action && this._cardHover === box, this._cardHoverTarget);
    }

    _onCard(x, y) {
        const [ax, ay] = this._card.get_transformed_position();
        return x >= ax && y >= ay && x < ax + this._card.width && y < ay + this._card.height;
    }

    _cardBox(x, y) {
        const [ax, ay] = this._card.get_transformed_position();
        const lx = x - ax - this._cardOrigin[0], ly = y - ay - this._cardOrigin[1];
        const pad = this._cardData?.style.actionPadding ?? [0, 0];
        return (this._cardBoxes ?? []).find(b => b.block.action && lx >= b.x - pad[0] && lx < b.x + b.w + pad[0] && ly >= b.y && ly < b.y + b.h) ?? null;
    }

    /** What a click there does: the line's own action, or its second one (an eye) at its end. */
    _cardTarget(x, y) {
        const box = this._cardBox(x, y);
        if (!box)
            return null;
        if (box.block.secondAction && box.second) {
            const [ax] = this._card.get_transformed_position();
            const lx = x - ax - this._cardOrigin[0] - box.x;
            if (lx >= box.second[0] && lx < box.second[1])
                return box.block.secondAction;
        }
        return box.block.action;
    }

    _cardPointer(x, y) {
        this._inside = true;
        this._send({move: [x, y]});
        const box = this._cardBox(x, y);
        const target = this._cardTarget(x, y);
        if (box !== this._cardHover || target !== this._cardHoverTarget) {
            this._cardHover = box;
            this._cardHoverTarget = target;
            this._card.queue_repaint();
        }
        this._setCursor(box ? 'pointer' : 'default');
        return Clutter.EVENT_PROPAGATE;
    }

    // MARK: What the core asks of GNOME

    _do(action) {
        switch (action.action) {
        case 'notify':
            Main.notify('Aki', action.text ?? '');
            break;
        case 'mark':
            this._marking.open(action.id ?? null).catch(e => Main.notify('Aki', String(e.message ?? e)));
            break;
        case 'destination':
            if (action.id && this._settings.get_string('last-destination') !== action.id)
                this._settings.set_string('last-destination', action.id);
            // Marking's own choice too: the next marks go where the bar says.
            if (action.id)
                this._marking._destination = action.id;
            break;
        case 'menu':
            this._showMenu(action.menu ?? [], action.at ?? global.get_pointer());
            break;
        case 'copy':
            if (action.text)
                St.Clipboard.get_default().set_text(St.ClipboardType.CLIPBOARD, action.text);
            break;
        case 'folder':
            if (action.text)
                Gio.AppInfo.launch_default_for_uri(Gio.File.new_for_path(action.text).get_uri(), null);
            break;
        case 'history':
            this.onHistory?.(action.id ?? null);
            break;
        case 'settings':
            this.onSettings?.(action.id ?? null);
            break;
        case 'url':
            Gio.AppInfo.launch_default_for_uri(action.id, null);
            break;
        case 'rename':
            this._rename(action.id, action.text);
            break;
        case 'quit':
            this.onQuit?.();
            break;
        case 'open':
            // The window that runs the session (Orca's, or any terminal's), to the front.
            if (!raiseWindowOf(Number(action.text)) && action.id !== 'tab')
                Main.notify('Aki', _('Its terminal isn’t open in Orca.'));
            break;
        }
    }

    /** The right-click menu (SidebarMenu in Aki's core), at the pointer. */
    _showMenu(items, at) {
        this._menu?.close();
        const anchor = new St.Widget({x: Math.round(at[0]), y: Math.round(at[1]), width: 1, height: 1});
        Main.uiGroup.add_child(anchor);
        const menu = new PopupMenu.PopupMenu(anchor, 0, St.Side.TOP);
        Main.uiGroup.add_child(menu.actor);
        const manager = new PopupMenu.PopupMenuManager(anchor);
        manager.addMenu(menu);
        fillMenu(menu, items, key => this.perform(key));
        menu.connect('open-state-changed', (_m, open) => {
            if (!open)
                GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
                    if (this._menu === menu)
                        this._menu = null;
                    this._send({menuClosed: true});
                    manager.removeMenu(menu);
                    menu.destroy();
                    anchor.destroy();
                    return GLib.SOURCE_REMOVE;
                });
        });
        this._menu = menu;
        menu.open();
    }
}
