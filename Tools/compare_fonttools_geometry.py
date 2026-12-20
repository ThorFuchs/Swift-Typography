#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare the public glyph geometry of Swift-Typography with FontTools + HarfBuzz.

Usage:
  TYPOGRAPHY_GEOMETRY_OUT=/tmp/geo swift test --filter galleryGeometryDump
  python3 Tools/compare_fonttools_geometry.py /tmp/geo ../Swift-Fonts/Sources/Fonts/Resources/Fonts

Each JSON in the first directory names a face by SHA-256; the font is found by hash under the
font root. Glyph IDs, advances, outlines and ink bounds (FontTools BoundsPen) and metrics must
match exactly. Shaped runs are compared with HarfBuzz (uharfbuzz) when available; the native
CoreText backend may differ there, which is reported separately and is not a geometry failure.
"""
import hashlib, json, sys
from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools.pens.basePen import BasePen
from fontTools.pens.boundsPen import BoundsPen


class OutlinePen(BasePen):
    def __init__(self, gs):
        super().__init__(gs); self.commands = []
    def add(self, kind, *pts): self.commands.append({"kind": kind, "points": [{"x": float(x), "y": float(y)} for x, y in pts]})
    def _moveTo(self, p): self.add("move", p)
    def _lineTo(self, p): self.add("line", p)
    def _qCurveToOne(self, p, q): self.add("quadratic", p, q)
    def _curveToOne(self, p, q, r): self.add("cubic", p, q, r)
    def _closePath(self): self.add("close")
    def _endPath(self): raise ValueError("open contour")


def fonts_by_hash(root):
    return {hashlib.sha256(p.read_bytes()).hexdigest(): p for p in Path(root).rglob("*") if p.suffix.lower() in (".otf", ".ttf")}


def main(dump_dir, font_root):
    fonts, failures, shaping = fonts_by_hash(font_root), [], []
    try:
        import uharfbuzz as hb
    except ImportError:
        hb = None
    for dump in sorted(Path(dump_dir).glob("*.json")):
        d = json.loads(dump.read_text())
        path = fonts[d["sha256"]]
        blob = path.read_bytes()
        font = TTFont(path, fontNumber=d["faceIndex"]) if blob[:4] == b"ttcf" else TTFont(path)
        gs, cmap, os2, hhea = font.getGlyphSet(), font.getBestCmap(), font["OS/2"], font["hhea"]
        expect = {"unitsPerEm": font["head"].unitsPerEm, "ascender": hhea.ascent, "descender": hhea.descent,
                  "family": font["name"].getBestFamilyName(), "style": font["name"].getBestSubFamilyName(),
                  "xHeight": getattr(os2, "sxHeight", 0) or None, "capHeight": getattr(os2, "sCapHeight", 0) or None}
        for k, v in expect.items():
            if d[k] != v: failures.append(f"{dump.name}: {k} {d[k]!r} != FontTools {v!r}")
        for g in d["glyphs"]:
            name = cmap.get(int(g["scalar"][2:], 16))
            pen, bp = OutlinePen(gs), BoundsPen(gs)
            gs[name].draw(pen); gs[name].draw(bp)
            ref = {"glyphID": font.getGlyphID(name), "advance": float(gs[name].width), "outline": pen.commands,
                   "bounds": None if bp.bounds is None else dict(zip(("minX", "minY", "maxX", "maxY"), map(float, bp.bounds)))}
            for k, v in ref.items():
                if g[k] != v:
                    failures.append(f"{dump.name} {g['scalar']}: {k} differs" + ("" if k == "outline" else f" ({g[k]} vs {v})"))
        if hb:
            hfont = hb.Font(hb.Face(blob, d["faceIndex"]))
            for run in d["shapedRuns"]:
                buf = hb.Buffer(); buf.add_str(run["text"])
                buf.guess_segment_properties(); buf.language = "el" if any(0x370 <= ord(c) < 0x400 for c in run["text"]) else "en"
                buf.cluster_level = hb.BufferClusterLevel.MONOTONE_GRAPHEMES
                hb.shape(hfont, buf, {})
                text8 = run["text"].encode("utf-8")
                # uharfbuzz add_str uses UTF-8 clusters already.
                ref = [{"glyphID": i.codepoint, "cluster": i.cluster, "xAdvance": float(p.x_advance), "yAdvance": float(p.y_advance),
                        "xOffset": float(p.x_offset), "yOffset": float(p.y_offset)} for i, p in zip(buf.glyph_infos, buf.glyph_positions)]
                if ref != run["glyphs"]:
                    shaping.append(f"{dump.name} {run['text']!r} [{run['backend']}]: {run['glyphs']} vs HarfBuzz {ref}")
        print(f"{dump.name}: {len(d['glyphs'])} glyphs, {len(d['shapedRuns'])} runs checked")
    for s in shaping: print("SHAPING DIFF", s)
    for f in failures: print("FAIL", f)
    print("GEOMETRY", "FAIL" if failures else "PASS", "· SHAPING vs HarfBuzz", "DIFF" if shaping else ("PASS" if hb else "SKIPPED"))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:3]))
