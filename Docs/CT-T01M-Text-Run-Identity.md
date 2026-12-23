# CT-T01M: Exact face identity and one text run on both platforms

Provider evidence for [Swift-Typography#44](https://github.com/ThorFuchs/Swift-Typography/issues/44): what a renderer can rely on when it draws a text run, and what it has to put into a cache key. It adds no public API. The checks run against the published Swift-Typography 0.3.2 and Swift-Fonts 0.3.1 in `Integration/TextRunClient`, and against the package under development in `ReferenceTextRunTests`.

## Reproduce

```sh
Integration/TextRunClient/verify.sh
```

It resolves both exact tags afresh, compares the revisions, and runs the client against `Reference/office-av-0123.json`. With `PYTHON` set to a Python that has `fonttools==4.69.1` and `uharfbuzz==0.57.0`, it first recomputes that file from the resolved font files. CI does so on Linux and macOS and keeps each report as an artifact (`text-run-harfbuzz`, `text-run-coretext`).

## Faces

All at face index 0, catalogue `R1-VENDOR-R0` at commit `2631dc21`. Full digests are in the reference file.

| Request | Size | Face ID | PostScript name | SHA-256 |
|---|---|---|---|---|
| `sans.source` 400 upright | 16 px = 12 pt | `source-sans-3/regular` | SourceSans3-Regular | `08df266400…` |
| `sans.source` 700 upright | 16 px = 12 pt | `source-sans-3/bold` | SourceSans3-Bold | `7776ddb9f3…` |
| `sans.source` 400 italic | 16 px = 12 pt | `source-sans-3/italic` | SourceSans3-It | `430b9f0eb1…` |
| `mono.default` 400 upright | 14 px = 10.5 pt | `cascadia-mono/regular` | CascadiaMono-Regular | `7498d9174e…` |
| `sans.plex` 400 and 700, and `at` wght 450, wdth 87.5 | 16 px = 12 pt | `ibm-plex-sans/regular` | IBMPlexSans-Regular | `3b031aa421…` |

For each one the client follows the request to the glyphs: `FaceResolver.resolve`, the descriptor of Swift-Fonts, and the file's bytes, which `FontCatalog.verify` hashes again. For the static faces it then opens those bytes with `OutlineFace(bytes:identity:)`, without the catalogue. Shaped runs and complete outlines must equal those of the face by request and of the face by pinned digest. A size given in points stays as it is.

## The run

`Office AV 0123`, in font units. Width in points is `units * sizePoints / unitsPerEm`.

| Face | Width | Points | without `kern` | without `liga` | with `zero` | Glyph IDs |
|---|---|---|---|---|---|---|
| Source Sans 3 Regular | 5851 | 70.212 | 5886 | 5858 | 5852 | 16 687 36 30 32 1 2 23 1 1333 1334 1335 1336 |
| Source Sans 3 Bold | 6197 | 74.364 | 6243 | 6222 | 6198 | 16 687 36 30 32 1 2 23 1 1333 1334 1335 1336 |
| Source Sans 3 Italic | 5599 | 67.188 | 5660 | 5614 | 5598 | 16 687 36 30 32 1 2 23 1 1333 1334 1335 1336 |
| Cascadia Mono Regular | 16800 | 86.133 | | | 16800 | 120 287 287 303 253 264 2013 1 193 2013 1732 1733 1734 1735 |
| IBM Plex Sans 400 | 6726 | 80.712 | 6773 | | | 44 7 197 4 6 1001 30 51 1001 56 59 60 61 |
| IBM Plex Sans 700 | 6953 | 83.436 | 7008 | | | 44 7 197 4 6 1001 30 51 1001 56 59 60 61 |
| IBM Plex Sans 450, width 87.5 | 6438 | 77.256 | 6489 | | | 44 7 197 4 6 1001 30 51 1001 56 59 60 61 |

- **Ligature.** Glyph 687 of Source Sans 3 is `ff`: one glyph for the cluster at UTF-8 offset 1, the next cluster starts at 3. The `i` stays separate.
- **Kerning.** In Source Sans 3 Regular `c` before `e` loses 21 units and `A` before `V` 14. It is part of the advance; every offset of this run is 0.
- **Glyph IDs are not an identity.** The three Source Sans 3 faces share all of them. Nor is a width: every 14-letter run in Cascadia Mono has the same.
- **Language and script.** `en`, no language, and `TextScript.automatic` give the same run for this text. That holds for this text and these faces, not in general (`locl`, CT-T01L).

### Results per platform

[CI run 51220718342](https://github.com/ThorFuchs/Swift-Typography/actions/runs/51220718342), 2026-12-23, published 0.3.2 (`6cbd07b1`) and 0.3.1 (`d08145f1`):

| | macOS 27.0.1, arm64 | Linux, x86_64 |
|---|---|---|
| Backend | CoreText | HarfBuzz 6.0.0, FreeType (libtool 24.3.18) |
| Runs with equal glyphs, clusters, advances and offsets | 34 of 34 | 34 of 34 |
| Largest deviation of ink bounds | 0 units | 0 units |
| Largest deviation of a measured width | 1.4e-14 pt | 1.4e-14 pt |
| Typed refusals | 24 of 24 | 24 of 24 |

The two reports hold 3702 values each. They differ in one, the name of the backend.

### Tolerances

| Value | Tolerance | Reason |
|---|---|---|
| Glyph IDs, clusters, advances, offsets, element counts | none | The engine reports whole font units on both backends. |
| Bounds of a glyph or run | 1e-9 units | Curve extrema are computed in another order than in FontTools. |
| `TextMeasurement.width` | 1e-9 pt | Sum of scaled advances instead of a scaled sum. |

There is no tolerance between platforms: both are held to the same file. The reference is made by HarfBuzz 15 and FontTools, not by either backend.

## Variable faces

IBM Plex Sans at 400, 700 and 450/87.5 is one file with one PostScript name. Only `ResolvedFace.variation` tells the three apart; it lists every axis in `fvar` order. `instancePostScriptName` is nil away from a named instance.

**Two ways to an instance, two outlines.** `FaceRequest(weight: 600)` and `at([wght 600])` report the same identity and shape the same run. Their outlines can differ, because a face chosen by weight takes them from the platform's font library, and `at` from the font tables. FreeType rounds varied points to whole units, which moves the bounds by up to 0.5 units for the glyphs of this run (200, 300, 500 and 600); CoreText differs by up to 0.01. The client prints the difference for each named instance. A renderer that caches outlines should therefore always go on from a resolved variable face with `face.at(face.face.variation)`. That also gives the same outlines on both platforms.

## What a cache key needs

`Sources/TextRunClient/RunKeys.swift` is a compiled example to copy.

| Key | Fields | Notes |
|---|---|---|
| Face | `sha256`, `faceIndex`, `variation` | Exact and independent of size, platform and catalogue. |
| Outline | face, glyph ID, engine version | Font units. For variable faces see above. |
| Run | face, text as UTF-8, script, language, features, engine version | Font units, so one entry serves every size. |
| Raster or placed text | run, `sizePoints`, and the renderer's own scale, colour and subpixel position | Not a matter of this package. |

- Do **not** use `ResolvedFace` itself as a key. It contains the query and the size, so `sans.source` and `source-sans-3` are different values for one face.
- Do **not** use the selector, family ID, face ID, display name or PostScript name. A selector may lead to another file in a later catalogue, and names are shared by instances. Store them with `projection` as provenance.
- Compare text by its bytes. Swift's `==` treats `é` and `e` + U+0301 as equal, but their clusters differ.
- Features set in the `FaceRequest` also act on the run and are not part of `ResolvedFace`. Set them in `shape`, as the example does, or add them to the key.
- The package has no public version constant. The consumer states the version it resolved.
- `ShapedGlyphRun.backend` is provenance. For what this document covers the platforms agree; a consumer that also draws runs outside it can add it to the key.

## Example

```swift
import Typography

let resolver = try FaceResolver.bundled()
let request = try FaceRequest(.selector("sans.source"), weight: 400, size: 16, unit: .cssPixel)
var face = try resolver.outlineFace(request)
if !face.face.variation.isEmpty { face = try face.at(face.face.variation) }  // exact outlines at an instance

let features = [FontFeatureSetting("zero")].filter { face.layoutFeatures.requestable.contains($0.tag) }
let run = try face.shape("Office AV 0123", script: .latin, language: "en", features: features)
let outlines = try face.outlines(glyphs: run.glyphs.map(\.glyphID))
let key = TextRunKey(run.text, script: .latin, language: "en", features: features, face: face.face, engine: "swift-typography 0.3.2")

let scale = request.sizePoints / Double(face.metrics.unitsPerEm)     // 12 / 1000
var pen = 0.0
for (glyph, outline) in zip(run.glyphs, outlines) {
    draw(outline.path, x: (pen + glyph.xOffset) * scale, y: glyph.yOffset * scale, scale: scale)  // the renderer's own
    pen += glyph.xAdvance
}
// Later, from a stored identity: this file or an error, never another face.
let again = try resolver.outlineFace(.familyID(face.face.familyID), sha256: key.face.sha256, faceIndex: key.face.faceIndex)
```

`face.face.sizePoints` of an `OutlineFace` is the internal shaping size. The requested size is `request.sizePoints` or `resolve(request).sizePoints`.

## Refusals

The client asserts 24 typed errors. None of them returns a face.

| Situation | Error |
|---|---|
| Pack not linked (`serif.roboto`) | `FaceSelectionError.packNotLinked(familyID:pack:)` |
| Unknown family, or a display name as selector | `.unknown` |
| No face of that weight or slope, or a weight between instances | `.unavailableStyle` |
| Feature the face does not have | `.unsupportedFeatures`, in a run `RunShapingError.unsupportedFeatures` |
| Malformed feature, or a value other than 0 and 1 | `RunShapingError.invalidFeature` |
| Unknown axis, value out of range, static face, unknown instance | `FontVariationError` |
| Pinned digest or index that the family does not have | `GlyphGeometryError.identityNotInFamily` |
| Supplied bytes with another digest, index or name | `SuppliedFaceError` |
| Catalogue that promises another digest than the file has | `FaceSelectionError.invalidFaceBytes(_, .hashMismatch)` |

**Changed here.** In 0.3.2 a catalogue that promises another PostScript name than the file has is refused only when the face is shaped or drawn, as `backendFailure`; `resolve` still reports the promised name. The file is right in either case, because its digest is checked first. `resolve` now compares the name too and answers `invalidFaceBytes(_, .identityMismatch)`. This takes effect with the next release.

## Limits

- `OutlineFace(bytes:identity:)` refuses variable faces, so an instance cannot be opened from supplied bytes. It needs the catalogue.
- `outlineFace(_:sha256:…)` takes a named instance's weight, not coordinates. A stored location is restored with `at(key.face.variation)`.
- `FaceRequest` cannot express axis coordinates.
- One Latin run on one line. Right-to-left text and further scripts are in [#28](https://github.com/ThorFuchs/Swift-Typography/issues/28); fallback, line breaking and embedding are outside this package. That a font was selected says nothing about an exported PDF or SVG.
