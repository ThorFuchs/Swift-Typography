# CT-T01D — donor consolidation: detached glyph contours and SVG path fragments

Status: draft engineering candidate, not an admitted public API or release. Stacks on CT-T01C (#8). No donor repository is a SwiftPM dependency.

## Reuse ledger (read-only donor snapshots)

| Donor at immutable revision | Inspected locator | Reuse in this ecosystem |
| --- | --- | --- |
| [Rhoe-Graphics](https://github.com/ThorFuchs/Rhoe-Graphics/tree/b2240e2ec10d810aa9935a8ae4da8353ab9e0e61) | tools/font-runtime/Sources/RhoeFontRuntime/TextLayout.swift:269–315 | Exact actual-glyph association, detached contours, empty ink guard, explicit axis reversal. Port the idea, not Rhoe's provider, registration, catalog or scene. |
| same | tools/font-runtime/Sources/RhoeFontRuntime/DetachedOutlines.swift:3–13; TextExport.swift:24–48 | Independent geometry lifetime, M/L/Q/C/Z finite round-trip decimal output. Direct Swift representation instead of SVG parse/reparse. |
| same | tools/glyph-probe/Sources/GlyphProbe/GlyphProbe.swift:27–107, 124–175; Tests/GlyphProbeTests/GlyphProbeTests.swift | Closure validation, actual shaped occurrence not Character count, geometry separate from paint. Gradient, viewport fitting, stroke and region algebra belong to graphics consumers, not typography. |
| same | contracts/glyph-probe.md, contracts/text-native-svg.md, contracts/text-runtime.md, contracts/font-runtime.md | Historical bounded semantics/evidence, not a normative API or current cross-platform qualification. Old report directories were not retrievable at this snapshot; do not promote historical claims into new PASS evidence. In particular Q-0162/Q-0163 and provider identity were not cleared by documentation. |
| [Swift-Math-Engine](https://github.com/ThorFuchs/Swift-Math-Engine/tree/47fdc46db1fa1d6e52382c0d00e4e15fa4801d01) | Sources/SwiftMathFreeType/FreeTypeOutlineFont.swift | Synchronous byte-bound FT memory face and FT_Outline_Decompose callback pattern; retain native quadratic curves rather than convert them to cubics. Math layout/MATH tables remain specialized. |
| [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit/tree/065deab6431f727da3e9fbd02db92829c895509b) | Sources/VectorKit/VectorRenderer.swift, VectorFontSet.swift, Rust/src/fonts.rs, Rust/src/render.rs | Existing full SVG document parser (usvg) and exporter (krilla PDF/resvg PNG). Customized Data-backed font sets and optional searchable PDF embedding exist, but its text resolver can select fallback and reshape. No dependency or change to VectorKit for this slice. |

Rhoe Graphics is a separate larger historical pilot, exclusively a codebase donor. Copy/adapt narrowly useful algorithms and test cases into the Swift-* packages, independently validate against Swift-Fonts, preserve donor history; do not require Rhoe or its catalogs, concepts, source-format schema or build system. Do not edit/delete donor files as part of this candidate. This is not a second Rhoe platform initiative.

## Independent ownership

- **Swift-Fonts:** curated bytes, notices, file/face identity, catalog and admission. No new resource or default in D.
- **Swift-DesignTokens:** semantic font roles and typography intent. No geometry or backend handles.
- **Swift-Typography:** verified face, shape/measure, actual glyph occurrence and detached local outline in points, lightweight SVG path-fragment serialization. Internal contract first; no public ABI commitment.
- **Swift-Math-Engine:** math semantic/layout engine and MATH-specific logic; consume shared typography APIs only once parity passes; no donor deletion yet.
- **Swift-VectorKit:** optional downstream SVG document to PDF/PNG, no direct dependency from Typography. Currently Apple-target Swift binary bridge; do not force into portable Linux typography.
- **Swift graphics packages:** composition, transforms, region algebra, clipping, paint, gradient/stroke, scene/viewport, and whole-document export. Route actual geometry/paint consumers to the appropriate existing Swift graphics package; do not introduce a Rhoe runtime dependency.

## D1 boundary

A shaped run owns exact face, glyph IDs, source UTF-16 ranges, physical positions/advances in y-up points. Outline extraction reuses the C identity verification, refuses another face, unknown/nonfinite/unclosed/over-budget contour commands, and refuses color/bitmap/SVG artwork. It never does Unicode lookup or shapes again. Whitespace can retain an empty contour and nonzero advance. M/L/Q/C/Z contour coordinates are local to the glyph, unhinted, preserve winding and retain native curves. No fitting, decorations or baked paint. Per-run cache is local; limit 8,192 commands/glyph and 100,000 commands per run counting occurrences.

CoreText extracts the actual glyph outline with CTFontCreatePathForGlyph, checks the zero-ink case and serializes neutral commands. FreeType uses the verified memory face, unscaled/unhinted/no-bitmap outlines and point scaling exactly once. Shape still resides in C. Rhoe's y-down convention is not imported: SVG adapter maps y-up to y-down once around caller-supplied baseline. Output is a fragment only, not a standalone document, and path output is not searchable or selectable native text.

Future explicit native SVG text is a separate representation: retain source/run/line baseline, exact independently admitted resource and style closure. Font family or load success does not prove consumer geometry; VectorKit can take the explicit bytes but its native text path is not a positioned-glyph oracle. Qualify against actual glyph/bounds and line agreement before claiming visual equivalence. For full SVG→PDF/PNG, use VectorKit downstream and path-only specimens to witness geometry without a second shaper; native text embedding has a separate gate.

## Qualification

Tests added against pinned actual Source Sans 3 upright/italic and Cascadia Mono OTF: occurrence retention, whitespace, Latin/Greek/combining and empty run, wrong-face refusal, contour grammar/finiteness, budgets, deterministic path syntax, two-size scale witness. No exact cross-backend numerical parity or full scene render claimed. CFF-only actual fixtures today; TrueType quadratic/composites, ink bounds, even-odd/color behavior, actual Linux+Apple comparison witness, Quartz/Cairo draw adapters, math consumer migration and VectorKit path-vs-native witnesses remain separate. Rhoe's prior probe cases (ligatures, tight bounds, stroke, gradients, consumer mismatch) are test seeds, not executed results in this candidate.

No Font/DesignToken changes, no Rhoe or VectorKit changes, no merge/release. 
