# CT-T01E — Exact static face selection and the first two-family integration

Issue [#12](https://github.com/ThorFuchs/Swift-Typography/issues/12), parent [#5](https://github.com/ThorFuchs/Swift-Typography/issues/5), coordination [Swift-Fonts#7](https://github.com/ThorFuchs/Swift-Fonts/issues/7), provider contract [Swift-Fonts#8](https://github.com/ThorFuchs/Swift-Fonts/issues/8). Stacked on CT-T01D (#9, `work/ct-t01d-glyph-outlines-svg` at `94bf17f362ba1028df25516fda35f60582a109a2`), which already contains A–C.

**Route used: test provider.** Swift-Fonts has not published a provider lookup API or a pinned provider revision yet. This slice therefore delivers the engine-side selection logic, a test-only provider backed by the real runtime bytes of the pinned Fonts package (`d7ea8b18820b9f7ec47a8f9b4ada144568e5847a`), and a proposed public interface. The production lookup adapter is deferred until an exact provider revision exists. No second catalogue, no alias table and no guessed production descriptors in `Sources/`.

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

## Test provider and fixture faces

`Tests/TypographyTests/StaticFaceSelectionTests.swift` holds the only fixture inventory. Values were read from the actual bytes at Fonts `d7ea8b18`; the first three equal the [verified identities](https://github.com/ThorFuchs/Swift-Fonts/issues/8#issuecomment-7870183295).

| Face ID (test) | Path | SHA-256 | PS | UPEM | Glyphs | Weight/slope |
|---|---|---|---|---:|---:|---|
| `source-sans-3/regular` | SourceSans3/SourceSans3-Regular.otf | `08df2664…3ab6` | SourceSans3-Regular | 1000 | 2478 | 400 upright |
| `source-sans-3/italic` | SourceSans3/SourceSans3-It.otf | `430b9f0e…1462` | SourceSans3-It | 1000 | 1998 | 400 italic |
| `cascadia-mono/regular` | CascadiaMono/CascadiaMono-Regular.otf | `7498d917…67d1` | CascadiaMono-Regular | 2048 | 4319 | 400 upright |
| `source-sans-3/medium` | SourceSans3/SourceSans3-Medium.otf | `02607dc3…3db6` | SourceSans3-Medium | 1000 | 2478 | 500 upright |
| `source-sans-3/semibold-italic` | SourceSans3/SourceSans3-SemiboldIt.otf | `81204ed2…b8b7` | SourceSans3-SemiboldIt | 1000 | 1998 | 600 italic |
| `ornaments.classic/regular` | Ornaments/fonts/OrnamentsClassic-Regular.ttf | `fc11655c…986d` | OrnamentsClassic-Regular | 1000 | 64 | 400 upright, Unicode ornament |

Medium and Semibold Italic are included only so that the missing Medium Italic sits between real neighbours. `sans.source → source-sans-3` and `mono.default → cascadia-mono` are test stubs mirroring the [R0 agreement](https://github.com/ThorFuchs/Swift-Fonts/issues/7#issuecomment-7869850364); `sans.plex → ibm-plex-sans` (source-only) and `test.catalog-only` are state stubs without descriptors or paths. Face IDs in the form `family/style` are a test convention, not a proposal Fonts must adopt.

Covered cases: selector and family ID give the same face, bytes, glyph IDs, positions and clusters for Latin, Greek and combining samples, and contours extract for the selected face; missing Source Sans 3 Medium Italic, 450 and oblique; missing Cascadia Mono Bold and Italic; text request for an ornament (legacy dotted ID) versus explicit ornament kind; unknown selector, display name, file name and wrong namespace; source-only and catalogue-only; axis on a static face; tnum; wrong hash; swapped bytes; path outside the family; ambiguous provider answer; unsafe paths; variable descriptor; repeat determinism; legacy `FontReference` encoding.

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

Open questions for Fonts (#8): the module and type names of the lookup and descriptor; face ID format; whether `unitsPerEm` and glyph count ship in descriptors (ACKed in principle); how resource kind and catalogue-only/source-only stubs are encoded; the projection schema version and the pinned candidate revision Typography may depend on.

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

## Holds

Production provider adapter (waits for a pinned Fonts API), public ABI, variable faces and axes, explicit features including tnum, tracking, fallback policy, BiDi/complex scripts, cross-backend tolerances (only after recorded differences), Math/Graphics migration, DesignTokens binding, Gallery, release.
