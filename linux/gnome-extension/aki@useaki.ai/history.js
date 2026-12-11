// SPDX-License-Identifier: GPL-2.0-or-later
// Aki's History window on Linux (the Mac's HistoryView), in GTK and libadwaita.
// What it shows comes whole from the core (`aki history feed`, `aki history sessions`);
// what it does goes back through `aki history do`. This file only lays it out.
//
//   gjs -m history.js --aki <path> [--session <id> | --sessions]
// A second run hands its arguments to the window already open.

import Adw from 'gi://Adw?version=1';
import Gdk from 'gi://Gdk?version=4.0';
import Gio from 'gi://Gio';
import GdkPixbuf from 'gi://GdkPixbuf';
import GLib from 'gi://GLib';
import Gtk from 'gi://Gtk?version=4.0';
import Pango from 'gi://Pango';

import {agentGlyph, appIcon, compactButton, icon, iconButton, label, rgba, run} from './ui.js';

const APP_ID = 'ai.useaki.Aki.History';

let TEXTS = {};
let MARK_KEYS = '';
let HISTORY_KEYS = '';
const _ = s => TEXTS[s] ?? s;

const CSS = `
window.aki-history, window.aki-history headerbar { background: rgb(15, 15, 15); }
window.aki-history headerbar { box-shadow: none; min-height: 40px; }
.aki-title { font-weight: 700; font-size: 13px; }
.aki-tabs { background: alpha(white, 0.08); border-radius: 99px; padding: 2px; }
.aki-tabs button { border-radius: 99px; padding: 0 9px; min-height: 21px; font-size: 11px; font-weight: 500; color: alpha(white, 0.65); background: transparent; transition: background 150ms ease-out, color 150ms ease-out; }
.aki-tabs button:checked { background: white; color: black; font-weight: 700; }
.aki-pill { border-radius: 99px; padding: 0 7px; min-height: 20px; font-size: 10.5px; font-weight: 500; color: alpha(white, 0.6); background: transparent; transition: transform 200ms ease-out, filter 200ms ease-out; }
.aki-pill:hover, .aki-act:hover, .aki-compact:hover, .aki-session:hover { transform: scale(1.07); filter: brightness(1.15); }
.aki-pill.on { background: white; color: black; font-weight: 700; }
.aki-search { min-height: 26px; font-size: 11.5px; border-radius: 8px; background: alpha(white, 0.07); }
.aki-chip { border-radius: 99px; background: alpha(white, 0.07); }
.aki-chip:hover { background: alpha(white, 0.13); }
.aki-chip.on { background: white; padding-right: 4px; }
menubutton.aki-filter > button { min-height: 26px; padding: 0 9px; border-radius: 99px; font-size: 11px; font-weight: 500; color: alpha(white, 0.85); background: transparent; }
.aki-chip.on menubutton.aki-filter > button { color: black; font-weight: 600; padding-right: 4px; }
menubutton.aki-act > button { min-width: 20px; min-height: 20px; padding: 0; border-radius: 99px; background: alpha(white, 0.14); color: white; }
.aki-filter-clear { min-width: 16px; min-height: 16px; padding: 0; border-radius: 99px; background: alpha(black, 0.08); color: alpha(black, 0.6); }
.aki-filter-clear:hover { background: alpha(black, 0.75); color: white; }
.aki-day { font-size: 9px; font-weight: 700; letter-spacing: 0.6px; color: alpha(white, 0.4); padding: 4px 12px 2px 12px; background: rgb(15, 15, 15); }
.aki-day-stuck { box-shadow: 0 1px 0 alpha(white, 0.06); }
.aki-row { border-radius: 8px; padding: 6px 7px; margin: 2px 24px 2px 12px; border: 1px solid transparent; background: transparent; transition: background 100ms ease-out, border-color 100ms ease-out; }
.aki-row:hover { background: alpha(white, 0.11); border-color: alpha(white, 0.14); }
.aki-row.ticked { background: alpha(white, 0.07); border-color: alpha(white, 0.1); }
.aki-number { border-radius: 99px; min-width: 15px; min-height: 15px; font-weight: 800; font-size: 8.5px; color: black; }
.aki-comment { font-size: 11.5px; font-weight: 500; color: alpha(white, 0.92); }
.aki-identity { font-size: 9.5px; font-weight: 500; color: alpha(white, 0.85); }
.aki-details { font-size: 9.5px; color: alpha(white, 0.5); }
.aki-done .aki-comment { color: alpha(white, 0.45); text-decoration: line-through; text-decoration-color: alpha(white, 0.35); }
checkbutton.aki-tick { padding: 0; margin: 0; min-height: 0; }
checkbutton.aki-tick check { margin: 0; padding: 0; min-width: 12px; min-height: 12px; border-radius: 4px; border: 1.5px solid alpha(white, 0.7); background: transparent; box-shadow: none; -gtk-icon-size: 11px; }
checkbutton.aki-tick:hover check { border-color: alpha(white, 0.9); }
checkbutton.aki-tick check:checked { background: rgb(255, 59, 31); border-color: rgb(255, 59, 31); color: white; }
.aki-done .aki-identity { color: alpha(white, 0.65); }
.aki-dot { min-width: 6px; min-height: 6px; border-radius: 99px; background: alpha(white, 0.7); margin-right: 3px; }
.aki-dim { color: alpha(white, 0.55); font-size: 11px; }
.aki-footer { padding: 6px 14px 12px 14px; }
.aki-footer-left { font-size: 9px; font-weight: 500; color: alpha(white, 0.4); }
.aki-footer-right { font-size: 9.5px; font-weight: 500; color: alpha(white, 0.55); font-feature-settings: "tnum"; }
.aki-pickbar { margin: 4px 12px 12px 12px; padding: 6px 10px; border-radius: 9px; background: alpha(white, 0.08); border: 1px solid alpha(white, 0.14); }
.aki-pickbar > * { margin-right: 8px; }
.aki-pickbar > *:last-child { margin-right: 0; }
.aki-pick-count { font-size: 11px; font-weight: 700; color: white; font-feature-settings: "tnum"; }
.aki-compact { min-height: 22px; padding: 3px 9px; border-radius: 99px; font-size: 11px; font-weight: 600; color: white; background: alpha(white, 0.08); border: 1px solid alpha(white, 0.09); transition: transform 200ms ease-out, filter 200ms ease-out, border-color 150ms; }
.aki-compact:hover { background: alpha(white, 0.14); border-color: alpha(white, 0.16); }
.aki-compact:active { transform: scale(0.97); }
menubutton.aki-pick-send > button { min-height: 22px; padding: 0 6px; font-size: 11px; font-weight: 600; color: white; background: transparent; }
.aki-actions { background: rgb(43, 43, 43); border-radius: 8px; padding: 4px 6px 4px 10px; box-shadow: -2px 0 6px alpha(black, 0.35); }
.aki-act { min-width: 20px; min-height: 20px; padding: 0; border-radius: 99px; background: alpha(white, 0.14); color: white; transition: transform 200ms ease-out, filter 200ms ease-out; }
.aki-actions, .aki-state { transition: opacity 100ms ease-out; }
.aki-act:hover { background: alpha(white, 0.24); }
.aki-badge { min-width: 20px; min-height: 20px; padding: 0; background: transparent; }
.aki-session { border-radius: 8px; padding: 6px 8px; margin: 2px 12px; background: alpha(white, 0.04); }
.aki-session { transition: transform 200ms ease-out, filter 200ms ease-out; }
.aki-session-title { font-size: 12px; font-weight: 600; color: white; }
.aki-session-sub { font-size: 10px; color: alpha(white, 0.5); }
.aki-session-glyph { color: alpha(white, 0.8); }
.aki-open, .aki-resume { border-radius: 99px; padding: 0 7px; min-height: 18px; font-size: 10px; font-weight: 700; }
.aki-open { background: alpha(rgb(52, 199, 89), 0.85); color: black; }
.aki-resume { background: alpha(white, 0.1); color: alpha(white, 0.8); }
.aki-notice { font-size: 10.5px; color: alpha(white, 0.7); padding: 0 14px 4px 14px; }
.aki-span { font-size: 10.5px; font-weight: 500; color: alpha(white, 0.5); }
.aki-red { color: rgb(255, 59, 31); }
.aki-green { color: alpha(rgb(52, 199, 89), 0.85); }
.aki-orange { color: rgb(255, 149, 0); }
popover.aki-menu button { font-weight: 400; font-size: 13px; padding: 4px 10px; min-height: 24px; }
popover.aki-menu button label { font-weight: 400; }
.aki-empty { color: alpha(white, 0.45); font-size: 11px; padding: 40px; }
.aki-header-left > * { margin-right: 6px; }
`;

