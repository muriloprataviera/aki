// SPDX-License-Identifier: GPL-2.0-or-later
// Marking: a layer over the whole screen where a click marks a point and a drag marks
// an area, each with what should change there, for one of your agent sessions. Saving
// and delivering are the core's (`aki mark-save`); this only draws and gathers.

import Clutter from 'gi://Clutter';
import GdkPixbuf from 'gi://GdkPixbuf';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Shell from 'gi://Shell';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {_} from './aki.js';

// Aki's session colours (the Mac app's): earthy, never the pointer's red.
const HUES = ['#6F93BD', '#D9A441', '#8FAE86', '#A587B0', '#C97B5C', '#5FA3A0', '#CF8E98', '#A9A35E', '#CDB98F', '#8C877C'];
const RED = '#FF3B1F';
const DRAG = 4;

/** A session's steady colour (FNV-1a of its id, as on the Mac when it has no number). */
export function hueOf(id) {
    if (!id)
        return '#A39E93';  // (a plain colour: Pango's markup takes no rgba())
    let hash = 0xcbf29ce484222325n;
    for (const byte of new TextEncoder().encode(id))
        hash = BigInt.asUintN(64, (hash ^ BigInt(byte)) * 0x100000001b3n);
    return HUES[Number(hash % BigInt(HUES.length))];
}

function rgba(hex, alpha) {
    const n = parseInt(hex.slice(1), 16);
    return `rgba(${n >> 16}, ${(n >> 8) & 255}, ${n & 255}, ${alpha})`;
}

const STATES = {
    waiting: 'waiting for you', working: 'working', shell: 'running a command', listening: 'listening', idle: 'idle',
};

/** Marks committed and not sent yet: one queue for the whole GNOME session, so a send
 * in flight or a screen lock (GNOME turns the extension off and on) never loses one. */
const queue = [];

export class Marking {
    constructor(aki, settings) {
        this._aki = aki;
        this._settings = settings;
        /** Marks committed (⏎) and not sent yet: they survive closing, until sent. */
        this.queue = queue;
        this._overlay = null;
        this._terminals = [];
        this._listeners = [];
    }

    get isOpen() {
        return this._overlay !== null;
    }

    /** Open, or taking its picture to open: Aki's own things step out of the picture. */
    get busy() {
        return this.isOpen || Boolean(this._opening);
    }

    /** What a test (or a shell's D-Bus caller) can read of the state. */
    state() {
        return {
            open: this.isOpen,
            editing: this._editing ? {kind: this._editing.kind, rect: this._editing.rect, comment: this._entry?.get_text() ?? ''} : null,
            queue: this.queue.map(m => ({kind: m.kind, comment: m.comment, destination: m.destination, number: m.number})),
            destination: this._destination,
            terminals: this._terminals.map(t => ({id: t.id, name: t.name})),
            lastResult: this.lastResult ?? null,
        };
    }

    onChange(callback) {
        this._listeners.push(callback);
    }

    _changed() {
        for (const callback of this._listeners)
            callback(this.state());
    }

    /** Marking opens; `destination`: a session chosen beforehand (a click on its ring). */
    async open(destination = null) {
        if (this.isOpen || this._opening)
            return;
        if (destination) {
            this._destination = destination;
            this._settings.set_string('last-destination', destination);
        }
        this._opening = true;
        this._changed();
        const ticket = this._ticket = (this._ticket ?? 0) + 1;
        try {
            // The screen as it is now, before anything of Aki's covers it: crops come from it.
            const grab = await captureScreen();
            // Closed meanwhile (Esc, or the extension turned off): nothing opens.
            if (ticket !== this._ticket) {
                GLib.unlink(grab.path);
                return;
            }
            this._grab = grab;
            this._windows = windowsNow();
            this._build();
            this._loadTerminals();
        } finally {
            this._opening = false;
            if (!this.isOpen)
                this._changed();
        }
    }

    close() {
        // An opening still taking its picture is called off.
        this._ticket = (this._ticket ?? 0) + 1;
        if (!this._overlay)
            return;
        if (this._modal)
            Main.popModal(this._modal);
        this._modal = null;
        this._overlay.destroy();
        this._overlay = null;
        this._editing = null;
        this._entry = null;
        this._card = null;
        if (this._grab)
            GLib.unlink(this._grab.path);
        this._grab = null;
        this._changed();
    }

