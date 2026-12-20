// SPDX-License-Identifier: GPL-2.0-or-later
// Aki for GNOME: the shortcut (⇧Super+A by default) opens marking; marks go to Aki's
// core (the `aki` command), which saves them and types them into your agent's Orca tab.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {Aki, _, shortcutText} from './aki.js';
import {Indicator} from './indicator.js';
import {Marking} from './marking.js';
import {Sidebar} from './sidebar.js';

// Only when the shell runs with AKI_SHELL_TEST=1 (a test shell, never yours): lets a
// test drive marking without a mouse or a keyboard.
const TEST_IFACE = `<node><interface name="ai.useaki.Aki.Test">
  <method name="Open"/>
  <method name="Click"><arg type="d" direction="in"/><arg type="d" direction="in"/></method>
  <method name="Drag"><arg type="d" direction="in"/><arg type="d" direction="in"/><arg type="d" direction="in"/><arg type="d" direction="in"/></method>
  <method name="Hover"><arg type="d" direction="in"/><arg type="d" direction="in"/></method>
  <method name="Type"><arg type="s" direction="in"/></method>
  <method name="Key"><arg type="s" direction="in"/></method>
  <method name="State"><arg type="s" direction="out"/></method>
  <method name="Shot"><arg type="s" direction="in"/><arg type="b" direction="out"/></method>
  <method name="Sidebar"><arg type="s" direction="out"/></method>
  <method name="Pointer"><arg type="d" direction="in"/><arg type="d" direction="in"/></method>
  <method name="Leave"/>
  <method name="PointerClick"><arg type="d" direction="in"/><arg type="d" direction="in"/></method>
  <method name="Perform"><arg type="s" direction="in"/></method>
  <method name="Core"><arg type="s" direction="in"/></method>
  <method name="RightClick"><arg type="d" direction="in"/><arg type="d" direction="in"/></method>
  <method name="OpenMenu"/>
  <method name="PickAt"><arg type="d" direction="in"/><arg type="d" direction="in"/><arg type="s" direction="out"/></method>
  <method name="RealMove"><arg type="d" direction="in"/><arg type="d" direction="in"/></method>
  <method name="RealClick"><arg type="d" direction="in"/><arg type="d" direction="in"/></method>
  <method name="RealButton"><arg type="b" direction="in"/></method>
  <method name="RealType"><arg type="s" direction="in"/></method>
  <method name="RealKey"><arg type="s" direction="in"/></method>
</interface></node>`;

// "Quit Aki": off until the next login. GNOME turns extensions off and on again around the
// lock screen; this stays as long as GNOME runs (a login starts it anew).
let quitUntilLogin = false;

export default class AkiExtension extends Extension {
    _placeWindow(win) {
        const id = win.get_gtk_application_id?.();
        if (id !== 'ai.useaki.Aki.History' && id !== 'ai.useaki.Aki.Settings')
            return;
        // History floats over the others (as on the Mac); Settings too, so asking for one
        // with the other open brings it in front (the last one asked for is on top).
        win.make_above();
        // A window that was starting, shown after another of Aki's windows was asked for
        // (it was slow to start): the last one asked for stays in front. Only the window
        // asked for, within 5 s (never one opened later, like History's zoom).
        const askedAt = this._starting?.get(id);
        this._starting?.delete(id);
        if (askedAt && Date.now() - askedAt < 5000 && this._wanted && this._wanted !== id) {
            const wanted = global.get_window_actors().map(w => w.meta_window)
                .find(w => w.get_gtk_application_id?.() === this._wanted);
            if (wanted)
                Main.activateWindow(wanted);
        }
        const area = win.get_work_area_for_monitor(Main.layoutManager.primaryIndex);
        const frame = win.get_frame_rect();
        win.move_frame(true, area.x + Math.round((area.width - frame.width) / 2),
            area.y + Math.round((area.height - frame.height) / 2));
    }

    /** Settings, its own window (settings.js), on one page when asked. A second call goes
     * to the window already open. */
    _openSettings(page) {
        const aki = this._aki.path;
        if (!aki)
            return;
        const args = ['gjs', '-m', GLib.build_filenamev([this.path, 'settings.js']), '--aki', aki];
        if (page)
            args.push('--page', page);
        try {
            Gio.Subprocess.new(args, Gio.SubprocessFlags.NONE);
        } catch (e) {
            logError(e, 'Aki settings');
        }
        this._raiseLater('ai.useaki.Aki.Settings');
    }

