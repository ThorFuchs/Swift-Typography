# Release client

The typography platform resolved **from published tags only**, fresh, with every root requirement an exact tag and no revision override (Swift-Typography#22, P0 last step). It is not part of the Swift-Typography library graph.

| Package | Tag | Note |
|---|---|---|
| Swift-Fonts | 0.3.1 | runtime packs, projection R1-VENDOR-R0 @ 2631dc21 (Comfortaa) |
| Swift-Typography | 0.3.0 | supplied font bytes, exact FreeType midpoints, CJK/emoji runs |
| Swift-DesignTokens | 0.3.0 | semantic font bindings (`FontBindings`), Typography `0.3.x` |
| Swift-DiagramKit | 0.3.1 | |
| Swift-Typography-Graphics | 0.2.0 | native provider, requires Typography `0.3.x` |
| Swift-Color | 0.2.0 | chosen by SwiftPM from DesignTokens' `from: 0.1.0` |

Minimal compatible set: Swift-Typography 0.3.0 needs Swift-Fonts ≥ 0.3.0; DesignTokens 0.3.0 and Typography-Graphics 0.2.0 need Swift-Typography 0.3.x. Swift-Diagram-Engine 0.4.0 (in preparation) takes Typography 0.3.x, Typography-Graphics 0.2.x and DesignTokens 0.3.x.

`./verify.sh` records toolchain, `Package.resolved`, a resolution table and the dependency graph under `results/<platform>/`. It fails if any package is resolved to a non-tag, or if a gallery copy differs from Swift-Typography-Graphics 0.2.0. Then it builds and runs the tests.

**Tests.** Fonts and Typography answer with one projection. The four shared gallery inputs draw with the released native provider, every expected scalar is mapped, and a wrong digest or face index fails. Every role bound by DesignTokens 0.3.0's candidate bindings resolves to an exact face.

**What this graph does not show.** The Diagram Engine and its gallery are not in this graph until Swift-Diagram-Engine is tagged; the Typography Gallery example moves to these tags separately.