    async _loadTerminals() {
        try {
            this._terminals = await this._aki.terminals();
        } catch (e) {
            this._terminals = [];
        }
        // Newest first; the last chosen stays the default while it's open.
        this._terminals.sort((a, b) => (b.last_used ?? 0) - (a.last_used ?? 0));
        const last = this._settings.get_string('last-destination');
        if (!this._terminals.some(t => t.id === this._destination))
            this._destination = this._terminals.find(t => t.id === last)?.id ?? this._terminals.find(t => t.in_orca)?.id ?? this._terminals[0]?.id ?? null;
        if (this._editing && !this._editing.destination)
            this._editing.destination = this._destination;
        this._adoptOrphans();
        this._refresh();
    }

    /** Queued marks whose session closed go where you're sending now (Tab picks it). */
    _adoptOrphans() {
        if (!this._terminals.length || !this._destination)
            return;
        for (const mark of this.queue) {
            if (!this._terminals.some(t => t.id === mark.destination)) {
                mark.destination = this._destination;
                // Rescued: it keeps following your choice (Tab) until it's sent.
                mark.rescued = true;
            }
        }
    }

    _terminal(id) {
        return this._terminals.find(t => t.id === id) ?? null;
    }

    // MARK: Drawing

    _build() {
        this._overlay = new St.Widget({
            reactive: true, can_focus: true, track_hover: true,
            x: 0, y: 0, width: global.stage.width, height: global.stage.height,
            style_class: 'aki-overlay',
        });
        this._marks = new St.Widget({x: 0, y: 0, width: global.stage.width, height: global.stage.height});
        // The screen as it was when marking opened, held still under the marks: what you
        // mark is what the crop shows (as the Mac's "freeze the screen").
        const frozen = new St.Widget({
            x: 0, y: 0, width: global.stage.width, height: global.stage.height,
            style: `background-image: url("file://${this._grab.path}"); background-size: contain;`,  // (fits the widget: CSS px would be scaled again on a HiDPI screen)
        });
        this._overlay.add_child(frozen);
        this._hover = new St.Widget({style_class: 'aki-hover', visible: false});
        this._hoverLabel = new St.Label({style_class: 'aki-hover-label', visible: false});
        this._rubber = new St.Widget({style_class: 'aki-rubber', visible: false});
        this._bar = this._makeBar();
        for (const actor of [this._hover, this._hoverLabel, this._marks, this._rubber, this._bar])
            this._overlay.add_child(actor);
        Main.layoutManager.addTopChrome(this._overlay);
        this._modal = Main.pushModal(this._overlay);
        this._overlay.grab_key_focus();
        this._overlay.connect('button-press-event', (_a, event) => this._press(event));
        this._overlay.connect('motion-event', (_a, event) => this._motion(event));
        this._overlay.connect('button-release-event', (_a, event) => this._release(event));
        this._overlay.connect('key-press-event', (_a, event) => this._key(event));
        this._refresh();
    }

    _makeBar() {
        const bar = new St.BoxLayout({style_class: 'aki-bar'});
        this._barSession = new St.Label({style_class: 'aki-bar-session', y_align: Clutter.ActorAlign.CENTER});
        bar.add_child(this._barSession);
        for (const [key, label] of [['Tab', _('Next session')], ['⏎', _('Keep marking')], ['Ctrl ⏎', _('Send now')], ['Esc', _('Leave')]])
            bar.add_child(keyChip(key, label));
        return bar;
    }

    /** Redraws what depends on the state: the marks, the bar, the card. */
    _refresh() {
        if (!this._overlay)
            return;
        this._marks.destroy_all_children();
        const shown = [...this.queue, ...(this._editing ? [this._editing] : [])];
        for (const mark of shown)
            this._marks.add_child(markActor(mark, mark === this._editing));
        const terminal = this._terminal(this._editing?.destination ?? this._destination);
        const hue = hueOf(terminal?.id);
        const count = this.queue.length;
        this._barSession.clutter_text.set_markup(
            `<span foreground="${hue}">●</span>  <b>${escape(terminal ? `${terminal.agent_name} · ${terminal.name}` : _('No destination'))}</b>` +
            (count ? `   ${escape(_('Queue'))} ${count}` : ''));
        const monitor = Main.layoutManager.primaryMonitor;
        const [, width] = this._bar.get_preferred_width(-1);
        this._bar.set_position(Math.round(monitor.x + (monitor.width - width) / 2), monitor.y + monitor.height - 72);
        if (this._editing)
            this._showCard();
        this._changed();
    }