    /** Aki's window to the front, whether it was open behind others or is only starting:
     * the shell brings it up (GTK can't on Wayland without the shell's say-so; left alone,
     * GNOME only says "is ready"). A window that takes a while to start (Settings, beside
     * an open History) is looked for again until it shows, for up to 5 s. */
    _raiseLater(appId) {
        this._wanted = appId;
        // Starting only when none of its windows is open yet (one already open is just
        // brought up; nothing of it is waited for).
        const open = global.get_window_actors().some(w => w.meta_window.get_gtk_application_id?.() === appId);
        this._starting ??= new Map();
        if (open)
            this._starting.delete(appId);
        else
            this._starting.set(appId, Date.now());
        if (this._raising)
            GLib.source_remove(this._raising);
        let tries = 0;
        this._raising = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 200, () => {
            const win = global.get_window_actors().map(w => w.meta_window)
                .find(w => w.get_gtk_application_id?.() === appId);
            if (win)
                Main.activateWindow(win);
            if (win || ++tries >= 25) {
                this._raising = 0;
                return GLib.SOURCE_REMOVE;
            }
            return GLib.SOURCE_CONTINUE;
        });
    }

    /** History, its own window (history.js): one session's marks, the sessions tab, or all.
     * A second call goes to the window already open. */
    /** History, if it's running (it only hides when closed), quits too. */
    _quitHistory() {
        let running = false;
        try {
            [running] = Gio.DBus.session.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
                'NameHasOwner', new GLib.Variant('(s)', ['ai.useaki.Aki.History']), null, Gio.DBusCallFlags.NONE, 500, null).deepUnpack();
        } catch (e) {}
        if (!running)
            return;
        try {
            Gio.Subprocess.new(['gjs', '-m', GLib.build_filenamev([this.path, 'history.js']), '--quit'], Gio.SubprocessFlags.NONE);
        } catch (e) {
            logError(e, 'Aki history');
        }
    }

    /** Settings, if open, closes too (and with it its `aki settings`). */
    _quitSettings() {
        for (const w of global.get_window_actors().map(a => a.meta_window)) {
            if (w.get_gtk_application_id?.() === 'ai.useaki.Aki.Settings')
                w.delete(global.get_current_time());
        }
    }

    _openHistory(id, toggle = false) {
        const aki = this._aki.path;
        if (!aki) {
            Main.notify('Aki', _('History'));
            return;
        }
        const args = ['gjs', '-m', GLib.build_filenamev([this.path, 'history.js']), '--aki', aki,
            '--mark-keys', shortcutText(this._settings), '--history-keys', shortcutText(this._settings, 'history')];
        if (toggle)
            args.push('--toggle');
        if (id === '@sessions')
            args.push('--sessions');
        else if (id)
            args.push('--session', id);
        try {
            Gio.Subprocess.new(args, Gio.SubprocessFlags.NONE);
        } catch (e) {
            logError(e, 'Aki history');
        }
        // Already open (it only hides when closed): the shell brings it up.
        this._raiseLater('ai.useaki.Aki.History');
    }

    enable() {
        if (quitUntilLogin)
            return;
        this._settings = this.getSettings();
        // Aki's windows open centred, and History floats over the others (as on the Mac):
        // GTK can't place its own windows on Wayland, the shell can.
        this._windowCreated = global.display.connect('window-created', (d, win) => {
            const shown = win.connect('shown', () => {
                win.disconnect(shown);
                this._placeWindow(win);
            });
        });
        this._aki = new Aki(this._settings);
        this._marking = new Marking(this._aki, this._settings);
        const marking = this._marking;
        this._aki.loadTexts().then(() => {
            // Its menu in the language in use, once the texts are in (and only for this
            // turning on: turned off and on again meanwhile, the newer one builds it).
            if (this._marking !== marking)
                return;
            this._indicator = new Indicator(this, this._marking);
            Main.panel.addToStatusArea(this.uuid, this._indicator);
            this._sidebar = new Sidebar(this._aki, this._marking, this._settings);
            this._sidebar.onHistory = id => this._openHistory(id);
            this._sidebar.onPinMenu = () => this._indicator?.rebuild();
            this._sidebar.onSettings = page => this._openSettings(page);
            // "Quit Aki": the extension turns itself off (Extensions brings it back).
            // "Quit Aki": gone until the next login, as on the Mac (it stays on in Extensions).
            this._sidebar.onQuit = () => this._quitForNow();
            if (this._testHooks) {
                this._testHooks.sidebar = this._sidebar;
                this._testHooks.indicator = this._indicator;
            }
        }).catch(e => logError(e, 'Aki'));
        this._aki.ensureServer();
        Main.wm.addKeybinding('mark', this._settings, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT,
            Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW, () => this._open());
        Main.wm.addKeybinding('history', this._settings, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT,
            Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW, () => this._openHistory(null, true));
        if (GLib.getenv('AKI_SHELL_TEST') === '1') {
            this._testHooks = new TestHooks(this._marking);
            this._test = Gio.DBusExportedObject.wrapJSObject(TEST_IFACE, this._testHooks);
            this._test.export(Gio.DBus.session, '/ai/useaki/Aki/Test');
            this._testName = Gio.bus_own_name(Gio.BusType.SESSION, 'ai.useaki.Aki.Test', 0, null, null, null);
        }
    }

    disable() {
        if (!this._settings)
            return;  // (quit before: nothing was started)
        this._quitHistory();
        this._quitSettings();
        global.display.disconnect(this._windowCreated);
        if (this._raising) {
            GLib.source_remove(this._raising);
            this._raising = 0;
        }
        Main.wm.removeKeybinding('mark');
        Main.wm.removeKeybinding('history');
        this._indicator?.destroy();
        this._indicator = null;
        this._sidebar?.destroy();
        this._sidebar = null;
        this._testHooks = null;
        this._marking?.close();
        // Locked, the agents keep working and reading their marks: the server stays (it
        // goes with GNOME itself). Turned off for good, it goes now.
        if (!Main.sessionMode.isLocked)
            this._aki?.stopServer();
        this._test?.unexport();
        if (this._testName)
            Gio.bus_unown_name(this._testName);
        this._test = null;
        this._testName = 0;
        this._marking = null;
        this._aki = null;
        this._settings = null;
    }

    /** Everything off for this session; the extension stays on, so Aki is back at login. */
    _quitForNow() {
        quitUntilLogin = true;
        this._quitHistory();
        this._quitSettings();
        Main.wm.removeKeybinding('mark');
        Main.wm.removeKeybinding('history');
        this._indicator?.destroy();
        this._indicator = null;
        this._sidebar?.destroy();
        this._sidebar = null;
        this._marking?.close();
        this._aki?.stopServer();
    }

    _open() {
        // "Only my week": no marking, its shortcut included (as on the Mac).
        if (this._sidebar?.markingOff)
            return;
        const open = () => this._marking?.open().catch(e => Main.notify('Aki', String(e.message ?? e)));
        // The overview goes first, all the way: its picture isn't what you mean to mark.
        if (Main.overview.visible) {
            const id = Main.overview.connect('hidden', () => {
                Main.overview.disconnect(id);
                open();
            });
            Main.overview.hide();
        } else {
            open();
        }
    }
}

