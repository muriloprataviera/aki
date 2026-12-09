// SPDX-License-Identifier: GPL-2.0-or-later
// Aki's icons, drawn with Cairo (the Mac's are Apple's symbols, which can't ship here).
// Each draws in a box `size` wide centred on (cx, cy), in the colour already set.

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
    draw(cr, size);
    cr.restore();
    return true;
}
