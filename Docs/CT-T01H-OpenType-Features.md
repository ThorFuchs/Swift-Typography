# CT-T01H — Explicit OpenType features

Follows CT-T01E/F/G. Lets a request set OpenType features (for example proportional or old-style figures, slashed zero, small caps, ligatures or kerning off) with a verified effect on both backends.

## Rules

- A feature is accepted only if the **exact resolved face** lists its tag in the GSUB or GPOS FeatureList (`StaticTextFontData.layoutFeatureTags`, parsed and bounds-checked from the font bytes), the tag is on the qualified list, and the value is 0 (off) or 1 (on).
- Qualified list: `kern liga clig dlig hlig calt pnum tnum onum lnum zero case smcp c2sc frac sups subs sinf ordn numr dnom salt titl ss01–ss20 cv01–cv99`.
- Refused with `unsupportedFeatures(faceID, tags)`: tags the face does not list (for example `tnum` in Source Sans 3, whose figures are tabular by default, `smcp` in Source Sans 3 Italic, `kern` in Cascadia Mono), required shaping features (`locl`, `ccmp`, `mark`, `mkmk`, `rlig`, positional forms; CoreText ignores `locl` = 0, see CT-T01G), unlisted tags such as `aalt`, and alternate indices above 1.
- Selection checks features after byte verification, against the verified face's own tables. The shaper repeats the check.
- HarfBuzz receives `hb_feature_t` settings for the whole run. CoreText receives `kCTFontFeatureSettingsAttribute` OpenType tag/value pairs on a copy of the verified font, and every run must report exactly that font.

## Public API

`FaceRequest(…, features: [FontFeatureSetting("pnum")])`, sorted by tag; `FaceRequestError.invalidFeature` for a malformed tag, duplicate or value outside 0…1; `FaceSelectionError.unsupportedFeatures(faceID:tags:)`. JSON: `"features":[{"tag":"pnum","value":1}]`, omitted when empty.

## Evidence

`Tests/TypographyTests/OpenTypeFeatureTests.swift` checks effects against the face's own cmap and hmtx on the backend under test: default Source Sans 3 figures are uniform and `pnum` makes them non-uniform; `onum` and `zero` change glyphs (Source Sans 3 and Cascadia Mono); `smcp` changes `abc`; `office` ligates by default and `liga` = 0 gives the nominal glyphs; `AV` is kerned by default and `kern` = 0 gives exactly the nominal advance sum. CoreText ignores a `kern` = 0 feature setting (A/V keeps its -14 unit GPOS pair on Xcode 27.2), so the CoreText shaper also sets `kCTKernAttributeName` = 0, CoreText's switch for no kerning. `featureParityReport` prints `CT-T01H-PARITY` lines for comparing the Apple and Linux logs.

## Per run

[CT-T01L](CT-T01L-Specimen-API.md) sets features per run on an exact face and there also accepts `mark` and `mkmk`. A face whose only kerning is a legacy `kern` table (Arvo) accepts `kern`.

## Holds

Per-range features, alternates above 1, variation axes, letter spacing and fallback remain unsupported.
