"""Compare two MathClient dumps field by field and print a Markdown summary.

    python3 diff_dumps.py <a/dump.json> <b/dump.json> [--strict]

Used for Typography 0.2.0 against the candidate on one host, and for CoreText against
HarfBuzz/FreeType for one Typography version. --strict exits 1 on any difference.
Shaping differences are split into glyph IDs, advances and offsets (positions) and
cluster or UTF-16 range bookkeeping, because they have different consequences.
"""
import json
import sys


def load(path):
    with open(path) as f:
        return json.load(f)


def main():
    a_path, b_path = sys.argv[1], sys.argv[2]
    strict = "--strict" in sys.argv[3:]
    a, b = load(a_path), load(b_path)
    print(f"### {a['typography']} / {a['backend']}  vs  {b['typography']} / {b['backend']}\n")
    faces_a = {f["sha256"]: f for f in a["faces"]}
    faces_b = {f["sha256"]: f for f in b["faces"]}
    problems = []
    if faces_a.keys() != faces_b.keys():
        problems.append("different font files")
    counts = dict(metrics=0, names=0, cmap=0, glyphs=0, advance=0, bounds=0, path=0,
                  runs=0, ids=0, positions=0, clusters=0, errors=0)
    examples = []
    for sha in sorted(faces_a.keys() & faces_b.keys()):
        fa, fb = faces_a[sha], faces_b[sha]
        name = fa["name"]
        if fa["metrics"] != fb["metrics"] or fa["unitsPerEm"] != fb["unitsPerEm"]:
            counts["metrics"] += 1
            examples.append(f"{name}: metrics {fa['metrics']} / {fb['metrics']}")
        if (fa["postScriptName"], fa["familyName"], fa["styleName"]) != (fb["postScriptName"], fb["familyName"], fb["styleName"]):
            counts["names"] += 1
        if fa["cmap"] != fb["cmap"]:
            counts["cmap"] += 1
        for gid, ga in fa["glyphs"].items():
            gb = fb["glyphs"].get(gid)
            counts["glyphs"] += 1
            if gb is None:
                counts["path"] += 1
                continue
            for key in ("advance", "bounds", "path"):
                if ga.get(key) != gb.get(key):
                    counts[key] += 1
                    if len(examples) < 12:
                        examples.append(f"{name} glyph {gid} {key}: {str(ga.get(key))[:80]} / {str(gb.get(key))[:80]}")
        texts = set(fa["shaping"]) | set(fb["shaping"]) | set(fa["shapingErrors"]) | set(fb["shapingErrors"])
        for text in sorted(texts):
            counts["runs"] += 1
            ra, rb = fa["shaping"].get(text), fb["shaping"].get(text)
            if ra is None or rb is None:
                if fa["shapingErrors"].get(text) != fb["shapingErrors"].get(text):
                    counts["errors"] += 1
                    examples.append(f"{name} {text!r}: {fa['shapingErrors'].get(text, 'ok')} / {fb['shapingErrors'].get(text, 'ok')}")
                continue
            if [g["glyph"] for g in ra] != [g["glyph"] for g in rb]:
                counts["ids"] += 1
                examples.append(f"{name} {text!r}: glyphs {[g['glyph'] for g in ra]} / {[g['glyph'] for g in rb]}")
                continue
            if [(g["x"], g["y"], g["dx"], g["dy"]) for g in ra] != [(g["x"], g["y"], g["dx"], g["dy"]) for g in rb]:
                counts["positions"] += 1
                examples.append(f"{name} {text!r}: positions differ")
            if [(g["cluster"], g["utf16"]) for g in ra] != [(g["cluster"], g["utf16"]) for g in rb]:
                counts["clusters"] += 1
                if len(examples) < 20:
                    examples.append(f"{name} {text!r}: clusters {[g['cluster'] for g in ra]} / {[g['cluster'] for g in rb]}")
    print("| check | compared | different |\n|---|---:|---:|")
    print(f"| font files | {len(faces_a)} | {len(faces_a.keys() ^ faces_b.keys())} |")
    print(f"| metrics, unitsPerEm | {len(faces_a)} | {counts['metrics']} |")
    print(f"| names (PostScript, family, style) | {len(faces_a)} | {counts['names']} |")
    print(f"| cmap entries matched | {len(faces_a)} | {counts['cmap']} |")
    for key in ("advance", "bounds", "path"):
        print(f"| glyph {key} | {counts['glyphs']} | {counts[key]} |")
    print(f"| shaped runs: glyph IDs | {counts['runs']} | {counts['ids']} |")
    print(f"| shaped runs: advances and offsets | {counts['runs']} | {counts['positions']} |")
    print(f"| shaped runs: clusters, UTF-16 ranges | {counts['runs']} | {counts['clusters']} |")
    print(f"| shaped runs: typed refusals | {counts['runs']} | {counts['errors']} |")
    for key in ("svgGlyphs", "svgUniqueGlyphs"):
        print(f"| Math SVG {key} | {a[key]} | {0 if a[key] == b[key] else 1} |")
    avatar = sum(1 for k in a["avatar"] if a["avatar"][k] != b["avatar"].get(k))
    print(f"| AVATAR offsets (3 fonts) | {len(a['avatar'])} | {avatar} |")
    print(f"| KaTeX Main T advance | {a['katexT'].get('advance')} | {0 if a['katexT'] == b['katexT'] else 1} |")
    if examples:
        print("\n" + "\n".join("- " + e for e in examples[:20]))
    different = sum(v for k, v in counts.items() if k not in ("glyphs", "runs")) + avatar + len(problems)
    different += a["katexT"] != b["katexT"] or a["svgGlyphs"] != b["svgGlyphs"] or a["svgUniqueGlyphs"] != b["svgUniqueGlyphs"]
    print(f"\n**{'identical' if different == 0 else f'{different} differences'}**")
    if strict and different:
        sys.exit(1)


main()
