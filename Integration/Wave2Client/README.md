# Wave 2 integration client

An isolated SwiftPM client that selects **one revision per package** of the typography platform and uses the products together through public API (Swift-Typography#22). It is not part of the Swift-Typography library graph.

| Package | Selected | Why |
|---|---|---|
| Swift-Fonts | 0.3.2 | projection `R1-VENDOR-R0`, catalogue commit `2631dc21` |
| Swift-Typography | 0.3.3 | the published release, not this checkout |
| Swift-Color | 0.2.1 | |
| Swift-Style-Engine | 2.2.0, trait `FontResolution` | provides the module `DesignTokens` with the semantic font bindings |
| Swift-DiagramKit | 0.3.6 | |
| Swift-Typography-Graphics | 0.4.0 | native provider |
| Swift-Diagram-Engine | 0.17.0 | engine themes on Swift-Style-Engine; provider `swift-typography.0.3.native` |

Every root requirement is an exact release. Until December 2026 this client pinned the revisions of the Wave 2 candidates, among them Swift-DesignTokens. Swift-Style-Engine, called Swift-Styles before 2.0, replaces it; `verify.sh` fails if either former package comes back into the graph. `WAVE2_CRYPTO=floor` adds `swift-crypto` exactly `5.2.0`, the lower bound of Typography's declared range.

**Run.** `./verify.sh` resolves from scratch (fresh scratch and cache directories, no dependency cache), records the resolution, dependency graph, actually checked-out packages and binary artifacts, manifest tools versions and platform floors, and fails on a wrong revision, a duplicate package identity, a module name declared by two packages, or a gallery copy that differs from the resolved Typography-Graphics checkout. Then it builds and runs the tests. Results go to `results/<platform>-<variant>/`.

**Tests** (`Tests/Wave2ClientTests`): one Fonts projection answers Fonts, Typography and the provider version; the four semantic bindings resolve to exact faces; an axis label goes role → token → binding → face → measurement → glyph outlines with the same digest and index; the four shared gallery inputs draw natively with every expected scalar mapped, and a wrong digest or face index fails; the engine's theme path runs on Swift-Style-Engine, gives a typography request its colours and leaves the source with face digest and scalars unchanged.

`Tests/Wave2ClientTests/Galleries` holds versioned copies of Swift-Typography-Graphics `Examples/Galleries` at the selected release; `SOURCE.json` records commit, path, git blob and SHA-256.
