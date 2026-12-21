"""Check actual Math SVG glyph contours against the public Typography outlines.

    python3 compare_svg_contours.py <work directory>
"""
import json
import math
import os
import sys
from pathlib import Path
from xml.etree import ElementTree

from fontTools.pens.basePen import BasePen
from fontTools.svgLib.path import parse_path


class Cubics(BasePen):
    """BasePen converts quadratic segments to cubics without approximation."""
    def __init__(self):
        super().__init__(None)
        self.ops = []
        self.points = []

    def _moveTo(self, p):
        self.ops.append("M")
        self.points.append(p)
        self.start = p

    def _lineTo(self, p):
        self.ops.append("L")
        self.points.append(p)

    def _curveToOne(self, a, b, p):
        self.ops.append("C")
        self.points.extend((a, b, p))

    def _closePath(self):
        if self.ops[-1] == "L" and self.points[-1] == self.start:
            self.ops.pop()
            self.points.pop()
        self.ops.append("Z")


def contour(d):
    pen = Cubics()
    parse_path(d, pen)
    return pen.ops, [x for point in pen.points for x in point]


def compare(actual, reference, scale):
    ops, a = contour(actual)
    commands, b = contour(reference)
    if not b or ops != commands or len(a) != len(b):
        return "commands"
    if scale is None:
        # SVG does not record per-glyph script sizes. Compare shape only.
        i = max(range(len(b)), key=lambda j: abs(b[j]))
        scale = a[i] / b[i]
    if not math.isfinite(scale) or scale <= 0:
        return "scale"
    delta = max(abs(x - y * scale) for x, y in zip(a, b))
    if not math.isfinite(delta) or delta > 1e-8:
        return f"delta {delta:.9g}"


os.chdir(sys.argv[1])
paths = json.loads(Path("paths.json").read_text())
units = {f["sha"]: f["upem"] for f in json.loads(Path("samples.json").read_text())}
cases = sorted(json.loads(Path("cases.json").read_text())) + ["digits"]
errors = total = 0
for font in ("stixTwo", "ibmPlex", "kaTeXFonts"):
    for case in cases:
        tree = ElementTree.parse(f"{font}-{case}.svg")
        glyphs = tree.findall(".//{http://www.w3.org/2000/svg}path[@data-glyph]")
        if not glyphs:
            raise ValueError(f"No glyphs in {font}-{case}")
        for glyph in glyphs:
            sha = glyph.attrib["data-font-sha256"]
            key = sha + ":" + glyph.attrib["data-glyph"]
            scale = 18 / units[sha] if case == "digits" else None
            error = compare(glyph.attrib["d"], paths[key], scale)
            total += 1
            if error:
                print(font, case, key, error)
                errors += 1
print("SVG glyphs", total, "mismatches", errors)
if errors or total != 246 or len(paths) != 85:
    raise SystemExit(1)