function parseArgs(argv) {
    const out = {aki: null, session: null, sessions: false, markKeys: '', historyKeys: '', toggle: false};
    for (let i = 0; i < argv.length; i++) {
        if (argv[i] === '--aki')
            out.aki = argv[++i];
        else if (argv[i] === '--session')
            out.session = argv[++i];
        else if (argv[i] === '--mark-keys')
            out.markKeys = argv[++i];
        else if (argv[i] === '--history-keys')
            out.historyKeys = argv[++i];
        else if (argv[i] === '--sessions')
            out.sessions = true;
        else if (argv[i] === '--toggle')
            out.toggle = true;
        else if (argv[i] === '--quit')
            out.quit = true;
    }
    return out;
}

/** A mark's picture, 34 × 24 with round corners, cut to fill (dimmed when done). */
const PICTURES = new Map();
function thumbnail(path, done) {
    // Read once, small (68 × 48, twice the drawn size): the list redraws without reading again.
    let pixbuf = PICTURES.get(path);
    if (pixbuf === undefined) {
        try {
            pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, 136, 96, true);
        } catch (e) {
            pixbuf = null;
        }
        PICTURES.set(path, pixbuf);
    }
    if (!pixbuf)
        return null;
    const [w, h] = [34, 24];
    const area = new Gtk.DrawingArea({content_width: w, content_height: h, valign: Gtk.Align.CENTER, opacity: done ? 0.5 : 1});
    area.set_draw_func((a, cr) => {
        const scale = Math.max(w / pixbuf.width, h / pixbuf.height);
        const r = 4;
        cr.newSubPath();
        cr.arc(w - r, r, r, -Math.PI / 2, 0);
        cr.arc(w - r, h - r, r, 0, Math.PI / 2);
        cr.arc(r, h - r, r, Math.PI / 2, Math.PI);
        cr.arc(r, r, r, Math.PI, 1.5 * Math.PI);
        cr.closePath();
        cr.clip();
        cr.translate((w - pixbuf.width * scale) / 2, (h - pixbuf.height * scale) / 2);
        cr.scale(scale, scale);
        Gdk.cairo_set_source_pixbuf(cr, pixbuf, 0, 0);
        cr.paint();
    });
    return area;
}

