# Release client

The typography platform resolved **from published tags only**, fresh, with every root requirement an exact tag and no revision override (Swift-Typography#22, P0 last step). It is not part of the Swift-Typography library graph.

| Package | Tag | Note |
|---|---|---|
| Swift-Fonts | 0.3.0 | runtime packs, projection R1-VENDOR-R0 |
| Swift-Typography | 0.2.0 | |
| Swift-DesignTokens | 0.2.1 | predates the semantic font bindings of Wave 2 |
| Swift-DiagramKit | 0.3.1 | |
| Swift-Typography-Graphics | 0.1.0 | native provider, requires Typography `0.2.x` |
| Swift-Color | 0.2.0 | chosen by SwiftPM from DesignTokens' `from: 0.1.0` |

`./verify.sh` records toolchain, `Package.resolved`, a resolution table and the dependency graph under `results/<platform>/`. It fails if any package is resolved to a non-tag, or if a gallery copy differs from Swift-Typography-Graphics 0.1.0. Then it builds and runs the tests.

**Tests.** Fonts and Typography answer with one projection. The four shared gallery inputs draw with the released native provider, every expected scalar is mapped, and a wrong digest or face index fails. DesignTokens 0.2.1 themes resolve on Typography 0.2.0, and the client records which font values reach an exact face.

**What this graph cannot show yet.** Semantic font bindings (`FontBindings`) are only on DesignTokens main. That needs DesignTokens 0.3.0. The Diagram Engine and its gallery have no tag, and the Typography Gallery pins revisions. Those consumers are still covered by `Integration/Wave2Client` with revision pins.
