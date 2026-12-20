# CT-T01C — Central typography engine / static shaping candidate

Decision: Swift-Typography is the single central text-rendering and typographic engine of the ecosystem. Keep current repository and existing Typography module/product names (not an approved rename); preserve dependents and compatibility. Swift-Fonts is the curated semantic catalog and asset authority. Swift-Math-Engine becomes a consumer of qualified reusable font/rendering primitives, but retains all mathematical notation, MATH-specific semantics/errata/KaTeX and formula layout. No reverse dependency. No source deletion until equivalent consumer qualification.

## Candidate consolidation

Branch starts on reviewed CT-T01B #7 head c1236f06 and includes CT-T01A #6 request validator/test files as an independent additive transplant byte-for-byte; both prior draft CIs PASS. This is a combined CT-T01C review candidate, not a merge of either original PR. Keep prior branches and evidence; coordinate merge disposition after review.

- `TypographyOpenTypeCore`: add math-neutral raw hhea/hmtx and OS/2 weight/slope/x-height snapshot extracted from Math OpenTypeFontData. Checked SFNT + cmap (existing B candidate); pure, no dependencies, no MATH required.
- `TypographyDigest`: transfer Math's CryptoKit/Swift Crypto SHA-256 boundary, same source and version family. Crypto declared as `5.2.0..<6.0.0` (was `exact: 5.2.0`; relaxed because consumers already resolve 5.3.0/5.4.0), Linux-only link, so build toolchain must support it (CI Swift 6.4.2 / Xcode 27.2); no claim of older toolchain compatibility in this candidate. This is a new conditional dependency to review.
- `Typography`: engine-internal explicit static identity, expected hash plus exact count/upem/weight/slope checks, strict nominal cmap, bounded request. Shared positioned glyph/UTF-16 cluster-range contract, physical points baseline y-up. CoreText creates from bytes and checks PS/UPEM/glyph count/matrix/variation and actual outline/cmap/hmtx/layout table readback, plus actual glyph-run font. Linux uses package-specific CTypographyHarfBuzz and CTypographyFreeType modules so clients can also import Swift Math Engine. It checks the memory face and scalar map through FT and uses HB design-unit shaping with explicit LTR/script/language and no system-font fallback. Handles never escape synchronous request. CoreText and HB may differ in shaping details; no cross-backend visual/metric parity claim beyond single-glyph fixture tolerances.
- Linux CI uses Math's reviewed container digest and installs FreeType/HarfBuzz development packages through pkg-config; no Cairo/fontconfig yet.
- Internal candidate, no public API freeze, no request for new font admission. Existing FontReference/original ornament API left intact.

## Real asset witness

Pin Fonts main d7ea8b18820b9f7ec47a8f9b4ada144568e5847a (prior Typography pin held only ornaments). This revision includes existing registered Source Sans 3 static 3.052R and Cascadia Mono 2407.24 assets; no W01 variable face or W02 source-only face. Test-only fixture values independently inspected, exact SHA-256 and metadata, not a second catalog nor a production lookup. CT-F01 has received exact values; future authoritative projection replaces the test-only adapter in integration, preserving gate separation.

| File | PostScript | SHA-256 | UPEM | glyph count |
|---|---|---|---:|---:|
| SourceSans3/SourceSans3-Regular.otf | SourceSans3-Regular | `08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6` | 1000 | 2478 |
| SourceSans3/SourceSans3-It.otf | SourceSans3-It | `430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462` | 1000 | 1998 |
| CascadiaMono/CascadiaMono-Regular.otf | CascadiaMono-Regular | `7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1` | 2048 | 4319 |

Probe Greek/Western Latin/combining and exact single glyph widths 12/24/36 pt, wrong SHA/PS, rejected missing scalar, unsupported input/style/axes/features/tracking, bounded input and empty text. Each backend returns actual observed glyph IDs and positions, source range clusters inferred from sorted native UTF-16 indices, raw scaled hhea metrics distinct from line layout.

## Deliberate holds

R0 supports static, selected LTR Latin/Greek, default OpenType features and no tracking; explicit tnum/other feature settings and variation axes are refused until both backends qualify requested/effective support. Nominal cmap precheck is deliberately strict (not an NFC normalization policy), not arbitrary Unicode coverage. No automatic fallback; no bidi algorithm, script itemization, line breaks/layout, outlines/raster/renderer, color glyphs, math shaping, text extraction/semantic export or public API yet. FontScope/admission still provider-owned; no authorizing production font choice based on this fixture. SHA verification here binds expected source bytes; actual native checks are not a full font sanitizer. No license/asset or metadata migration in Math.

Next: validate CI and inspect actual runs; add generic path/outline drawing extracted from Math (FreeType outline decomposer + Quartz and portable Cairo/SVG), feature and axis support as separately qualified slices; once common public product is ready, integrate CT-M01 Math issue 20 via parity branch and retire duplicated original implementation only with full native golden corpus, floor runtime, external API and locked receipt. Keep original math behavior (including optional system fallback) in Math's adapter.
