// SPDX-License-Identifier: GPL-2.0-or-later
// Aki's icons, drawn with Cairo (the Mac's are Apple's symbols, which can't ship here).
// Each draws in a box `size` wide centred on (cx, cy), in the colour already set.

import GLib from 'gi://GLib';

const TAU = Math.PI * 2;

function stroke(cr, k, width = 0.11) {
    cr.setLineWidth(Math.max(1, k * width));
    cr.setLineCap(1);  // round
    cr.setLineJoin(1);
    cr.stroke();
}

function circle(cr, x, y, r) {
    cr.newSubPath();
    cr.arc(x, y, r, 0, TAU);
}

const ICONS = {
    viewfinder(cr, k) {
        const a = 0.42, b = 0.18;
        for (const [sx, sy] of [[-1, -1], [1, -1], [1, 1], [-1, 1]]) {
            cr.moveTo(sx * a * k, sy * (a - b) * k);
            cr.lineTo(sx * a * k, sy * a * k);
            cr.lineTo(sx * (a - b) * k, sy * a * k);
        }
        stroke(cr, k);
        circle(cr, 0, 0, 0.1 * k);
        cr.fill();
    },
    history(cr, k) {
        cr.newSubPath();
        cr.arc(0, 0, 0.38 * k, -Math.PI * 0.95, Math.PI * 0.7);
        stroke(cr, k);
        // The arrow head at the start of the loop.
        const hx = -0.38 * k, hy = -0.06 * k;
        cr.moveTo(hx - 0.13 * k, hy - 0.12 * k);
        cr.lineTo(hx, hy + 0.02 * k);
        cr.lineTo(hx + 0.12 * k, hy - 0.13 * k);
        stroke(cr, k);
        cr.moveTo(0, -0.2 * k);
        cr.lineTo(0, 0);
        cr.lineTo(0.14 * k, 0.1 * k);
        stroke(cr, k);
    },
    gear(cr, k) {
        const teeth = 8;
        cr.newSubPath();
        for (let i = 0; i < teeth * 2; i++) {
            const r = (i % 2 ? 0.33 : 0.45) * k;
            const a0 = (i / (teeth * 2)) * TAU, a1 = ((i + 1) / (teeth * 2)) * TAU;
            cr.lineTo(Math.cos(a0) * r, Math.sin(a0) * r);
            cr.lineTo(Math.cos(a1) * r, Math.sin(a1) * r);
        }
        cr.closePath();
        circle(cr, 0, 0, 0.14 * k);
        cr.setFillRule(1);  // even-odd
        cr.fill();
    },
    pin(cr, k, fill = false) {
        cr.save();
        cr.rotate(Math.PI / 4);
        cr.moveTo(-0.16 * k, -0.42 * k);
        cr.lineTo(0.16 * k, -0.42 * k);
        cr.lineTo(0.12 * k, -0.12 * k);
        cr.lineTo(0.26 * k, 0.04 * k);
        cr.lineTo(-0.26 * k, 0.04 * k);
        cr.lineTo(-0.12 * k, -0.12 * k);
        cr.closePath();
        if (fill)
            cr.fillPreserve();
        stroke(cr, k, 0.1);
        cr.moveTo(0, 0.04 * k);
        cr.lineTo(0, 0.44 * k);
        stroke(cr, k, 0.1);
        cr.restore();
    },
    'pin.fill'(cr, k) {
        ICONS.pin(cr, k, true);
    },
    'pin.slash'(cr, k) {
        ICONS.pin(cr, k);
        cr.moveTo(-0.4 * k, -0.4 * k);
        cr.lineTo(0.4 * k, 0.4 * k);
        stroke(cr, k);
    },
    eye(cr, k) {
        cr.moveTo(-0.46 * k, 0);
        cr.curveTo(-0.2 * k, -0.36 * k, 0.2 * k, -0.36 * k, 0.46 * k, 0);
        cr.curveTo(0.2 * k, 0.36 * k, -0.2 * k, 0.36 * k, -0.46 * k, 0);
        cr.closePath();
        stroke(cr, k, 0.1);
        circle(cr, 0, 0, 0.13 * k);
        cr.fill();
    },
    'eye.slash'(cr, k) {
        ICONS.eye(cr, k);
        cr.moveTo(-0.38 * k, -0.38 * k);
        cr.lineTo(0.38 * k, 0.38 * k);
        stroke(cr, k, 0.1);
    },
    sparkle(cr, k) {
        const r = 0.46 * k, w = 0.1 * k;
        cr.moveTo(0, -r);
        cr.curveTo(w, -w, w, -w, r, 0);
        cr.curveTo(w, w, w, w, 0, r);
        cr.curveTo(-w, w, -w, w, -r, 0);
        cr.curveTo(-w, -w, -w, -w, 0, -r);
        cr.closePath();
        cr.fill();
    },
    // Aki's own pin (the mark): a speech-bubble ring with its tail at the lower left.
    'aki.pin'(cr, k) {
        const r = 0.36 * k;
        cr.newSubPath();
        cr.arc(0.06 * k, -0.04 * k, r, 0, TAU);
        cr.moveTo(-0.22 * k, 0.18 * k);
        cr.lineTo(-0.44 * k, 0.44 * k);
        cr.lineTo(-0.06 * k, 0.3 * k);
        cr.closePath();
        circle(cr, 0.06 * k, -0.04 * k, 0.13 * k);
        cr.setFillRule(1);
        cr.fill();
    },
    // Aki's mark in colour (the Mac's pin): red bubble, white edge, dark dot, soft shadow.
    'aki.mark'(cr, k) {
        const u = k / 53;
        const P = (x, y) => [(x - 42.5) * u, (y - 40.5) * u];
        const bubble = () => {
            const [cx, cy] = P(42, 40), r = 24 * u;
            cr.newPath();
            cr.arc(cx, cy, r, -Math.PI / 2, Math.atan2(60.2 - 40, 29 - 42));
            cr.lineTo(...P(18, 65));
            cr.lineTo(...P(22, 54.4));
            cr.arc(cx, cy, r, Math.atan2(54.4 - 40, 22 - 42), 3 * Math.PI / 2);
            cr.closePath();
        };
        cr.save();
        cr.translate(0, 1);
        bubble();
        cr.setSourceRGBA(0, 0, 0, 0.3);
        cr.setLineWidth(6 * u);
        cr.setLineJoin(1);
        cr.strokePreserve();
        cr.restore();
        bubble();
        cr.setSourceRGBA(1, 1, 1, 1);
        cr.setLineWidth(4 * u);
        cr.setLineJoin(1);
        cr.strokePreserve();
        cr.setSourceRGBA(1, 0x3b / 255, 0x1f / 255, 1);
        cr.fill();
        const [dx, dy] = P(42, 40);
        circle(cr, dx, dy, 8 * u);
        cr.setSourceRGBA(0x14 / 255, 0x14 / 255, 0x14 / 255, 1);
        cr.fill();
    },
    dot(cr, k) {
        circle(cr, 0, 0, 0.5 * k);
        cr.fill();
    },
    'resize.nwse'(cr, k) {
        cr.moveTo(-0.3 * k, -0.3 * k);
        cr.lineTo(0.3 * k, 0.3 * k);
        cr.moveTo(-0.3 * k, -0.05 * k);
        cr.lineTo(-0.3 * k, -0.3 * k);
        cr.lineTo(-0.05 * k, -0.3 * k);
        cr.moveTo(0.3 * k, 0.05 * k);
        cr.lineTo(0.3 * k, 0.3 * k);
        cr.lineTo(0.05 * k, 0.3 * k);
        stroke(cr, k, 0.12);
    },
    'resize.nesw'(cr, k) {
        cr.save();
        cr.scale(-1, 1);
        ICONS['resize.nwse'](cr, k);
        cr.restore();
    },
    'arrow.up.right'(cr, k) {
        cr.moveTo(-0.28 * k, 0.28 * k);
        cr.lineTo(0.28 * k, -0.28 * k);
        cr.moveTo(-0.12 * k, -0.28 * k);
        cr.lineTo(0.28 * k, -0.28 * k);
        cr.lineTo(0.28 * k, 0.12 * k);
        stroke(cr, k, 0.14);
    },
    'chevron.right'(cr, k) {
        cr.moveTo(-0.14 * k, -0.34 * k);
        cr.lineTo(0.18 * k, 0);
        cr.lineTo(-0.14 * k, 0.34 * k);
        stroke(cr, k, 0.16);
    },
    tray(cr, k) {
        cr.moveTo(-0.42 * k, 0.02 * k);
        cr.lineTo(-0.3 * k, -0.34 * k);
        cr.lineTo(0.3 * k, -0.34 * k);
        cr.lineTo(0.42 * k, 0.02 * k);
        cr.lineTo(0.42 * k, 0.34 * k);
        cr.lineTo(-0.42 * k, 0.34 * k);
        cr.closePath();
        cr.fill();
    },
    // The tray with lines in it (marks already with the agent).
    'tray.full'(cr, k) {
        ICONS.tray(cr, k);
        cr.save();
        cr.setOperator(0);  // clear: two lines cut out of it
        cr.setLineWidth(Math.max(1, 0.08 * k));
        for (const y of [-0.18, -0.04]) {
            cr.moveTo(-0.2 * k, y * k);
            cr.lineTo(0.2 * k, y * k);
        }
        cr.stroke();
        cr.restore();
    },
    // A spinner: an arc turning with the clock (its card repaints while one shows).
    spinner(cr, k) {
        const turn = (GLib.get_monotonic_time() / 1e6 * 1.6 % 1) * TAU;
        cr.arc(0, 0, 0.36 * k, turn, turn + TAU * 0.7);
        stroke(cr, k, 0.13);
    },
    'checkmark.circle.fill'(cr, k) {
        circle(cr, 0, 0, 0.46 * k);
        cr.fill();
        cr.save();
        cr.setOperator(0);
        cr.moveTo(-0.2 * k, 0.02 * k);
        cr.lineTo(-0.05 * k, 0.17 * k);
        cr.lineTo(0.22 * k, -0.14 * k);
        stroke(cr, k, 0.12);
        cr.restore();
    },
    'text.cursor'(cr, k) {
        cr.moveTo(0, -0.38 * k);
        cr.lineTo(0, 0.38 * k);
        cr.moveTo(-0.16 * k, -0.42 * k);
        cr.curveTo(-0.04 * k, -0.42 * k, 0, -0.38 * k, 0, -0.3 * k);
        cr.curveTo(0, -0.38 * k, 0.04 * k, -0.42 * k, 0.16 * k, -0.42 * k);
        cr.moveTo(-0.16 * k, 0.42 * k);
        cr.curveTo(-0.04 * k, 0.42 * k, 0, 0.38 * k, 0, 0.3 * k);
        cr.curveTo(0, 0.38 * k, 0.04 * k, 0.42 * k, 0.16 * k, 0.42 * k);
        stroke(cr, k, 0.1);
    },
    'hand.raised.fill'(cr, k) {
        // Four fingers and a thumb on a palm.
        for (const [x, top] of [[-0.21, -0.26], [-0.07, -0.4], [0.07, -0.42], [0.21, -0.32]]) {
            cr.newSubPath();
            cr.arc(x * k, top * k, 0.06 * k, Math.PI, 0);
            cr.lineTo((x + 0.06) * k, 0.05 * k);
            cr.lineTo((x - 0.06) * k, 0.05 * k);
            cr.closePath();
        }
        cr.fill();
        cr.moveTo(-0.27 * k, 0);
        cr.lineTo(0.27 * k, 0);
        cr.curveTo(0.27 * k, 0.32 * k, 0.15 * k, 0.44 * k, 0, 0.44 * k);
        cr.curveTo(-0.15 * k, 0.44 * k, -0.27 * k, 0.32 * k, -0.27 * k, 0);
        cr.closePath();
        cr.fill();
        cr.moveTo(0.24 * k, 0.12 * k);
        cr.lineTo(0.42 * k, -0.06 * k);
        stroke(cr, k, 0.12);
    },
    'exclamationmark.triangle.fill'(cr, k) {
        cr.moveTo(0, -0.42 * k);
        cr.lineTo(0.46 * k, 0.38 * k);
        cr.lineTo(-0.46 * k, 0.38 * k);
        cr.closePath();
        cr.fill();
        cr.save();
        cr.setOperator(0);
        cr.moveTo(0, -0.12 * k);
        cr.lineTo(0, 0.1 * k);
        stroke(cr, k, 0.11);
        circle(cr, 0, 0.24 * k, 0.055 * k);
        cr.fill();
        cr.restore();
    },
    // Two arrows, one each way (move marks to another session).
    'arrow.left.arrow.right'(cr, k) {
        cr.moveTo(-0.4 * k, -0.14 * k);
        cr.lineTo(0.4 * k, -0.14 * k);
        cr.moveTo(0.22 * k, -0.32 * k);
        cr.lineTo(0.4 * k, -0.14 * k);
        cr.lineTo(0.22 * k, 0.04 * k);
        cr.moveTo(0.4 * k, 0.18 * k);
        cr.lineTo(-0.4 * k, 0.18 * k);
        cr.moveTo(-0.22 * k, 0);
        cr.lineTo(-0.4 * k, 0.18 * k);
        cr.lineTo(-0.22 * k, 0.36 * k);
        stroke(cr, k, 0.1);
    },
    // Done: a green disc with a white check, glowing (its own colours).
    'checkmark.done'(cr, k) {
        for (let i = 4; i >= 1; i--) {
            circle(cr, 0, 0, 0.46 * k + i * 0.08 * k);
            cr.setSourceRGBA(0.2, 0.78, 0.35, 0.1);
            cr.fill();
        }
        circle(cr, 0, 0, 0.46 * k);
        cr.setSourceRGBA(0.2, 0.78, 0.35, 1);
        cr.fill();
        cr.moveTo(-0.2 * k, 0.02 * k);
        cr.lineTo(-0.05 * k, 0.17 * k);
        cr.lineTo(0.22 * k, -0.14 * k);
        cr.setSourceRGBA(1, 1, 1, 1);
        stroke(cr, k, 0.12);
    },
    send(cr, k) {
        cr.moveTo(-0.42 * k, -0.36 * k);
        cr.lineTo(0.44 * k, 0);
        cr.lineTo(-0.42 * k, 0.36 * k);
        cr.lineTo(-0.26 * k, 0);
        cr.closePath();
        cr.fill();
    },
    check(cr, k) {
        circle(cr, 0, 0, 0.42 * k);
        stroke(cr, k, 0.1);
        cr.moveTo(-0.18 * k, 0);
        cr.lineTo(-0.04 * k, 0.14 * k);
        cr.lineTo(0.2 * k, -0.13 * k);
        stroke(cr, k, 0.12);
    },
    // A plain tick (the Mac's checkmark, bold).
    checkmark(cr, k) {
        cr.moveTo(-0.36 * k, 0.02 * k);
        cr.lineTo(-0.1 * k, 0.28 * k);
        cr.lineTo(0.38 * k, -0.26 * k);
        stroke(cr, k, 0.16);
    },
    // A bin: lid with its handle, then the can (the Mac's trash).
    trash(cr, k) {
        cr.moveTo(-0.4 * k, -0.28 * k);
        cr.lineTo(0.4 * k, -0.28 * k);
        cr.moveTo(-0.12 * k, -0.28 * k);
        cr.lineTo(-0.12 * k, -0.42 * k);
        cr.lineTo(0.12 * k, -0.42 * k);
        cr.lineTo(0.12 * k, -0.28 * k);
        stroke(cr, k, 0.1);
        cr.moveTo(-0.3 * k, -0.2 * k);
        cr.lineTo(-0.24 * k, 0.44 * k);
        cr.lineTo(0.24 * k, 0.44 * k);
        cr.lineTo(0.3 * k, -0.2 * k);
        stroke(cr, k, 0.1);
    },
    scope(cr, k) {
        circle(cr, 0, 0, 0.34 * k);
        stroke(cr, k, 0.1);
        for (const [x, y] of [[0, -1], [1, 0], [0, 1], [-1, 0]]) {
            cr.moveTo(x * 0.2 * k, y * 0.2 * k);
            cr.lineTo(x * 0.46 * k, y * 0.46 * k);
        }
        stroke(cr, k, 0.1);
    },
};

/** The icons every shell must draw (the parity check reads this list). */
export const ICON_NAMES = Object.keys(ICONS);

/** Draws the icon `name` in a box `size` wide centred on (cx, cy). */
export function drawIcon(cr, name, cx, cy, size) {
    const draw = ICONS[name];
    if (!draw)
        return false;
    cr.save();
    cr.translate(cx, cy);
    // In a group of its own: an icon's cut-outs (clear) never reach what's under it.
    cr.pushGroup();
    draw(cr, size);
    cr.popGroupToSource();
    cr.paint();
    cr.restore();
    return true;
}
