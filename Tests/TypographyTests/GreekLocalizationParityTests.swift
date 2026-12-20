// SPDX-License-Identifier: Apache-2.0
// CT-T01G regression: modern Greek keeps the nominal cmap glyphs on every backend.
// Source Sans 3 carries a polytonic-only `locl` (grek/PGR: etatonos → uni1F75) that
// CoreText used to apply for language `el` while HarfBuzz did not.
import Foundation
import Testing
@testable import Typography

@Test func modernGreekKeepsNominalGlyphsOnEveryBackend() throws {
    let provider = try FontCatalogFaceProvider.bundled()
    for (query, slope) in [(FaceQuery.selector("sans.source"), RequestedFontSlope.upright),
                           (.selector("sans.source"), .italic), (.selector("mono.default"), .upright)] {
        for size in [12.0, 24.0, 36.0] {
            let selected = try StaticFaceSelector.select(
                StaticFaceRequest(query, parameters: try TextRunParameters(weight: 400, slope: slope, size: size, unit: .point)),
                from: provider)
            for text in ["βήτα", "Αλφα βήτα", "άέήίόύώ"] {
                let run = try selected.shape(text, script: .greek)
                let nominal = try text.unicodeScalars.map { try selected.face.raw.glyph(for: $0.value) }
                #expect(run.glyphs.map(\.id) == nominal, "\(selected.faceID) \(size) \(text) \(run.backend)")
            }
        }
    }
}
