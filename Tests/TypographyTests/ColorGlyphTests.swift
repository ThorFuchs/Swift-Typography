// SPDX-License-Identifier: Apache-2.0
// COLR version 0 layers of OpenMoji. Expected layers, colours and bounds come from
// FontTools 4.69 (COLR, CPAL, BoundsPen).
import Foundation
import Testing
@testable import Typography

private func emoji(_ id: String) throws -> OutlineFace {
    try FaceResolver.bundled().outlineFace(FaceRequest(.familyID(id), size: 12, resourceKind: .emoji))
}
private func refusal(_ body: () throws(ColorGlyphError) -> ColorGlyph) -> ColorGlyphError? {
    do { _ = try body(); return nil } catch { return error }
}

struct ColorGlyphTests {
    @Test func layersComeInDrawingOrderWithPaletteColours() throws {
        let face = try emoji("openmoji-color")
        #expect(face.face.sha256.hasPrefix("8376fee0"))
        let g = try face.colorGlyph(for: "😀")
        #expect(g.glyphID == 2222 && g.advance == 1320 && g.hasColorRecord)
        #expect(g.layers.map(\.outline.glyphID) == [22952, 22948, 22949, 22953, 22950, 22951, 22954, 22955])
        #expect(g.layers.prefix(4).map(\.paint) == [
            .color(GlyphColor(red: 252, green: 234, blue: 43)), .color(GlyphColor(red: 255, green: 255, blue: 255)),
            .color(GlyphColor(red: 234, green: 90, blue: 71)), .color(GlyphColor(red: 0, green: 0, blue: 0)),
        ])
        // A scaled component keeps its fractions on every platform.
        #expect(g.layers[0].outline.bounds == GlyphBounds(minX: 237.87860107421875, minY: -37.381591796875, maxX: 1081.7703247070312, maxY: 806.5101318359375))
        #expect(g.bounds == GlyphBounds(minX: 220, minY: -55, maxX: 1100, maxY: 825))
    }

    @Test(arguments: [("🇩🇪", 140, [5161, 5162, 5163, 4691]), ("🏳️‍🌈", 739, [10969, 10970, 10971, 10972, 10973, 10974, 5198]),
                      ("👍🏽", 941, Array(13013...13021))] as [(String, UInt16, [UInt16])])
    func sequencesDrawAsOneGlyph(text: String, id: UInt16, layers: [UInt16]) throws {
        let face = try emoji("openmoji-color")
        let run = try face.shape(text, script: .emoji, language: nil)
        #expect(run.glyphs.map(\.glyphID) == [id])
        #expect(try face.colorGlyph(glyph: id).layers.map(\.outline.glyphID) == layers)
    }

    @Test func severalGlyphsKeepTheirOrder() throws {
        let face = try emoji("openmoji-color"), ids: [UInt16] = [2222, 140, 2222, 739]
        let all = try face.colorGlyphs(glyphs: ids)
        #expect(all.map(\.glyphID) == ids && all[0] == all[2])
        #expect(try all[1] == face.colorGlyph(glyph: 140))
        #expect(try face.colorGlyphs(glyphs: []).isEmpty)
    }

    @Test func aGlyphWithoutColoursIsItsForegroundOutline() throws {
        let face = try emoji("openmoji-color")
        let space = try face.colorGlyph(for: " ")
        #expect(space.layers.isEmpty && space.bounds == nil && space.advance > 0 && !space.hasColorRecord)
        let layer = try face.colorGlyph(glyph: 22952)
        #expect(!layer.hasColorRecord && layer.layers.map(\.paint) == [.foreground] && layer.layers[0].outline.glyphID == 22952)
    }

    @Test func refusalsAreTyped() throws {
        let face = try emoji("openmoji-color")
        #expect(refusal { () throws(ColorGlyphError) in try face.colorGlyph(for: "\u{4E00}") } == .geometry(.unmappedScalar(0x4E00)))
        #expect(refusal { () throws(ColorGlyphError) in try face.colorGlyph(glyph: 0) } == .geometry(.invalidGlyphID(0)))
        // Plain outlines of a colour face stay refused, as before.
        #expect(throws: GlyphGeometryError.unsupportedOutline(2222)) { try face.outline(glyph: 2222) }
        let v1 = try emoji("blobmoji-2"), bitmaps = try emoji("noto-3d-emoji")
        #expect(refusal { () throws(ColorGlyphError) in try v1.colorGlyph(for: "😀") } == .unsupportedFormat(formats: ["COLR v1"]))
        #expect(refusal { () throws(ColorGlyphError) in try bitmaps.colorGlyph(for: "😀") } == .unsupportedFormat(formats: ["sbix"]))
        let sans = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("source-sans-3"), size: 12))
        #expect(refusal { () throws(ColorGlyphError) in try sans.colorGlyph(for: "a") } == .unsupportedFormat(formats: []))
    }
}
