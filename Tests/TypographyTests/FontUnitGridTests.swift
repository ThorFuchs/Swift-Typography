// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import Typography

@Test func coreTextFontMatrixDriftIsRestoredToTheFontUnitGrid() {
    let drift = 1 - 0x1p-19  // observed for Cascadia Mono on CoreText (Apple CI, PR #21)
    for v in [1155.0, -478, 1420, 45, 2048, 16000, 0.5, -0.25, 12.015625] {
        #expect(GlyphGeometryBackend.fontUnitGrid(v * drift) == v)
    }
    // Real fractional coordinates off the 1/64 grid, and larger errors, stay as reported.
    for v in [0.3, 100.01, 1155.05] { #expect(GlyphGeometryBackend.fontUnitGrid(v) == v) }
}
