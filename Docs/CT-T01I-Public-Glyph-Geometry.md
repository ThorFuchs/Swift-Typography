# CT-T01I — Public glyph geometry

P0 of Typography Integration Wave 1 ([#20](https://github.com/ThorFuchs/Swift-Typography/issues/20)). Makes the CT-T01D outlines and CT-T01C shaping reachable through the public `Typography` product, in the form the native provider of Swift-Typography-Graphics needs ([TY-Native-Provider](https://github.com/ThorFuchs/Swift-Typography-Graphics/blob/74193542/Design/TY-Native-Provider.md)). Candidate API: names may change before a qualified release.

## Surface (`Sources/Typography/GlyphGeometry.swift`)

| API | Contract |
|---|---|
| `FaceResolver.outlineFace(_ query:, sha256:, faceIndex:, resourceKind:)` | The static runtime face of the queried family whose bytes hash to exactly this SHA-256 at this index. A specimen's pinned identity is honoured or fails with `identityNotInFamily`; no style or name matching, no other face |
| `FaceResolver.outlineFace(_ request: FaceRequest)` | The face a style request selects (CT-T01E); request features apply to `shape` |
| `OutlineFace.face` / `familyName` / `styleName` / `metrics` | `ResolvedFace` identity; best names from the face's `name` table (IDs 21→16→1, 22→17→2); `FontUnitMetrics` in font units (hhea ascender/descender/line gap, OS/2 x-height and cap height, nil unless positive) |
| `glyphID(for:)` | Nominal cmap lookup in the exact face; nil when unmapped. No normalization, no fallback |
| `outline(for:)`, `outline(glyph:)`, `outlines(glyphs:)` | `GlyphOutline`: glyph ID, hmtx advance, ink bounds with exact curve extrema, path of `move/line/quadratic/cubic/close` in font units, y-up. Quadratic stays quadratic, cubic stays cubic. Empty path + nil bounds = zero-ink glyph. `controlBounds`: the box around every on-curve and control point (FreeType's control box, CoreText's ink for CFF faces) |
| `storedBounds(glyph:)` | The `glyf` header box of a TrueType glyph, which CoreText reports as ink. Nil for CFF, named instances, glyphs without contours and invalid IDs (`GlyphBoxTests`, FontTools values) |
| `shape(_:script:)` | One LTR Latin or Greek run on the platform backend (CoreText on Apple, HarfBuzz on Linux). `ShapedGlyph`: glyph ID, UTF-8 cluster offset at a scalar boundary, UTF-16 range, advances and offsets relative to the pen, font units. `script: .automatic` leaves the script to the backend (HarfBuzz `guess_segment_properties`, CoreText's own itemization), passes no language and accepts every mapped scalar except control characters, for text that mixes scripts and symbols (`AutomaticScriptTests`) |
| `GlyphGeometryError` | `selection(FaceSelectionError)`, `invalidIdentity`, `identityNotInFamily`, `unmappedScalar`, `invalidGlyphID`, `unsupportedOutline` (colour/bitmap/SVG), `shaping(TextMeasurementError)`, `backendFailure` |

Contours have one canonical form on every backend: a final straight segment back to the contour start is implied by `close` and dropped, as FontTools pens report it. On Apple, CoreText applies a CFF FontMatrix in reduced precision (Cascadia Mono, FontMatrix 0.00048828 at 2048 units per em, comes back scaled by 1 − 2⁻¹⁹: 1155 reads as 1154.9978). Coordinates within 2⁻¹⁸ (relative) of a whole unit are restored to it, small ones also to the 1/64 grid; FreeType reads unscaled units and needs no correction. First Apple CI run showed the drift on all 11 Cascadia glyphs and none on Source Sans 3. Geometry is taken at an internal em of `unitsPerEm` points, so no rescaling happens for faces up to 4096 units per em. Backend handles, paths and bytes stay private.

## Evidence

- `Tests/TypographyTests/PublicGlyphGeometryTests.swift` imports only `Typography` (no `@testable`): exact identity for Source Sans 3 Regular/Italic and Cascadia Mono Regular, typed failures (wrong hash, wrong index, malformed hash, unknown, source-only, wrong resource kind), unmapped scalar, `.notdef`, whitespace, Greek UTF-8 clusters, combining mark, monospaced advances.
- `Examples/PublicGeometryClient` is a separate SwiftPM package depending on the public product; CI runs it on Apple and Linux for the four gallery requests.
- `Tools/compare_fonttools_geometry.py` compares the dump of `galleryGeometryDump` with FontTools (glyph IDs, advances, outlines, `BoundsPen` bounds, metrics, names) and HarfBuzz (shaped runs). Geometry must be identical; a CoreText shaping difference is reported separately.

The existing 27 shaping and 6 feature parity comparisons (#18, #19) are unchanged and stay separate from this geometry evidence.

## Not in scope

Variation axes, colour glyphs, RTL and other scripts, vertical layout, fallback. Specimen projection stays in Swift-Typography-Graphics; MATH layout stays in Swift-Math-Engine.
