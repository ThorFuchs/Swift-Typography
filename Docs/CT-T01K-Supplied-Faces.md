# CT-T01K · Caller-supplied faces and the Math qualification

**Status: candidate, draft.** This document records which public Typography interfaces a later, isolated Math integration experiment could use. It does not authorise a backend switch, an asset move or a change to Math's fallback policy. Those decisions stay with Swift Math Engine (CT-M01, ThorFuchs/Swift-Math-Engine#20).

## Responsibility boundary

| Swift-Typography | Swift Math Engine |
|---|---|
| Exact face identity (SHA-256, face index, PostScript name) | Logical font roles (STIX, Plex, KaTeX families and styles) |
| cmap lookup, design units, physical `hmtx` advances | KaTeX compatibility metrics (logical widths, heights, italic corrections) |
| Glyph contours and ink bounds in font units | MATH table: constants, variants, assembly, italic corrections, kerning |
| Generic text shaping (CoreText, HarfBuzz/FreeType) with typed refusals | Stretchy characters, mathematical layout, renderer API |
| No fallback inside the engine | The existing `.systemFonts` default and the explicit `.disabled` mode |

The reference case is `\text{AVATAR}` at 18 pt in KaTeX Main. Math advances T by the logical 0.72222 em, and the font's `hmtx` stores 722/1000 em. A and R therefore start 0.00396 pt later in Math than in raw shaping. Typography reports 722 units and must keep doing so. Math keeps its logical width. Neither side gets a correction or a tolerance.

## The interface

```swift
let face = try OutlineFace(bytes: data, identity: SuppliedFaceIdentity(
    sha256: "…64 lowercase hex…", faceIndex: 0, postScriptName: "KaTeX_Main-Regular"))
face.glyphID(for: "T")             // nominal cmap, nil when unmapped
try face.outlines(glyphs: ids)      // advance (hmtx, font units), ink bounds, contour
try face.shape("AVATAR", script: .latin)  // glyph IDs, advances, offsets, clusters
face.metrics                        // unitsPerEm, ascender, descender, lineGap, xHeight, capHeight
```

- **Identity comes from the bytes.** The hash covers the whole file. The face index selects a face in a `.ttc`. A pinned PostScript name must equal name ID 6. The resolved face reports a synthetic family ID `sha256-<hash>` and face ID `sha256-<hash>/<index>`. These are not Swift-Fonts IDs, and no catalogue is consulted.
- **Same code as a catalogue face.** After verification, the face goes through the same `VerifiedStaticFace` and backends as `FaceResolver.outlineFace`. The same bytes give identical answers through both paths (tests below).
- **Typed refusals, never a substitute.** `SuppliedFaceError` has the cases `invalidIdentity`, `emptyBytes`, `tooLarge`, `hashMismatch(expected:actual:)`, `faceIndexOutOfRange(faceIndex:faceCount:)`, `postScriptNameMismatch`, `malformedFace` and `unsupportedFace` (WOFF/WOFF2, no CFF/glyf outlines, variable faces). Unmapped text keeps failing as `unmappedScalar`, `invalidGlyphID` or `shaping(.missingGlyph)`.
- **Out of scope.** Variable faces (use a catalogue descriptor and a named instance), colour glyph drawing (#28), and MATH-table access (#28, separately evaluated).

## Package footprint

| Item | Bytes | Consequence |
|---|---:|---|
| Swift-Fonts core bundle (Source Sans 3, Cascadia Mono, ornaments, projection), linked through the `Typography` product | 3,184,419 | Every Typography consumer carries it today, including one that only uses supplied bytes |
| `FontPackMath` STIX Two Math + IBM Plex Math | 1,586,364 | Byte-identical to Math's own copies. A Math backend must not link the pack |
| Math's own 38 files | about 5 MB | Unchanged. Supplied bytes need no second copy |

The 3.2 MB core bundle is the only unavoidable duplicate-free overhead for Math. A product without the Fonts dependency would remove it. That is a package-structure decision for a later release, not part of this candidate.

## Evidence

`Integration/MathClient` (fresh SwiftPM resolution, Math 1.0.1, Fonts 0.3.0) runs Typography 0.2.0 and this candidate side by side. `.github/workflows/math-client.yml` repeats it on macOS with CoreText and runs the macOS 15 and iOS 18 Simulator floors. Results from 2026-12-21:

| Check | Linux x86_64, Swift 6.4.2, HarfBuzz 8.3.0 |
|---|---|
| Math `.supplied` contract | 0 accepted, 12 expected `.resources` errors (1.0.1 refuses the mode on Linux) |
| 38 files: cmap / advances / pack outlines | 28,002 / 38,229 / 13,850, 0 issues, 0.2.0 and candidate |
| Math SVG contours | 21 SVGs, 246 glyph uses, 85 distinct, 0 mismatches |
| AVATAR | STIX and Plex 0 offset, KaTeX Main 0.00396 pt for A and R, T = 722/1000 |
| Supplied bytes (candidate) | 38 of 38 equal to the catalogue face, 5 of 5 refusals typed |
| 0.2.0 against candidate (`diff_dumps.py`) | identical: 38,229 glyphs, 180 shaped runs, metrics, names, SVG, AVATAR |

The Apple results are posted on the pull request and on Swift-Typography#22 once the workflow has run.
