// SPDX-License-Identifier: GPL-2.0-or-later
// Aki for GNOME: the shortcut (⇧Super+A by default) opens marking; marks go to Aki's
// core (the `aki` command), which saves them and types them into your agent's Orca tab.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {Aki} from './aki.js';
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
  <method name="Terminals"><arg type="s" direction="in"/></method>
</interface></node>`;

export default class AkiExtension extends Extension {
    enable() {
        this._settings = this.getSettings();
        this._aki = new Aki(this._settings);
        this._marking = new Marking(this._aki, this._settings);
        this._aki.loadTexts().then(() => {
            // Its menu in the language in use, once the texts are in.
            if (!this._marking)
                return;
            this._indicator = new Indicator(this, this._marking);
            Main.panel.addToStatusArea(this.uuid, this._indicator);
            this._sidebar = new Sidebar(this._aki, this._marking);
            if (this._testHooks)
                this._testHooks.sidebar = this._sidebar;
        }).catch(e => logError(e, 'Aki'));
        this._aki.ensureServer();
        Main.wm.addKeybinding('mark', this._settings, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT,
            Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW, () => this._open());
        if (GLib.getenv('AKI_SHELL_TEST') === '1') {
            this._testHooks = new TestHooks(this._marking);
            this._test = Gio.DBusExportedObject.wrapJSObject(TEST_IFACE, this._testHooks);
            this._test.export(Gio.DBus.session, '/ai/useaki/Aki/Test');
            this._testName = Gio.bus_own_name(Gio.BusType.SESSION, 'ai.useaki.Aki.Test', 0, null, null, null);
        }
    }

    disable() {
        Main.wm.removeKeybinding('mark');
        this._indicator?.destroy();
        this._indicator = null;
        this._sidebar?.destroy();
        this._sidebar = null;
        this._testHooks = null;
        this._marking?.close();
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

    _open() {
        if (Main.overview.visible)
            Main.overview.hide();
        this._marking.open().catch(e => Main.notify('Aki', String(e.message ?? e)));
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

    Sidebar() {
        return JSON.stringify(this.sidebar?.state() ?? null);
    }

    /** The pointer at (x, y) on the sidebar, as if it moved there. */
    Pointer(x, y) {
        this.sidebar?._pointer(x, y);
    }

    Leave() {
        this.sidebar?._expand(false);
    }

    PointerClick(x, y) {
        this.sidebar?._pointer(x, y);
        this.sidebar?._click(x, y);
    }

    /** Sessions given by the test (a JSON array, as `aki terminals --watch` prints them). */
    Terminals(json) {
        this.sidebar?._watcher?.force_exit();
        this.sidebar._stopped = true;
        this.sidebar?.setTerminals(JSON.parse(json));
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
