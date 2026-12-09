// SPDX-License-Identifier: GPL-2.0-or-later
// Aki's pin in the top bar (the Mac's menu bar item): mark the screen, see the queue.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GObject from 'gi://GObject';
import St from 'gi://St';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

import {_} from './aki.js';

export const Indicator = GObject.registerClass(
class AkiIndicator extends PanelMenu.Button {
    _init(extension, marking) {
        super._init(0.5, 'Aki');
        this._marking = marking;
        this._extension = extension;
        this.add_child(new St.Icon({
            gicon: Gio.icon_new_for_string(`${extension.path}/icons/aki-pin-symbolic.svg`),
            style_class: 'system-status-icon',
        }));
        // Built each time it opens: it shows how things are right now.
        this.menu.connect('open-state-changed', (_menu, open) => {
            if (open)
                this._build();
        });
        this._build();
    }

    _build() {
        this.menu.removeAll();
        const mark = new PopupMenu.PopupMenuItem(_('Mark the screen'));
        mark.add_child(new St.Label({text: '⇧ Super A', style_class: 'aki-menu-keys', x_expand: true, x_align: Clutter.ActorAlign.END}));
        // The same way as the shortcut (the overview goes first).
        mark.connect('activate', () => this._extension._open());
        this.menu.addMenuItem(mark);
        // Hidden from its own menu: this is the way back.
        const sidebar = this._extension._sidebar;
        if (sidebar?.state()?.hidden) {
            const show = new PopupMenu.PopupMenuItem(_('Show the sidebar'));
            show.connect('activate', () => sidebar.perform('showbar'));
            this.menu.addMenuItem(show);
        }
        const queued = this._marking.queue.length;
        if (queued) {
            const send = new PopupMenu.PopupMenuItem(`${_('Send all')} (${queued})`);
            send.connect('activate', () => this._marking.sendAll());
            this.menu.addMenuItem(send);
        }
    }
});
