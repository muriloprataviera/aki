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
import GioUnix from 'gi://GioUnix';
import GdkPixbuf from 'gi://GdkPixbuf';
import GLib from 'gi://GLib';
import Gtk from 'gi://Gtk?version=4.0';
import Pango from 'gi://Pango';
import Cairo from 'cairo';

import {OPTICAL_SCALE, OUTLINES} from './glyphs.js';
import {ICON_NAMES, drawIcon} from './icons.js';

const APP_ID = 'ai.useaki.Aki.History';

let TEXTS = {};
let MARK_KEYS = '';
const _ = s => TEXTS[s] ?? s;

const CSS = `
window.aki-history, window.aki-history headerbar { background: rgb(15, 15, 15); }
window.aki-history headerbar { box-shadow: none; min-height: 40px; }
.aki-title { font-weight: 700; font-size: 13px; }
.aki-tabs { background: alpha(white, 0.07); border-radius: 99px; padding: 2px; }
.aki-tabs button { border-radius: 99px; padding: 0 9px; min-height: 20px; font-size: 10.5px; font-weight: 500; color: alpha(white, 0.6); background: transparent; }
.aki-tabs button:checked { background: white; color: black; font-weight: 700; }
.aki-pill { border-radius: 99px; padding: 0 7px; min-height: 20px; font-size: 10.5px; font-weight: 500; color: alpha(white, 0.6); background: transparent; }
.aki-pill.on { background: white; color: black; font-weight: 700; }
.aki-search { min-height: 26px; font-size: 11.5px; border-radius: 8px; background: alpha(white, 0.07); }
menubutton.aki-filter > button { min-height: 26px; padding: 0 9px; border-radius: 99px; font-size: 11px; font-weight: 500; color: alpha(white, 0.85); background: alpha(white, 0.07); }
menubutton.aki-filter > button:hover { background: alpha(white, 0.13); }
menubutton.aki-filter.on > button { background: white; color: black; font-weight: 600; }
menubutton.aki-act > button { min-width: 20px; min-height: 20px; padding: 0; border-radius: 99px; background: alpha(white, 0.14); color: white; }
.aki-filter-clear { min-width: 16px; min-height: 16px; padding: 0; border-radius: 99px; background: alpha(black, 0.08); color: alpha(white, 0.7); }
.aki-filter-clear:hover { background: alpha(black, 0.75); color: white; }
.aki-day { font-size: 9px; font-weight: 700; letter-spacing: 0.6px; color: alpha(white, 0.4); padding: 4px 12px 2px 12px; background: rgb(15, 15, 15); }
.aki-row { border-radius: 8px; padding: 6px 7px; margin: 2px 10px; border: 1px solid transparent; background: transparent; }
.aki-row:hover { background: alpha(white, 0.11); border-color: alpha(white, 0.14); }
.aki-row.ticked { background: alpha(white, 0.07); border-color: alpha(white, 0.1); }
.aki-number { border-radius: 99px; min-width: 15px; min-height: 15px; font-weight: 800; font-size: 8.5px; color: black; }
.aki-comment { font-size: 11.5px; font-weight: 500; color: alpha(white, 0.92); }
.aki-identity { font-size: 9.5px; font-weight: 500; color: alpha(white, 0.85); }
.aki-details { font-size: 9.5px; color: alpha(white, 0.5); }
.aki-done .aki-comment { color: alpha(white, 0.45); text-decoration: line-through; }
.aki-done .aki-identity { color: alpha(white, 0.65); }
.aki-dot { min-width: 6px; min-height: 6px; border-radius: 99px; background: alpha(white, 0.7); margin-right: 3px; }
.aki-dim { color: alpha(white, 0.55); font-size: 11px; }
.aki-footer { padding: 6px 14px 12px 14px; }
.aki-footer-left { font-size: 9px; font-weight: 500; color: alpha(white, 0.4); }
.aki-footer-right { font-size: 9.5px; font-weight: 500; color: alpha(white, 0.55); font-feature-settings: "tnum"; }
.aki-pickbar { margin: 4px 12px 12px 12px; padding: 6px 10px; border-radius: 9px; background: alpha(white, 0.08); border: 1px solid alpha(white, 0.14); }
.aki-pickbar > * { margin-right: 6px; }
.aki-pickbar > *:last-child { margin-right: 0; }
.aki-pick-count { font-size: 11px; font-weight: 700; color: white; font-feature-settings: "tnum"; }
.aki-compact { min-height: 22px; padding: 0 8px; border-radius: 99px; font-size: 11px; font-weight: 500; color: white; background: alpha(white, 0.08); }
.aki-compact:hover { background: alpha(white, 0.14); }
menubutton.aki-pick-send > button { min-height: 22px; padding: 0 6px; font-size: 11px; font-weight: 600; color: white; background: transparent; }
.aki-actions { background: rgb(43, 43, 43); border-radius: 8px; padding: 4px 6px 4px 10px; box-shadow: -2px 0 6px alpha(black, 0.35); }
.aki-act { min-width: 20px; min-height: 20px; padding: 0; border-radius: 99px; background: alpha(white, 0.14); color: white; }
.aki-act:hover { background: alpha(white, 0.24); }
.aki-badge { min-width: 20px; min-height: 20px; padding: 0; background: transparent; }
.aki-session { border-radius: 8px; padding: 6px 8px; margin: 2px 12px; background: alpha(white, 0.04); }
.aki-session:hover { background: alpha(white, 0.09); }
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
`;

