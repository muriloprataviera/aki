// SPDX-License-Identifier: GPL-2.0-or-later
// The sidebar (the Mac app's): a red pill at the bottom of the screen that opens, under
// the pointer, into a bar with a ring per agent session; a session's card on hover, and
// a click on its ring marks the screen for it.
//
// Measurements and shapes follow the Mac app's SidebarLayout and EdgeShape, which take
// them from Codenotch (MIT, Copyright (c) 2026 Vinz, https://github.com/vinzdg/codenotch).
// Only the bottom edge and the "card" shape (the Mac's defaults) are drawn here.

import Cairo from 'cairo';
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Pango from 'gi://Pango';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {_} from './aki.js';
import {OPTICAL_SCALE, OUTLINES} from './glyphs.js';

// MARK: Look (AkiPalette, dark)

const PAPER = [243, 239, 230];
const INK = [17, 17, 17];
const RED = [255, 59, 31];
const SECONDARY = [163, 158, 147];
const LINE = [42, 42, 42];
/** How full a limit is (the Mac's bands, after Codenotch's): green, yellow, orange, red. */
const BANDS = {green: [0, 224, 122], yellow: [242, 230, 0], orange: [255, 140, 0], red: RED};

const AGENTS = {
    claude: {outline: 'claude', working: [217, 119, 87], fill: [217, 119, 87], glyph: [255, 255, 255]},
    codex: {outline: 'openai', working: [107, 125, 255], fill: [255, 255, 255], glyph: [0, 0, 0]},
    gemini: {outline: 'gemini', working: [66, 133, 245], fill: [66, 133, 245], glyph: [255, 255, 255]},
    grok: {outline: 'grok', working: [140, 153, 255], fill: [255, 255, 255], glyph: [0, 0, 0]},
    cursor: {outline: 'cursor', working: [140, 153, 255], fill: [255, 255, 255], glyph: [0, 0, 0]},
    opencode: {outline: 'opencode', working: [140, 153, 255], fill: [46, 46, 51], glyph: [255, 255, 255]},
};

const STATE_WORDS = {
    waiting: 'waiting for you', working: 'working', shell: 'running a command', listening: 'listening', idle: 'idle',
};

function css(rgb, alpha = 1) {
    return `rgba(${rgb[0]}, ${rgb[1]}, ${rgb[2]}, ${alpha})`;
}

function source(cr, rgb, alpha = 1) {
    cr.setSourceRGBA(rgb[0] / 255, rgb[1] / 255, rgb[2] / 255, alpha);
}

// MARK: Layout (SidebarLayout, bottom edge)

const M = {
    ringMargin: 13, cornerRadius: 29.6, curlRadius: 38.7, padTop: 26.1, padBottom: 18.8, cellSpacing: 31.4,
    pillDepth: 9.8, pillLength: 79, wakeDepth: 33.8, ring: 44, trackStroke: 5.8, progressStroke: 3, glyph: 17.3,
    cardWidth: 225.6, cardRadius: 18.6, cardPadding: 12, tailGap: 10.5, bleed: 2, labelGap: 5, labelHeight: 25,
    labelFont: 10,
};
/** The Mac's default size ("small"). */
const SIZE = 0.8;

/** Past five rings, everything shrinks a little per ring so the bar doesn't run off. */
function density(rings) {
    return rings <= 5 ? 1 : Math.max(0.66, 5 / rings * 1.04);
}

/**
 * Every position in the sidebar, in the panel's own coordinates: `along` the bottom edge
 * from the panel's left, `depth` up from the panel's bottom (which sits `bleed` under the
 * screen). The drawing and the pointer both use it, so they never disagree.
 */
export class Layout {
    constructor(count, scale) {
        this.count = Math.max(count, 1);
        this.scale = scale;
        const s = v => v * scale;
        this.ring = s(M.ring);
        this.stack = s(M.ring) + s(M.labelGap + M.labelHeight);
        this.depth = 2 * s(M.ringMargin) + this.stack;
        this.cellAlong = s(M.ring);
        this.curl = s(M.curlRadius);
        this.corner = s(M.cornerRadius);
        this.spacing = s(M.cellSpacing);
        this.pad = s(M.padTop + M.padBottom) / 2;
        this.step = this.cellAlong + this.spacing;
        this.bodyLength = 2 * this.curl + 2 * this.pad + this.count * this.cellAlong + (this.count - 1) * this.spacing;
        // Room past the ends for the corner buttons.
        this.margin = s(40);
        this.bodyStart = this.margin;
        this.width = this.bodyLength + 2 * this.margin;
        this.height = M.bleed + this.depth + s(20);
        this.floating = s(6);
    }

    s(v) {
        return v * this.scale;
    }

    /** Panel coordinates of a point given along and in depth. */
    point(along, depth) {
        return [along, this.height - depth];
    }

    /** The card shape's box (expanded) or the pill's (folded), in panel coordinates. */
    bodyBox(expanded) {
        if (expanded) {
            const a0 = this.bodyStart + this.curl, a1 = this.bodyStart + this.bodyLength - this.curl;
            return {x: a0, y: this.height - (M.bleed + this.depth), width: a1 - a0, height: M.bleed + this.depth - this.floating, radius: Math.min(this.corner, (a1 - a0) / 2)};
        }
        const center = this.bodyStart + this.bodyLength / 2;
        const half = this.s(M.pillLength) / 2 - this.s(6);
        const depth = M.bleed + this.s(M.pillDepth);
        return {x: center - half, y: this.height - depth, width: 2 * half, height: depth, radius: this.s(M.pillDepth) / 2};
    }

