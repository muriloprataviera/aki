// SPDX-License-Identifier: GPL-2.0-or-later
// The bridge to Aki's core: everything that isn't drawing is asked of the `aki` command
// (the same core the Mac app runs), so this extension stays a thin shell.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

let table = {};
/** The server this extension started: kept across a screen lock (GNOME turns the
 * extension off and on again), so turning it off for good still stops it. */
let server = null;
/** Bumped when the extension stops: a start still looking at the port is called off. */
let generation = 0;

/** Aki's text in the language in use (from the core's tables; English when it has none). */
export function _(english) {
    return table[english] ?? english;
}

/** The marking shortcut as Aki writes it ("⇧ Super A"). */
export function shortcutText(settings, key = 'mark') {
    const accel = settings.get_strv(key)[0] ?? '';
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

export class Aki {
    constructor(settings) {
        this._settings = settings;
    }

    /** The `aki` command: AKI_BIN, the setting, ~/.local/bin/aki, then the PATH. */
    get path() {
        const candidates = [
            GLib.getenv('AKI_BIN'),
            this._settings.get_string('aki-path'),
            GLib.build_filenamev([GLib.get_home_dir(), '.local', 'bin', 'aki']),
            GLib.find_program_in_path('aki'),
        ];
        return candidates.find(p => p && GLib.file_test(p, GLib.FileTest.IS_EXECUTABLE)) ?? null;
    }

    /** Runs `aki <args>` and resolves with its output (rejects when it fails). */
    run(args, input = null) {
        const path = this.path;
        if (!path)
            return Promise.reject(new Error('aki not found'));
        const flags = Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_PIPE |
            (input !== null ? Gio.SubprocessFlags.STDIN_PIPE : Gio.SubprocessFlags.NONE);
        const process = Gio.Subprocess.new([path, ...args], flags);
        return new Promise((resolve, reject) => {
            process.communicate_utf8_async(input, null, (p, result) => {
                try {
                    const [, stdout, stderr] = p.communicate_utf8_finish(result);
                    if (p.get_successful())
                        resolve(stdout);
                    else
                        reject(new Error(stderr || `aki ${args[0]} failed`));
                } catch (e) {
                    reject(e);
                }
            });
        });
    }

    async json(args, input = null) {
        return JSON.parse(await this.run(args, input));
    }

    /** Loads Aki's texts in the language in use. */
    async loadTexts() {
        try {
            table = (await this.json(['strings'])).table ?? {};
        } catch (e) {
            table = {};
        }
    }

    /** The agent sessions a mark can go to. */
    terminals() {
        return this.json(['terminals', '--json']);
    }

    /** Saves marks (and types them into their sessions' Orca tabs). */
    saveMarks(marks, {deliver = true} = {}) {
        return this.json(['mark-save', ...(deliver ? ['--deliver'] : [])], JSON.stringify(marks));
    }

    /** Starts Aki's local server (agents read marks through it) unless one already answers. */
    async ensureServer() {
        const port = GLib.getenv('AKI_PORT') ?? '3850';
        const mine = generation;
        if (server || await portAnswers(Number(port)) || mine !== generation)
            return;
        const path = this.path;
        if (!path)
            return;
        const started = Gio.Subprocess.new([path, 'serve', '--port', port, '--with-parent'], Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_SILENCE);
        server = started;
        started.wait_async(null, () => {
            if (server === started)
                server = null;
        });
    }

    stopServer() {
        generation++;
        server?.force_exit();
        server = null;
    }
}

function portAnswers(port) {
    return new Promise(resolve => {
        const client = new Gio.SocketClient({timeout: 1});
        client.connect_to_host_async('127.0.0.1', port, null, (c, result) => {
            try {
                c.connect_to_host_finish(result).close(null);
                resolve(true);
            } catch (e) {
                resolve(false);
            }
        });
    });
}
