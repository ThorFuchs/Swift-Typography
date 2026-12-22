// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import TypographyOpenTypeCore

private func be(_ values: (Int, Int)...) -> [UInt8] {
    values.flatMap { value, size in (0..<size).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
}
/// One base glyph (3) with layers 4 (palette entry 1) and 5 (`index`), two palettes of two entries.
private func tables(index: Int = 0xFFFF, layerGlyph: Int = 5, version: Int = 0) -> (colr: [UInt8], cpal: [UInt8]) {
    (be((version, 2), (1, 2), (14, 4), (20, 4), (2, 2)) + be((3, 2), (0, 2), (2, 2)) + be((4, 2), (1, 2), (layerGlyph, 2), (index, 2)),
     be((0, 2), (2, 2), (2, 2), (4, 2), (16, 4), (0, 2), (2, 2)) + [1, 2, 3, 255, 10, 20, 30, 128] + [UInt8](repeating: 99, count: 8))
}

@Test func colorLayersUseTheFirstPaletteAndTheForeground() throws {
    let t = tables()
    let layers = try OpenTypeColorLayers(colr: t.colr, cpal: t.cpal, glyphCount: 6)
    #expect(try layers.layers(of: 3) == [.init(glyph: 4, color: .init(red: 30, green: 20, blue: 10, alpha: 128)), .init(glyph: 5, color: nil)])
    #expect(try layers.layers(of: 2) == nil && layers.layers(of: 4) == nil)
}

@Test func damagedColorTablesAreRefused() throws {
    for t in [tables(index: 2), tables(layerGlyph: 6), tables(layerGlyph: 0)] {
        let layers = try OpenTypeColorLayers(colr: t.colr, cpal: t.cpal, glyphCount: 6)
        #expect(throws: OpenTypeDecodeFailure.self) { try layers.layers(of: 3) }
    }
    let good = tables()
    #expect(throws: OpenTypeDecodeFailure.unsupported("COLR version 1")) {
        try OpenTypeColorLayers(colr: tables(version: 1).colr, cpal: good.cpal, glyphCount: 6)
    }
    for cut in 0..<good.colr.count {
        #expect(throws: OpenTypeDecodeFailure.self) { try OpenTypeColorLayers(colr: Array(good.colr.prefix(cut)), cpal: good.cpal, glyphCount: 6) }
    }
    #expect(throws: OpenTypeDecodeFailure.self) { try OpenTypeColorLayers(colr: good.colr, cpal: Array(good.cpal.prefix(30)), glyphCount: 6) }
}
