#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare ProfileClient's answers with FontTools and HarfBuzz (uharfbuzz), exactly.

Usage: python3 -I compare_reference.py <dump.json> <Swift-Fonts checkout>/Sources [--report-only]

Glyphs, clusters, advances, offsets, tags and colours must be equal. Coordinates may
differ by floating-point noise only (1e-9 units, for sums taken in another order); the
largest deviation is printed, so a backend that differs says by how much.
"""
import collections, hashlib, json, sys
from pathlib import Path
import uharfbuzz as hb
from fontTools.pens.basePen import BasePen
from fontTools.pens.boundsPen import BoundsPen
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

LANGUAGE = {"latin": "en", "greek": "el", "emoji": None, "automatic": None}
SCRIPT = {"latin": "Latn", "greek": "Grek", "emoji": "Zyyy"}


class Pen(BasePen):
    def __init__(self, glyphs):
        super().__init__(glyphs); self.out = []
    def _moveTo(self, p): self.out.append(["M", *p])
    def _lineTo(self, p): self.out.append(["L", *p])
    def _qCurveToOne(self, c, p): self.out.append(["Q", *c, *p])
    def _curveToOne(self, a, b, p): self.out.append(["C", *a, *b, *p])
    def _closePath(self): self.out.append(["Z"])


def main(dump, root, report_only=False):
    data = json.loads(Path(dump).read_text())
    wanted = {e["sha256"] for k in ("runs", "listings", "located") for e in data[k]} | {data["color"]["sha256"]} | {e["sha256"] for e in data["painted"]}
    files = {}
    for p in Path(root).rglob("*"):
        if p.is_file() and p.suffix.lower() not in (".json", ".swift", ".md", ".txt", ".svg", ".png"):
            h = hashlib.sha256(p.read_bytes()).hexdigest()
            if h in wanted: files[h] = p
    checked, wrong, examples = collections.Counter(), collections.Counter(), {}

    def same(kind, ours, reference, label):
        checked[kind] += 1
        if ours != reference:
            wrong[kind] += 1
            examples.setdefault(kind, []).append(f"{label}\n      ours      {str(ours)[:300]}\n      reference {str(reference)[:300]}")

    def drawn(kind, ours, reference, label):
        """One outline with bounds; records the largest coordinate deviation."""
        ours_, reference_ = ours["path"], reference[0]
        d = None
        if [c[0] for c in ours_] == [c[0] for c in reference_]:
            d = max((abs(x - y) for p, q in zip(ours_, reference_) for x, y in zip(p[1:], q[1:])), default=0)
            largest[kind] = max(largest[kind], d)
        else: segments[kind] += 1
        same(kind + " outlines", reference_ if d is not None and d <= 1e-9 else ours_, reference_, label)
        a, b = ours["bounds"], reference[1]
        near = a is not None and b is not None and all(abs(x - y) <= 1e-9 for x, y in zip(a, b))
        same(kind + " bounds", b if near else a, b, label)
    largest, segments = collections.Counter(), collections.Counter()

    # Shaping
    hbfaces = {}
    for run in data["runs"]:
        key = (run["sha256"], run["index"])
        if key not in hbfaces: hbfaces[key] = hb.Face(files[key[0]].read_bytes(), key[1])
        font = hb.Font(hbfaces[key])
        if run["variation"]: font.set_variations(dict(run["variation"]))
        buf = hb.Buffer(); buf.add_str(run["text"])
        if run["script"] == "automatic": buf.guess_segment_properties()
        else: buf.direction = "ltr"; buf.script = SCRIPT[run["script"]]
        language = run["language"].split("-")[0] or LANGUAGE[run["script"]]
        if language: buf.language = language
        buf.cluster_level = hb.BufferClusterLevel.MONOTONE_GRAPHEMES
        buf.flags = hb.BufferFlags.REMOVE_DEFAULT_IGNORABLES
        hb.shape(font, buf, dict(run["features"]))
        # uharfbuzz counts clusters in code points; the API reports UTF-8 offsets.
        offset = [len(run["text"][:n].encode()) for n in range(len(run["text"]) + 1)]
        reference = [[i.codepoint, offset[i.cluster], p.x_advance, p.y_advance, p.x_offset, p.y_offset]
                     for i, p in zip(buf.glyph_infos, buf.glyph_positions)]
        ours = run.get("glyphs", [])
        label = f"{files[key[0]].name} {run['variation']} {run['script']}/{run['language']} {run['text']!r} {run['features']}"
        kind = "runs, variable" if run["variation"] else "runs, static"
        same(kind + ": glyphs and clusters", [g[:2] for g in ours], [g[:2] for g in reference], label)
        same(kind + ": positions", [g[2:] for g in ours], [g[2:] for g in reference], label)

    # Feature lists, axes, instances
    for e in data["listings"]:
        font = TTFont(files[e["sha256"]], fontNumber=e["index"], lazy=True)
        def tags(t):
            table = font[t].table if t in font else None
            return sorted({r.FeatureTag for r in table.FeatureList.FeatureRecord}) if table and table.FeatureList else []
        same("feature lists", [e["gsub"], e["gpos"], e["kern"]], [tags("GSUB"), tags("GPOS"), "kern" in font], files[e["sha256"]].name)
        axes, instances = [], []
        if "fvar" in font:
            name = lambda i: "" if i in (0xFFFF, None) else font["name"].getDebugName(i) or ""
            axes = [[a.axisTag, name(a.axisNameID), a.minValue, a.defaultValue, a.maxValue, bool(a.flags & 1)] for a in font["fvar"].axes]
            order = [a[0] for a in axes]
            instances = [[i, name(n.subfamilyNameID), name(n.postscriptNameID), [n.coordinates[t] for t in order]]
                         for i, n in enumerate(font["fvar"].instances)]
        same("axes and named instances", [e["axes"], e["instances"]], [axes, instances], files[e["sha256"]].name)

    # Outlines at coordinates
    def outline(glyphs, name):
        pen, bounds = Pen(glyphs), BoundsPen(glyphs)
        glyphs[name].draw(pen); glyphs[name].draw(bounds)
        return pen.out, None if bounds.bounds is None else [float(v) for v in bounds.bounds]
    for place in data["located"]:
        path = files[place["sha256"]]
        font = TTFont(path, fontNumber=place["index"])
        order = font.getGlyphOrder()
        names = [order[g["glyph"]] for g in place["glyphs"]]
        subset(font, names)
        still = instancer.instantiateVariableFont(font, dict(place["variation"]), inplace=True)
        glyphs = still.getGlyphSet()
        for g, name in zip(place["glyphs"], names):
            label = f"{path.name} {place['variation']} {name}"
            same("variable advances", g["advance"], float(still["hmtx"][name][0]), label)
            drawn("variable", g, outline(glyphs, name), label)

    # Colour layers
    font = TTFont(files[data["color"]["sha256"]])
    order, glyphs, palette = font.getGlyphOrder(), font.getGlyphSet(), font["CPAL"].palettes[0]
    for g in data["color"]["glyphs"]:
        name = order[g["glyph"]]
        record = font["COLR"].ColorLayers.get(name)
        layers = [(l.name, "foreground" if l.colorID == 0xFFFF else [getattr(palette[l.colorID], c) for c in ("red", "green", "blue", "alpha")])
                  for l in record] if record is not None else [(name, "foreground")] if outline(glyphs, name)[0] else []
        same("colour layers", [g["record"], [[order[l["outline"]["glyph"]], l["paint"]] for l in g["layers"]]],
             [record is not None, [list(l) for l in layers]], name)
        for l, (n, _) in zip(g["layers"], layers): drawn("colour layer", l["outline"], outline(glyphs, n), f"{name} layer {n}")
        same("colour advance", g["advance"], float(font["hmtx"][name][0]), name)

    # Paint operations
    fonts = {}
    for e in data["painted"]:
        if e["sha256"] not in fonts:
            font = TTFont(files[e["sha256"]])
            fonts[e["sha256"]] = font, font.getGlyphOrder(), font.getGlyphSet(), Paints(font)
        font, order, glyphs, paints = fonts[e["sha256"]]
        name = order[e["glyph"]]
        label = f"{files[e['sha256']].name} {name}"
        clipped = []
        same("paint operations", bare(e["root"], clipped), rounded(paints.glyph(name)), label)
        same("paint clip boxes", e["clipBox"], paints.box(name), label)
        same("paint advances", e["advance"], float(font["hmtx"][name][0]), label)
        for o in clipped: drawn("paint", o, outline(glyphs, order[o["glyph"]]), f"{label} clip {o['glyph']}")

    backend = next((r["backend"] for r in data["runs"] if "backend" in r), "?")
    print(f"backend {backend}, reference HarfBuzz {hb.version_string()} and FontTools")
    for kind in checked: print(f"  {'DIFF' if wrong[kind] else 'same'} {kind}: {checked[kind] - wrong[kind]} of {checked[kind]} equal")
    for k in largest: print(f"  largest {k} deviation: {largest[k]} units; {segments[k]} with other segments")
    for kind, items in examples.items():
        print(f"\n{kind}: {len(items)} different, first ones")
        for item in items[:4]: print("   ", item)
    print("\nREFERENCE", "DIFF" if wrong else "PASS")
    return 0 if report_only or not wrong else 1


def rounded(node):
    """Computed coordinates carry floating-point noise; compare them to 1e-9."""
    if isinstance(node, (list, tuple)): return [rounded(n) for n in node]
    return round(node, 9) + 0.0 if isinstance(node, (int, float)) and not isinstance(node, bool) else node


def bare(node, clipped):
    """A dumped tree with glyph IDs in place of outlines; the outlines go to `clipped`."""
    if node[0] == "clip":
        clipped.append(node[1])
        return ["clip", float(node[1]["glyph"]), bare(node[2], clipped)]
    if node[0] == "layers": return ["layers", [bare(n, clipped) for n in node[1]]]
    if node[0] in ("transform", "clipBox"): return [node[0], rounded(node[1]), bare(node[2], clipped)]
    if node[0] == "composite": return ["composite", float(node[1]), bare(node[2], clipped), bare(node[3], clipped)]
    return rounded(node)


class Paints:
    """FontTools' reading of COLR as the same operations, at the default location."""
    def __init__(self, font):
        self.ids, self.palette = font.getReverseGlyphMap(), font["CPAL"].palettes[0]
        self.zero = font["COLR"].ColorLayers if font["COLR"].version == 0 else {}
        table = None if font["COLR"].version == 0 else font["COLR"].table
        self.records = {r.BaseGlyph: r.Paint for r in table.BaseGlyphList.BaseGlyphPaintRecord} if table else {}
        self.layers = table.LayerList.Paint if table and table.LayerList else []
        self.clips = table.ClipList.clips if table and table.ClipList else {}

    def box(self, name):
        b = self.clips.get(name)
        return b and [b.xMin, b.yMin, b.xMax, b.yMax]

    def color(self, index, alpha):
        c = self.palette[index] if index != 0xFFFF else None
        return [[c.red, c.green, c.blue, c.alpha] if c else "foreground", min(max(alpha, 0), 1)]

    def line(self, line):
        stops = sorted(line.ColorStop, key=lambda s: s.StopOffset)
        return [[s.StopOffset, self.color(s.PaletteIndex, s.Alpha)] for s in stops], line.Extend.name.lower()

    def glyph(self, name):
        if name in self.records: return self.node(self.records[name])
        return ["layers", [["clip", self.ids[l.name], ["solid", self.color(l.colorID, 1)]] for l in self.zero[name]]]

    def node(self, p):
        kind = p.getFormatName().removeprefix("PaintVar").removeprefix("Paint")
        if kind == "ColrLayers":
            return ["layers", [self.node(q) for q in self.layers[p.FirstLayerIndex:p.FirstLayerIndex + p.NumLayers]]]
        if kind == "Solid": return ["solid", self.color(p.PaletteIndex, p.Alpha)]
        if kind == "Glyph": return ["clip", self.ids[p.Glyph], self.node(p.Paint)]
        if kind == "ColrGlyph":
            inner, box = self.glyph(p.Glyph), self.box(p.Glyph)
            return ["clipBox", box, inner] if box else inner
        if kind == "Composite":
            return ["composite", int(p.CompositeMode), self.node(p.SourcePaint), self.node(p.BackdropPaint)]
        if kind.endswith("Gradient") and len(p.ColorLine.ColorStop) < 2:
            stops, _ = self.line(p.ColorLine)
            return ["solid", stops[0][1]] if stops else ["layers", []]
        if kind == "LinearGradient":
            stops, extend = self.line(p.ColorLine)
            # Drop from p1 the part along p0-p2.
            ax, ay, bx, by = p.x1 - p.x0, p.y1 - p.y0, p.x2 - p.x0, p.y2 - p.y0
            if ax * by == ay * bx: return ["layers", []]
            t = (ax * bx + ay * by) / (bx * bx + by * by)
            return ["linear", [p.x0, p.y0, p.x1 - t * bx, p.y1 - t * by], stops, extend]
        if kind == "RadialGradient":
            stops, extend = self.line(p.ColorLine)
            return ["radial", [p.x0, p.y0, p.r0, p.x1, p.y1, p.r1], stops, extend]
        if kind == "SweepGradient":
            stops, extend = self.line(p.ColorLine)
            return ["sweep", [p.centerX, p.centerY, p.startAngle, p.endAngle], stops, extend]
        return ["transform", list(p.getTransform()), self.node(p.Paint)]


def subset(font, names):
    """Only these glyphs and their components vary, which is all the outline check reads."""
    keep, todo = set(), list(names)
    while todo:
        n = todo.pop()
        if n in keep: continue
        keep.add(n)
        glyph = font["glyf"][n]
        if glyph.isComposite(): todo += [c.glyphName for c in glyph.components]
    for n in list(font["gvar"].variations):
        if n not in keep: font["gvar"].variations[n] = []
    for tag in ("GSUB", "GPOS", "GDEF", "MVAR", "STAT"):
        if tag in font: del font[tag]


if __name__ == "__main__":
    arguments = [a for a in sys.argv[1:] if not a.startswith("--")]
    sys.exit(main(*arguments, report_only="--report-only" in sys.argv))
