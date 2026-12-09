// SPDX-License-Identifier: GPL-2.0-or-later
// Aki's Settings window on Linux (the Mac's SettingsWindow), in GTK and libadwaita.
// Its pages, sections and controls come whole from the core (`aki settings`, a line of
// JSON each time something changes); what is changed goes back to it on stdin. This file
// only draws them. The shortcuts are GNOME's own settings, written here.
//
//   gjs -m settings.js --aki <path> [--page <id>]
// A second run hands its page to the window already open.

import Adw from 'gi://Adw?version=1';
import Gdk from 'gi://Gdk?version=4.0';
import GdkPixbuf from 'gi://GdkPixbuf';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Gtk from 'gi://Gtk?version=4.0';
import Pango from 'gi://Pango';

import {agentGlyph, icon, label, run} from './ui.js';

const APP_ID = 'ai.useaki.Aki.Settings';
const HERE = GLib.path_get_dirname(GLib.filename_from_uri(import.meta.url)[0]);

let TEXTS = {};
const _ = s => TEXTS[s] ?? s;

const CSS = `
window.aki-settings { background: rgb(14, 14, 16); color: white; border-radius: 20px; outline: 1px solid alpha(white, 0.09); outline-offset: -1px; }
.aki-band { min-height: 52px; }
.aki-close { min-width: 22px; min-height: 22px; padding: 0; margin: 14px 14px 0 0; border-radius: 99px; background: alpha(white, 0.08); color: alpha(white, 0.75); }
.aki-close:hover { background: alpha(white, 0.16); color: white; }
.aki-side { background: rgb(22, 22, 24); border-right: 1px solid alpha(white, 0.07); }
.aki-nav { min-height: 0; border-radius: 8px; padding: 6px 8px 6px 10px; margin: 0 10px; background: transparent; color: alpha(white, 0.78); font-size: 13px; transition: background 150ms ease-out, color 150ms ease-out, transform 120ms ease-out; }
.aki-nav:hover { background: alpha(white, 0.05); color: alpha(white, 0.92); }
.aki-nav:active { transform: scale(0.97); }
.aki-nav .aki-nav-icon { opacity: 0.6; transition: opacity 150ms ease-out, transform 150ms ease-out; }
.aki-nav:hover .aki-nav-icon { opacity: 0.85; transform: translateX(1.5px); }
.aki-nav.on .aki-nav-icon { opacity: 0.95; transform: none; }
.aki-nav:hover .aki-nav-count, .aki-nav.on .aki-nav-count { color: alpha(white, 0.55); }
.aki-nav.on { background: alpha(white, 0.10); color: alpha(white, 0.95); font-weight: 500; box-shadow: inset 0 0.5px alpha(white, 0.10); }
.aki-nav.child { padding-left: 28px; }
.aki-chevron { min-height: 0; min-width: 0; padding: 0 2px; background: transparent; }
.aki-nav-count { font-size: 11px; font-weight: 500; color: alpha(white, 0.42); font-feature-settings: "tnum"; }
.aki-foot { min-height: 0; border-radius: 8px; padding: 6px 10px; margin: 0 10px; background: transparent; color: alpha(white, 0.55); font-size: 13px; transition: color 150ms ease-out, background 150ms ease-out; }
.aki-foot:hover { background: alpha(white, 0.05); color: white; }
.aki-foot.support:hover { color: rgb(255, 92, 168); }
.aki-foot.quit:hover { color: rgb(255, 69, 58); }
.aki-version { font-size: 11px; color: alpha(white, 0.32); margin: 2px 20px 16px 20px; }
.aki-pane-title { font-size: 19px; font-weight: 600; color: white; }
.aki-pane-sub { font-size: 12px; color: alpha(white, 0.5); }
.aki-pane-head { padding: 20px 24px; border-bottom: 1px solid alpha(white, 0.07); }
.aki-section-title { font-size: 13px; font-weight: 600; color: alpha(white, 0.85); margin: 18px 4px 6px 4px; }
.aki-group { background: alpha(white, 0.045); border-radius: 10px; border: 1px solid alpha(white, 0.06); }
.aki-item { padding: 8px 12px; border-bottom: 1px solid alpha(white, 0.06); }
.aki-item.last { border-bottom: none; }
.aki-item.joined { border-bottom: none; padding-bottom: 2px; }
.aki-title { font-size: 13px; color: alpha(white, 0.92); }
.aki-caption { font-size: 11px; color: alpha(white, 0.5); }
.aki-text { font-size: 13px; color: alpha(white, 0.85); }
.aki-value { font-size: 13px; color: alpha(white, 0.55); font-feature-settings: "tnum"; }
.aki-off { opacity: 0.45; }
.aki-reason { font-size: 11px; color: rgb(255, 149, 0); }
.aki-seg { background: alpha(white, 0.08); border-radius: 7px; padding: 2px; }
.aki-seg button { min-height: 22px; padding: 0 10px; border-radius: 5px; font-size: 12px; background: transparent; color: alpha(white, 0.75); }
.aki-seg button:checked { background: alpha(white, 0.22); color: white; font-weight: 500; }
.aki-btn { min-height: 24px; padding: 0 12px; border-radius: 7px; font-size: 12.5px; font-weight: 500; background: alpha(white, 0.08); color: white; }
.aki-btn:hover { background: alpha(white, 0.14); }
.aki-btn.prominent { background: white; color: black; }
.aki-step-n { min-width: 20px; min-height: 20px; border-radius: 99px; background: rgb(255, 59, 31); color: white; font-size: 11px; font-weight: 700; }
.aki-task { padding: 12px; }
.aki-task-done { color: rgb(52, 199, 89); }
.aki-pill-ok { border-radius: 99px; padding: 1px 8px; background: alpha(rgb(52, 199, 89), 0.18); color: rgb(52, 199, 89); font-size: 11px; font-weight: 600; }
.aki-card { border-radius: 10px; padding: 12px; background: alpha(white, 0.05); border: 1px solid alpha(white, 0.08); }
.aki-card:hover { background: alpha(white, 0.08); }
.aki-card.on { border: 1.5px solid rgb(255, 59, 31); background: alpha(rgb(255, 59, 31), 0.08); }
.aki-card-title { font-size: 13px; font-weight: 600; }
.aki-card-detail { font-size: 11px; color: alpha(white, 0.55); }
.aki-swatch { min-width: 18px; min-height: 18px; border-radius: 99px; padding: 0; border: 2px solid transparent; }
.aki-swatch.on { border-color: white; }
.aki-keys { min-height: 24px; padding: 0 10px; border-radius: 7px; font-size: 12px; font-weight: 500; background: alpha(white, 0.08); color: white; font-feature-settings: "tnum"; }
.aki-keys.recording { background: rgb(255, 59, 31); }
.aki-red { color: rgb(255, 59, 31); }
.aki-green { color: rgb(52, 199, 89); }
.aki-orange { color: rgb(255, 149, 0); }
.aki-link { font-size: 13px; color: alpha(white, 0.85); padding: 0; min-height: 0; background: transparent; }
.aki-link:hover { color: white; text-decoration: underline; }
dropdown > button { min-height: 24px; padding: 0 8px; border-radius: 7px; font-size: 12.5px; font-weight: 500; background: alpha(white, 0.08); }
.aki-logo { margin: 0 20px 18px 20px; }
`;