    /** Where the folded pill listens for the pointer: deeper and longer than the pill. */
    get wakeBox() {
        const center = this.bodyStart + this.bodyLength / 2;
        const half = this.s(M.pillLength) + 24;
        return {x: center - half, y: this.height - (M.bleed + M.wakeDepth), width: 2 * half, height: M.bleed + M.wakeDepth};
    }

    cellAlongCenter(i) {
        return this.bodyStart + this.curl + this.pad + i * this.step + this.cellAlong / 2;
    }

    /** The ring's centre: the top of the cell's stack, its name under it. */
    ringCenter(i) {
        const stackTop = M.bleed + this.depth / 2 + this.stack / 2;
        return this.point(this.cellAlongCenter(i), stackTop - this.ring / 2);
    }

    labelTop(i) {
        return this.ringCenter(i)[1] + this.ring / 2 + this.s(M.labelGap);
    }

    cellIndex(x) {
        const i = Math.floor((x - (this.bodyStart + this.curl + this.pad - this.spacing / 2)) / this.step);
        return i >= 0 && i < this.count ? i : null;
    }

    /** The card's own corners: centre and radius of each round corner. */
    cardCorner(start, outer) {
        const box = this.bodyBox(true);
        const r = box.radius;
        const along = start ? box.x + r : box.x + box.width - r;
        const y = outer ? box.y + r : box.y + box.height - r;
        return {x: along, y, r};
    }

    /** The end buttons: past the card's end, one above the other. */
    orbCenter(start, outer) {
        const box = this.bodyBox(true);
        const along = start ? box.x - this.s(32) : box.x + box.width + this.s(32);
        const middle = M.bleed + this.depth / 2 + this.s(3);
        const inner = Math.max(middle + this.s(4) - this.s(22), M.bleed + this.s(19));
        return this.point(along, outer ? inner + this.s(44) : inner);
    }

    /** One end of the card, where its buttons wake. */
    endZone(start) {
        const box = this.bodyBox(true);
        const a0 = start ? box.x - this.s(55) : box.x + box.width - this.curl * 0.6;
        const a1 = start ? box.x + this.curl * 0.6 : box.x + box.width + this.s(55);
        return {x: a0, y: box.y - this.s(10), width: a1 - a0, height: this.height - box.y + this.s(10)};
    }
}

function inside(box, x, y) {
    return x >= box.x && y >= box.y && x < box.x + box.width && y < box.y + box.height;
}

// MARK: Drawing

