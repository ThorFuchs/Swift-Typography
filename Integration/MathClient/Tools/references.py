"""Reference data from the unmodified Swift Math Engine 1.0.1 checkout, with FontTools.

Writes into OUT: samples.json (per file: hash, units per em, best cmap, hmtx advances)
and probe.json (a disposable Swift-Fonts projection over the same files, so that the
published Typography 0.2.0, which has no byte API, can open them too).

    python3 references.py <Math checkout>/Sources <OUT>
"""
import hashlib
import logging
import json
import sys
from pathlib import Path

from fontTools.ttLib import TTFont

logging.getLogger("fontTools").setLevel(logging.ERROR)  # KaTeX head timestamps are 0

base, out = Path(sys.argv[1]), Path(sys.argv[2])
otf = sorted((base / "SwiftMathOpenTypeResources/Resources").glob("*.otf"))
ttf = sorted((base / "SwiftMathKaTeXResources/Resources/Fonts").glob("*.ttf"))
if (len(otf), len(ttf)) != (18, 20):
    raise SystemExit("Expected 18 OpenType and 20 KaTeX resources in Math 1.0.1")
math = {"STIXTwoMath-Regular": "stix-two-math", "IBMPlexMath-Regular": "ibm-plex-math"}
families, samples = [], []
for path in otf + ttf:
    with TTFont(path) as font:
        name = path.stem
        fid = math.get(name, "probe-" + name.lower().replace("_", "-"))
        kind = "math" if name in math else "text"
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        upem = font["head"].unitsPerEm
        style = "italic" if font["head"].macStyle & 2 else "upright"
        face = dict(faceID=fid + "/probe", path=str(path.relative_to(base)), sha256=digest, faceIndex=0,
                    postScriptName=font["name"].getDebugName(6), weight=font["OS/2"].usWeightClass,
                    style=style, unitsPerEm=upem, glyphCount=len(font.getGlyphOrder()), variationAxes=[])
        runtime = dict(admission="candidate", version="probe", license="see upstream", faces=[face])
        families.append(dict(familyID=fid, selector="probe." + fid, displayName=name, category=kind,
                             resourceKind=kind, designStatus="probe", state="runtime", runtime=runtime))
        samples.append(dict(id=fid, name=name, path=face["path"], sha=digest, math=name in math, upem=upem,
                            postScriptName=face["postScriptName"],
                            cmap=[[cp, font.getGlyphID(g)] for cp, g in font.getBestCmap().items()],
                            widths=[font["hmtx"][g][0] for g in font.getGlyphOrder()]))
projection = dict(schemaVersion=1, catalogRevision="local-probe",
                  catalogSource=dict(path="Sources", commit="f18178bdf66c29acd9ec1d002b3b0aaff1bdb649"),
                  families=families, aliases={})
out.mkdir(parents=True, exist_ok=True)
(out / "probe.json").write_text(json.dumps(projection))
(out / "samples.json").write_text(json.dumps(samples))
print("references", len(samples), "files")