    _showCard() {
        const mark = this._editing;
        const terminal = this._terminal(mark.destination);
        const hue = hueOf(terminal?.id);
        if (!this._card) {
            this._card = new St.BoxLayout({style_class: 'aki-card', vertical: true, reactive: true});
            this._cardHead = new St.Label({style_class: 'aki-card-head'});
            this._entry = new St.Entry({style_class: 'aki-entry', hint_text: _('What should change here?'), can_focus: true});
            this._entry.clutter_text.set_single_line_mode(false);
            this._entry.clutter_text.set_activatable(false);
            this._entry.clutter_text.connect('key-press-event', (_a, event) => this._key(event));
            this._entry.clutter_text.connect('text-changed', () => this._changed());
            this._card.add_child(this._cardHead);
            this._card.add_child(this._entry);
            this._overlay.add_child(this._card);
            this._entry.set_text(mark.comment ?? '');
            this._entry.grab_key_focus();
        }
        this._card.set_style(`border-color: ${rgba(hue.startsWith('#') ? hue : '#ffffff', 0.6)};`);
        const state = terminal ? _(STATES[terminal.state] ?? 'idle') : '';
        this._cardHead.clutter_text.set_markup(
            `${escape(_('Send to'))}  <span foreground="${hue}"><b>${escape(terminal?.name ?? _('No destination'))}</b></span>` +
            (terminal ? `  <span foreground="#ffffff80">· ${escape(terminal.agent_name)} · ${escape(state)}</span>` : ''));
        // Beside the mark, on its screen.
        const r = mark.rect;
        const monitor = monitorAt(r.x + r.width / 2, r.y + r.height / 2);
        const width = 380, height = 120;
        let x = r.x + r.width + 14, y = r.y;
        if (x + width > monitor.x + monitor.width)
            x = r.x - width - 14;
        x = Math.max(monitor.x + 8, Math.min(x, monitor.x + monitor.width - width - 8));
        y = Math.max(monitor.y + 8, Math.min(y, monitor.y + monitor.height - height - 90));
        this._card.set_position(Math.round(x), Math.round(y));
        this._card.set_width(width);
    }

    _hideCard() {
        this._card?.destroy();
        this._card = null;
        this._entry = null;
        this._overlay?.grab_key_focus();
    }

    // MARK: Pointer

    _press(event) {
        if (event.get_button() !== 1)
            return Clutter.EVENT_PROPAGATE;
        const [x, y] = event.get_coords();
        if (this._card && inside(this._card, x, y))
            return Clutter.EVENT_PROPAGATE;
        this.pressAt(x, y);
        return Clutter.EVENT_STOP;
    }

    _motion(event) {
        const [x, y] = event.get_coords();
        this.moveTo(x, y);
        return Clutter.EVENT_STOP;
    }

    _release(event) {
        if (event.get_button() !== 1 || !this._pressed)
            return Clutter.EVENT_PROPAGATE;
        const [x, y] = event.get_coords();
        this.releaseAt(x, y);
        return Clutter.EVENT_STOP;
    }

    pressAt(x, y) {
        // A new mark while one is open: the open one goes to the queue if it has words.
        if (this._editing) {
            this._commit(false);
            // Not committed (no session to send it to yet): it stays, the click starts nothing.
            if (this._editing) {
                this._pressed = null;
                return;
            }
        }
        this._pressed = {x, y};
        this._hover.hide();
        this._hoverLabel.hide();
    }

    moveTo(x, y) {
        if (this._pressed) {
            const r = rectBetween(this._pressed, {x, y});
            if (r.width >= DRAG || r.height >= DRAG) {
                this._rubber.set_position(r.x, r.y);
                this._rubber.set_size(r.width, r.height);
                this._rubber.show();
            }
            return;
        }
        if (this._editing)
            return;
        // What the pointer is over: its window, named.
        const w = this._windows.find(w => x >= w.x && y >= w.y && x < w.x + w.width && y < w.y + w.height);
        if (!w) {
            this._hover.hide();
            this._hoverLabel.hide();
            return;
        }
        this._hover.set_position(w.x, w.y);
        this._hover.set_size(w.width, w.height);
        this._hover.show();
        this._hoverLabel.set_text([w.app, w.title].filter(Boolean).join(' · '));
        this._hoverLabel.set_position(w.x + 8, Math.max(w.y - 26, 0));
        this._hoverLabel.show();
    }

