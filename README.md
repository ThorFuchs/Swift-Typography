# Swift-Typography

The typography engine of the Swift diagram family: reading OpenType tables,
shaping, measuring and rendering text. Font files come from
[Swift-Fonts](https://github.com/ThorFuchs/Swift-Fonts); this package holds
logic only.

Typographic specimens (font maps, brand tables, type scales) are an engine of
their own and live in
[Swift-Typography-Graphics](https://github.com/ThorFuchs/Swift-Typography-Graphics),
which depends on this package.

The [Typography Gallery scaffold](Examples/SwiftTypographyGallery/README.md) is a separate example package for browsing the working catalogue and selecting specimen profiles.

## Place in the dependency graph

```
Swift-Fonts ─→ Swift-Typography ─┐
               Swift-Color ──────┴→ Swift-Styles → engines → Swift-Diagrams
```

## Status

Public glyph geometry (candidate, [CT-T01I](Docs/CT-T01I-Public-Glyph-Geometry.md)): `FaceResolver.outlineFace` resolves an exact face by selector or family ID plus SHA-256, and returns nominal glyph IDs, outlines and ink bounds in font units and shaped runs with UTF-8 clusters. See `Examples/PublicGeometryClient`.

Specimens (candidate, [CT-T01L](Docs/CT-T01L-Specimen-API.md)): on the exact face, `shape(_:script:language:features:)` sets language and OpenType features per run, `layoutFeatures` lists what the face offers, `variationAxes`, `namedInstances` and `at(_:)` open a variable face at any allowed coordinates, `colorGlyph` returns COLR v0 layers and `painting` the paint operations of COLR v0 and v1. `Integration/ProfileClient` compares all of it with FontTools and HarfBuzz.

Fonts for the system's text APIs: `OutlineFace.coreTextFont(size:)` gives the exact face as a `CTFont`, and `Font(_:size:)` in the product `TypographySwiftUI` gives it to SwiftUI's `Text`. Both load the face from its bytes, without installing or registering it. `FaceResolver.query(familyNamed:)` finds the family that a style sheet names, and `OutlineFace.fontData` hands the font file to other renderers. An app that ships such a font has to include its licence.

Fallback fonts: a face never takes a glyph from another font by itself. Where a label may hold Japanese, Arabic or a rare sign, `FaceResolver.fontStack(_:fallbacks:)` puts a list of catalogue fonts behind it. `FontStack.width(of:size:)` measures with them, `runs(in:)` tells which font has which part, and `faces(for:)` gives the font files that a renderer needs for a list of texts. The fonts of `FontStack.defaultFallbacks` are in the Swift-Fonts products `FontPackLanguage` and `FontPackSans`.

Text runs and cache keys ([CT-T01M](Docs/CT-T01M-Text-Run-Identity.md)): reference glyphs, positions and bounds of one run in seven faces, equal on both platforms, and which values identify a face and a run. `Integration/TextRunClient` checks the published tags.

Caller-supplied faces (candidate, [CT-T01K](Docs/CT-T01K-Supplied-Faces.md)): `OutlineFace(bytes:identity:)` opens font bytes a consumer already holds, verified by SHA-256, face index and optionally the PostScript name, with the same geometry and shaping as a catalogue face. Missing, altered, swapped or malformed bytes fail with a typed `SuppliedFaceError`; nothing is substituted. `Integration/MathClient` qualifies it against Swift Math Engine 1.0.1.

Scaffold: `FontReference` names a face of a vendored family and resolves it
against Swift-Fonts' manifest.

## Ornament rendering contract (R1 candidate)

The public `OrnamentReference` stores a stable catalog ID, not an arbitrary
PUA character. `OrnamentCatalog` reads the canonical Swift-Fonts manifest
and resolves only explicitly bound scalar/font pairs, along with a URL for
the same outline SVG. The catalog checks uniqueness, resource paths, known
families, encoding and file existence. Native CoreText uses the explicit
font binary and rejects fallback or missing glyphs. No decorative ASCII
mapping and no process-global font registration are needed.

The two render paths preserve identity: inline text uses the explicit
font run and baseline; graphic composition uses the same SVG asset with
its own geometry. Section-break semantics and accessibility are separate
from ornamental presentation. A private-use scalar must not become
unqualified document text; PDF/EPUB export qualification is still open.

Swift-Typography depends on Swift-Fonts with
`from: "0.3.0"`. No font binaries
or duplicate SVGs are included in Swift-Typography.

The R1 gate runs 103 catalog resolutions on all platforms; on Apple it
also tries every ornament at 12, 32 and 96 pt with CoreText, checking its
actual run font and nonzero glyph. Linux binary/shape/vector QA already
passes in Swift-Fonts; successful Apple CI and actual consumer PDF/EPUB
tests remain necessary before a production claim.
