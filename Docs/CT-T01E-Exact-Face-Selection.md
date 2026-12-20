# CT-T01E — Exact static face selection and the first two-family integration

Issue [#12](https://github.com/ThorFuchs/Swift-Typography/issues/12), parent [#5](https://github.com/ThorFuchs/Swift-Typography/issues/5), coordination [Swift-Fonts#7](https://github.com/ThorFuchs/Swift-Fonts/issues/7), provider contract [Swift-Fonts#8](https://github.com/ThorFuchs/Swift-Fonts/issues/8). Stacked on CT-T01D (#9, `work/ct-t01d-glyph-outlines-svg` at `94bf17f362ba1028df25516fda35f60582a109a2`), which already contains A–C.

**Route used: real Fonts provider API.** The CT-F01 provider API ([Swift-Fonts#9](https://github.com/ThorFuchs/Swift-Fonts/pull/9)) is merged on Swift-Fonts main. `Package.swift` pins main `3c2d246cff87caad35979d9c962cec0496116b85` by revision (no Fonts release tag yet). Against the earlier draft pin `a250d5a3` only the projection data changed (catalogue commit `1716bcda` → `1596d6f5`, nine families catalogue-only → source-only); the Swift API and the eleven runtime face descriptors are identical. `FontCatalogFaceProvider` (`Sources/Typography/FontCatalogFaceProvider.swift`) adapts `FontCatalog.bundled()` (projection schema 1, catalogue `R1-VENDOR-R0` at `1596d6f5`) to the selection seam and replaces the earlier test provider. Typography holds no catalogue, alias table or descriptors of its own; `FontResourceKind` is the Fonts type.

## What selection does

`StaticFaceSelector.select(_:from:)` (internal, `Sources/Typography/StaticFaceSelection.swift`) takes a request and an injected provider and returns exactly one verified face or one typed failure. Checks run in a fixed order:

1. **Recognition.** `FaceQuery` is explicitly tagged: `.selector("sans.source")` or `.familyID("source-sans-3")`. A string is never classified by punctuation, display name or file name. Legacy `FontReference` always becomes `.familyID`, including dotted ornament IDs such as `ornaments.classic`; its Codable encoding is unchanged.
2. **Availability.** The provider answers `unknown`, `unavailable(catalogOnly | sourceOnly)` (no faces, no path) or `runtime(family)`.
3. **Resource kind.** An ordinary text request never resolves to an ornament, math or emoji family.
4. **Provider sanity.** Empty families, duplicate face IDs or paths, unsafe paths (absolute, traversal, scheme, backslash), a family-ID answer for another family, a selector answer without a canonical selector, and two static faces with the same weight/slope are contract errors, not choices.
5. **Exact style.** Weight 1…1000 and slope (upright/italic/oblique) must match one static face exactly. No nearest cut, no synthetic bold or italic, no oblique-for-italic, no platform fallback. Variable descriptors are never chosen in R0.
6. **Axes and features.** Any requested axis on the static face, and any explicit feature (tnum included), is refused with the face ID until both backends qualify it.
7. **Bytes.** The provider loads the bytes; `VerifiedStaticFace` checks SHA-256, face index, unitsPerEm, glyph count, OS/2 weight and slope. The backends verify PostScript name and actual run face during shaping (CT-T01C).

| Failure | Meaning |
|---|---|
| `unknown(query)` | Not recognized in that namespace |
| `unavailable(familyID, .catalogOnly / .sourceOnly)` | Known, but not in the runtime projection |
| `unsupportedResourceKind(familyID, requested, actual)` | For example a text request for `ornaments.classic` |
| `unavailableStyle(familyID, weight, slope)` | No exact static cut, for example Source Sans 3 500 italic, Cascadia Mono 700 |
| `unsupportedAxes(faceID, tags)` / `unsupportedFeatures(faceID, tags)` | Static face, R0 feature gate |
| `invalidProviderResult(reason)` | Provider answer violates the contract |
| `unreadableFace(faceID)` | Provider could not serve bytes for that path |
| `invalidFaceBytes(faceID, StaticTextError)` | Wrong hash or identity mismatch |

The selected face goes through the existing CT-T01C shaping (`SelectedStaticFace.shape`) and CT-T01D contour extraction unchanged.

## Provider adapter and real faces

The adapter maps `FontCatalogLookup` one to one: `.unknown` → `unknown`, `.catalogOnly` / `.sourceOnly` → `unavailable` (no faces, no path), `.runtime` → family with byte-derived descriptors (`faceID`, `path`, `sha256`, `faceIndex`, PostScript name, weight, style, unitsPerEm, glyph count, axis tags). The canonical selector is reported only when the query went through the selector namespace (canonical or alias). Bytes are read from `FontCatalog.url(of:)` for the exact descriptor the catalogue lists for that face ID and path; any other face/path pair is refused. Hash and identity are then checked by `VerifiedStaticFace`, so a mismatch surfaces as `invalidFaceBytes`, not as an opaque provider error.

Faces exercised from the real projection (assertions in `Tests/TypographyTests/StaticFaceSelectionTests.swift`, cross-checked with the [independent CT-T01C values](https://github.com/ThorFuchs/Swift-Fonts/issues/8#issuecomment-7870183295)):

| Face ID | Path | SHA-256 | PS | UPEM | Glyphs | Weight/style |
|---|---|---|---|---:|---:|---|
| `source-sans-3/regular` | SourceSans3/SourceSans3-Regular.otf | `08df2664…3ab6` | SourceSans3-Regular | 1000 | 2478 | 400 upright |
| `source-sans-3/italic` | SourceSans3/SourceSans3-It.otf | `430b9f0e…1462` | SourceSans3-It | 1000 | 1998 | 400 italic |
| `cascadia-mono/regular` | CascadiaMono/CascadiaMono-Regular.otf | `7498d917…67d1` | CascadiaMono-Regular | 2048 | 4319 | 400 upright |

All 7 Source Sans 3 faces and the Cascadia Mono face also pass the engine's own byte verification. Projection rows used for negative cases: `sans.plex` / `ibm-plex-sans` (source-only), `unifrakturmaguntia` / `blackletter.fraktur` (catalogue-only), `ornaments.classic` (runtime, `unicodeOrnament`; its selector equals its family ID, and a text request is refused in both namespaces). Contract violations (wrong hash, swapped bytes, shared path, duplicate style, variable descriptor) are injected by a test-only wrapper around the real adapter; it adds no families or descriptors.

Covered cases: selector and family ID give the same face, bytes, glyph IDs, positions and clusters for Latin, Greek and combining samples, and contours extract for the selected face; missing Source Sans 3 Medium Italic, 450 and oblique; missing Cascadia Mono Bold and Italic; text request for an ornament (legacy dotted ID and selector) versus explicit ornament kind; unknown selector, display name, file name and wrong namespace; source-only and catalogue-only; axis on a static face; tnum; wrong hash; swapped bytes; face/path pair outside the catalogue; ambiguous provider answer; unsafe paths; variable descriptor; repeat determinism; legacy `FontReference` encoding.

## Proposed public interface (for Fonts and DesignTokens review, not frozen)

Typography would expose only resolution and its outcomes. Fonts implements the provider; Typography adapts it. Nothing here parses the R1 catalogue.

```swift
public enum FontQuery: Hashable, Sendable, Codable {
    case selector(String)   // Fonts semantic selector, e.g. "sans.source"
    case familyID(String)   // Fonts stable family ID, e.g. "source-sans-3"
}
public enum FontSlope: String, Hashable, Sendable, Codable { case upright, italic, oblique }

public struct FaceRequest: Hashable, Sendable {
    public init(_ query: FontQuery, weight: Int = 400, slope: FontSlope = .upright,
                size: Double, unit: FontSizeUnit = .point) throws(FaceRequestError)
    public init(_ legacy: FontReference, size: Double, unit: FontSizeUnit = .point) throws(FaceRequestError)
}

public struct ResolvedFace: Hashable, Sendable {
    public let familyID: String, canonicalSelector: String?, familyVersion: String
    public let faceID: String, sha256: String, faceIndex: UInt32, postScriptName: String
    public let weight: Int, slope: FontSlope, unitsPerEm: Int
}

public enum FaceSelectionError: Error, Equatable, Sendable { /* the table above */ }

public struct FaceResolver: Sendable {
    public init(provider: some FontFaceProvider)   // adapter over the Swift-Fonts projection
    public func resolve(_ request: FaceRequest) throws(FaceSelectionError) -> ResolvedFace
}
```

Smallest DesignTokens example ([CT-D01](https://github.com/ThorFuchs/Swift-DesignTokens/issues/5)):

```swift
// The token binds a role to a Fonts selector; it never stores a file or a platform family name.
let body = try FaceRequest(.selector("sans.source"), weight: 400, size: 16, unit: .cssPixel)
switch Result { try resolver.resolve(body) } {
case .success(let face):  // face.familyID == "source-sans-3", face.faceID names the exact Regular cut
    theme.body = face
case .failure(.unavailableStyle(let family, let weight, let slope)):
    report(family, weight, slope)  // typed failure, never another font
case .failure(let other):
    report(other)
}
// Legacy serialized values keep meaning family ID:
let legacy = try FaceRequest(FontReference(family: "source-sans-3", weight: 400), size: 12)
```

Answers to the open questions of Swift-Fonts#9: the face ID format `<familyID>/<weight name>[-italic|-oblique]` works for Typography (it never parses face IDs, it only compares them). Byte-derived `ornaments.flourish/medium` is fine from the engine side, since selection uses `usWeightClass` too. Once the API is frozen, the public `FontQuery` above can become a thin wrapper over `FontCatalogQuery` or reuse it directly.

## Apple/Linux evidence

`parityReportForSelectedFaces` prints one `CT-T01E-PARITY` JSON line per face × size (12/24/36 pt) × sample (Latin `office AV München`, Greek `Αλφα βήτα`, combining `e\u0301a\u0308`): glyph IDs, cluster starts, x/y, advances and width rounded to 0.001 pt. It asserts structural validity only. Two successful jobs are not a numerical comparison; the comparison below is made from the two CI logs.

First CI run [50518837604](https://github.com/ThorFuchs/Swift-Typography/actions/runs/50518837604) at `b7d3dee91fb789ac657d5cfad48d1fbb3024c919`:

- Linux / Swift 6.4.2 (HarfBuzz/FreeType), [job 155879376618](https://github.com/ThorFuchs/Swift-Typography/actions/runs/50518837604/job/155879376618): SUCCESS, 24 Typography + 6 OpenType tests. Local Linux run (Swift 6.4.2, HarfBuzz 8.3.0, FreeType 26.1.20) gives the same 27 report lines.
- Apple / Xcode 27.2 (CoreText), [job 155879376751](https://github.com/ThorFuchs/Swift-Typography/actions/runs/50518837604/job/155879376751): SUCCESS, 26 Typography (includes the Apple-only ornament tests) + 6 OpenType tests.

Numerical comparison of the 27 line pairs (3 faces × 12/24/36 pt × 3 samples):

| Observation | Result |
|---|---|
| Cluster starts | identical in all 27 |
| x, y, advances, run width (rounded to 0.001 pt) | identical in all 27, max difference 0.000 pt |
| Glyph IDs | identical in 21; differ in 6 |
| Differing lines | Source Sans 3 Regular and Italic, Greek sample, all three sizes, one glyph |

The difference: for U+03AE `ή` HarfBuzz returns the cmap glyph 865 `etatonos`; CoreText returns 994 `uni1F75` (polytonic oxia form). In Source Sans 3 that substitution is `locl` lookup 44, registered only for script `grek` language `PGR` (polytonic Greek). Both backends receive language `el`, so CoreText applies the polytonic localisation to modern Greek while HarfBuzz does not. Advances are equal, so metrics and positions match; the glyph identity does not. Cascadia Mono has no such lookup and matches fully. Combining sequences compose to the same precomposed glyphs on both backends.

Consequence: a glyph-ID parity gate cannot be declared for Greek yet. Positions and advances support a strict tolerance for these samples, but no tolerance is fixed in tests until the `locl` language mapping is resolved (explicit OpenType language tag on CoreText, or a documented per-backend difference). This is a HOLD on the CT-T01C shaper, not on selection.

**CT-T01G follow-up.** An Apple CI probe (main `b176cfe`, Xcode 27.2) showed the cause: CoreText applies the polytonic `locl` for every Greek language input tried (`el`, `el-GR`, `ell`, `grc`), and a `locl` = 0 feature setting does not stop it; with no language attribute, or `en`/`und`, it keeps 865. The CoreText shaper now passes no language for modern Greek, which selects the script's default language system just as HarfBuzz does for `el`. `GreekLocalizationParityTests` asserts nominal cmap glyphs for Greek samples at 12/24/36 pt on every backend.

## Holds

Release tag pin of Swift-Fonts (revision pin until a qualified Fonts tag), public ABI, variable faces and axes, explicit features including tnum, tracking, fallback policy, BiDi/complex scripts, cross-backend tolerances (only after recorded differences), Math/Graphics migration, DesignTokens binding, Gallery, release.
