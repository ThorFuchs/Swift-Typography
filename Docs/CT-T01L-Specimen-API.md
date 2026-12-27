# CT-T01L — Runs, axes and colour layers on an exact face

What typography specimens (Swift-Typography-Graphics) need beyond single outlines. Everything hangs on `OutlineFace`, so the face is fixed by SHA-256 and face index first; nothing here chooses, substitutes or synthesizes a face. All of it is additive: no existing signature, error case or result changes, except the two noted under Behaviour.

## Signatures

```swift
extension OutlineFace {
    func shape(_ text: String, script: TextScript, language: String?,
               features: [FontFeatureSetting] = []) throws(RunShapingError) -> ShapedGlyphRun
    var layoutFeatures: FontLayoutFeatures { get }          // substitution, positioning, hasKernTable, requestable

    var variationAxes: [FontVariationAxis] { get }          // tag, name, minimum, defaultValue, maximum, isHidden
    var namedInstances: [FontNamedInstance] { get }         // index, name, postScriptName, coordinates
    func at(_ coordinates: [FontAxisValue]) throws(FontVariationError) -> OutlineFace
    func at(namedInstance index: Int) throws(FontVariationError) -> OutlineFace

    func colorGlyph(for scalar: Unicode.Scalar) throws(ColorGlyphError) -> ColorGlyph
    func colorGlyph(glyph id: UInt16) throws(ColorGlyphError) -> ColorGlyph
    func colorGlyphs(glyphs ids: [UInt16]) throws(ColorGlyphError) -> [ColorGlyph]

    func painting(for scalar: Unicode.Scalar) throws(ColorGlyphError) -> GlyphPainting
    func painting(glyph id: UInt16) throws(ColorGlyphError) -> GlyphPainting
    func paintings(glyphs ids: [UInt16]) throws(ColorGlyphError) -> [GlyphPainting]
}
```

## Language and features

- `language` is BCP 47 with an optional region. The region has no effect. It selects `locl` forms the face records for that language. Accepted are the languages in `ShapingLanguage`, whose OpenType tags are checked against HarfBuzz; any other is `unsupportedLanguage`. A CJK script already names its language and accepts only that one.
- CoreText receives the language only when the face records a language system for it. CoreText applies polytonic forms to every Greek tag (CT-T01G), so a language without forms of its own must not reach it.
- A tag outside `layoutFeatures.requestable` is `unsupportedFeatures`. A caller filters by that list and shows the rest as unavailable. Source Sans 3 has no `clig`, `lnum` or `tnum`.
- Run features take precedence over those of the `FaceRequest`.

## `mark` and `mkmk`

The choice was between a tested switch and a run without GPOS offsets. It is a **switch**, because removing offsets after shaping would also remove kerning and could not tell `mark` from `mkmk`. HarfBuzz honours 0 and 1. CoreText positions marks regardless, so for 0 it shapes with a copy of the verified file in which those two feature records have no lookups. The copy differs in nothing else, never leaves the call, and is refused if a face shares such a record with another feature; no runtime face does. `ccmp` still composes: `é` from `e` and U+0301 stays one glyph.

## One form on both platforms

`shape(_:script:language:features:)` reports a run as HarfBuzz divides it. Where CoreText draws the same run in another form, the result is brought over (`CommonRunForm`), without tolerances:

- An attached mark has no advance of its own; its base keeps the whole advance.
- A legacy `kern` value is shared by both glyphs of the pair.
- `o`, U+0308, U+0304 is `ö` with a macron in a face without `ȫ`.
- A mark that the face attaches to nothing stands at the pen, where CoreText places it by its own estimate: with `mark` = 0, and for example `ö` with a macron in Source Sans 3.
- At coordinates, kerning of half a unit is rounded upwards.

`shape(_:script:)` keeps its CoreText results, so the two calls can divide such a run differently on Apple.

## Coordinates

- An axis that is not named takes its default, not the value of the current location. An unknown axis, a repeated axis, a value outside the range or a non-finite value is an error. Nothing is clamped.
- `face.variation` holds the coordinates as requested and is part of the drawn identity.
- Outlines at coordinates are read from `glyf`, `gvar` and `avar` in Swift, unrounded, so both platforms report the same numbers. FreeType's unscaled outlines round every varied point to a whole unit. Faces chosen by weight keep their previous outlines, which on Linux can differ from `at(_:)` by that rounding. Advances and shaping come from the backend, in whole units.
- `xHeight` and `capHeight` are nil where `MVAR` varies them. A face that varies its line metrics is `unsupportedMetricVariation`; no runtime face does.
- Supplied bytes (CT-T01K) still refuse variable faces.

## Colour layers

- `colorGlyph` reads COLR version 0 only: layers bottom first, each with outline, bounds and an sRGB colour with straight alpha from the first palette. Palette index 0xFFFF is `foreground`.
- A glyph without a colour record is one foreground layer (`hasColorRecord == false`).
- COLR v1, CBDT, sbix and SVG are `unsupportedFormat` with the formats found. `outline(glyph:)` of a colour face stays refused.
- Shape a sequence first, then ask for its glyph ID.

## Paint operations

`painting` reads COLR versions 0 and 1 and returns a tree (`GlyphPaintNode`) in font units, y-up. This package paints nothing; a renderer walks the tree.

- Nodes: layers, fill (solid, linear, radial, sweep), clip to an outline or a box, affine transform, and composite with one of the 28 W3C modes. `composite` needs its own transparency layer: draw the backdrop, blend the source onto it, then put the result over what is there.
- A linear gradient is given by two points with its colour lines at right angles to them; COLR's third point is worked in. A gradient with one stop is returned as a solid fill, one without a direction as nothing.
- `clipBox` limits the whole glyph. A glyph that another one refers to is expanded in place with its own box.
- Colours come from the first palette. A variable colour table is read at the default location; at any other `at(_:)` location it is `unsupportedFormat(["COLR v1 variations"])`. No catalogue face has one.
- A graph deeper than 64 levels, larger than 65,536 nodes or with a cycle is `malformedColorTables`.
- A face with only CBDT, sbix or SVG artwork is `unsupportedFormat`. Noto 3D Emoji is sbix: pictures, not outlines.

## Behaviour

- Latin and Greek runs now accept common symbols (currency, arrows, mathematical operators and similar), which were `unsupportedScalar` before. The face still needs the glyph. `€ 12.345,67` and `± × ÷ ≠` give the same glyphs as `TextScript.automatic`.
- `kern` can be set for faces with only a legacy `kern` table.

## Evidence

`Integration/ProfileClient` uses public products only. It shapes, lists, varies and layers, checks the typed refusals, and writes every answer; `Tools/compare_reference.py` compares them with FontTools and HarfBuzz. Glyphs, clusters, advances, offsets, tags and colours must be equal, and coordinates within 1e-9 units of floating-point noise.

```sh
swift run --package-path Integration/ProfileClient ProfileClient /tmp/profile.json
python3 -I Integration/ProfileClient/Tools/compare_reference.py /tmp/profile.json Integration/ProfileClient/.build/checkouts/Swift-Fonts/Sources
```
