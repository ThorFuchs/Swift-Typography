# Wave 2 integration client

An isolated SwiftPM client that selects **one revision per package** of the typography platform and uses the products together through public API (Swift-Typography#22). It is not part of the Swift-Typography library graph.

| Package | Selected | Why |
|---|---|---|
| Swift-Fonts | `8411d3c42b4a4a24a0cdb879efcce0281dc8e20c` | Fonts main; projection 5 runtime / 129 sourceOnly / 15 catalogOnly, catalogue commit `49a17f4f` |
| Swift-Typography | `d163a6e1fe806a431aaa76297139e87ee5729997` | #21 + availability per projection + `FaceResolver.projection` |
| Swift-Color | 0.1.1 | latest release |
| Swift-DesignTokens | `4954e2b57a21360fd45c06bb8536d7062b1539aa` | CT-D01 (#6) re-pinned to the Typography candidate |
| Swift-DiagramKit | 0.3.1 | latest release |
| Swift-Typography-Graphics | `9e182a50348f233681c84e623150de8c5fbaa98d` | native provider (#9) re-pinned; provider `swift-typography.d163a6e.native` |
| Swift-Diagram-Engine | `585b9f3da2e3d358da42e524752c772287cc4a77` | #11 reconciled with main (ThemeReach) and re-pinned |

**Overrides.** The root revision pins of DesignTokens, Typography and Typography-Graphics replace the `0.2.x` and `0.1.x` ranges that DiagramKit, the engine and DesignTokens 0.2.x declare. No other overrides. `WAVE2_CRYPTO=floor` adds `swift-crypto` exactly `5.2.0`, the lower bound of Typography's declared range.

**Run.** `./verify.sh` resolves from scratch (fresh scratch and cache directories, no dependency cache), records the resolution, dependency graph, actually checked-out packages and binary artifacts, manifest tools versions and platform floors, and fails on a wrong revision, a duplicate package identity, a module name declared by two packages, or a gallery copy that differs from the resolved Typography-Graphics checkout. Then it builds and runs the tests. Results go to `results/<platform>-<variant>/`.

**Tests** (`Tests/Wave2ClientTests`): one Fonts projection answers Fonts, Typography and the provider version; the four semantic bindings resolve to exact faces; an axis label goes role → token → binding → face → measurement → glyph outlines with the same digest and index; the four shared gallery inputs draw natively with every expected scalar mapped, and a wrong digest or face index fails; the engine's theme path runs on the candidate DesignTokens and leaves typography requests unchanged.

`Tests/Wave2ClientTests/Galleries` holds versioned copies of Swift-Typography-Graphics `Examples/Galleries` at the selected commit; `SOURCE.json` records commit, path, git blob and SHA-256.
