// SPDX-License-Identifier: GPL-2.0-or-later
// What Aki's own windows (History, Settings) share: running `aki`, the bar's icons and
// agent marks drawn in GTK, small buttons. Each window only lays out what the core sends.

import Gio from 'gi://Gio';
import GioUnix from 'gi://GioUnix';
import Gtk from 'gi://Gtk?version=4.0';
import Cairo from 'cairo';

import {OPTICAL_SCALE, OUTLINES} from './glyphs.js';
import {ICON_NAMES, drawIcon} from './icons.js';

/** Runs `aki …` and gives its output. */
export function run(aki, args) {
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

export function rgba(c) {
    return `rgba(${c.r}, ${c.g}, ${c.b}, ${c.a ?? 1})`;
}

export function label(text, classes = [], props = {}) {
    const l = new Gtk.Label({label: text ?? '', xalign: 0, ...props});
    for (const c of classes)
        l.add_css_class(c);
    return l;
}

/** Which outline draws each agent's mark (glyphs.js), as on the bar. */
export const OUTLINE = {claude: 'claude', codex: 'openai', gemini: 'gemini', grok: 'grok', cursor: 'cursor', opencode: 'opencode'};

/** An agent's mark, in the text's colour (the Mac's AgentGlyphView). */
export function agentGlyph(agent, size, tooltip) {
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

/** The core's icon names (the Mac's SF Symbols) as GNOME's own symbolic icons, best first. */
const SYSTEM = {
    'checklist': ['checkbox-checked-symbolic'],
    'gearshape.fill': ['emblem-system-symbolic'],
    'paintbrush.fill': ['applications-graphics-symbolic'],
    'keyboard.fill': ['input-keyboard-symbolic'],
    'person.crop.circle.fill': ['avatar-default-symbolic'],
    'chart.bar.fill': ['utilities-system-monitor-symbolic', 'x-office-spreadsheet-symbolic'],
    'macwindow.on.rectangle': ['focus-windows-symbolic', 'window-new-symbolic'],
    'internaldrive.fill': ['drive-harddisk-symbolic'],
    'heart': ['emblem-favorite-symbolic', 'starred-symbolic'],
    'power': ['system-shutdown-symbolic'],
    'arrow.counterclockwise': ['edit-undo-symbolic'],
    'terminal': ['utilities-terminal-symbolic'],
    'gauge.with.dots.needle.50percent': ['power-profile-balanced-symbolic'],
    'chevron.down': ['pan-down-symbolic'],
    'chevron.right.small': ['pan-end-symbolic'],
    'circle.dashed': ['radio-symbolic', 'media-record-symbolic'],
};

/** One of the bar's own icons (icons.js), in the text's colour; else the system's. */
export function icon(name, size, classes = []) {
    let w;
    if (ICON_NAMES.includes(name)) {
        w = new Gtk.DrawingArea({content_width: size, content_height: size, valign: Gtk.Align.CENTER});
        w.set_draw_func((a, cr) => {
            const c = a.get_color();
            cr.setSourceRGBA(c.red, c.green, c.blue, c.alpha);
            drawIcon(cr, name, size / 2, size / 2, size);
        });
    } else {
        w = new Gtk.Image({gicon: Gio.ThemedIcon.new_from_names(SYSTEM[name] ?? [name]), pixel_size: size, valign: Gtk.Align.CENTER});
    }
    for (const c of classes)
        w.add_css_class(c);
    return w;
}

/** The core's app names as this system's .desktop ids, best first ("orca.desktop" is
 * GNOME's screen reader: the terminals app is orca-ide). */
export const DESKTOP_IDS = {orca: ['orca-ide']};

/** An app's own icon (the core's app name), or nothing. */
export function appIcon(id, size) {
    const info = id && (DESKTOP_IDS[id] ?? [id]).map(d => GioUnix.DesktopAppInfo.new(`${d}.desktop`)).find(Boolean);
    const icon = info?.get_icon();
    return icon ? new Gtk.Image({gicon: icon, pixel_size: size, valign: Gtk.Align.CENTER}) : null;
}

/** A small dark pill (the Mac's compact settings button): an icon, a text, or both. */
export function compactButton(symbol, text, tooltip, onClick) {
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

export function iconButton(name, tooltip, onClick) {
    const b = new Gtk.Button({tooltip_text: tooltip, has_frame: false, valign: Gtk.Align.CENTER});
    b.set_child(icon(name, 10));
    b.add_css_class('aki-act');
    b.connect('clicked', onClick);
    return b;
}
