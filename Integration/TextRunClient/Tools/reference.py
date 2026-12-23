#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Expected values for the shared text run, computed without Swift-Typography.

Glyphs and positions come from HarfBuzz (uharfbuzz), names, metrics and outlines from
FontTools, and hashes from the files themselves.

Usage: python3 -I reference.py <Swift-Fonts checkout>/Sources <reference.json>          write
       python3 -I reference.py <Swift-Fonts checkout>/Sources <reference.json> --check  compare
"""
import hashlib, json, sys
from pathlib import Path
import uharfbuzz as hb
from fontTools import subset
from fontTools.pens.basePen import BasePen
from fontTools.pens.boundsPen import BoundsPen
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

TEXT = "Office AV 0123"
SANS, MONO = "Fonts/Resources/Fonts/SourceSans3", "Fonts/Resources/Fonts/CascadiaMono"
PLEX = "FontPacks/Sans/Fonts/ibm-plex-sans/IBMPlexSans[wdth,wght].ttf"
FACES = [  # name, file, query, weight, slope, css px, variation, feature runs
    ("source-sans-3-regular", f"{SANS}/SourceSans3-Regular.otf", "sans.source", 400, "upright", 16, [], [[["kern", 0]], [["liga", 0]], [["zero", 1]]]),
    ("source-sans-3-bold", f"{SANS}/SourceSans3-Bold.otf", "sans.source", 700, "upright", 16, [], [[["kern", 0]], [["liga", 0]], [["zero", 1]]]),
    ("source-sans-3-italic", f"{SANS}/SourceSans3-It.otf", "sans.source", 400, "italic", 16, [], [[["kern", 0]], [["liga", 0]], [["zero", 1]]]),
    ("cascadia-mono-regular", f"{MONO}/CascadiaMono-Regular.otf", "mono.default", 400, "upright", 14, [], [[["zero", 1]]]),
    ("ibm-plex-sans-regular", PLEX, "sans.plex", 400, "upright", 16, [["wght", 400], ["wdth", 100]], [[["kern", 0]]]),
    ("ibm-plex-sans-bold", PLEX, "sans.plex", 700, "upright", 16, [["wght", 700], ["wdth", 100]], [[["kern", 0]]]),
    ("ibm-plex-sans-450-87.5", PLEX, "sans.plex", 400, "upright", 16, [["wght", 450], ["wdth", 87.5]], [[["kern", 0]]]),
]


class Counter(BasePen):
    """Counts path elements as the public API lists them; an implied closing line is none."""
    def __init__(self, glyphs): super().__init__(glyphs); self.count = 0
    def _moveTo(self, p): self.count += 1
    def _lineTo(self, p): self.count += 1
    def _qCurveToOne(self, c, p): self.count += 1
    def _curveToOne(self, a, b, p): self.count += 1
    def _closePath(self): self.count += 1


def shape(face, variation, script, language, features):
    font = hb.Font(face)
    if variation: font.set_variations(dict(variation))
    buffer = hb.Buffer(); buffer.add_str(TEXT)
    if script == "automatic": buffer.guess_segment_properties()
    else: buffer.direction = "ltr"; buffer.script = "Latn"; buffer.language = language or "en"
    hb.shape(font, buffer, dict(features))
    # The text is ASCII: code points, UTF-8 and UTF-16 offsets are the same number.
    return [[i.codepoint, i.cluster, p.x_advance, p.y_advance, p.x_offset, p.y_offset]
            for i, p in zip(buffer.glyph_infos, buffer.glyph_positions)]


def build(root):
    out = []
    for name, file, query, weight, slope, px, variation, extra in FACES:
        data = (Path(root) / file).read_bytes()
        font = TTFont(Path(root) / file)
        upem, points = font["head"].unitsPerEm, px * 0.75
        face = hb.Face(data)
        runs = []
        for script, language, features in [("latin", "en", []), ("latin", None, []), ("automatic", None, [])] + [("latin", "en", f) for f in extra]:
            glyphs = shape(face, variation, script, language, features)
            runs.append({"script": script, "language": language, "features": features, "glyphs": glyphs, "advance": sum(g[2] for g in glyphs)})
        used = sorted({g[0] for r in runs for g in r["glyphs"]})
        order = font.getGlyphOrder()
        still = font
        if variation:
            options = subset.Options(retain_gids=True, notdef_outline=True, layout_features=[], glyph_names=True)
            s = subset.Subsetter(options); s.populate(gids=used); s.subset(font)
            for tag in ("GSUB", "GPOS", "GDEF", "MVAR", "STAT"):
                if tag in font: del font[tag]
            still = instancer.instantiateVariableFont(font, dict(variation))
        glyphs, outlines = still.getGlyphSet(), []
        for g in used:
            pen, bounds = Counter(glyphs), BoundsPen(glyphs)
            glyphs[order[g]].draw(pen); glyphs[order[g]].draw(bounds)
            outlines.append({"glyph": g, "name": order[g], "advance": still["hmtx"][order[g]][0], "elements": pen.count,
                             "bounds": None if bounds.bounds is None else [float(v) for v in bounds.bounds]})
        box = {o["glyph"]: o["bounds"] for o in outlines}
        for run in runs:
            pen, corners = 0, []
            for g, _, advance, _, dx, dy in run["glyphs"]:
                if b := box[g]: corners.append((b[0] + pen + dx, b[1] + dy, b[2] + pen + dx, b[3] + dy))
                pen += advance
            run["inkBounds"] = [f(c[i] for c in corners) for i, f in enumerate((min, min, max, max))]
        out.append({"name": name, "query": query, "weight": weight, "slope": slope, "cssPixels": px, "points": points,
                    "sha256": hashlib.sha256(data).hexdigest(), "faceIndex": 0, "postScriptName": str(font["name"].getName(6, 3, 1)),
                    "unitsPerEm": upem, "ascender": font["hhea"].ascent, "descender": font["hhea"].descent, "lineGap": font["hhea"].lineGap,
                    "variation": variation, "runs": runs, "outlines": outlines})
    return {"text": TEXT, "units": "font units, y up; points = units * size / unitsPerEm", "glyphFields": ["glyph", "cluster", "xAdvance", "yAdvance", "xOffset", "yOffset"],
            "faces": out}


def dump(value):
    """One line per run and per outline, so that a diff names what changed."""
    def line(v): return json.dumps(v, separators=(", ", ": "))
    head = {k: v for k, v in value.items() if k != "faces"}
    text = "{\n" + "".join(f" {json.dumps(k)}: {line(v)},\n" for k, v in head.items()) + ' "faces": [\n'
    faces = []
    for f in value["faces"]:
        rows = [f"  {json.dumps(k)}: {line(v)}" for k, v in f.items() if k not in ("runs", "outlines")]
        for k in ("runs", "outlines"): rows.append(f'  "{k}": [\n   ' + ",\n   ".join(line(r) for r in f[k]) + "]")
        faces.append(" {\n" + ",\n".join(rows) + "}")
    return text + ",\n".join(faces) + "\n ]\n}\n"


if __name__ == "__main__":
    root, path = sys.argv[1:3]
    made = dump(build(root))
    versions = f"HarfBuzz {hb.version_string()}, uharfbuzz {hb.__version__}"
    if "--check" in sys.argv:
        if made != Path(path).read_text(): sys.exit(f"REFERENCE DIFF: {path} is not what the fonts give ({versions})")
        print(f"REFERENCE PASS: {path} reproduced from the font files ({versions})")
    else:
        Path(path).write_text(made); print(f"wrote {path} ({versions})")