    releaseAt(x, y) {
        const start = this._pressed;
        this._pressed = null;
        if (!start)
            return;
        this._rubber.hide();
        const r = rectBetween(start, {x, y});
        const area = r.width >= DRAG || r.height >= DRAG;
        // A drag straight across or down still covers something (a line has no picture).
        if (area) {
            for (const [pos, size] of [['x', 'width'], ['y', 'height']]) {
                if (r[size] < 8) {
                    r[pos] -= (8 - r[size]) / 2;
                    r[size] = 8;
                }
            }
        }
        this._editing = {
            kind: area ? 'area' : 'point',
            rect: area ? r : {x: x - 1, y: y - 1, width: 2, height: 2},
            number: this.queue.length + 1,
            destination: this._destination,
            comment: '',
        };
        this._refresh();
    }

    // MARK: Keys

    _key(event) {
        const symbol = event.get_key_symbol();
        const control = (event.get_state() & Clutter.ModifierType.CONTROL_MASK) !== 0;
        if (symbol === Clutter.KEY_Escape) {
            this.escape();
            return Clutter.EVENT_STOP;
        }
        if (symbol === Clutter.KEY_Tab || symbol === Clutter.KEY_ISO_Left_Tab) {
            this.nextSession(symbol === Clutter.KEY_ISO_Left_Tab ? -1 : 1);
            return Clutter.EVENT_STOP;
        }
        if (symbol === Clutter.KEY_Return || symbol === Clutter.KEY_KP_Enter) {
            if ((event.get_state() & Clutter.ModifierType.SHIFT_MASK) !== 0)
                return Clutter.EVENT_PROPAGATE; // a line break in the comment
            if (control)
                this.sendAll();
            else
                this._commit(true);
            return Clutter.EVENT_STOP;
        }
        return Clutter.EVENT_PROPAGATE;
    }

    escape() {
        if (this._editing) {
            this._editing = null;
            this._hideCard();
            this._refresh();
        } else {
            this.close();
        }
    }

    nextSession(step = 1) {
        if (!this._terminals.length)
            return;
        const current = this._editing?.destination ?? this._destination;
        const i = this._terminals.findIndex(t => t.id === current);
        const next = this._terminals[(i + step + this._terminals.length) % this._terminals.length].id;
        const orphans = this.queue.filter(m => m.rescued || !this._terminals.some(t => t.id === m.destination));
        this._destination = next;
        if (this._editing)
            this._editing.destination = next;
        // (Marks queued for a session that closed follow the choice too.)
        for (const mark of orphans) {
            mark.destination = next;
            mark.rescued = true;
        }
        this._refresh();
    }

    type(text) {
        this._entry?.set_text(text);
    }

    /** The mark being written goes to the queue (with its crop, taken now). */
    _commit(keepMarking) {
        const mark = this._editing;
        if (!mark)
            return;
        // No session to send it to yet (still loading, or none open): kept as it is.
        if (!mark.destination) {
            Main.notify('Aki', _('No agents running'));
            return;
        }
        // Its picture first: one that can't be written keeps the mark open (never sent without it).
        const crop = cropMark(this._grab, mark);
        if (this._grab && !crop) {
            Main.notify('Aki', _("Couldn't save the picture. Try again."));
            return;
        }
        mark.comment = this._entry?.get_text().trim() ?? '';
        this._editing = null;
        this._hideCard();
        if (mark.destination) {
            mark.crop = crop;
            mark.app = this._windows.find(w => {
                const cx = mark.rect.x + mark.rect.width / 2, cy = mark.rect.y + mark.rect.height / 2;
                return cx >= w.x && cy >= w.y && cx < w.x + w.width && cy < w.y + w.height;
            }) ?? null;
            this.queue.push(mark);
        }
        if (keepMarking)
            this._refresh();
    }