function parseArgs(argv) {
    const out = {aki: null, session: null, sessions: false, markKeys: ''};
    for (let i = 0; i < argv.length; i++) {
        if (argv[i] === '--aki')
            out.aki = argv[++i];
        else if (argv[i] === '--session')
            out.session = argv[++i];
        else if (argv[i] === '--mark-keys')
            out.markKeys = argv[++i];
        else if (argv[i] === '--sessions')
            out.sessions = true;
    }
    return out;
}

/** Runs `aki …` and gives its output. */
function run(aki, args) {
    return new Promise(resolve => {
        const proc = Gio.Subprocess.new([aki, ...args], Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        proc.communicate_utf8_async(null, null, (p, res) => {
            try {
                const [, out] = p.communicate_utf8_finish(res);
                resolve(out ?? '');
            } catch (e) {
                resolve('');
            }
        });
    });
}

function rgba(c) {
    return `rgba(${c.r}, ${c.g}, ${c.b}, ${c.a ?? 1})`;
}

function label(text, classes = [], props = {}) {
    const l = new Gtk.Label({label: text ?? '', xalign: 0, ...props});
    for (const c of classes)
        l.add_css_class(c);
    return l;
}

/** Which outline draws each agent's mark (glyphs.js), as on the bar. */
const OUTLINE = {claude: 'claude', codex: 'openai', gemini: 'gemini', grok: 'grok', cursor: 'cursor', opencode: 'opencode'};

/** An agent's mark, in the text's colour (the Mac's AgentGlyphView). */
function agentGlyph(agent, size, tooltip) {
    const area = new Gtk.DrawingArea({content_width: size, content_height: size, valign: Gtk.Align.CENTER, tooltip_text: tooltip ?? null});
    area.set_draw_func((a, cr) => {
        const c = a.get_color();
        cr.setSourceRGBA(c.red, c.green, c.blue, c.alpha);
        const k = size * (OPTICAL_SCALE[agent] ?? 1);
        cr.translate((size - k) / 2, (size - k) / 2);
        cr.setFillRule(Cairo.FillRule.EVEN_ODD);
        for (const loop of OUTLINES[OUTLINE[agent] ?? 'claude'] ?? []) {
            cr.moveTo(loop[0][0] * k, loop[0][1] * k);
            for (const [x, y] of loop.slice(1))
                cr.lineTo(x * k, y * k);
            cr.closePath();
        }
        cr.fill();
    });
    return area;
}

/** One of the bar's own icons (icons.js), in the text's colour; else the system's. */
function icon(name, size, classes = []) {
    let w;
    if (ICON_NAMES.includes(name)) {
        w = new Gtk.DrawingArea({content_width: size, content_height: size, valign: Gtk.Align.CENTER});
        w.set_draw_func((a, cr) => {
            const c = a.get_color();
            cr.setSourceRGBA(c.red, c.green, c.blue, c.alpha);
            drawIcon(cr, name, size / 2, size / 2, size);
        });
    } else {
        w = new Gtk.Image({icon_name: name, pixel_size: size, valign: Gtk.Align.CENTER});
    }
    for (const c of classes)
        w.add_css_class(c);
    return w;
}

/** An app's own icon (the system's .desktop id), or nothing. */
function appIcon(id, size) {
    const info = id && GioUnix.DesktopAppInfo.new(`${id}.desktop`);
    const icon = info?.get_icon();
    return icon ? new Gtk.Image({gicon: icon, pixel_size: size, valign: Gtk.Align.CENTER}) : null;
}

/** A mark's picture, 34 × 24 with round corners, cut to fill (dimmed when done). */
function thumbnail(path, done) {
    let pixbuf;
    try {
        pixbuf = GdkPixbuf.Pixbuf.new_from_file(path);
    } catch (e) {
        return null;
    }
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

/** A small dark pill (the Mac's compact settings button): an icon, a text, or both. */
function compactButton(symbol, text, tooltip, onClick) {
    const b = new Gtk.Button({has_frame: false, tooltip_text: tooltip, valign: Gtk.Align.CENTER});
    const inner = new Gtk.Box({spacing: 5});
    if (symbol)
        inner.append(icon(symbol, 10));
    if (text)
        inner.append(new Gtk.Label({label: text}));
    b.set_child(inner);
    b.add_css_class('aki-compact');
    b.connect('clicked', onClick);
    return b;
}

function iconButton(name, tooltip, onClick) {
    const b = new Gtk.Button({tooltip_text: tooltip, has_frame: false, valign: Gtk.Align.CENTER});
    b.set_child(icon(name, 10));
    b.add_css_class('aki-act');
    b.connect('clicked', onClick);
    return b;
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
        this.window.add_controller(keys);

        const root = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
        this.window.set_content(root);
        root.append(this._header());
        this.stack = new Gtk.Stack({vexpand: true});
        this.stack.add_named(this._marksPage(), 'marks');
        this.stack.add_named(this._sessionsPage(), 'sessions');
        root.append(this.stack);
        this._watch();
    }

    // MARK: Header (both tabs)

    _header() {
        const bar = new Adw.HeaderBar({show_title: false});
        const left = new Gtk.Box({spacing: 8});
        left.append(icon('history', 13, ['aki-red']));
        left.append(label(_('History'), ['aki-title']));
        const tabs = new Gtk.Box({spacing: 0});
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
        if (args.sessions) {
            this._setTab('sessions');
        } else {
            this._setTab('marks');
            this.filters.session = args.session ?? null;
            this._render();
        }
        this.window.present();
    }

    // MARK: Marks

    _marksPage() {
        const page = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
        const tools = new Gtk.Box({spacing: 6, margin_start: 12, margin_end: 12, margin_top: 6, margin_bottom: 6});
        this.search = new Gtk.SearchEntry({placeholder_text: _('Search marks'), width_chars: 6, max_width_chars: 24, hexpand: true});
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
        this.list = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
        scroll.set_child(this.list);
        page.append(scroll);
        this.bottom = new Gtk.Box({spacing: 8});
        this.bottom.add_css_class('aki-footer');
        page.append(this.bottom);
        return page;
    }

    _filterMenu(kind, symbol, allTitle, options) {
        const chosen = this.filters[kind];
        const current = options.find(o => o.key === chosen);
        const box = new Gtk.Box({spacing: 0});
        const menu = new Gtk.MenuButton({has_frame: false, always_show_arrow: false});
        menu.add_css_class('aki-filter');
        if (chosen)
            menu.add_css_class('on');
        const inner = new Gtk.Box({spacing: 4});
        // The chosen AI's own mark, else the filter's icon.
        if (kind === 'agent' && chosen)
            inner.append(agentGlyph(chosen, 11));
        else
            inner.append(icon(symbol, 11));
        let title = current ? current.short ?? current.title : allTitle;
        if (title.length > 20)
            title = `${title.slice(0, 19)}…`;
        inner.append(new Gtk.Label({label: title}));
        const chevron = new Gtk.Image({icon_name: 'pan-down-symbolic', pixel_size: 8, opacity: 0.6});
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
            box.spacing = 4;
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
        while ((child = this.filterBox.get_first_child()))
            this.filterBox.remove(child);
        if (f) {
            this.filterBox.append(this._filterMenu('agent', 'sparkle', _('All AIs'), f.agents));
            this.filterBox.append(this._filterMenu('app', 'window-new-symbolic', _('All apps'), f.apps));
            this.filterBox.append(this._filterMenu('project', 'folder-symbolic', _('All projects'), f.projects));
            this.filterBox.append(this._filterMenu('session', 'utilities-terminal-symbolic', _('All sessions'), f.sessions));
        }
        while ((child = this.list.get_first_child()))
            this.list.remove(child);
        const shown = this._shown();
        if (!shown.length) {
            const mark = MARK_KEYS;
            this.list.append(label(_('Nothing here yet. Mark with {mark}.').replace('{mark}', mark), ['aki-empty'], {xalign: 0.5, wrap: true}));
        }
        let day = null;
        for (const m of shown) {
            if (m.day !== day) {
                day = m.day;
                this.list.append(label(m.dayTitle.toUpperCase(), ['aki-day']));
            }
            this.list.append(this._row(m, shown));
        }
        this._renderBottom(shown);
    }

    _renderBottom(shown) {
        let child;
        while ((child = this.bottom.get_first_child()))
            this.bottom.remove(child);
        const f = this.feed;
        this.bottom.set_css_classes(['aki-footer']);
        if (!this.ticked.size) {
            this.bottom.append(label(f?.footer || MARK_KEYS, ['aki-footer-left'], {hexpand: true}));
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
    _sendMenu(title, tooltip, ids, symbol = null) {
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
        const row = new Gtk.Box({spacing: 10});
        row.add_css_class('aki-row');
        if (m.done)
            row.add_css_class('aki-done');
        if (this.ticked.has(m.id))
            row.add_css_class('ticked');
        const tick = new Gtk.CheckButton({active: this.ticked.has(m.id), tooltip_text: _('Select'), valign: Gtk.Align.CENTER});
        tick.connect('toggled', () => {
            if (tick.active)
                this.ticked.add(m.id);
            else
                this.ticked.delete(m.id);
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
        if (m.agent)
            who.append(agentGlyph(m.agent, 12, m.agentName));
        const app = appIcon(m.appIcon, 12);
        if (app)
            who.append(app);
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
            'arrow.left.arrow.right'));
        if (!m.done && m.terminal && m.canSend)
            actions.append(m.sendState ? this._sendBadge(m)
                : iconButton('send', _('Send to the terminal now'), () => this._do(['resend', m.terminal], false)));
        if (!m.done)
            actions.append(iconButton('check', _('Mark as done'), () => this._do(['done', m.id], false)));
        actions.append(iconButton('user-trash-symbolic', _('Delete'), () => this._do(['delete', m.id], false)));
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
                const ids = shown.map(s => s.id);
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

    _zoom(path) {
        const win = new Gtk.Window({transient_for: this.window, modal: true, default_width: 900, default_height: 640, title: _('See it bigger')});
        const pic = Gtk.Picture.new_for_filename(path);
        pic.content_fit = Gtk.ContentFit.CONTAIN;
        win.set_child(pic);
        const keys = new Gtk.EventControllerKey();
        keys.connect('key-pressed', () => {
            win.close();
            return true;
        });
        win.add_controller(keys);
        win.present();
    }

    async _do(args, clearTicks) {
        await run(this.aki, ['history', 'do', ...args]);
        if (clearTicks)
            this.ticked.clear();
        this._refresh();
    }

    // MARK: Sessions

    _sessionsPage() {
        const page = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
        const tools = new Gtk.Box({spacing: 6, margin_start: 12, margin_end: 12, margin_top: 6, margin_bottom: 6});
        this.sessionSearch = new Gtk.SearchEntry({placeholder_text: _('Search sessions'), hexpand: true});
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
            this.sessionList.append(label(_('No conversations in the last 7 days.'), ['aki-empty'], {xalign: 0.5}));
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
        this.notice = _(result.result === 'orca' ? 'Opened in a new Orca tab.'
            : 'Command copied: paste it in a terminal to resume the conversation.');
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
            if (line === null)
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
        this.window.connect('close-request', () => {
            proc.force_exit();
            return false;
        });
        // The sessions tab, every 30 s while it shows.
        GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 30, () => {
            if (this.tab === 'sessions')
                this._loadSessions();
            return GLib.SOURCE_CONTINUE;
        });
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
            win.window.connect('close-request', () => {
                win = null;
                return false;
            });
        }
        win.open(args);
    };
    a.hold();
    start().finally(() => a.release());
    return 0;
});
app.run([imports.system.programInvocationName, ...ARGV]);