function roundedRect(cr, box) {
    const {x, y, width: w, height: h} = box;
    const r = Math.min(box.radius, w / 2, h / 2);
    cr.newSubPath();
    cr.arc(x + w - r, y + r, r, -Math.PI / 2, 0);
    cr.arc(x + w - r, y + h - r, r, 0, Math.PI / 2);
    cr.arc(x + r, y + h - r, r, Math.PI / 2, Math.PI);
    cr.arc(x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
    cr.closePath();
}

/** An agent's mark, `size` wide, centred on (cx, cy). */
export function drawGlyph(cr, agent, cx, cy, size, rgb, alpha = 1) {
    const look = AGENTS[agent] ?? AGENTS.claude;
    const loops = OUTLINES[look.outline] ?? [];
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
    source(cr, rgb, alpha);
    cr.fill();
    cr.restore();
}

function area(width, height, paint) {
    const actor = new St.DrawingArea({width, height});
    actor.connect('repaint', a => {
        const cr = a.get_context();
        try {
            paint(cr, ...a.get_surface_size());
        } finally {
            cr.$dispose();
        }
    });
    return actor;
}

function label(text, style, width = -1) {
    const l = new St.Label({text, style});
    l.clutter_text.ellipsize = Pango.EllipsizeMode.END;
    l.clutter_text.line_wrap = false;
    if (width > 0)
        l.width = width;
    return l;
}

function reduceMotion() {
    return !St.Settings.get().enable_animations;
}

// MARK: Sidebar

export class Sidebar {
    constructor(aki, marking) {
        this._aki = aki;
        this._marking = marking;
        this._terminals = [];
        /** The AI accounts' limits, one ring each after the sessions (`aki limits --watch`). */
        this._usage = [];
        this._watchers = {};
        this._expanded = false;
        this._kept = false;
        this._hovered = null;
        this._cornerEnd = null;
        this._cells = [];

        this._root = new St.Widget({name: 'aki-sidebar', reactive: false, layout_manager: new Clutter.FixedLayout()});
        Main.layoutManager.addTopChrome(this._root, {trackFullscreen: true});
        this._hit = new St.Widget({reactive: true, track_hover: true});
        Main.layoutManager.addTopChrome(this._hit, {trackFullscreen: true});
        this._hit.connect('motion-event', (_a, event) => {
            this._pointer(...event.get_coords());
            return Clutter.EVENT_PROPAGATE;
        });
        this._hit.connect('enter-event', (_a, event) => {
            this._pointer(...event.get_coords());
            return Clutter.EVENT_PROPAGATE;
        });
        this._hit.connect('leave-event', () => {
            this._maybeFold();
            return Clutter.EVENT_PROPAGATE;
        });
        this._hit.connect('button-release-event', (_a, event) => {
            this._click(...event.get_coords());
            return Clutter.EVENT_STOP;
        });

        this._monitorsChanged = Main.layoutManager.connect('monitors-changed', () => this._rebuild());
        // Marking covers the screen: the sidebar steps aside, and its queue shows on the pill.
        marking.onChange(() => {
            if (this._stopped)
                return;
            // Only what the bar shows of marking: whether it's on, and the queue's count.
            const seen = `${marking.busy}|${marking.queue.length}`;
            if (seen === this._markingSeen)
                return;
            this._markingSeen = seen;
            this._root.visible = this._hit.visible = !marking.busy;
            if (marking.busy) {
                // Its card too: nothing of the sidebar's in marking's picture.
                this._hovered = null;
                this._hideCard();
                this._expand(false);
            }
            this._rebuild();
        });
        this._watch();
        this._rebuild();
    }

    destroy() {
        this._stopped = true;
        for (const watcher of Object.values(this._watchers))
            watcher.force_exit();
        this._watchers = {};
        if (this._foldTimer)
            GLib.source_remove(this._foldTimer);
        this._foldTimer = 0;
        Main.layoutManager.disconnect(this._monitorsChanged);
        this._hideCard();
        this._root.destroy();
        this._hit.destroy();
    }

    /** What a test can read of it. */
    state() {
        return {
            expanded: this._expanded, opacity: this._root.opacity, usage: this._usage.length, hovered: this._hovered, terminals: this._terminals.map(t => ({id: t.id, name: t.name, state: t.state})),
            card: this._card ? this._cardFor : null, rect: [this._root.x, this._root.y, this._root.width, this._root.height],
            rings: this._layout ? this._terminals.map((_t, i) => {
                const [x, y] = this._layout.ringCenter(i);
                return [Math.round(this._root.x + x), Math.round(this._root.y + y)];
            }) : [],
            cardButton: this._cardButton && this._card ? (() => {
                const [x, y] = this._cardButton.get_transformed_position();
                return [Math.round(x + this._cardButton.width / 2), Math.round(y + this._cardButton.height / 2)];
            })() : null,
            orbs: this._layout ? [true, false].map(start => {
                const [x, y] = this._layout.orbCenter(start, true);
                return [Math.round(this._root.x + x), Math.round(this._root.y + y)];
            }) : [],
        };
    }

    // MARK: Sessions

    /**
     * `aki terminals --watch` and `aki limits --watch`: one process each for as long as the
     * sidebar lives, one line per change.
     */
    _watch() {
        this._follow('terminals', list => this.setTerminals(list));
        this._follow('limits', list => this.setUsage(list));
    }

    _follow(what, take) {
        const path = this._aki.path;
        if (!path || this._stopped)
            return;
        let watcher;
        try {
            watcher = Gio.Subprocess.new([path, what, '--watch'], Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        } catch (e) {
            return;
        }
        this._watchers[what] = watcher;
        const lines = new Gio.DataInputStream({base_stream: watcher.get_stdout_pipe(), close_base_stream: true});
        const next = () => {
            lines.read_line_async(GLib.PRIORITY_LOW, null, (stream, result) => {
                let line = null;
                try {
                    [line] = stream.read_line_finish_utf8(result);
                } catch (e) {
                    line = null;
                }
                if (line === null) {
                    // Gone (Aki updated, or it crashed): started again in a moment.
                    delete this._watchers[what];
                    if (!this._stopped)
                        GLib.timeout_add_seconds(GLib.PRIORITY_LOW, 5, () => {
                            this._follow(what, take);
                            return GLib.SOURCE_REMOVE;
                        });
                    return;
                }
                if (this._stopped)
                    return;
                try {
                    take(JSON.parse(line));
                } catch (e) {
                    logError(e, `Aki: a line from aki ${what} --watch`);
                }
                next();
            });
        };
        next();
    }

    setUsage(usage) {
        const drawn = list => JSON.stringify(list);
        if (drawn(usage) === drawn(this._usage))
            return;
        // A ring more or less moves the others: the same as a session coming or going.
        const moved = usage.length !== this._usage.length;
        this._usage = usage;
        if (moved) {
            this._hovered = null;
            this._hideCard();
        }
        this._rebuild();
        if (!moved)
            this._refreshHover();
    }

    setTerminals(terminals) {
        const drawn = ts => JSON.stringify(ts.map(t => [t.id, t.name, t.agent, t.state, t.pending, t.in_orca]));
        const changed = drawn(terminals) !== drawn(this._terminals);
        const order = ts => ts.map(t => t.id).join('|');
        const moved = order(terminals) !== order(this._terminals);
        this._terminals = terminals;
        // (A new last message changes only the card: the rings keep turning.)
        if (changed && !moved) {
            // Same rings in the same places, a state or count changed: redrawn, and the
            // card you're reading (or about to click) stays, updated.
            const hovered = this._hovered, shown = this._cardFor;
            this._rebuild();
            this._hovered = hovered;
            this._refreshHover();
            const index = this._terminals.findIndex(t => t.id === shown);
            // (One already on its way out, the pointer gone from its ring, goes on going.)
            if (shown !== null && index >= 0 && !this._hideTimer)
                this._showCard(index);
        } else if (changed) {
            // The rings moved: what's under the pointer is found again (a click goes to the
            // ring you see there, and the card follows it).
            this._hovered = null;
            this._cornerEnd = null;
            this._orbHovered = null;
            this._hideCard();
            this._rebuild();
            if (this._expanded) {
                const [x, y] = global.get_pointer();
                if (inside({x: this._hit.x, y: this._hit.y, width: this._hit.width, height: this._hit.height}, x, y))
                    this._pointer(x, y);
                else
                    this._refreshHover();
            }
        } else if (this._hovered !== null && this._card) {
            this._showCard(this._hovered);
        }
    }

    // MARK: Building

    _rebuild() {
        const monitor = Main.layoutManager.primaryMonitor;
        if (!monitor)
            return;
        const count = this._terminals.length + this._usage.length;
        this._layout = new Layout(count, SIZE * density(count));
        const L = this._layout;
        this._root.destroy_all_children();
        this._cells = [];
        this._root.set_position(Math.round(monitor.x + (monitor.width - L.width) / 2), Math.round(monitor.y + monitor.height + M.bleed - L.height));
        this._root.set_size(Math.ceil(L.width), Math.ceil(L.height));

        this._body = area(Math.ceil(L.width), Math.ceil(L.height), (cr, w, h) => this._paintBody(cr));
        this._root.add_child(this._body);

        if (this._expanded) {
            this._terminals.forEach((t, i) => this._cells.push(this._cell(t, i)));
            const first = this._terminals.length;
            this._usage.forEach((u, j) => this._cells.push(this._usageCell(u, first + j)));
            // A hairline between the sessions and the limits rings.
            if (first > 0 && this._usage.length) {
                const along = (L.cellAlongCenter(first - 1) + L.cellAlongCenter(first)) / 2;
                const [x, y] = L.point(along, M.bleed + L.depth / 2);
                const line = new St.Widget({style: `background-color: ${css(PAPER, 0.18)}; border-radius: 1px;`});
                line.set_size(Math.max(1, Math.round(L.s(1.5))), Math.round(L.s(26)));
                line.set_position(Math.round(x - line.width / 2), Math.round(this._cells[first].ring.y + this._cells[first].ring.height / 2 - line.height / 2));
                this._root.add_child(line);
            }
            if (!count) {
                const [x, y] = L.point(L.bodyStart + L.bodyLength / 2, M.bleed + L.depth / 2);
                const empty = label(_('No agents running'), `font-size: ${Math.round(L.s(11))}px; font-weight: 600; color: ${css(SECONDARY)};`);
                this._root.add_child(empty);
                empty.connect('notify::width', () => empty.set_position(Math.round(x - empty.width / 2), Math.round(y - empty.height / 2)));
            }
            this._orbGroup = new St.Widget({layout_manager: new Clutter.FixedLayout()});
            this._root.add_child(this._orbGroup);
            this._orbs();
        } else if (this._marking.queue.length) {
            // Folded with marks saved in the queue: their count on the pill.
            const pill = L.bodyBox(false);
            const badge = new St.Label({
                text: String(this._marking.queue.length),
                style: `min-width: 15px; min-height: 15px; border-radius: 8px; background-color: ${css(PAPER)}; color: ${css(INK)}; font-size: 9px; font-weight: 800; text-align: center; border: 1px solid ${css(INK, 0.6)};`,
            });
            badge.set_position(Math.round(pill.x + pill.width - 10), Math.round(pill.y - 6));
            this._root.add_child(badge);
        }
        this._placeHit();
    }

    _placeHit() {
        const L = this._layout;
        const box = this._expanded
            ? {x: 0, y: L.bodyBox(true).y - L.s(16), width: L.width, height: L.height - L.bodyBox(true).y + L.s(16)}
            : L.wakeBox;
        this._hit.set_position(Math.round(this._root.x + box.x), Math.round(this._root.y + box.y));
        this._hit.set_size(Math.ceil(box.width), Math.ceil(box.height));
    }

    _paintBody(cr) {
        const L = this._layout;
        if (!this._expanded) {
            // Folded: a small pill in Aki's red.
            roundedRect(cr, L.bodyBox(false));
            source(cr, RED);
            cr.fill();
            return;
        }
        const box = L.bodyBox(true);
        roundedRect(cr, box);
        source(cr, INK, 0.94);
        cr.fillPreserve();
        source(cr, LINE);
        cr.setLineWidth(1);
        cr.stroke();
        // A quarter arc hugging each corner: there's a button at that end. Lit (red)
        // while the pointer is on the bar.
        cr.setLineCap(Cairo.LineCap.ROUND);
        for (const start of [true, false]) {
            for (const outer of [true, false]) {
                const c = L.cardCorner(start, outer);
                const here = this._cornerEnd === (start ? 0 : 1);
                const from = start ? (outer ? Math.PI : Math.PI / 2) : (outer ? -Math.PI / 2 : 0);
                cr.newSubPath();
                cr.arc(c.x, c.y, c.r + L.s(here ? 7 : 5), from, from + Math.PI / 2);
                source(cr, this._hovered !== null || this._cornerEnd !== null || this._inside ? RED : INK);
                cr.setLineWidth(L.s(here ? 5 : 3));
                cr.stroke();
            }
        }
    }

    _cell(t, i) {
        const L = this._layout;
        const pad = L.s(8);
        const size = Math.ceil(L.ring + 2 * pad);
        const [cx, cy] = L.ringCenter(i);
        const look = AGENTS[t.agent] ?? AGENTS.claude;

        // The ring: its track, the state (steady), the agent's mark in the middle.
        const ring = area(size, size, cr => {
            const c = size / 2, r = L.ring / 2;
            const track = L.s(M.trackStroke), progress = L.s(M.progressStroke);
            if (this._hovered === i) {
                cr.arc(c, c, r + L.s(6), 0, 2 * Math.PI);
                source(cr, PAPER, 0.10);
                cr.fill();
            }
            cr.setLineWidth(track);
            cr.arc(c, c, r - track / 2, 0, 2 * Math.PI);
            source(cr, PAPER, 0.19);
            cr.stroke();
            if (t.pending > 0 && t.state !== 'working' && t.state !== 'shell' && t.state !== 'waiting') {
                cr.setLineWidth(progress);
                cr.arc(c, c, r - track / 2, 0, 2 * Math.PI);
                source(cr, PAPER, 0.75);
                cr.stroke();
            }
            drawGlyph(cr, t.agent, c, c, L.s(M.glyph), PAPER);
        });
        ring.set_position(Math.round(cx - size / 2), Math.round(cy - size / 2));
        ring.set_pivot_point(0.5, 0.5);
        this._root.add_child(ring);

        // What moves: an arc turning while it works, the ring breathing when it waits for
        // you or listens. Clutter turns or fades it: nothing is drawn again per frame.
        const working = t.state === 'working' || t.state === 'shell';
        const waiting = t.state === 'waiting';
        const listening = t.state === 'listening';
        let motion = null;
        if (working || waiting || listening) {
            motion = area(size, size, cr => {
                const c = size / 2, r = L.ring / 2, track = L.s(M.trackStroke), progress = L.s(M.progressStroke);
                cr.setLineCap(Cairo.LineCap.ROUND);
                if (working) {
                    cr.setLineWidth(progress);
                    cr.arc(c, c, r - track / 2, -Math.PI / 2, -Math.PI / 2 + 0.28 * 2 * Math.PI);
                    source(cr, look.working);
                } else {
                    cr.setLineWidth(waiting ? progress + 1 : progress);
                    cr.arc(c, c, r - track / 2, 0, 2 * Math.PI);
                    source(cr, waiting ? RED : PAPER);
                }
                cr.stroke();
            });
            motion.set_position(ring.x, ring.y);
            motion.set_pivot_point(0.5, 0.5);
            this._root.add_child(motion);
            if (working) {
                if (!reduceMotion())
                    motion.ease({rotation_angle_z: 360, duration: 5000, mode: Clutter.AnimationMode.LINEAR, repeatCount: -1});
            } else {
                const [low, high, period] = waiting ? [0.45, 1, 2800] : [0.2, 0.7, 1800];
                motion.opacity = Math.round((reduceMotion() ? (waiting ? 0.8 : 0.2) : high) * 255);
                if (!reduceMotion())
                    motion.ease({opacity: Math.round(low * 255), duration: period / 2, mode: Clutter.AnimationMode.EASE_IN_OUT_SINE, repeatCount: -1, autoReverse: true});
            }
        }

        // Where it runs: Orca's icon, small, by the ring's foot.
        if (t.in_orca) {
            const icon = new St.Icon({gicon: Gio.ThemedIcon.new_from_names(['orca-ide', 'utilities-terminal']), icon_size: Math.round(L.s(15))});
            icon.set_position(Math.round(cx - L.ring / 2 - L.s(3)), Math.round(cy + L.ring / 2 - L.s(12)));
            this._root.add_child(icon);
        }

        // Your requests this AI hasn't finished yet, in words: "1 to do".
        if (t.pending > 0) {
            const badge = new St.BoxLayout({
                style: `background-color: ${css(INK)}; border: 1px solid ${css(PAPER, 0.3)}; border-radius: 99px; padding: 0 ${L.s(5)}px 0 ${L.s(3)}px; spacing: ${L.s(2.5)}px; height: ${L.s(15)}px;`,
            });
            const pin = area(Math.ceil(L.s(9)), Math.ceil(L.s(9)), (cr, w, h) => {
                cr.arc(w / 2, h / 2, w / 2, 0, 2 * Math.PI);
                source(cr, RED);
                cr.fill();
            });
            pin.y_align = Clutter.ActorAlign.CENTER;
            badge.add_child(pin);
            badge.add_child(new St.Label({
                text: `${t.pending} ${_('to do')}`, y_align: Clutter.ActorAlign.CENTER,
                style: `font-size: ${L.s(8.5)}px; font-weight: 700; color: ${css(PAPER)};`,
            }));
            // Its right end 14 past the ring's, a little over its top (the Mac's overlay).
            this._root.add_child(badge);
            const place = () => badge.set_position(Math.round(cx + L.ring / 2 + L.s(14) - badge.width), Math.round(cy - L.ring / 2 - L.s(6)));
            badge.connect('notify::width', place);
            place();
        }

        // Its number (picks it while marking) and its name; what it's doing, in a word.
        const width = Math.round(L.s(M.ring + 22));
        const name = new St.Label({style: nameStyle(L, false)});
        name.clutter_text.set_markup(`<b>${i + 1}</b> ${GLib.markup_escape_text(t.name, -1)}`);
        name.clutter_text.ellipsize = Pango.EllipsizeMode.END;
        name.width = width;
        const state = label(_(STATE_WORDS[t.state] ?? t.state).toUpperCase(),
            `font-size: ${L.s(7.5)}px; font-weight: 700; letter-spacing: ${L.s(0.4)}px; text-align: center; color: ${waiting ? css(RED) : t.state === 'idle' ? css(SECONDARY, 0.7) : css(SECONDARY)};`, width);
        const labels = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, width, style: `spacing: ${L.s(1)}px;`});
        labels.add_child(name);
        labels.add_child(state);
        labels.set_position(Math.round(cx - width / 2), Math.round(L.labelTop(i)));
        this._root.add_child(labels);
        return {ring, motion, name};
    }

    /** An AI account's limit: the share used as an arc in its band's colour, the AI's mark inside. */
    _usageCell(u, i) {
        const L = this._layout;
        const pad = L.s(8);
        const size = Math.ceil(L.ring + 2 * pad);
        const [cx, cy] = L.ringCenter(i);
        const share = Math.min(Math.max(u.percent ?? 0, 0), 100) / 100;
        const ring = area(size, size, cr => {
            const c = size / 2, r = L.ring / 2;
            const track = L.s(M.trackStroke), progress = L.s(M.progressStroke);
            if (this._hovered === i) {
                cr.arc(c, c, r + L.s(6), 0, 2 * Math.PI);
                source(cr, PAPER, 0.10);
                cr.fill();
            }
            cr.setLineWidth(track);
            cr.arc(c, c, r - track / 2, 0, 2 * Math.PI);
            source(cr, PAPER, 0.19);
            cr.stroke();
            if (share > 0) {
                cr.setLineCap(Cairo.LineCap.ROUND);
                cr.setLineWidth(progress);
                cr.arc(c, c, r - track / 2, -Math.PI / 2, -Math.PI / 2 + share * 2 * Math.PI);
                source(cr, BANDS[u.band] ?? BANDS.green);
                cr.stroke();
            }
            drawGlyph(cr, u.agent, c, c, L.s(M.glyph) * 0.85, PAPER, 0.85);
        });
        ring.set_position(Math.round(cx - size / 2), Math.round(cy - size / 2));
        ring.set_pivot_point(0.5, 0.5);
        this._root.add_child(ring);

        // In big, the share in its colour; under it, today's pace ("RITMO 35%").
        const width = Math.round(L.s(M.ring + 22));
        const big = label(`${u.percent}%`,
            `font-size: ${L.s(M.labelFont + 1)}px; font-weight: 900; text-align: center; color: ${css(BANDS[u.band] ?? BANDS.green)};`, width);
        const small = u.pace !== undefined
            ? label(`${_('pace').toUpperCase()} ${u.pace}%`,
                `font-size: ${L.s(7.5)}px; font-weight: 700; letter-spacing: ${L.s(0.4)}px; text-align: center; color: ${css(BANDS[u.pace_band] ?? SECONDARY)};`, width)
            : label(_(u.metric === 'month' ? 'month' : 'week').toUpperCase(),
                `font-size: ${L.s(7.5)}px; font-weight: 700; letter-spacing: ${L.s(0.4)}px; text-align: center; color: ${css(SECONDARY)};`, width);
        const labels = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, width, style: `spacing: ${L.s(1)}px;`});
        labels.add_child(big);
        labels.add_child(small);
        labels.set_position(Math.round(cx - width / 2), Math.round(L.labelTop(i)));
        this._root.add_child(labels);
        return {ring, motion: null, name: null};
    }

    /** The pointer moved over the bar: only what shows it changes (rings keep turning). */
    _refreshHover() {
        const L = this._layout;
        this._body.queue_repaint();
        this._cells.forEach((cell, i) => {
            const on = this._hovered === i;
            cell.ring.queue_repaint();
            for (const a of [cell.ring, cell.motion].filter(Boolean))
                a.ease({scale_x: on ? 1.08 : 1, scale_y: on ? 1.08 : 1, duration: 150, mode: Clutter.AnimationMode.EASE_OUT_BACK});
            if (cell.name)
                cell.name.style = nameStyle(L, on);
        });
        this._orbGroup?.destroy();
        this._orbGroup = new St.Widget({layout_manager: new Clutter.FixedLayout()});
        this._root.add_child(this._orbGroup);
        this._orbs();
    }

    /** At the card's start, "mark the screen"; at its far end, "keep open". */
    _orbs() {
        const L = this._layout;
        this._orbActors = [];
        const make = (start, outer, paint, hoveredKey) => {
            const size = Math.ceil(L.s(36));
            const lit = this._orbHovered === hoveredKey;
            const orb = area(size + 8, size + 8, cr => {
                const c = (size + 8) / 2, r = size / 2;
                cr.arc(c, c, r, 0, 2 * Math.PI);
                source(cr, lit ? RED : INK, lit ? 1 : 0.92);
                cr.fillPreserve();
                source(cr, PAPER, lit ? 0.35 : 0.18);
                cr.setLineWidth(1);
                cr.stroke();
                paint(cr, c, L.s(17), lit);
            });
            const [x, y] = L.orbCenter(start, outer);
            orb.set_position(Math.round(x - (size + 8) / 2), Math.round(y - (size + 8) / 2));
            orb.set_pivot_point(0.5, 0.5);
            if (lit)
                orb.set_scale(1.18, 1.18);
            this._orbGroup.add_child(orb);
            return orb;
        };
        if (this._cornerEnd === 0) {
            // Mark the screen: a viewfinder.
            make(true, true, (cr, c, k, lit) => {
                const h = k / 2, arm = k * 0.28;
                cr.setLineWidth(L.s(2));
                cr.setLineCap(Cairo.LineCap.ROUND);
                for (const [sx, sy] of [[-1, -1], [1, -1], [1, 1], [-1, 1]]) {
                    cr.moveTo(c + sx * h, c + sy * (h - arm));
                    cr.lineTo(c + sx * h, c + sy * h);
                    cr.lineTo(c + sx * (h - arm), c + sy * h);
                }
                source(cr, PAPER, lit ? 1 : 0.85);
                cr.stroke();
                cr.arc(c, c, L.s(2), 0, 2 * Math.PI);
                cr.fill();
            }, 'mark');
        }
        if (this._cornerEnd === 1) {
            // Keep open: a pin, standing and filled on red when on.
            make(false, true, (cr, c, k, lit) => {
                cr.arc(c, c - k * 0.12, k * 0.26, 0, 2 * Math.PI);
                source(cr, this._kept ? RED : PAPER, lit || this._kept ? 1 : 0.85);
                if (this._kept || lit)
                    cr.fillPreserve();
                cr.setLineWidth(L.s(1.8));
                cr.stroke();
                cr.moveTo(c, c + k * 0.14);
                cr.lineTo(c, c + k * 0.45);
                cr.stroke();
            }, 'keep');
        }
    }

    // MARK: Pointer

    _local(x, y) {
        return [x - this._root.x, y - this._root.y];
    }

    _pointer(x, y) {
        const L = this._layout;
        const [lx, ly] = this._local(x, y);
        if (!this._expanded) {
            this._expand(true);
            return;
        }
        this._inside = true;
        const box = L.bodyBox(true);
        const end = inside(L.endZone(true), lx, ly) ? 0 : inside(L.endZone(false), lx, ly) ? 1 : null;
        const onBody = lx >= box.x + L.curl * 0.6 && lx < box.x + box.width - L.curl * 0.6;
        const cell = onBody && end === null ? L.cellIndex(lx) : null;
        let orb = null;
        if (end !== null) {
            const [ox, oy] = L.orbCenter(end === 0, true);
            if (Math.hypot(lx - ox, ly - oy) < L.s(22))
                orb = end === 0 ? 'mark' : 'keep';
        }
        if (cell === this._hovered && end === this._cornerEnd && orb === this._orbHovered)
            return;
        this._hovered = cell;
        this._cornerEnd = end;
        this._orbHovered = orb;
        this._refreshHover();
        if (cell !== null)
            this._showCard(cell);
        else
            this._hideCardSoon();
    }

    _click(x, y) {
        if (!this._expanded)
            return;
        if (this._orbHovered === 'mark') {
            this._fold();
            this._marking.open().catch(e => Main.notify('Aki', String(e.message ?? e)));
            return;
        }
        if (this._orbHovered === 'keep') {
            this._kept = !this._kept;
            this._refreshHover();
            return;
        }
        if (this._hovered !== null)
            this.markFor(this._hovered);
    }

    /** A ring's click: marking opens with that session as the destination. */
    markFor(index) {
        const t = this._terminals[index];
        if (t)
            this.markForId(t.id);
    }

    markForId(id) {
        // Gone meanwhile: marking opens on the usual destination instead.
        const known = this._terminals.some(t => t.id === id);
        this._fold();
        this._marking.open(known ? id : null).catch(e => Main.notify('Aki', String(e.message ?? e)));
    }

    _expand(open) {
        if (this._expanded === open)
            return;
        this._expanded = open;
        if (!open) {
            this._hovered = null;
            this._cornerEnd = null;
            this._orbHovered = null;
            this._inside = false;
            this._hideCard();
        }
        this._rebuild();
        // Opening grows from the pill: the bar scales up from the bottom middle.
        if (open && !reduceMotion()) {
            this._root.set_pivot_point(0.5, 1);
            this._root.set_scale(0.5, 0.3);
            this._root.opacity = 0;
            this._root.ease({scale_x: 1, scale_y: 1, duration: 220, mode: Clutter.AnimationMode.EASE_OUT_BACK});
            // (Its own curve: the spring's overshoot would carry the opacity past 255.)
            this._root.ease({opacity: 255, duration: 160, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        }
    }

    _fold() {
        this._kept = false;
        this._expand(false);
    }

    _maybeFold() {
        if (this._foldTimer)
            GLib.source_remove(this._foldTimer);
        this._foldTimer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 350, () => {
            this._foldTimer = 0;
            const [x, y] = global.get_pointer();
            const onHit = inside({x: this._hit.x, y: this._hit.y, width: this._hit.width, height: this._hit.height}, x, y);
            const onCard = this._card && inside({x: this._card.x, y: this._card.y, width: this._card.width, height: this._card.height + M.tailGap + 4}, x, y);
            if (!onHit && !onCard) {
                this._inside = false;
                if (this._kept) {
                    this._hovered = null;
                    this._cornerEnd = null;
                    this._orbHovered = null;
                    this._hideCard();
                    this._refreshHover();
                } else {
                    this._expand(false);
                }
            }
            return GLib.SOURCE_REMOVE;
        });
    }

    // MARK: A session's card

    _showCard(index) {
        const t = this._terminals[index];
        if (!t || this._marking.busy)
            return;
        if (this._hideTimer) {
            GLib.source_remove(this._hideTimer);
            this._hideTimer = 0;
        }
        const fade = this._cardFor !== t.id;
        this._hideCard();
        const look = AGENTS[t.agent] ?? AGENTS.claude;
        const L = this._layout;
        const card = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, reactive: true, track_hover: true, style_class: 'aki-session-card', width: M.cardWidth});

        const head = new St.BoxLayout({style: 'spacing: 6.4px;'});
        const badge = area(28, 28, cr => {
            cr.arc(14, 14, 14, 0, 2 * Math.PI);
            source(cr, look.fill);
            cr.fill();
            drawGlyph(cr, t.agent, 14, 14, 17, look.glyph);
        });
        badge.y_align = Clutter.ActorAlign.CENTER;
        head.add_child(badge);
        const titles = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, x_expand: true});
        const title = new St.Label({text: t.name, style_class: 'aki-session-title'});
        title.clutter_text.line_wrap = true;
        title.clutter_text.ellipsize = Pango.EllipsizeMode.END;
        titles.add_child(title);
        const white = look.fill.every(v => v === 255);
        titles.add_child(label(t.agent_name, `font-size: 9.5px; font-weight: 600; color: ${css(white ? SECONDARY : look.fill)};`));
        titles.add_child(label([t.project, t.branch, t.in_orca ? `${_('in')} Orca` : null].filter(Boolean).join(' · '), `font-size: 9.5px; color: ${css(SECONDARY)};`, 170));
        head.add_child(titles);
        card.add_child(head);

        card.add_child(hairline());
        const row = new St.BoxLayout({style: 'spacing: 6px;'});
        const dotColor = t.state === 'waiting' ? RED : t.state === 'working' || t.state === 'shell' ? look.working : t.state === 'listening' ? PAPER : SECONDARY;
        const dot = area(6, 6, cr => {
            cr.arc(3, 3, 3, 0, 2 * Math.PI);
            source(cr, dotColor);
            cr.fill();
        });
        dot.y_align = Clutter.ActorAlign.CENTER;
        row.add_child(dot);
        row.add_child(new St.Label({text: capitalize(_(STATE_WORDS[t.state] ?? t.state)), x_expand: true, style: `font-size: 9.5px; font-weight: 600; color: ${css(PAPER)};`}));
        if (t.updated_at)
            row.add_child(new St.Label({text: ago(t.updated_at), style: `font-size: 9.5px; color: ${css(SECONDARY)};`}));
        card.add_child(row);

        if (t.last_message) {
            const message = new St.Label({text: t.last_message.replaceAll('**', ''), style: `font-size: 9.5px; color: ${css(SECONDARY)};`});
            message.clutter_text.line_wrap = true;
            message.clutter_text.ellipsize = Pango.EllipsizeMode.END;
            message.clutter_text.set_line_wrap_mode(Pango.WrapMode.WORD_CHAR);
            message.style += ` max-height: ${4 * 13}px;`;
            card.add_child(message);
        }

        if (t.pending_comments?.length) {
            card.add_child(hairline());
            card.add_child(label(`${t.pending} ${_('with the agent')}`, `font-size: 9.5px; font-weight: 600; color: ${css(PAPER)};`));
            for (const comment of t.pending_comments.slice(0, 5)) {
                const line = new St.BoxLayout({style: 'spacing: 6px;'});
                const bullet = area(5, 5, cr => {
                    cr.arc(2.5, 2.5, 2.5, 0, 2 * Math.PI);
                    source(cr, RED);
                    cr.fill();
                });
                bullet.y_align = Clutter.ActorAlign.CENTER;
                line.add_child(bullet);
                line.add_child(label(comment, `font-size: 9.5px; color: ${css(PAPER)};`, 190));
                card.add_child(line);
            }
        }

        card.add_child(hairline());
        const mark = new St.Button({label: _('Mark the screen for this'), style_class: 'aki-session-action', x_expand: true, can_focus: false});
        // By the session's id, not its place: the rings may have moved since.
        mark.connect('clicked', () => this.markForId(t.id));
        card.add_child(mark);

        card.connect('leave-event', () => {
            this._maybeFold();
            this._hideCardSoon();
            return Clutter.EVENT_PROPAGATE;
        });
        card.connect('enter-event', () => {
            if (this._hideTimer) {
                GLib.source_remove(this._hideTimer);
                this._hideTimer = 0;
            }
            if (this._foldTimer) {
                GLib.source_remove(this._foldTimer);
                this._foldTimer = 0;
            }
            return Clutter.EVENT_PROPAGATE;
        });

        // The tail points back at the ring.
        const tail = area(18, 9, cr => {
            cr.moveTo(0, 0);
            cr.lineTo(9, 9);
            cr.lineTo(18, 0);
            cr.closePath();
            source(cr, INK, 0.96);
            cr.fill();
        });
        Main.layoutManager.addTopChrome(card, {trackFullscreen: true});
        Main.layoutManager.addTopChrome(tail, {trackFullscreen: true});
        const monitor = Main.layoutManager.primaryMonitor;
        const [cx] = L.ringCenter(index);
        const place = () => {
            const [, height] = card.get_preferred_height(M.cardWidth);
            const top = this._root.y + L.bodyBox(true).y - M.tailGap - height;
            const x = Math.min(Math.max(this._root.x + cx - M.cardWidth / 2, monitor.x + 8), monitor.x + monitor.width - M.cardWidth - 8);
            card.set_position(Math.round(x), Math.round(top));
            tail.set_position(Math.round(this._root.x + cx - 9), Math.round(top + height - 1));
        };
        place();
        card.connect('notify::height', place);
        card.opacity = fade ? 0 : 255;
        card.ease({opacity: 255, duration: 120, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        this._card = card;
        this._tail = tail;
        this._cardFor = t.id;
        this._cardButton = mark;
    }

    _hideCardSoon() {
        if (this._hideTimer)
            GLib.source_remove(this._hideTimer);
        this._hideTimer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 250, () => {
            this._hideTimer = 0;
            const [x, y] = global.get_pointer();
            const onCard = this._card && inside({x: this._card.x, y: this._card.y, width: this._card.width, height: this._card.height + M.tailGap + 4}, x, y);
            if (!onCard && this._hovered === null)
                this._hideCard();
            return GLib.SOURCE_REMOVE;
        });
    }

    _hideCard() {
        this._card?.destroy();
        this._tail?.destroy();
        this._card = null;
        this._tail = null;
        this._cardFor = null;
    }
}

function nameStyle(L, hovered) {
    return `font-size: ${L.s(M.labelFont)}px; font-weight: 700; color: ${css(hovered ? PAPER : SECONDARY)}; text-align: center;`;
}

function hairline() {
    return new St.Widget({style: `height: 1px; background-color: ${css(PAPER, 0.1)};`, x_expand: true});
}

function capitalize(text) {
    return text.charAt(0).toUpperCase() + text.slice(1);
}

/** How long ago, short: "now", "4 min", "2 h", "3 d". */
function ago(seconds) {
    const minutes = Math.max(0, Math.floor((Date.now() / 1000 - seconds) / 60));
    if (minutes < 1)
        return _('now');
    if (minutes < 60)
        return `${minutes} min`;
    if (minutes < 60 * 24)
        return `${Math.floor(minutes / 60)} h`;
    return `${Math.floor(minutes / 60 / 24)} d`;
}
