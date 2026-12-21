# Typography Gallery

[App roadmap and session entry point](https://github.com/ThorFuchs/Swift-Typography/issues/10) · [Shared requests](https://github.com/ThorFuchs/Swift-Typography-Graphics/pull/7) · [Adapter](https://github.com/ThorFuchs/Swift-Typography-Graphics/issues/6) · [Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams/issues/16) · [Diagram Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery/issues/5)

## What runs now

The independent SwiftPM example contains a SwiftUI catalogue browser, a macOS launcher and portable tests. It reads the Swift-Fonts runtime projection bundled with Swift-Fonts 0.3.x and links every runtime pack (`AllFontPacks`), so the browser lists all 149 catalogue identities: 146 runtime families and the 3 source-only design proposals. Each row shows its category and state (`runtime` core or pack, `pack not linked`, `source only`, `catalogue only`); search covers name, selector, ID and category, with a category filter.

For a runtime family the face picker lists every exact face from the projection. Families whose faces share a weight and slope (Compagnon, Graffiti Treat, EB Garamond Initials, Source Han Sans) are selected by face name (`FaceRequest.face`). The selected face is resolved through Swift-Typography (`FaceResolver`) and drawn as Glyph Anatomy or Glyph Grid by the shared TypographyDiagrams adapter with its `NativeFontProvider`. The request is the same JSON the Diagram Gallery submits for that cell; changing the face changes only `data.font`. The tests check that against the four shared requests (`Tests/SwiftTypographyGalleryTests/SharedRequests`).

Run `swift run swift-typography-gallery` on macOS, or `swift test` on macOS or Linux.

### Measured coverage

`everyRuntimeFamilyDrawsOrNamesWhyNot` draws both profiles for the default face of every runtime family (292 cells): 93 Glyph Anatomy and 96 Glyph Grid cells draw. The rest fail with a typed reason, shown in the app:

- **38 variable families (76 cells):** the shared request names a face by `ref`, `sha256` and `faceIndex`, and the provider's exact-identity path serves static faces only. A variable face needs a defined instance in that path.
- **11 emoji, math and ornament families (22 cells):** the native provider asks for text faces, so other resource kinds are refused.
- **5 cells:** the face has no outline for the profile's scalar (`g` or `A`). That is correct behaviour.

Variable faces are offered at their default instance; the request schema has no instance field yet.

## Next session

The [Math Gallery](https://github.com/ThorFuchs/Swift-Math-Engine/tree/47fdc46db1fa1d6e52382c0d00e4e15fa4801d01/Examples/SwiftMathGallery) supplies the app pattern. Preserve the independence of the library, launcher and optional future Apple app wrapper. Add package references for engine/provider and diagram rendering only to this example. A dependency from the root package back to TypographyGraphics would form a cycle.

1. Select the family and exact face using [Swift-Fonts](https://github.com/ThorFuchs/Swift-Fonts/issues/8) and the [verified Typography provider](https://github.com/ThorFuchs/Swift-Typography-Graphics/issues/5). Preserve the distinction between design, source custody, registration and actual capability. Resolve only admitted assets. Keep private-use ornaments scoped.
2. Use the same two faces and profiles as the shared requests. The font-first gallery fixes the selected font while exploring projections. Diagram Gallery explores profiles with representative fonts. A font swap keeps the chosen projection, scalars and compatible properties. Show a reason if the requested combination cannot render.
3. Build the upstream specimen request from data, profile and compatible properties. Keep host drawing style separate. Use the shared DiagramKit registration once available. Preserve source, identity and export evidence for comparing both hosts. Extend per profile, including profiles requiring multiple inputs.
4. Add comparison, inspector, playground and export incrementally. The font programme retains catalogue decisions and quality sign-off. The app consumes those decisions.

The pilot Rhoe-Graphics contributes historical ideas only. Keep the rendering code in the Swift packages. The gallery does not own another renderer, font registry or diagram schema.
