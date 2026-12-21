# CT-T01F — Public face resolution for Swift-DesignTokens

Priority 4 of the engine plan; consumer contract for [CT-D01](https://github.com/ThorFuchs/Swift-DesignTokens/issues/5). Builds on CT-T01E (`Docs/CT-T01E-Exact-Face-Selection.md`) and the Swift-Fonts provider API at main `3c2d246`. Candidate API on a review branch: names may still change before a qualified release.

## Surface (`Sources/Typography/FaceResolution.swift`)

| Type | Role |
|---|---|
| `FontQuery` | `.selector("sans.source")` or `.familyID("source-sans-3")`; JSON `{"selector": …}` / `{"familyID": …}`, exactly one key |
| `FaceRequest` | query, weight 1…1000, `FontSlope` (upright/italic/oblique), size + `FontSizeUnit` (point, cssPixel at 96 px = 72 pt), `FontResourceKind` (default `.text`). Codable with validation; omitted fields default to 400 / upright / point / text. `init(FontReference, size:)` keeps legacy family-ID meaning |
| `FaceResolver` | `bundled()` or `init(catalog: FontCatalog)`; `resolve(_:) throws(FaceSelectionError) -> ResolvedFace`; `measure(_:script:with:) throws(TextMeasurementError) -> TextMeasurement` |
| `ResolvedFace` | family ID, canonical selector (selector queries only), family version, face ID, SHA-256, face index, PostScript name, weight, slope, unitsPerEm, size in points, hhea ascender/descender/line gap and x-height in points. No path or URL |
| `FaceSelectionError` | `unknown`, `catalogOnly`, `sourceOnly`, `packNotLinked`, `unsupportedResourceKind`, `unavailableStyle`, `unknownFace`, `ambiguousStyle`, `invalidProvider`, `unreadableFace`, `invalidFaceBytes(hashMismatch / identityMismatch / unsupportedFace)` |
| `TextMeasurementError` | `selection(…)`, `unsupportedScalar`, `missingGlyph`, `unsupportedRequest`, `backendFailure` |

Not expressible yet, by design: variation axes, letter spacing, fallback lists, line-height policy. Explicit OpenType features arrived in CT-T01H (`Docs/CT-T01H-OpenType-Features.md`). Line height and letter spacing stay token values in DesignTokens; Typography reports raw metrics only.

## DesignTokens usage

```swift
import Typography

let resolver = try FaceResolver.bundled()
let body = try FaceRequest(.selector("sans.source"), size: 16, unit: .cssPixel)
let face = try resolver.resolve(body)          // source-sans-3/regular, sha256 08df2664…, 12 pt
let label = try resolver.measure("Axis 2026", script: .latin, with: body)   // width in points
// Legacy serialized FontReference keeps meaning family ID:
let legacy = try FaceRequest(FontReference(family: "source-sans-3", weight: 400), size: 12)
```

A theme can store `FaceRequest` directly as JSON next to the DTCG `fontFamily` label; the label stays a display string and is never parsed as a selector.

## Evidence

`Tests/TypographyTests/PublicFaceResolutionTests.swift` imports `Typography` without `@testable`: selector/ID equality, typed failures (unknown, source-only `sans.plex`, catalogue-only `blackletter.fraktur`, Source Sans 3 500 italic, Cascadia Mono 700, ornament kind), request validation, JSON round trip and rejection of ambiguous queries, measurement in the resolved face only (missing glyph and unsupported scalar), and a four-role DesignTokens witness (body, emphasis, code, legacy).

## Holds

No cache (bytes are read and verified per call), single-line single-script runs only, Greek `locl` glyph-ID parity HOLD from CT-T01E, no DesignTokens code change in this slice, no release.

## Runtime packs and named faces

Swift-Fonts ships most families in opt-in per-category products (`FontPack<Category>`, or `AllFontPacks`). A family whose pack is not linked resolves to `packNotLinked(familyID:pack:)`; nothing is substituted.

Some families have several faces with the same weight and slope: layer fonts, the EB Garamond Initials fills, regional cuts of a collection, or cuts whose OS/2 metadata repeats a weight. Swift-Fonts then names every face of such a family by its PostScript name, for example `graffiti-treat/graffititreatfront-regular`. A style request among them fails with `ambiguousStyle(familyID:weight:slope:faces:)`, which lists the face names. `FaceRequest(…, face: "graffititreatfront-regular")` selects exactly that face, at its own weight and slope. An unknown name fails with `unknownFace`.

A variable face without a `wght` axis (for example only `opsz`) serves exactly its OS/2 weight at its default location.

## CT-T01K: CJK runs and emoji sequences

`TextScript` gains `simplifiedChinese`, `traditionalChinese`, `japanese`, `korean` and `emoji`.

- **CJK runs** accept Han, Kana, Hangul and Bopomofo plus Latin letters and CJK punctuation. The case names the language (`zh-Hans`, `zh-Hant`, `ja`, `ko`), which is passed to the backend and selects the face's regional forms through `locl`. In Source Han Sans the same `直骨` takes three different glyph sets across the four languages. The face stays the one requested (for example `sourcehansanssc-regular`); a language never changes the face.
- **Script runs.** CoreText itemizes a line by script. The HarfBuzz backend now does the same: Han, Hiragana, Katakana, Hangul, Bopomofo, Latin and Greek runs are shaped separately with the whole text as context; characters of no one script join the run before them. Clusters stay UTF-16 offsets into the whole text.
- **Emoji runs** (`resourceKind: .emoji`) accept emoji and the parts of their sequences: ZWJ, variation selectors, skin-tone modifiers, regional indicators, keycaps and tags. A sequence the face ligates is one glyph in one cluster; one it does not ligate keeps its parts in the same cluster (Fluent Emoji Flat has no family ligature).
- **Default ignorables** (ZWJ, variation selectors, tags) may be unmapped in the face. Where no lookup consumes them they leave no glyph on either backend (HarfBuzz `REMOVE_DEFAULT_IGNORABLES`; CoreText's deleted glyph 0xFFFF is dropped). Any other unmapped scalar is still `missingGlyph`, for example the flags in Fluent Emoji Flat.
- **Colour bitmap faces** (sbix, CBDT) are measured; FreeType reports them as not scalable and may report unitsPerEm 0, so its identity check accepts that for such faces only. Colour glyph outlines remain refused.
- Expected glyphs, clusters and advances in `CJKAndEmojiShapingTests` come from HarfBuzz with the same run split; `CT-T01K-PARITY` lines are printed for the cross-backend comparison.

## Exact identity for every runtime face

`FaceResolver.outlineFace(_:sha256:faceIndex:weight:resourceKind:)` is the path a pinned
specimen or snapshot identity takes (`ref`, `sha256`, `faceIndex`). It now serves every
runtime face of the family:

- **Variable faces** bind a named instance: the default one (the face's OS/2 weight), or
  `weight` when given. A weight without a named instance is `unavailableStyle`; a variable
  file is still never used without an instance. Outlines and advances are the instance's,
  the same as a style request for that face and weight.
- **Static faces** accept only their own weight.
- **Resource kind** `nil` (the default) accepts the family's own kind, since the bytes are
  pinned already. A stated kind must match. Colour glyphs (COLR, CBDT, sbix, SVG) are
  refused per glyph with `unsupportedOutline`.

Measured in the Typography Gallery sweep (both profiles for the default face of each of
the 146 runtime families): 274 of 292 cells draw; the other 18 are faces without an
outline for the profile's scalar.
