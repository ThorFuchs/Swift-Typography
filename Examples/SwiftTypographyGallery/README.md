# Typography Gallery

[App roadmap and session entry point](https://github.com/ThorFuchs/Swift-Typography/issues/10) · [Shared requests](https://github.com/ThorFuchs/Swift-Typography-Graphics/pull/7) · [Adapter](https://github.com/ThorFuchs/Swift-Typography-Graphics/issues/6) · [Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams/issues/16) · [Diagram Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery/issues/5)

## What runs now

The independent SwiftPM example contains a SwiftUI catalogue browser, a macOS launcher and portable tests. It reads a user-selected JSON file as metadata, then resolves the selected family to an exact face through Swift-Typography (`FaceResolver`) and draws Glyph Anatomy or Glyph Grid natively with the shared TypographyDiagrams adapter and its `NativeFontProvider` (Wave 1, candidate pins). The request it builds is the same JSON the Diagram Gallery submits for that cell; changing the face changes only `data.font`. The tests check that against the four shared requests (`Tests/SwiftTypographyGalleryTests/SharedRequests`, copied from Swift-Typography-Graphics `7419354`). There are no embedded fonts, stored inventory copies or new root dependencies.

From this directory on macOS, run `swift run swift-typography-gallery` and open `Catalog/FontCatalog-R1.json` from a local checkout of [Swift-Fonts PR 6](https://github.com/ThorFuchs/Swift-Fonts/pull/6). The working snapshot at `efafb9e8180d6d8d6eec5539967d92d0aa16967c` contains 149 target identities, including pending and ornament entries. Counts can change. Use `swift test` on macOS or Linux. To also exercise the real inventory, run `GALLERY_CATALOGUE=/absolute/path/to/FontCatalog-R1.json swift test`.

## Next session

The [Math Gallery](https://github.com/ThorFuchs/Swift-Math-Engine/tree/47fdc46db1fa1d6e52382c0d00e4e15fa4801d01/Examples/SwiftMathGallery) supplies the app pattern. Preserve the independence of the library, launcher and optional future Apple app wrapper. Add package references for engine/provider and diagram rendering only to this example. A dependency from the root package back to TypographyGraphics would form a cycle.

1. Select the family and exact face using [Swift-Fonts](https://github.com/ThorFuchs/Swift-Fonts/issues/8) and the [verified Typography provider](https://github.com/ThorFuchs/Swift-Typography-Graphics/issues/5). Preserve the distinction between design, source custody, registration and actual capability. Resolve only admitted assets. Keep private-use ornaments scoped.
2. Use the same two faces and profiles as the shared requests. The font-first gallery fixes the selected font while exploring projections. Diagram Gallery explores profiles with representative fonts. A font swap keeps the chosen projection, scalars and compatible properties. Show a reason if the requested combination cannot render.
3. Build the upstream specimen request from data, profile and compatible properties. Keep host drawing style separate. Use the shared DiagramKit registration once available. Preserve source, identity and export evidence for comparing both hosts. Extend per profile, including profiles requiring multiple inputs.
4. Add comparison, inspector, playground and export incrementally. The font programme retains catalogue decisions and quality sign-off. The app consumes those decisions.

The pilot Rhoe-Graphics contributes historical ideas only. Keep the rendering code in the Swift packages. The gallery does not own another renderer, font registry or diagram schema.