function parseArgs(argv) {
    const out = {aki: null, page: null};
    for (let i = 0; i < argv.length; i++) {
        if (argv[i] === '--aki')
            out.aki = argv[++i];
        else if (argv[i] === '--page')
            out.page = argv[++i];
    }
    return out;
}

/** The marking and History shortcuts, GNOME's own settings (the extension's schema). */
function shortcutSettings() {
    try {
        const source = Gio.SettingsSchemaSource.new_from_directory(GLib.build_filenamev([HERE, 'schemas']),
            Gio.SettingsSchemaSource.get_default(), false);
        const schema = source.lookup('org.gnome.shell.extensions.aki', false);
        return schema ? new Gio.Settings({settings_schema: schema}) : null;
    } catch (e) {
        logError(e, 'Aki settings');
        return null;
    }
}

/** "<Shift><Super>a" → "⇧ Super A" (as the bar's cards show it). */
function keysText(accel) {
    if (!accel)
        return '';
    const parts = [];
    if (/<Shift>/.test(accel))
        parts.push('⇧');
    if (/<Control>|<Primary>/.test(accel))
        parts.push('Ctrl');
    if (/<Alt>/.test(accel))
        parts.push('Alt');
    if (/<Super>/.test(accel))
        parts.push('Super');
    parts.push(accel.replace(/<[^>]+>/g, '').toUpperCase());
    return parts.join(' ');
}