    /** The mark being written and the whole queue go to their sessions. */
    async sendAll() {
        if (this._editing) {
            this._commit(false);
            // Not committed (no session to send it to yet): it stays open, nothing goes.
            if (this._editing)
                return;
        }
        const marks = this.queue.splice(0);
        this.close();
        if (!marks.length)
            return;
        this._settings.set_string('last-destination', marks[marks.length - 1].destination);
        const requests = marks.map(m => ({
            comment: m.comment, kind: m.kind, number: m.number, destination: m.destination,
            rect: {x: m.rect.x, y: m.rect.y, width: m.rect.width, height: m.rect.height, screen: monitorIndexAt(m.rect.x, m.rect.y)},
            app: m.app ? {name: m.app.app, id: m.app.appId, window: m.app.title} : null,
            crop: m.crop ?? null,
        }));
        try {
            // With the bar on, it sends them after the wait (its countdown); else at once.
            const later = !!this.deliverLater;
            this.lastResult = await this._aki.saveMarks(requests, {deliver: !later});
            const reached = this.lastResult.delivered?.length ?? 0;
            const names = (this.lastResult.sessions ?? []).map(id => this._terminal(id)?.name).filter(Boolean).join(', ');
            // Marks whose session closed weren't saved: back in the queue, never lost.
            const failed = (this.lastResult.failed ?? []).map(i => marks[i]).filter(Boolean);
            if (failed.length) {
                this.queue.unshift(...failed);
                Main.notify('Aki', _('This session closed. Choose another destination.'));
            } else if (later) {
                // How the send goes shows on the bar (as on the Mac).
                this.deliverLater(this.lastResult.sessions ?? []);
            } else if ((this.lastResult.sessions ?? []).some(id => !(this.lastResult.delivered ?? []).includes(id) && !(this.lastResult.held ?? []).includes(id))) {
                // Saved, not typed yet: Aki tries again in a moment.
                Main.notify('Aki', `${_("Couldn't find its tab")}${names ? ` · ${names}` : ''}`);
            } else if (this.lastResult.held?.length) {
                Main.notify('Aki', `${_("It's asking you something: answer it first")}${names ? ` · ${names}` : ''}`);
            } else {
                Main.notify('Aki', `${reached ? _('Sent to the terminal') : _('Marks sent')}${names ? ` · ${names}` : ''}`);
            }
        } catch (e) {
            this.lastResult = {error: String(e.message ?? e)};
            // Not lost: back in the queue for the next try.
            this.queue.unshift(...marks);
            Main.notify('Aki', `${_('marks saved in the queue')} · ${this.lastResult.error.split('\n')[0]}`);
        }
        this._changed();
    }
}

// MARK: Helpers

function keyChip(key, label) {
    const box = new St.BoxLayout({style_class: 'aki-chip'});
    box.add_child(new St.Label({text: key, style_class: 'aki-key', y_align: Clutter.ActorAlign.CENTER}));
    box.add_child(new St.Label({text: label, style_class: 'aki-chip-label', y_align: Clutter.ActorAlign.CENTER}));
    return box;
}

function markActor(mark, editing) {
    const hue = hueOf(mark.destination);
    const group = new St.Widget();
    if (mark.kind === 'area') {
        const box = new St.Widget({
            x: mark.rect.x, y: mark.rect.y, width: mark.rect.width, height: mark.rect.height,
            style: `background-color: ${rgba(hue.startsWith('#') ? hue : '#ffffff', 0.22)}; border: 1.5px solid ${hue}; border-radius: 3px;`,
        });
        group.add_child(box);
    }
    const badge = new St.Label({
        text: String(mark.number),
        style_class: 'aki-pin',
        style: `background-color: ${mark.kind === 'point' && editing ? RED : hue};`,
    });
    const size = 24;
    badge.set_position(Math.round(mark.kind === 'point' ? mark.rect.x + mark.rect.width / 2 - size / 2 : mark.rect.x - size / 2),
        Math.round(mark.kind === 'point' ? mark.rect.y + mark.rect.height / 2 - size / 2 : mark.rect.y - size / 2));
    group.add_child(badge);
    return group;
}

function rectBetween(a, b) {
    return {x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), width: Math.abs(a.x - b.x), height: Math.abs(a.y - b.y)};
}

function inside(actor, x, y) {
    const [ax, ay] = actor.get_transformed_position();
    const [w, h] = actor.get_transformed_size();
    return x >= ax && y >= ay && x < ax + w && y < ay + h;
}

