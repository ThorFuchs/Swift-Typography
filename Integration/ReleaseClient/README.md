# Release client

The typography platform resolved **from published tags only**, fresh, with every root requirement an exact tag and no revision override (Swift-Typography#22, P0 last step). It is not part of the Swift-Typography library graph.

| Package | Tag | Note |
|---|---|---|
| Swift-Fonts | 0.3.2 | runtime packs, projection R1-VENDOR-R0 @ 2631dc21 (Comfortaa) |
| Swift-Typography | 0.3.3 | supplied font bytes, exact FreeType midpoints, CJK/emoji runs |
| Swift-Styles | 1.0.0, trait `FontResolution` | the module `DesignTokens` with semantic font bindings (`FontBindings`) |
| Swift-DiagramKit | 0.3.5 | |
| Swift-Typography-Graphics | 0.4.0 | native provider, requires Typography from `0.3.2` |
| Swift-Color | 0.2.1 | chosen by SwiftPM |

Swift-Styles replaces Swift-DesignTokens, which this client used up to 0.3.0. Both offer a module named `DesignTokens`, so a graph cannot hold both.

`./verify.sh` records toolchain, `Package.resolved`, a resolution table and the dependency graph under `results/<platform>/`. It fails if any package is resolved to a non-tag, or if a gallery copy differs from Swift-Typography-Graphics 0.4.0. Then it builds and runs the tests.

**Tests.** Fonts and Typography answer with one projection. The four shared gallery inputs draw with the released native provider, every expected scalar is mapped, and a wrong digest or face index fails. Every role bound by the candidate bindings in Swift-Styles 1.0.0 resolves to an exact face.

**What this graph does not show.** The Diagram Engine is in the [Wave 2 client](../Wave2Client/README.md).
