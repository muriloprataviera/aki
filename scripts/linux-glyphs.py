#!/usr/bin/env python3
"""The agents' marks for Linux's GNOME extension, from the Mac app's outlines
(Sources/Aki/Sidebar/AgentGlyph.swift): run again when those change."""
import json, pathlib, re

root = pathlib.Path(__file__).resolve().parent.parent
swift = (root / "Sources/Aki/Sidebar/AgentGlyph.swift").read_text()
body = swift[swift.index("enum GlyphOutline"):]
outlines = {}
for m in re.finditer(r"static let (\w+): \[\[CGPoint\]\] = \[(.*?)\n    \]\n", body, re.S):
    loops = []
    for loop in re.findall(r"\[(\s*CGPoint.*?)\]", m.group(2), re.S):
        points = [[float(x), float(y)] for x, y in re.findall(r"CGPoint\(x: ([-\d.]+), y: ([-\d.]+)\)", loop)]
        if points:
            loops.append(points)
    outlines[m.group(1)] = loops
scales = dict(re.findall(r"case \.(\w+): ([\d.]+)", swift[swift.index("var opticalScale"):swift.index("struct GlyphShape")]))
for group in re.findall(r"case ((?:\.\w+, )+\.\w+): ([\d.]+)", swift[swift.index("var opticalScale"):swift.index("struct GlyphShape")]):
    for name in re.findall(r"\.(\w+)", group[0]):
        scales[name] = group[1]
out = root / "linux/gnome-extension/aki@useaki.ai/glyphs.js"
out.write_text(
    "// The agents' marks (their makers' trademarks, not under this folder's GPL), as the Mac app\n"
    "// draws them: loops of points in a unit square, filled even-odd. Made by scripts/linux-glyphs.py.\n\n"
    f"export const OUTLINES = {json.dumps(outlines, separators=(',', ':'))};\n\n"
    f"export const OPTICAL_SCALE = {json.dumps({k: float(v) for k, v in scales.items()})};\n")
print(out, {k: len(v) for k, v in outlines.items()}, scales)
