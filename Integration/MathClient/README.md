# Math client

An external, isolated SwiftPM client that links **Swift Math Engine 1.0.1** and **Swift-Fonts 0.3.0** beside Swift-Typography. Typography never depends on Math. Only this client links both. It does not change Math. It reads the 38 font files of the unchanged Math checkout and writes nothing back.

| Variant | Typography | How |
|---|---|---|
| `release` | 0.2.0, the published tag | `.package(url:exact: "0.2.0")` |
| `candidate` | this checkout | `.package(path:)` through a link named `Swift-Typography` |

`run.sh` resolves from scratch each time (new scratch and cache directories, no dependency cache) and records toolchain, `Package.resolved` and a resolution table under `results/<platform>-<variant>/`.

## What the client checks

1. **Math's own supplied-bytes contract** (`SuppliedFonts.swift`). This is Math 1.0.1's public `MathFontResources.supplied` with exact, missing, altered and swapped STIX files, each with `.systemFonts` and `.disabled`. On Apple, 4 outputs must equal the packaged ones and 8 must fail at `.resources`. On Linux, 1.0.1 refuses the mode before it reads bytes, so all 12 fail at `.resources`.
2. **All 38 files through public Typography.** They are opened by SHA-256 and face index 0 through a disposable projection (`Tools/references.py`). The client compares 28,002 cmap entries and 38,229 glyph advances with FontTools. The two math faces are also compared with the byte-identical copies in `FontPackMath` (13,850 outlines).
3. **Math's SVG against Typography contours.** The client renders 21 SVGs (the six formulas in `Tools/cases.json` plus `1+2=3`, each in STIX, Plex and KaTeX) with text fallback disabled. It then compares 246 glyph uses with 85 distinct (hash, glyph) pairs to the public outlines in `Tools/compare_svg_contours.py`. The tolerance is 10⁻⁸ pt.
4. **Logical and physical positions.** The reference case is `\text{AVATAR}` at 18 pt. In STIX and Plex, Math's positions equal raw shaping. In KaTeX Main, A and R after T start 0.00396 pt later, because Math advances T by its logical KaTeX width of 0.72222 em and the font's `hmtx` says 722/1000 em. The client requires exactly that offset and Typography's physical advance of 722 units. The offset is a regression fixture, not a tolerance. Typography reports what the font stores. The logical metric belongs to Math.
5. **Candidate only: caller-supplied bytes.** All 38 files are opened again with `OutlineFace(bytes:identity:)` and no catalogue (CT-T01K). Metrics, cmap, every outline and the AVATAR run must equal the catalogue path. Missing, swapped, altered, wrong-index and wrong-name bytes must fail with the matching `SuppliedFaceError`.
6. **`dump.json`.** Each run records every glyph (advance, ink bounds, contour), the metrics and names of every face, and five Latin runs shaped in each of the 36 text faces (glyph IDs, advances, offsets, clusters, UTF-16 ranges, or the typed refusal). `Tools/diff_dumps.py` compares two dumps. It is used for 0.2.0 against the candidate, for CoreText against HarfBuzz/FreeType, and for the macOS 15 and iOS 18 floors against the host.

## Run

```bash
Integration/MathClient/run.sh local release      # or candidate
python3 Integration/MathClient/Tools/diff_dumps.py \
  Integration/MathClient/results/linux-x86_64-release/dump.json \
  Integration/MathClient/results/linux-x86_64-candidate/dump.json
```

Needs Swift 6.4, Python 3 with FontTools 4.61.1, and on Linux pkg-config with the FreeType, HarfBuzz, Cairo and Fontconfig development packages (Math's native product). The Apple floors are built with `run.sh pack macos|ios-simulator <variant> <archive>` on a current Xcode. They then run with `run.sh exec … <archive>` on macOS 15 and in the oldest installed iOS 18 Simulator. The workflow `.github/workflows/math-client.yml` does all of this and writes the comparisons to its job summary.

## Limits

- `FontPackMath` is linked only as a control source. A Math backend must not link it, because it ships the same STIX Two Math and IBM Plex Math bytes (1,586,364 bytes) that Math already bundles.
- The comparison covers glyph identity, geometry and generic shaping. It does not cover MATH-table access, stretchy assembly, logical KaTeX metrics or Math's layout. Those stay in Math.
- No backend switch, no asset move and no change to Math's fallback policy follow from a green run.