class HistoryWindow {
    constructor(app, aki) {
        this.app = app;
        this.aki = aki;
        this.feed = null;
        this.sessionsFeed = null;
        this.tab = 'marks';
        this.show = 'all';
        this.filters = {agent: null, app: null, project: null, session: null};
        this.query = '';
        this.sessionQuery = '';
        this.ticked = new Set();
        this.notice = '';

        this.window = new Adw.ApplicationWindow({application: app, default_width: 600, default_height: 620, title: _('History')});
        this.window.add_css_class('aki-history');
        this.window.set_size_request(480, 380);
        // Esc and Ctrl+W close it, as on the Mac.
        const keys = new Gtk.EventControllerKey();
        keys.connect('key-pressed', (c, key, code, state) => {
            if (key === Gdk.KEY_Escape || (key === Gdk.KEY_w && (state & Gdk.ModifierType.CONTROL_MASK))) {
                this.window.close();
                return true;
            }
            return false;
        });
        // Before the search field (which keeps Esc for itself).
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        this.window.add_controller(keys);

        const root = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
        this.window.set_content(root);
        root.append(this._header());
        this.stack = new Gtk.Stack({vexpand: true});
        this.stack.add_named(this._marksPage(), 'marks');
        this.stack.add_named(this._sessionsPage(), 'sessions');
        root.append(this.stack);
        // Closed, it only hides (as the Mac's panel): open again, it's there at once at the
        // size it had; its feed rests while it's hidden.
        this.window.connect('close-request', () => {
            this.window.visible = false;
            this.proc?.force_exit();
            this.proc = null;
            return true;
        });
        // The sessions tab, every 30 s while it shows.
        GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 30, () => {
            if (this.tab === 'sessions' && this.window.visible)
                this._loadSessions();
            return GLib.SOURCE_CONTINUE;
        });
    }

    // MARK: Header (both tabs)

    _header() {
        const bar = new Adw.HeaderBar({show_title: false});
        const left = new Gtk.Box({spacing: 0});
        left.add_css_class('aki-header-left');
        left.append(icon('history', 11, ['aki-red']));
        left.append(label(_('History'), ['aki-title']));
        const tabs = new Gtk.Box({spacing: 2});
        tabs.add_css_class('aki-tabs');
        this.tabButtons = {};
        let group = null;
        for (const [key, title] of [['marks', _('Marks')], ['sessions', _('Sessions')]]) {
            const b = new Gtk.ToggleButton({label: title, has_frame: false, group});
            group ??= b;
            b.connect('toggled', () => b.active && this._setTab(key));
            this.tabButtons[key] = b;
            tabs.append(b);
        }
        left.append(tabs);
        bar.pack_start(left);
        // At the right: the marks' three pills, or the Sessions tab's span.
        this.right = new Gtk.Stack({hhomogeneous: false, interpolate_size: false, halign: Gtk.Align.END});
        const pills = new Gtk.Box({spacing: 4});
        this.showPills = {};
        for (const [key, title] of [['pending', _('Pending')], ['resolved', _('Done marks')], ['all', _('All')]]) {
            const b = new Gtk.Button({has_frame: false});
            b.add_css_class('aki-pill');
            b.connect('clicked', () => {
                this.show = key;
                this._render();
            });
            this.showPills[key] = {button: b, title};
            pills.append(b);
        }
        this.right.add_named(pills, 'marks');
        this.right.add_named(label(_('Last 7 days'), ['aki-span']), 'sessions');
        bar.pack_end(this.right);
        return bar;
    }

    _setTab(tab) {
        this.tab = tab;
        this.tabButtons[tab].active = true;
        this.stack.visible_child_name = tab;
        this.right.visible_child_name = tab;
        if (tab === 'sessions')
            this._loadSessions();
    }

    /** Opened (again) for a session, the sessions tab, or everything. */
    open(args) {
        // The shortcut again, the window in front: it closes (as ⇧⌘H on the Mac).
        if (args.toggle && this.window.visible) {
            this.window.close();
            return;
        }
        if (args.sessions) {
            this._setTab('sessions');
        } else {
            this._setTab('marks');
            this.filters.session = args.session ?? null;
            this._render();
        }
        if (!this.proc)
            this._watch();
        this.window.present();
    }

    // MARK: Marks

    _marksPage() {
        const page = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
        const tools = new Gtk.Box({spacing: 6, margin_start: 12, margin_end: 12, margin_top: 6, margin_bottom: 6});
        this.search = new Gtk.SearchEntry({placeholder_text: _('Search marks'), width_request: 220, hexpand: false});
        this.search.add_css_class('aki-search');
        this.search.connect('search-changed', () => {
            this.query = this.search.text.trim().toLowerCase();
            this._render();
        });
        tools.append(this.search);
        this.filterBox = new Gtk.Box({spacing: 4});
        tools.append(this.filterBox);
        page.append(tools);
        const scroll = new Gtk.ScrolledWindow({vexpand: true, hscrollbar_policy: Gtk.PolicyType.NEVER});
        this.scroll = scroll;
        this.list = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
        scroll.set_child(this.list);
        // The pinned day over the list's top.
        const over = new Gtk.Overlay({vexpand: true});
        over.set_child(scroll);
        this.stuck = label('', ['aki-day', 'aki-day-stuck'], {valign: Gtk.Align.START, hexpand: true, visible: false, can_target: false});
        over.add_overlay(this.stuck);
        scroll.vadjustment.connect('value-changed', () => this._stickDay());
        page.append(over);
        this.bottom = new Gtk.Box({spacing: 8});
        this.bottom.add_css_class('aki-footer');
        page.append(this.bottom);
        return page;
    }

    _filterMenu(kind, symbol, allTitle, options) {
        const chosen = this.filters[kind];
        const current = options.find(o => o.key === chosen);
        const box = new Gtk.Box({spacing: 0, valign: Gtk.Align.CENTER});
        box.add_css_class('aki-chip');
        const menu = new Gtk.MenuButton({has_frame: false, always_show_arrow: false});
        menu.add_css_class('aki-filter');
        if (chosen)
            box.add_css_class('on');
        const inner = new Gtk.Box({spacing: 5});
        // The chosen AI's own mark, else the filter's icon.
        if (kind === 'agent' && chosen)
            inner.append(agentGlyph(chosen, 11));
        else
            inner.append(icon(symbol, 10));
        let title = current ? current.short ?? current.title : allTitle;
        if (title.length > 20)
            title = `${title.slice(0, 19)}…`;
        inner.append(new Gtk.Label({label: title}));
        const chevron = new Gtk.Image({icon_name: 'pan-down-symbolic', pixel_size: 7, opacity: 0.6});
        inner.append(chevron);
        menu.set_child(inner);
        const pop = new Gtk.Popover();
        pop.add_css_class('aki-menu');
        const items = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 2, margin_top: 4, margin_bottom: 4});
        const add = (text, key) => {
            const b = new Gtk.Button({label: text, has_frame: false});
            b.get_child().xalign = 0;
            b.connect('clicked', () => {
                pop.popdown();
                this.filters[kind] = key;
                this._render();
            });
            items.append(b);
        };
        add(allTitle, null);
        items.append(new Gtk.Separator());
        for (const o of options)
            add(kind === 'session' ? o.title : `${o.title}  ·  ${o.count}`, o.key);
        pop.set_child(items);
        menu.set_popover(pop);
        box.append(menu);
        if (chosen) {
            const clear = iconButton('window-close-symbolic', _('Clear'), () => {
                this.filters[kind] = null;
                this._render();
            });
            clear.remove_css_class('aki-act');
            clear.add_css_class('aki-filter-clear');
            clear.valign = Gtk.Align.CENTER;
            box.append(clear);
        }
        return box;
    }

    _shown() {
        const f = this.feed;
        if (!f)
            return [];
        return f.marks.filter(m =>
            (this.show === 'all' || (this.show === 'pending' ? !m.done : m.done)) &&
            (!this.filters.agent || m.agent === this.filters.agent) &&
            (!this.filters.app || m.app === this.filters.app) &&
            (!this.filters.project || m.worktree === this.filters.project) &&
            (!this.filters.session || m.session === this.filters.session) &&
            (!this.query || m.search.includes(this.query)));
    }

    _render() {
        const f = this.feed;
        for (const [key, {button, title}] of Object.entries(this.showPills)) {
            button.label = `${title} ${f?.counts?.[key] ?? 0}`;
            if (this.show === key)
                button.add_css_class('on');
            else
                button.remove_css_class('on');
        }
        let child;
        // The filters only when what they offer changed (an open one stays open).
        const filterKey = JSON.stringify([f?.agents, f?.apps, f?.projects, f?.sessions, this.filters]);
        if (filterKey !== this._filterKey) {
            this._filterKey = filterKey;
            while ((child = this.filterBox.get_first_child()))
                this.filterBox.remove(child);
            if (f) {
                this.filterBox.append(this._filterMenu('agent', 'sparkle', _('All AIs'), f.agents));
                this.filterBox.append(this._filterMenu('app', 'window-new-symbolic', _('All apps'), f.apps));
                this.filterBox.append(this._filterMenu('project', 'folder-symbolic', _('All projects'), f.projects));
                this.filterBox.append(this._filterMenu('session', 'utilities-terminal-symbolic', _('All sessions'), f.sessions));
            }
        }
        const shown = this._shown();
        // What the list should hold, each line with a key and what it shows: only lines that
        // changed are made again (the one under the pointer, its menu open, stays as it is).
        const wanted = [];
        if (!shown.length)
            wanted.push({key: 'empty', sig: MARK_KEYS, make: () => label(_('Nothing here yet. Mark with {mark}.').replace('{mark}', MARK_KEYS), ['aki-empty'],
                {xalign: 0.5, wrap: true, vexpand: true, valign: Gtk.Align.CENTER})});
        let day = null;
        // (A row's send-to menu lists the open sessions: made again when they change.)
        const targets = JSON.stringify(this.feed?.targets ?? []);
        for (const m of shown) {
            if (m.day !== day) {
                day = m.day;
                const title = m.dayTitle.toUpperCase();
                wanted.push({key: `day:${m.day}`, sig: title, day: title, make: () => label(title, ['aki-day'])});
            }
            wanted.push({key: m.id, sig: JSON.stringify([m, this.ticked.has(m.id), this.ticked.size > 0, targets]), make: () => this._row(m, shown)});
        }
        const had = new Map((this._lines ?? []).map(l => [l.key, l]));
        const lines = wanted.map(w => {
            const old = had.get(w.key);
            return old && old.sig === w.sig ? old : {...w, widget: w.make()};
        });
        const same = lines.length === (this._lines?.length ?? -1) && lines.every((l, i) => l === this._lines[i]);
        if (!same) {
            const keep = new Set(lines.map(l => l.widget));
            for (const l of this._lines ?? [])
                if (!keep.has(l.widget))
                    this.list.remove(l.widget);
            // In order: each after the one before it (a widget already there just moves).
            let before = null;
            for (const l of lines) {
                if (l.widget.get_parent() !== this.list)
                    this.list.insert_child_after(l.widget, before);
                else if (l.widget.get_prev_sibling() !== before)
                    this.list.reorder_child_after(l.widget, before);
                before = l.widget;
            }
            this._lines = lines;
        }
        this._shownNow = shown;
        this._stickDay();
        const bottomKey = JSON.stringify([f?.footer, f?.sent, [...this.ticked], shown.map(m => m.id), f?.targets]);
        if (bottomKey !== this._bottomKey) {
            this._bottomKey = bottomKey;
            this._renderBottom(shown);
        }
    }

    /** The day of the lines at the top stays pinned there while the list scrolls (the Mac's). */
    _stickDay() {
        const top = this.scroll.vadjustment.value;
        let title = null;
        for (const l of this._lines ?? []) {
            if (!l.day)
                continue;
            const [ok, , y] = l.widget.translate_coordinates(this.list, 0, 0);
            if (ok && y <= top + 1)
                title = l.day;
            else if (ok)
                break;
        }
        this.stuck.label = title ?? '';
        this.stuck.visible = !!title && top > 0;
    }

    _renderBottom(shown) {
        let child;
        while ((child = this.bottom.get_first_child()))
            this.bottom.remove(child);
        const f = this.feed;
        this.bottom.set_css_classes(['aki-footer']);
        if (!this.ticked.size) {
            this.bottom.append(label(f?.footer || HISTORY_KEYS, ['aki-footer-left'], {hexpand: true}));
            this.bottom.append(label(f?.sent ?? '', ['aki-footer-right']));
            return;
        }
        // Something ticked: what can be done with all of them, in place of the footer.
        this.bottom.set_css_classes(['aki-pickbar']);
        const n = this.ticked.size;
        this.bottom.append(label(`${n} ${_(n === 1 ? 'mark selected' : 'marks selected')}`, ['aki-pick-count']));
        const all = shown.length && shown.every(m => this.ticked.has(m.id));
        this.bottom.append(compactButton(null, _(all ? 'Select none' : 'Select all shown'), null, () => {
            if (all)
                shown.forEach(m => this.ticked.delete(m.id));
            else
                shown.forEach(m => this.ticked.add(m.id));
            this._render();
        }));
        this.bottom.append(new Gtk.Box({hexpand: true}));
        const send = this._sendMenu(_('Send to…'), _('Send the selected marks to one terminal'), [...this.ticked]);
        this.bottom.append(send);
        const marks = f.marks.filter(m => this.ticked.has(m.id));
        if (marks.some(m => !m.done))
            this.bottom.append(compactButton('check', _('Mark as done'), null, () => this._do(['done', ...this.ticked], true)));
        this.bottom.append(compactButton('user-trash-symbolic', _('Delete'), null, () => this._do(['delete', ...this.ticked], true)));
        this.bottom.append(compactButton('window-close-symbolic', null, _('Clear the selection'), () => {
            this.ticked.clear();
            this._render();
        }));
    }

    /** "Send to…": the numbered sessions, a line, then the rest. */
    _sendMenu(title, tooltip, ids, symbol = null, own = null) {
        const menu = new Gtk.MenuButton({tooltip_text: tooltip, valign: Gtk.Align.CENTER});
        if (symbol) {
            menu.set_child(icon(symbol, 10));
            menu.add_css_class('aki-act');
            menu.has_frame = false;
        } else {
            const inner = new Gtk.Box({spacing: 5});
            inner.append(icon('arrow.left.arrow.right', 11));
            inner.append(new Gtk.Label({label: title}));
            menu.set_child(inner);
            menu.has_frame = false;
            menu.add_css_class('aki-pick-send');
        }
        const pop = new Gtk.Popover();
        pop.add_css_class('aki-menu');
        const items = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 2});
        let numbered = true;
        for (const t of this.feed?.targets ?? []) {
            // (Not the session it's already in.)
            if (own && t.id === own)
                continue;
            if (numbered && !t.numbered) {
                items.append(new Gtk.Separator());
                numbered = false;
            }
            const b = new Gtk.Button({label: t.title, has_frame: false});
            b.get_child().xalign = 0;
            b.get_child().ellipsize = Pango.EllipsizeMode.END;
            b.connect('clicked', () => {
                pop.popdown();
                this._do(['send', t.id, ...ids], true);
            });
            items.append(b);
        }
        pop.set_child(items);
        menu.set_popover(pop);
        return menu;
    }

    _row(m, shown) {
        const row = new Gtk.Box({spacing: 8});
        row.add_css_class('aki-row');
        if (m.done)
            row.add_css_class('aki-done');
        if (this.ticked.has(m.id))
            row.add_css_class('ticked');
        const tick = new Gtk.CheckButton({active: this.ticked.has(m.id), tooltip_text: _('Select'), valign: Gtk.Align.CENTER});
        tick.add_css_class('aki-tick');
        // Shift on the box too: the whole range from the last one.
        let shifted = false;
        const press = new Gtk.GestureClick({propagation_phase: Gtk.PropagationPhase.CAPTURE});
        press.connect('pressed', g => (shifted = (g.get_current_event_state() & Gdk.ModifierType.SHIFT_MASK) !== 0));
        tick.add_controller(press);
        tick.connect('toggled', () => {
            if (shifted && this._lastTick) {
                const ids = (this._shownNow ?? shown).map(s => s.id);
                const [a, b] = [ids.indexOf(this._lastTick), ids.indexOf(m.id)].sort((p, q) => p - q);
                if (a >= 0)
                    ids.slice(a, b + 1).forEach(id => (tick.active ? this.ticked.add(id) : this.ticked.delete(id)));
            } else if (tick.active) {
                this.ticked.add(m.id);
            } else {
                this.ticked.delete(m.id);
            }
            shifted = false;
            this._lastTick = m.id;
            this._render();
        });
        row.append(tick);
        const number = label(m.number ? String(m.number) : '·', ['aki-number'], {xalign: 0.5, valign: Gtk.Align.CENTER});
        const css = new Gtk.CssProvider();
        css.load_from_string(`label { background: ${rgba(m.hue)}; opacity: ${m.done ? 0.5 : 1}; }`);
        number.get_style_context().add_provider(css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        row.append(number);
        const thumb = m.image && thumbnail(m.image, m.done);
        if (thumb) {
            thumb.tooltip_text = _('See it bigger');
            thumb.set_cursor_from_name('pointer');
            const click = new Gtk.GestureClick();
            click.connect('released', () => this._zoom(m.image));
            thumb.add_controller(click);
            row.append(thumb);
        }
        const text = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 1, hexpand: true, valign: Gtk.Align.CENTER});
        text.append(label(m.comment, ['aki-comment'], {wrap: true, wrap_mode: Pango.WrapMode.WORD_CHAR, lines: 2,
            ellipsize: Pango.EllipsizeMode.END, max_width_chars: 1, hexpand: true}));
        const who = new Gtk.Box({spacing: 6});
        const identity = new Gtk.Box({spacing: 4});
        if (m.agent)
            identity.append(agentGlyph(m.agent, 12, m.agentName));
        const app = appIcon(m.appIcon, 12);
        if (app)
            identity.append(app);
        if (identity.get_first_child())
            who.append(identity);
        who.append(label(m.sessionName, ['aki-identity'], {ellipsize: Pango.EllipsizeMode.END}));
        if (m.folder)
            who.append(label(`· ${m.folder}`, ['aki-identity'], {opacity: 0.6, ellipsize: Pango.EllipsizeMode.END}));
        text.append(who);
        text.append(label(m.details, ['aki-details'], {ellipsize: Pango.EllipsizeMode.END}));
        row.append(text);
        // At the right: its state; with the pointer on it, what can be done.
        let state;
        if (!m.done && m.canSend && m.sendState) {
            state = this._sendBadge(m);
        } else if (m.done) {
            state = icon('checkmark.circle.fill', 11, ['aki-green']);
            state.tooltip_text = _('Done marks');
        } else {
            state = new Gtk.Box({tooltip_text: _('Pending'), valign: Gtk.Align.CENTER, halign: Gtk.Align.END});
            state.add_css_class('aki-dot');
        }
        state.halign = Gtk.Align.END;
        state.valign = Gtk.Align.CENTER;
        row.append(state);
        // With the pointer on it, what can be done, over the row's end (as on the Mac): always
        // there, only see-through when away, so a menu opened from it stays open.
        const actions = new Gtk.Box({spacing: 3, halign: Gtk.Align.END, valign: Gtk.Align.CENTER, margin_end: 6,
            opacity: 0, can_target: false});
        actions.add_css_class('aki-actions');
        actions.append(this._sendMenu('', _(m.done || m.delivered ? 'Send to another terminal' : 'Move to another terminal'), [m.id],
            'arrow.left.arrow.right', m.terminal ?? m.session));
        if (!m.done && m.terminal && m.canSend)
            actions.append(m.sendState ? this._sendBadge(m)
                : iconButton('send', _('Send to the terminal now'), () => this._do(['resend', m.terminal], false)));
        if (!m.done)
            actions.append(iconButton('checkmark', _('Mark as done'), () => this._do(['done', m.id], false)));
        actions.append(iconButton('trash', _('Delete'), () => this._do(['delete', m.id], false)));
        const frame = new Gtk.Overlay();
        frame.add_css_class('aki-row');
        for (const c of row.get_css_classes())
            if (c !== 'aki-row')
                frame.add_css_class(c);
        row.set_css_classes([]);
        frame.set_child(row);
        frame.add_overlay(actions);
        let menuOpen = false;
        const show = on => {
            actions.opacity = on ? 1 : 0;
            actions.can_target = on;
            state.opacity = on ? 0 : 1;
        };
        for (let child = actions.get_first_child(); child; child = child.get_next_sibling()) {
            const pop = child.get_popover?.();
            if (!pop)
                continue;
            pop.connect('show', () => (menuOpen = true));
            pop.connect('closed', () => {
                menuOpen = false;
                show(motion.contains_pointer);
            });
        }
        const motion = new Gtk.EventControllerMotion();
        motion.connect('enter', () => show(true));
        motion.connect('leave', () => !menuOpen && show(false));
        frame.add_controller(motion);
        // A click on the row ticks it while some are ticked, or with Shift / Ctrl
        // (Shift: the whole range from the last one, as in a file list).
        const click = new Gtk.GestureClick();
        click.connect('released', (g, n, x, y) => {
            const mods = g.get_current_event_state();
            const shift = mods & Gdk.ModifierType.SHIFT_MASK, ctrl = mods & Gdk.ModifierType.CONTROL_MASK;
            if (!this.ticked.size && !shift && !ctrl)
                return;
            if (shift && this._lastTick) {
                // Every mark between the last one clicked and this one takes this one's new state.
                const on = !this.ticked.has(m.id);
                const ids = (this._shownNow ?? shown).map(s => s.id);
                const [a, b] = [ids.indexOf(this._lastTick), ids.indexOf(m.id)].sort((p, q) => p - q);
                if (a >= 0)
                    ids.slice(a, b + 1).forEach(id => (on ? this.ticked.add(id) : this.ticked.delete(id)));
            } else if (this.ticked.has(m.id)) {
                this.ticked.delete(m.id);
            } else {
                this.ticked.add(m.id);
            }
            this._lastTick = m.id;
            this._render();
        });
        frame.add_controller(click);
        return frame;
    }

    /** How sending it went (as on the bar's card); a click sends again. */
    _sendBadge(m) {
        const looks = {
            sending: [null, 'Sending to it…'],
            sent: ['checkmark.circle.fill', 'Sent to it', 'aki-green'],
            pasted: ['text.cursor', 'Left in its box: click to send'],
            held: ['hand.raised.fill', "It's asking you something: answer it first", 'aki-orange'],
            failed: ['exclamationmark.triangle.fill', "Couldn't send it", 'aki-orange'],
        }[m.sendState] ?? ['exclamationmark.triangle.fill', "Couldn't send it", 'aki-orange'];
        const b = new Gtk.Button({has_frame: false, tooltip_text: _(looks[1]), valign: Gtk.Align.CENTER,
            sensitive: m.sendState !== 'sending' && m.sendState !== 'sent'});
        b.add_css_class('aki-badge');
        if (looks[0]) {
            b.set_child(icon(looks[0], 11, looks[2] ? [looks[2]] : []));
        } else {
            b.set_child(new Gtk.Spinner({spinning: true, width_request: 10, height_request: 10}));
        }
        b.connect('clicked', () => this._do(['resend', m.terminal], false));
        return b;
    }

    /** The picture bigger, as the Mac's: the window fits it (never past it, nor past the
     * screen); Ctrl+scroll zooms, a double-click goes between fitting and 100 %; Esc or a
     * click elsewhere closes it. */
    _zoom(path) {
        let pixbuf;
        try {
            pixbuf = GdkPixbuf.Pixbuf.new_from_file(path);
        } catch (e) {
            return;
        }
        const monitor = Gdk.Display.get_default().get_monitor_at_surface(this.window.get_surface())?.get_geometry();
        const room = [Math.round((monitor?.width ?? 1600) * 0.85), Math.round((monitor?.height ?? 1000) * 0.85)];
        const fit = Math.min(1, room[0] / pixbuf.width, room[1] / pixbuf.height);
        const win = new Gtk.Window({transient_for: this.window, title: _('See it bigger'),
            default_width: Math.round(pixbuf.width * fit), default_height: Math.round(pixbuf.height * fit)});
        const texture = Gdk.Texture.new_for_pixbuf(pixbuf);
        const pic = new Gtk.Picture({paintable: texture, can_shrink: true, content_fit: Gtk.ContentFit.SCALE_DOWN});
        const scroll = new Gtk.ScrolledWindow();
        scroll.set_child(pic);
        win.set_child(scroll);
        let zoom = null;  // null: fits the window
        const set = z => {
            zoom = z === null ? null : Math.max(0.1, Math.min(8, z));
            if (zoom === null) {
                pic.set_size_request(-1, -1);
                pic.can_shrink = true;
                pic.content_fit = Gtk.ContentFit.SCALE_DOWN;
            } else {
                pic.can_shrink = false;
                pic.content_fit = Gtk.ContentFit.FILL;
                pic.set_size_request(Math.round(pixbuf.width * zoom), Math.round(pixbuf.height * zoom));
            }
        };
        const twice = new Gtk.GestureClick();
        twice.connect('pressed', (g, n) => n === 2 && set(zoom === null ? 1 : null));
        pic.add_controller(twice);
        const wheel = new Gtk.EventControllerScroll({flags: Gtk.EventControllerScrollFlags.VERTICAL});
        wheel.connect('scroll', (c, dx, dy) => {
            if (!(c.get_current_event_state() & Gdk.ModifierType.CONTROL_MASK))
                return false;
            set((zoom ?? fit) * (dy < 0 ? 1.15 : 1 / 1.15));
            return true;
        });
        win.add_controller(wheel);
        const pinch = new Gtk.GestureZoom();
        let from = 1;
        pinch.connect('begin', () => (from = zoom ?? fit));
        pinch.connect('scale-changed', (g, k) => set(from * k));
        win.add_controller(pinch);
        const keys = new Gtk.EventControllerKey();
        keys.connect('key-pressed', (c, key) => {
            if (key !== Gdk.KEY_Escape)
                return false;
            win.close();
            return true;
        });
        win.add_controller(keys);
        // A click elsewhere: it goes.
        win.connect('notify::is-active', () => !win.is_active && win.close());
        win.present();
    }

    async _do(args, clearTicks) {
        await run(this.aki, ['history', 'do', ...args]);
        if (clearTicks) {
            this.ticked.clear();
            this._render();
        }
        // (The feed's watcher brings the change within a second.)
    }

    // MARK: Sessions

    _sessionsPage() {
        const page = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
        const tools = new Gtk.Box({spacing: 6, margin_start: 12, margin_end: 12, margin_top: 6, margin_bottom: 6});
        this.sessionSearch = new Gtk.SearchEntry({placeholder_text: _('Search sessions'), width_request: 260, hexpand: false, halign: Gtk.Align.START});
        this.sessionSearch.add_css_class('aki-search');
        this.sessionSearch.connect('search-changed', () => {
            this.sessionQuery = this.sessionSearch.text.trim().toLowerCase();
            this._renderSessions();
        });
        tools.append(this.sessionSearch);
        page.append(tools);
        this.noticeLabel = label('', ['aki-notice'], {wrap: true, visible: false});
        page.append(this.noticeLabel);
        const scroll = new Gtk.ScrolledWindow({vexpand: true, hscrollbar_policy: Gtk.PolicyType.NEVER});
        this.sessionList = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
        scroll.set_child(this.sessionList);
        page.append(scroll);
        return page;
    }

    async _loadSessions() {
        if (this._loadingSessions)
            return;
        this._loadingSessions = true;
        if (!this.sessionsFeed)
            this._renderSessions();
        try {
            this.sessionsFeed = JSON.parse(await run(this.aki, ['history', 'sessions']));
        } catch (e) {
            this.sessionsFeed ??= {entries: []};
        }
        this._loadingSessions = false;
        this._renderSessions();
    }

    _renderSessions() {
        let child;
        while ((child = this.sessionList.get_first_child()))
            this.sessionList.remove(child);
        this.noticeLabel.label = this.notice;
        this.noticeLabel.visible = !!this.notice;
        if (!this.sessionsFeed) {
            const box = new Gtk.Box({spacing: 8, halign: Gtk.Align.CENTER, margin_top: 40});
            box.append(new Gtk.Spinner({spinning: true}));
            box.append(label(_('Loading sessions…'), ['aki-dim']));
            this.sessionList.append(box);
            return;
        }
        const entries = this.sessionsFeed.entries.filter(e => !this.sessionQuery || e.search.includes(this.sessionQuery));
        if (!entries.length) {
            this.sessionList.append(label(_('No conversations in the last 7 days.'), ['aki-empty'], {xalign: 0.5, vexpand: true, valign: Gtk.Align.CENTER}));
            return;
        }
        let day = null;
        for (const e of entries) {
            if (e.day !== day) {
                day = e.day;
                this.sessionList.append(label(e.dayTitle.toUpperCase(), ['aki-day']));
            }
            const row = new Gtk.Button({has_frame: false});
            row.add_css_class('aki-session');
            const box = new Gtk.Box({spacing: 9});
            const glyph = agentGlyph(e.agent, 13);
            glyph.add_css_class('aki-session-glyph');
            glyph.set_size_request(16, -1);
            box.append(glyph);
            const text = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 1, hexpand: true});
            text.append(label(e.title, ['aki-session-title'], {ellipsize: Pango.EllipsizeMode.END}));
            text.append(label(e.subtitle, ['aki-session-sub'], {ellipsize: Pango.EllipsizeMode.END}));
            box.append(text);
            box.append(label(_(e.open ? 'Open now' : 'Resume'), [e.open ? 'aki-open' : 'aki-resume'], {valign: Gtk.Align.CENTER}));
            row.set_child(box);
            row.connect('clicked', () => this._openSession(e));
            this.sessionList.append(row);
        }
    }

    async _openSession(e) {
        if (e.open) {
            await run(this.aki, ['history', 'do', 'open', e.open]);
            return;
        }
        let result = {};
        try {
            result = JSON.parse(await run(this.aki, ['history', 'do', 'resume', e.id]));
        } catch (err) {}
        if (result.command)
            Gdk.Display.get_default().get_clipboard().set(result.command);
        this.notice = result.result === 'orca' ? _('Opened in a new Orca tab.')
            : result.command ? _('Command copied: paste it in a terminal to resume the conversation.')
            : _("Couldn't open it");
        this._renderSessions();
    }

    // MARK: Data

    /** The core's feed, again whenever it changes (it looks every 3 s). */
    _watch() {
        const proc = Gio.Subprocess.new([this.aki, 'history', 'feed', '--watch'],
            Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        this.proc = proc;
        const stream = new Gio.DataInputStream({base_stream: proc.get_stdout_pipe()});
        const next = () => stream.read_line_async(GLib.PRIORITY_DEFAULT, null, (s, res) => {
            let line;
            try {
                [line] = s.read_line_finish_utf8(res);
            } catch (e) {
                return;
            }
            if (line === null || this.proc !== proc)
                return;
            try {
                this.feed = JSON.parse(line);
                // (Ticks of marks gone go too.)
                const ids = new Set(this.feed.marks.map(m => m.id));
                for (const id of [...this.ticked])
                    if (!ids.has(id))
                        this.ticked.delete(id);
                this._render();
            } catch (e) {
                logError(e);
            }
            next();
        });
        next();
    }

    async _refresh() {
        try {
            this.feed = JSON.parse(await run(this.aki, ['history', 'feed']));
            this._render();
        } catch (e) {}
    }
}