function monitorIndexAt(x, y) {
    const i = Main.layoutManager.monitors.findIndex(m => x >= m.x && y >= m.y && x < m.x + m.width && y < m.y + m.height);
    return i < 0 ? 0 : i;
}

function monitorAt(x, y) {
    return Main.layoutManager.monitors[monitorIndexAt(x, y)] ?? Main.layoutManager.primaryMonitor;
}

function escape(text) {
    return GLib.markup_escape_text(String(text), -1);
}

/** The visible windows, top first: where each is and what it is. */
function windowsNow() {
    const tracker = Shell.WindowTracker.get_default();
    return global.get_window_actors().filter(a => a.visible && !a.get_meta_window().minimized).reverse().map(a => {
        const w = a.get_meta_window();
        const r = w.get_frame_rect();
        const app = tracker.get_window_app(w);
        return {x: r.x, y: r.y, width: r.width, height: r.height, title: w.get_title() ?? '', pid: w.get_pid(),
            app: app?.get_name() ?? w.get_wm_class() ?? '', appId: app?.get_id() ?? w.get_wm_class() ?? ''};
    });
}

/** Aki's temporary folder: made fresh (private, a name no one can guess) once per
 * GNOME session; the screen pictures and crops live there until the core moves them. */
let tmpFolder = null;

function privateFolder() {
    if (!tmpFolder || !GLib.file_test(tmpFolder, GLib.FileTest.IS_DIR))
        tmpFolder = GLib.dir_make_tmp('aki-XXXXXX');
    return tmpFolder;
}

/** The whole screen now, as a PNG in Aki's temporary folder. */
function captureScreen() {
    const folder = privateFolder();
    const path = GLib.build_filenamev([folder, `screen-${Date.now()}.png`]);
    const stream = Gio.File.new_for_path(path).replace(null, false, Gio.FileCreateFlags.PRIVATE, null);
    const shot = new Shell.Screenshot();
    return new Promise((resolve, reject) => {
        shot.screenshot(false, stream, (s, result) => {
            try {
                s.screenshot_finish(result);
                stream.close(null);
                const pixbuf = GdkPixbuf.Pixbuf.new_from_file(path);
                // Pixels per point (a scaled screen gives more pixels than the stage has points).
                resolve({path, pixbuf, scale: pixbuf.get_width() / global.stage.width});
            } catch (e) {
                reject(e);
            }
        });
    });
}

/** The mark's crop as a small JPEG (at most 1200 px, 70%), as on the Mac: an area as
 *  drawn, a point with its surroundings. Its path, or null. */
function cropMark(grab, mark) {
    if (!grab)
        return null;
    const r = mark.kind === 'point'
        ? {x: mark.rect.x + mark.rect.width / 2 - 220, y: mark.rect.y + mark.rect.height / 2 - 150, width: 440, height: 300}
        : mark.rect;
    const w = grab.pixbuf.get_width(), h = grab.pixbuf.get_height();
    const x0 = Math.max(0, Math.round(r.x * grab.scale)), y0 = Math.max(0, Math.round(r.y * grab.scale));
    const x1 = Math.min(w, Math.round((r.x + r.width) * grab.scale)), y1 = Math.min(h, Math.round((r.y + r.height) * grab.scale));
    if (x1 - x0 < 1 || y1 - y0 < 1)
        return null;
    let crop = grab.pixbuf.new_subpixbuf(x0, y0, x1 - x0, y1 - y0);
    const factor = Math.min(1, 1200 / Math.max(crop.get_width(), crop.get_height()));
    if (factor < 1)
        crop = crop.scale_simple(Math.round(crop.get_width() * factor), Math.round(crop.get_height() * factor), GdkPixbuf.InterpType.BILINEAR);
    // JPEG has no transparency (and GNOME's encoder refuses it): flattened on white.
    if (crop.get_has_alpha()) {
        const flat = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, false, 8, crop.get_width(), crop.get_height());
        flat.fill(0xffffffff);
        crop.composite(flat, 0, 0, crop.get_width(), crop.get_height(), 0, 0, 1, 1, GdkPixbuf.InterpType.NEAREST, 255);
        crop = flat;
    }
    const path = grab.path.replace(/screen-\d+\.png$/, `crop-${Date.now()}-${mark.number}.jpg`);
    try {
        crop.savev(path, 'jpeg', ['quality'], ['70']);
        return path;
    } catch (e) {
        return null;
    }
}