class SettingsWindow {
    constructor(app, aki) {
        this.app = app;
        this.aki = aki;
        this.model = null;
        this.page = null;
        this.agentsOpen = true;
        this.keys = shortcutSettings();

        this.window = new Adw.ApplicationWindow({application: app, default_width: 860, default_height: 600, title: _('Aki Settings')});
        this.window.add_css_class('aki-settings');
        this.window.resizable = false;
        const esc = new Gtk.EventControllerKey();
        esc.connect('key-pressed', (c, key, code, state) => {
            if (this._recording)
                return false;
            if (key === Gdk.KEY_Escape || (key === Gdk.KEY_w && (state & Gdk.ModifierType.CONTROL_MASK))) {
                this.window.close();
                return true;
            }
            return false;
        });
        this.window.add_controller(esc);

        const split = new Gtk.Box();
        this.window.set_content(split);
        // The pages' list.
        const side = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, width_request: 220, hexpand: false});
        side.add_css_class('aki-side');
        // The band the window's buttons sit in on the Mac.
        const band = new Gtk.WindowHandle({child: new Gtk.Box({css_classes: ['aki-band']})});
        side.append(band);
        // The lockup, 40 high, centred over the list (the Mac's).
        const pixbuf = GdkPixbuf.Pixbuf.new_from_file(GLib.build_filenamev([HERE, 'icons', 'logotype.png']));
        const logo = new Gtk.DrawingArea({content_height: 40, content_width: Math.round(40 * pixbuf.width / pixbuf.height),
            halign: Gtk.Align.CENTER});
        logo.set_draw_func((a, cr, w, h) => {
            cr.scale(h / pixbuf.height, h / pixbuf.height);
            Gdk.cairo_set_source_pixbuf(cr, pixbuf, 0, 0);
            cr.paint();
        });
        logo.add_css_class('aki-logo');
        side.append(logo);
        const navScroll = new Gtk.ScrolledWindow({vexpand: true, hscrollbar_policy: Gtk.PolicyType.NEVER});
        this.nav = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 2});
        navScroll.set_child(this.nav);
        side.append(navScroll);
        this.foot = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 6});
        side.append(this.foot);
        split.append(side);
        // The page.
        const main = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, hexpand: true});
        this.head = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 3, hexpand: true});
        this.head.add_css_class('aki-pane-head');
        this.titleLabel = label('', ['aki-pane-title']);
        this.subLabel = label('', ['aki-pane-sub'], {wrap: true});
        this.head.append(this.titleLabel);
        this.head.append(this.subLabel);
        // The title at the window's top (it drags the window), the close button beside it.
        const top = new Gtk.Overlay({child: new Gtk.WindowHandle({child: this.head})});
        const close = new Gtk.Button({has_frame: false, halign: Gtk.Align.END, valign: Gtk.Align.START, tooltip_text: _('Close')});
        close.set_child(new Gtk.Image({icon_name: 'window-close-symbolic', pixel_size: 12}));
        close.add_css_class('aki-close');
        close.connect('clicked', () => this.window.close());
        top.add_overlay(close);
        main.append(top);
        this.scroll = new Gtk.ScrolledWindow({vexpand: true, hscrollbar_policy: Gtk.PolicyType.NEVER});
        this.body = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, margin_start: 24, margin_end: 24, margin_bottom: 24});
        this.scroll.set_child(this.body);
        main.append(this.scroll);
        split.append(main);

        this._serve();
        this.window.connect('close-request', () => {
            this.proc?.force_exit();
            return false;
        });
    }

    // MARK: The core

    _serve() {
        const args = [this.aki, 'settings', '--mark-keys', keysText(this.keys?.get_strv('mark')[0]),
            '--history-keys', keysText(this.keys?.get_strv('history')?.[0])];
        this.proc = Gio.Subprocess.new(args, Gio.SubprocessFlags.STDIN_PIPE | Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        this.stdin = this.proc.get_stdin_pipe();
        const stream = new Gio.DataInputStream({base_stream: this.proc.get_stdout_pipe()});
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
                const model = JSON.parse(line);
                const language = model.title !== this.model?.title;
                this.model = model;
                if (language)
                    this._loadTexts();
                this.page ??= model.first;
                this._render();
            } catch (e) {
                logError(e, 'Aki settings');
            }
            next();
        });
        next();
    }

    async _loadTexts() {
        try {
            TEXTS = JSON.parse(await run(this.aki, ['strings'])).table ?? {};
            this.window.title = this.model?.title ?? _('Aki Settings');
        } catch (e) {}
    }

    _send(message) {
        try {
            this.stdin.write_all(new TextEncoder().encode(`${JSON.stringify(message)}\n`), null);
        } catch (e) {
            logError(e, 'Aki settings');
        }
    }

    open(page) {
        if (page)
            this.page = page;
        if (this.model)
            this._render();
        this.window.present();
    }

    // MARK: Drawing

    _render() {
        const m = this.model;
        if (!m)
            return;
        // Keep the scroll where it was (a setting changed redraws the page).
        const at = this.scroll.vadjustment.value;
        this._renderNav(m);
        const page = m.pages.find(p => p.id === this.page) ?? m.pages[0];
        this.titleLabel.label = page.title;
        this.subLabel.label = page.subtitle;
        let child;
        while ((child = this.body.get_first_child()))
            this.body.remove(child);
        for (const section of page.sections) {
            if (section.title)
                this.body.append(label(section.title, ['aki-section-title']));
            else
                this.body.append(new Gtk.Box({height_request: 18}));
            const group = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
            group.add_css_class('aki-group');
            const items = section.items;
            items.forEach((item, i) => {
                const w = this._item(item);
                if (!w)
                    return;
                w.add_css_class('aki-item');
                // A caption belongs to the setting above it: no line between them.
                if (items[i + 1]?.kind === 'caption')
                    w.add_css_class('joined');
                if (i === items.length - 1)
                    w.add_css_class('last');
                group.append(w);
            });
            this.body.append(group);
        }
        GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
            this.scroll.vadjustment.value = at;
            return GLib.SOURCE_REMOVE;
        });
    }

    _renderNav(m) {
        let child;
        while ((child = this.nav.get_first_child()))
            this.nav.remove(child);
        for (const page of m.pages) {
            if (page.child && !this.agentsOpen)
                continue;
            const b = new Gtk.Button({has_frame: false});
            b.add_css_class('aki-nav');
            if (page.child)
                b.add_css_class('child');
            if (page.id === this.page)
                b.add_css_class('on');
            const row = new Gtk.Box({spacing: 10});
            const glyph = page.agent ? agentGlyph(page.agent, 14) : icon(page.icon, page.child ? 12 : 13);
            glyph.set_size_request(18, -1);
            glyph.add_css_class('aki-nav-icon');
            row.append(glyph);
            row.append(label(page.title, [], {hexpand: true, ellipsize: Pango.EllipsizeMode.END}));
            if (page.badge)
                row.append(label(page.badge, ['aki-nav-count']));
            if (page.id === 'agents') {
                const chevron = new Gtk.Button({has_frame: false, valign: Gtk.Align.CENTER, css_classes: ['aki-chevron']});
                chevron.set_child(icon(this.agentsOpen ? 'chevron.down' : 'chevron.right.small', 10));
                chevron.connect('clicked', () => {
                    this.agentsOpen = !this.agentsOpen;
                    this._renderNav(m);
                });
                row.append(chevron);
            }
            b.set_child(row);
            b.connect('clicked', () => {
                this.page = page.id;
                this.scroll.vadjustment.value = 0;
                this._render();
            });
            this.nav.append(b);
        }
        while ((child = this.foot.get_first_child()))
            this.foot.remove(child);
        for (const item of m.footer) {
            const b = new Gtk.Button({has_frame: false});
            b.add_css_class('aki-foot');
            b.add_css_class(item.id);
            const row = new Gtk.Box({spacing: 10});
            row.append(icon(item.icon, 12));
            row.append(label(item.title));
            b.set_child(row);
            b.connect('clicked', () => this._act(item));
            this.foot.append(b);
        }
        this.foot.append(label(m.version, ['aki-version']));
    }

    /** What a button does: open a link, another page, quit, or ask the core. */
    _act(item) {
        if (item.url) {
            try {
                Gio.AppInfo.launch_default_for_uri(item.url, null);
            } catch (e) {
                logError(e, 'Aki settings');
            }
        } else if (item.action?.startsWith('page:')) {
            this.page = item.action.slice(5);
            this.scroll.vadjustment.value = 0;
            this._render();
        } else if (item.action === 'quit') {
            // The bar quits (until the next login), then this window.
            this._send({do: 'quit'});
            GLib.timeout_add(GLib.PRIORITY_DEFAULT, 300, () => {
                this.window.close();
                return GLib.SOURCE_REMOVE;
            });
        } else if (item.action === 'open-data') {
            Gio.AppInfo.launch_default_for_uri(GLib.filename_to_uri(GLib.build_filenamev([GLib.get_home_dir(), '.aki']), null), null);
        } else if (item.action) {
            this._send({do: item.action});
        }
    }

    _set(item, value) {
        if (item.member !== undefined && item.member !== null)
            this._send({toggle: item.key, member: item.member, on: value});
        else
            this._send({set: item.key, value});
    }

    _button(title, item, prominent = false) {
        const b = new Gtk.Button({label: title, has_frame: false, valign: Gtk.Align.CENTER, sensitive: !item.disabled});
        b.add_css_class('aki-btn');
        if (prominent)
            b.add_css_class('prominent');
        b.connect('clicked', () => this._act(item));
        return b;
    }

    /** A title on the left and the control on the right; the reason under it when off. */
    _row(item, control, titleWidget = null) {
        const box = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 2});
        const row = new Gtk.Box({spacing: 12, valign: Gtk.Align.CENTER});
        if (titleWidget)
            row.append(titleWidget);
        else if (item.title)
            row.append(label(item.title, ['aki-title'], {hexpand: true, wrap: true}));
        else
            row.append(new Gtk.Box({hexpand: true}));
        if (control)
            row.append(control);
        box.append(row);
        if (item.disabled && item.reason) {
            row.add_css_class('aki-off');
            row.sensitive = false;
            box.append(label(item.reason, ['aki-reason'], {wrap: true}));
        }
        return box;
    }

    _item(item) {
        switch (item.kind) {
        case 'caption':
            return label(item.caption, ['aki-caption'], {wrap: true});
        case 'text': {
            const l = label(item.caption, ['aki-text'], {wrap: true});
            if (item.tone)
                l.add_css_class(`aki-${item.tone}`);
            if (!item.icon)
                return l;
            const row = new Gtk.Box({spacing: 10});
            row.append(icon(item.icon, 16, ['aki-red']));
            l.hexpand = true;
            row.append(l);
            return row;
        }
        case 'toggle': {
            const sw = new Gtk.Switch({active: item.value === true, valign: Gtk.Align.CENTER});
            sw.connect('notify::active', () => this._set(item, sw.active));
            let title = null;
            if (item.agent || item.caption) {
                title = new Gtk.Box({spacing: 8, hexpand: true, valign: Gtk.Align.CENTER});
                if (item.agent)
                    title.append(agentGlyph(item.agent, 14));
                const words = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
                words.append(label(item.title, ['aki-title']));
                if (item.caption)
                    words.append(label(item.caption, ['aki-caption'], {ellipsize: Pango.EllipsizeMode.MIDDLE}));
                title.append(words);
            }
            return this._row(item, sw, title);
        }
        case 'choice':
            return this._choice(item);
        case 'stepper': {
            const box = new Gtk.Box({spacing: 6, valign: Gtk.Align.CENTER});
            const value = Number(item.value);
            box.append(label(item.display ?? String(value), ['aki-value']));
            const seg = new Gtk.Box();
            seg.add_css_class('aki-seg');
            for (const [text, step] of [['−', -1], ['+', 1]]) {
                const b = new Gtk.Button({label: text, has_frame: false,
                    sensitive: step < 0 ? value > item.min : value < item.max});
                b.connect('clicked', () => this._set(item, Math.min(item.max, Math.max(item.min, value + step))));
                seg.append(b);
            }
            box.append(seg);
            return this._row(item, box);
        }
        case 'button': {
            const b = this._button(item.actionTitle ?? item.title, item, item.id === 'recentre');
            if (item.icon) {
                const inner = new Gtk.Box({spacing: 6});
                inner.append(icon(item.icon, 12));
                inner.append(new Gtk.Label({label: item.actionTitle ?? ''}));
                b.set_child(inner);
            }
            if (!item.caption)
                return this._row({...item, title: null}, b);
            const row = new Gtk.Box({spacing: 12});
            row.append(label(item.caption, ['aki-caption'], {wrap: true, hexpand: true}));
            row.append(b);
            return row;
        }
        case 'value': {
            const end = new Gtk.Box({spacing: 8, valign: Gtk.Align.CENTER});
            if (item.display) {
                const v = label(item.display, ['aki-value'], {wrap: true, xalign: 1, max_width_chars: 40});
                if (item.tone)
                    v.add_css_class(`aki-${item.tone}`);
                end.append(v);
            }
            if (item.done !== undefined && item.done !== null && !item.action)
                end.append(icon(item.done ? 'checkmark.circle.fill' : 'circle.dashed', 13, [item.done ? 'aki-green' : 'aki-caption']));
            if (item.actionTitle)
                end.append(this._button(item.actionTitle, item));
            let title = null;
            if (item.icon) {
                title = new Gtk.Box({spacing: 10, hexpand: true});
                title.append(icon(item.icon, 28, ['aki-red']));
                const words = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
                words.append(label(item.title, ['aki-title']));
                if (item.caption)
                    words.append(label(item.caption, ['aki-caption'], {wrap: true}));
                title.append(words);
            }
            return this._row(item, end, title);
        }
        case 'step': {
            const row = new Gtk.Box({spacing: 10});
            row.append(label(String(item.value), ['aki-step-n'], {xalign: 0.5, valign: Gtk.Align.START}));
            row.append(label(item.caption, ['aki-text'], {wrap: true, hexpand: true}));
            return row;
        }
        case 'task':
            return this._task(item);
        case 'link': {
            if (item.options) {
                const row = new Gtk.Box({spacing: 6});
                row.append(label(item.caption, ['aki-text']));
                for (const o of item.options) {
                    row.append(label('·', ['aki-caption']));
                    const link = new Gtk.Button({label: o.title, has_frame: false});
                    link.add_css_class('aki-link');
                    link.connect('clicked', () => Gio.AppInfo.launch_default_for_uri(o.value, null));
                    row.append(link);
                }
                return row;
            }
            const b = new Gtk.Button({label: item.title, has_frame: false, halign: Gtk.Align.START});
            b.add_css_class('aki-link');
            b.connect('clicked', () => this._act(item));
            return b;
        }
        case 'shortcut':
            return this._shortcut(item);
        case 'share': {
            const box = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 4});
            const row = new Gtk.Box({spacing: 8});
            row.append(label(item.title, ['aki-title'], {hexpand: true, ellipsize: Pango.EllipsizeMode.END}));
            row.append(label(item.display, ['aki-value']));
            row.append(label(item.caption, ['aki-value']));
            box.append(row);
            box.append(this._bar(item.share ?? 0, null, 4));
            return box;
        }
        case 'figures': {
            const box = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 6});
            if (item.title)
                box.append(label(item.title, ['aki-title']));
            const row = new Gtk.Box({spacing: 24, homogeneous: true});
            for (const f of item.figures ?? []) {
                const cell = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL});
                cell.append(label(String(f.value), ['aki-card-title']));
                cell.append(label(f.title, ['aki-caption'], {wrap: true}));
                row.append(cell);
            }
            box.append(row);
            return box;
        }
        case 'bars': {
            const box = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 4});
            const numbers = item.numbers ?? [];
            const top = Math.max(1, ...numbers);
            const area = new Gtk.DrawingArea({content_height: 40, hexpand: true});
            area.set_draw_func((a, cr, w, h) => {
                const gap = 3;
                const bw = Math.max(2, (w - gap * (numbers.length - 1)) / Math.max(1, numbers.length));
                numbers.forEach((n, i) => {
                    const bh = Math.max(2, (n / top) * h);
                    cr.setSourceRGBA(1, 0.42, 0.21, i === numbers.length - 1 ? 1 : 0.55);
                    cr.rectangle(i * (bw + gap), h - bh, bw, bh);
                    cr.fill();
                });
            });
            box.append(area);
            box.append(label(item.title, ['aki-caption']));
            return box;
        }
        case 'meter':
            return this._bar(item.share ?? 0, item.second, 8);
        default:
            return null;
        }
    }

    /** A thin filled bar (the disk; a model's share). */
    _bar(share, second, height) {
        const area = new Gtk.DrawingArea({content_height: height, hexpand: true});
        area.set_draw_func((a, cr, w, h) => {
            const r = h / 2;
            const pill = (x, width) => {
                if (width <= 0)
                    return;
                cr.newSubPath();
                cr.arc(x + Math.max(width - r, r), r, r, -Math.PI / 2, Math.PI / 2);
                cr.arc(x + r, r, r, Math.PI / 2, 1.5 * Math.PI);
                cr.closePath();
                cr.fill();
            };
            cr.setSourceRGBA(1, 1, 1, 0.08);
            pill(0, w);
            cr.setSourceRGBA(1, 1, 1, 0.45);
            pill(0, w * Math.min(1, share));
            if (second) {
                cr.setSourceRGBA(1, 59 / 255, 31 / 255, 1);
                pill(0, Math.max(h, w * second));
            }
        });
        return area;
    }

    _choice(item) {
        const value = item.value;
        const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
        if (item.style === 'cards') {
            const box = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 8});
            for (const o of item.options) {
                const b = new Gtk.Button({has_frame: false});
                b.add_css_class('aki-card');
                if (same(o.value, value))
                    b.add_css_class('on');
                const row = new Gtk.Box({spacing: 12});
                const icons = new Gtk.Box({spacing: 4, valign: Gtk.Align.CENTER});
                for (const name of o.icons ?? [])
                    icons.append(icon(name, 20, ['aki-red']));
                row.append(icons);
                const words = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 2, hexpand: true});
                words.append(label(o.title, ['aki-card-title']));
                words.append(label(o.detail ?? '', ['aki-card-detail'], {wrap: true}));
                row.append(words);
                b.set_child(row);
                b.connect('clicked', () => this._set(item, o.value));
                box.append(b);
            }
            return box;
        }
        let control;
        if (item.style === 'segmented') {
            control = new Gtk.Box({valign: Gtk.Align.CENTER});
            control.add_css_class('aki-seg');
            let group = null;
            for (const o of item.options) {
                const b = new Gtk.ToggleButton({label: o.title, has_frame: false, active: same(o.value, value), group});
                group ??= b;
                b.connect('toggled', () => b.active && !same(o.value, value) && this._set(item, o.value));
                control.append(b);
            }
        } else if (item.style === 'swatches') {
            control = new Gtk.Box({spacing: 6, valign: Gtk.Align.CENTER});
            for (const o of item.options) {
                const b = new Gtk.Button({has_frame: false, tooltip_text: o.title});
                b.add_css_class('aki-swatch');
                if (same(o.value, value))
                    b.add_css_class('on');
                const css = new Gtk.CssProvider();
                const c = o.color ?? {r: 128, g: 128, b: 128};
                css.load_from_string(`button { background: rgb(${c.r}, ${c.g}, ${c.b}); }`);
                b.get_style_context().add_provider(css, Gtk.STYLE_PROVIDER_PRIORITY_USER);
                b.connect('clicked', () => this._set(item, o.value));
                control.append(b);
            }
        } else {
            const titles = item.options.map(o => o.title);
            control = Gtk.DropDown.new_from_strings(titles);
            control.valign = Gtk.Align.CENTER;
            control.selected = Math.max(0, item.options.findIndex(o => same(o.value, value)));
            control.connect('notify::selected', () => {
                const o = item.options[control.selected];
                if (o && !same(o.value, value))
                    this._set(item, o.value);
            });
        }
        return this._row(item, control);
    }

    /** Something to do once: its goal, what it is, why, and its button (Get started). */
    _task(item) {
        const box = new Gtk.Box({orientation: Gtk.Orientation.VERTICAL, spacing: 4});
        const top = new Gtk.Box({spacing: 10});
        top.append(icon(item.done ? 'checkmark.circle.fill' : 'circle.dashed', 16, [item.done ? 'aki-green' : 'aki-caption']));
        top.append(label(item.title, ['aki-card-title'], {hexpand: true, wrap: true}));
        if (item.done)
            top.append(label(_('Allowed'), ['aki-pill-ok']));
        box.append(top);
        if (item.display)
            box.append(label(item.display, ['aki-text'], {wrap: true, margin_start: 26}));
        if (item.caption)
            box.append(label(item.caption, ['aki-caption'], {wrap: true, margin_start: 26}));
        const b = this._button(item.actionTitle, item, !item.done);
        b.halign = Gtk.Align.START;
        b.margin_start = 26;
        b.margin_top = 4;
        box.append(b);
        return box;
    }

    /** A shortcut: click, press the new keys (esc cancels); written to GNOME's settings. */
    _shortcut(item) {
        const b = new Gtk.Button({label: item.display || '—', has_frame: false, valign: Gtk.Align.CENTER});
        b.add_css_class('aki-keys');
        if (!this.keys) {
            b.sensitive = false;
            return this._row(item, b);
        }
        b.connect('clicked', () => {
            this._recording = true;
            b.label = _('Press the keys…');
            b.add_css_class('recording');
            const keys = new Gtk.EventControllerKey();
            const done = () => {
                this._recording = false;
                this.window.remove_controller(keys);
                b.remove_css_class('recording');
            };
            keys.connect('key-pressed', (c, keyval, code, state) => {
                if (keyval === Gdk.KEY_Escape) {
                    done();
                    b.label = item.display || '—';
                    return true;
                }
                const mods = state & Gtk.accelerator_get_default_mod_mask();
                // A modifier alone: wait for the key. A combo needs Ctrl, Alt or Super (F-keys alone are fine).
                if ([Gdk.KEY_Shift_L, Gdk.KEY_Shift_R, Gdk.KEY_Control_L, Gdk.KEY_Control_R, Gdk.KEY_Alt_L, Gdk.KEY_Alt_R,
                    Gdk.KEY_Super_L, Gdk.KEY_Super_R, Gdk.KEY_Meta_L, Gdk.KEY_Meta_R].includes(keyval))
                    return true;
                const fkey = keyval >= Gdk.KEY_F1 && keyval <= Gdk.KEY_F12;
                if (!fkey && !(mods & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SUPER_MASK)))
                    return true;
                const accel = Gtk.accelerator_name(Gdk.keyval_to_lower(keyval), mods);
                this.keys.set_strv(item.key, [accel]);
                done();
                const text = keysText(accel);
                b.label = text;
                this._send({keys: {[item.key]: text}});
                return true;
            });
            this.window.add_controller(keys);
        });
        return this._row(item, b);
    }
}

const app = new Adw.Application({application_id: APP_ID, flags: Gio.ApplicationFlags.HANDLES_COMMAND_LINE});
let win = null;
app.connect('command-line', (a, cmdline) => {
    const args = parseArgs(cmdline.get_arguments().slice(1));
    const start = async () => {
        if (!win) {
            Adw.StyleManager.get_default().color_scheme = Adw.ColorScheme.FORCE_DARK;
            const css = new Gtk.CssProvider();
            css.load_from_string(CSS);
            Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
            const aki = args.aki ?? GLib.find_program_in_path('aki');
            try {
                TEXTS = JSON.parse(await run(aki, ['strings'])).table ?? {};
            } catch (e) {}
            win = new SettingsWindow(a, aki);
            win.window.connect('close-request', () => {
                win = null;
                return false;
            });
        }
        win.open(args.page);
    };
    a.hold();
    start().finally(() => a.release());
    return 0;
});
app.run([imports.system.programInvocationName, ...ARGV]);
