"""Check actual Math SVG glyph contours against the public Typography outlines.

    python3 compare_svg_contours.py <work directory>
"""
import json
import math
import os
import re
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


def freetype_truncated(reference):
    """The same contour with every half-unit implied on-curve point truncated toward
    zero, as FreeType's unscaled FT_Outline_Decompose reports it (95.5 → 95)."""
    out = []
    for sub in re.findall(r"M[^M]*", reference):
        tokens = re.findall(r"[MLQCZ][^MLQCZ]*", sub)
        segs = [[t[0], [float(v) for v in t[1:].split()]] for t in tokens]
        points = [s[1] for s in segs]

        def implied(i, j):
            # segment i ends at a point between its control and segment j's control
            if segs[i][0] != "Q" or segs[j][0] != "Q":
                return False
            c1, e, c2 = points[i][:2], points[i][2:], points[j][:2]
            m = [(c1[0] + c2[0]) / 2, (c1[1] + c2[1]) / 2]
            return e == m and any(v != int(v) for v in m)

        quads = [k for k, sg in enumerate(segs) if sg[0] in "QLC"]
        for a, b in zip(quads, quads[1:]):
            if implied(a, b):
                points[a][2:] = [float(math.trunc(v)) for v in points[a][2:]]
        if quads and segs[0][0] == "M" and implied(quads[-1], quads[0]):
            points[quads[-1]][2:] = [float(math.trunc(v)) for v in points[quads[-1]][2:]]
            points[0] = [float(math.trunc(v)) for v in points[0]]
        out.append(" ".join(sg[0] + " ".join(repr(v) for v in pts) for sg, pts in zip(segs, points)))
    return " ".join(out)


def compare(actual, reference, scale):
    """Return (error or None, truncated). Typography's contour is the exact one.

    Swift Math Engine 1.0.1 on Linux draws TrueType glyphs through FreeType's unscaled
    decomposition, which truncates an implied on-curve point between two off-curve
    points toward zero. A glyph that equals the exact contour passes. A glyph that
    differs passes only as `truncated` if it equals, to 10⁻⁸ pt, the exact contour with
    exactly those midpoints truncated. This is a model of one known cause, not a tolerance.
    """
    error = shape(actual, reference, scale)
    if error is None:
        return None, False
    model = freetype_truncated(reference)
    if model != reference and shape(actual, model, scale) is None:
        return None, True
    return error, False


def shape(actual, reference, scale):
    ops, a = contour(actual)
    commands, b = contour(reference)
    if not b or ops != commands or len(a) != len(b):
        return "commands"
    if scale is None:
        # SVG does not record per-glyph script sizes. Take the scale from the largest
        # whole-unit coordinate, which no midpoint truncation changes.
        whole = [j for j in range(len(b)) if b[j] == int(b[j]) and b[j] != 0]
        if not whole:
            return "scale"
        i = max(whole, key=lambda j: abs(b[j]))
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
errors = total = truncated = 0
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
            error, cut = compare(glyph.attrib["d"], paths[key], scale)
            total += 1
            truncated += cut
            if error:
                print(font, case, key, error)
                errors += 1
print("SVG glyphs", total, "mismatches", errors, "| glyph uses with FreeType-truncated midpoints in Math:", truncated)
if errors or total != 246 or len(paths) != 85:
    raise SystemExit(1)
