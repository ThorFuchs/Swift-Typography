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

`Integration/MathClient` (fresh SwiftPM resolution, Math 1.0.1, Fonts 0.3.0) runs Typography 0.2.0 and the candidate side by side. `.github/workflows/math-client.yml` repeats it on macOS with CoreText and runs the macOS 15 and iOS 18 Simulator floors. Results from 2026-12-21 ([run 50815087801](https://github.com/ThorFuchs/Swift-Typography/actions/runs/50815087801)):

| Check | Linux x86_64, HarfBuzz/FreeType | macOS (Xcode 27.2 host), CoreText | macOS 15.8.3 floor (candidate) | iOS 18.5 Simulator floor (0.2.0) |
|---|---|---|---|---|
| Math `.supplied` contract | 0 accepted, 12 `.resources` (mode refused on Linux) | 4 accepted, 8 `.resources` | 4 / 8 | 4 / 8 |
| 38 files: cmap / advances / pack outlines | 28,002 / 38,229 / 13,850, 0 issues | same | same | same |
| Math SVG contours, 246 glyph uses | 0 mismatches | 0 mismatches | 0 | 0 |
| AVATAR | STIX, Plex 0; KaTeX Main 0.00396 pt; T = 722/1000 | same | same | same |
| Supplied bytes (candidate) | 38 of 38, 5 refusals typed | same | same | pending in that run |
| Dump comparison | 0.2.0 = candidate | 0.2.0 = candidate | identical to the macOS host | 73 contours differ from the macOS host (see below) |

Binaries for the floors record `minos 15.0` (macOS) and `minos 18.0` (iOS Simulator). In that run the macOS 15 job for 0.2.0 and the iOS 18 job for the candidate were still queued.

### CoreText against HarfBuzz/FreeType

Both backends give identical metrics, names, cmap, advances and all 180 shaped runs (glyph IDs, advances, offsets, clusters). Contours differ only for TrueType outlines and degenerate segments:

1. **FreeType truncated implied on-curve points (fixed in the follow-up).** `FT_Outline_Decompose` over an unscaled outline computes the point between two off-curve points as `(a + b) / 2` in integer font units, so 95.5 became 95. Typography now scales the outline by 64 before decomposing, which keeps these points exact. `TrueTypeMidpointTests` checks five glyphs against FontTools. Linux then has 0 ink-bound differences to CoreText, down from 44, and 65 contour differences, down from 1,873.
2. **CoreText rounds the start point of a contour that begins between two off-curve points** (KaTeX Main Bold glyph 10: 547.5 becomes 547). This covered 40 of the remaining 65. CoreText truncates toward zero, and only that point. Since CT-T01K follow-up, the CoreText path reads the `glyf` point flags (`OpenTypeSFNT.impliedContourStarts`) and puts the exact start back on such contours of static faces (`ImpliedContourStartTests`). It is not a tolerance: a start is only replaced when the flags mark it as implied.
3. **Zero-length segments and other start rotations**, 25 glyphs. Both backends drop zero-length closing lines that FontTools keeps. CoreText starts some contours at a different point of the same closed curve.
4. **CoreText output depends on the OS version.** On the iOS 18.5 Simulator, 73 contours differ from the macOS host with identical advances and ink bounds. In 58 of them, zero-length segments or the contour order differ. In 15, the start point is rotated. Consumers that hash contour strings must not mix OS versions. Consumers that compare geometry are unaffected.
5. **Swift Math Engine 1.0.1 on Linux has the same truncation as point 1.** With exact contours in Typography, 58 of the 246 SVG glyph uses differ from Math's Linux SVG. Each of them is reproduced exactly (10⁻⁸ pt) by truncating Typography's half-unit implied points. `compare_svg_contours.py` counts these separately and fails on anything else. This is a Math finding. Nothing in Math was changed.