const app = new Adw.Application({application_id: APP_ID, flags: Gio.ApplicationFlags.HANDLES_COMMAND_LINE});
let win = null;
app.connect('command-line', (a, cmdline) => {
    const args = parseArgs(cmdline.get_arguments().slice(1));
    const start = async () => {
        if (args.markKeys)
            MARK_KEYS = args.markKeys;
        if (args.historyKeys)
            HISTORY_KEYS = args.historyKeys;
        // Aki quits: so does History, hidden or not.
        if (args.quit) {
            win?.proc?.force_exit();
            a.quit();
            return;
        }
        if (!win) {
            Adw.StyleManager.get_default().color_scheme = Adw.ColorScheme.FORCE_DARK;
            const css = new Gtk.CssProvider();
            css.load_from_string(CSS);
            Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
            const aki = args.aki ?? GLib.find_program_in_path('aki');
            try {
                const strings = JSON.parse(await run(aki, ['strings']));
                TEXTS = strings.table ?? {};
            } catch (e) {}
            win = new HistoryWindow(a, aki);
            // (Its window, even hidden, keeps it running.)
            a.hold();
        }
        win.open(args);
    };
    a.hold();
    start().finally(() => a.release());
    return 0;
});
app.run([imports.system.programInvocationName, ...ARGV]);