class TestHooks {
    constructor(marking) {
        this._marking = marking;
    }

    OpenAsync(_params, invocation) {
        this._marking.open().then(() => invocation.return_value(null),
            e => invocation.return_dbus_error('ai.useaki.Aki.Error', String(e)));
    }

    Click(x, y) {
        this._marking.pressAt(x, y);
        this._marking.releaseAt(x, y);
    }

    Drag(x1, y1, x2, y2) {
        this._marking.pressAt(x1, y1);
        this._marking.moveTo(x2, y2);
        this._marking.releaseAt(x2, y2);
    }

    Hover(x, y) {
        this._marking.moveTo(x, y);
    }

    Type(text) {
        this._marking.type(text);
    }

    Key(name) {
        if (name === 'Return')
            this._marking._commit(true);
        else if (name === 'CtrlReturn')
            this._marking.sendAll();
        else if (name === 'Tab')
            this._marking.nextSession(1);
        else if (name === 'Escape')
            this._marking.escape();
    }

    State() {
        return JSON.stringify(this._marking.state());
    }

    // A real pointer and keyboard (the seat's virtual devices): events go through
    // GNOME's picking, focus and grabs, as a person's would.
    _devices() {
        if (!this._pointerDevice) {
            const seat = Clutter.get_default_backend().get_default_seat();
            this._pointerDevice = seat.create_virtual_device(Clutter.InputDeviceType.POINTER_DEVICE);
            this._keyboardDevice = seat.create_virtual_device(Clutter.InputDeviceType.KEYBOARD_DEVICE);
        }
        return [this._pointerDevice, this._keyboardDevice];
    }

    OpenMenu() {
        this.indicator?.menu.open();
    }

    PickAt(x, y) {
        const actor = global.stage.get_actor_at_pos(Clutter.PickMode.REACTIVE, x, y);
        return `${actor?.constructor?.name ?? 'none'} ${actor?.name ?? ''} ${actor?.style_class ?? ''}`;
    }

    RealMove(x, y) {
        const [pointer] = this._devices();
        pointer.notify_absolute_motion(GLib.get_monotonic_time(), x, y);
    }

    RealClick(x, y) {
        const [pointer] = this._devices();
        pointer.notify_absolute_motion(GLib.get_monotonic_time(), x, y);
        pointer.notify_button(GLib.get_monotonic_time(), Clutter.BUTTON_PRIMARY, Clutter.ButtonState.PRESSED);
        pointer.notify_button(GLib.get_monotonic_time() + 1, Clutter.BUTTON_PRIMARY, Clutter.ButtonState.RELEASED);
    }

    RealButton(down) {
        const [pointer] = this._devices();
        pointer.notify_button(GLib.get_monotonic_time(), Clutter.BUTTON_PRIMARY,
            down ? Clutter.ButtonState.PRESSED : Clutter.ButtonState.RELEASED);
    }

    _keyval(keyval, ctrl = false) {
        const [, keyboard] = this._devices();
        const t = GLib.get_monotonic_time();
        if (ctrl)
            keyboard.notify_keyval(t, Clutter.KEY_Control_L, Clutter.KeyState.PRESSED);
        keyboard.notify_keyval(t + 1, keyval, Clutter.KeyState.PRESSED);
        keyboard.notify_keyval(t + 2, keyval, Clutter.KeyState.RELEASED);
        if (ctrl)
            keyboard.notify_keyval(t + 3, Clutter.KEY_Control_L, Clutter.KeyState.RELEASED);
    }

    RealType(text) {
        for (const ch of text)
            this._keyval(Clutter.unicode_to_keysym(ch.codePointAt(0)));
    }

    RealKey(name) {
        const keys = {Return: [Clutter.KEY_Return], CtrlReturn: [Clutter.KEY_Return, true], Escape: [Clutter.KEY_Escape], Tab: [Clutter.KEY_Tab]};
        this._keyval(...keys[name]);
    }

    Sidebar() {
        return JSON.stringify(this.sidebar?.state() ?? null);
    }

    /** The pointer at (x, y) on the sidebar, as if it moved there. */
    Pointer(x, y) {
        this.sidebar?.move(x, y);
    }

    Leave() {
        this.sidebar?.leave();
    }

    PointerClick(x, y) {
        this.sidebar?.click(x, y);
    }

    RightClick(x, y) {
        this.sidebar?.click(x, y, 3);
    }

    /** A card's or the menu's action, by its key. */
    Perform(key) {
        this.sidebar?.perform(key);
    }

    /** A line straight to the core (as the shell sends them). */
    Core(json) {
        this.sidebar?._send(JSON.parse(json));
    }

    ShotAsync([path], invocation) {
        const stream = Gio.File.new_for_path(path).replace(null, false, Gio.FileCreateFlags.NONE, null);
        new Shell.Screenshot().screenshot(false, stream, (s, result) => {
            try {
                s.screenshot_finish(result);
                stream.close(null);
                invocation.return_value(new GLib.Variant('(b)', [true]));
            } catch (e) {
                invocation.return_value(new GLib.Variant('(b)', [false]));
            }
        });
    }
}
