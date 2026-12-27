// SPDX-License-Identifier: Apache-2.0
// COLR version 0 layers. The layers are those of ColorLayerFixture; colours and bounds come
// from FontTools 4.69 (CPAL, BoundsPen).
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
        let g = try ColorLayerFixture.face().colorGlyph(for: "😀")
        #expect(g.glyphID == 2028 && g.advance == 1275 && g.hasColorRecord)
        #expect(g.layers.map(\.outline.glyphID) == [9455, 9456, 10422, 10423])
        #expect(g.layers.map(\.paint) == [
            .color(GlyphColor(red: 0, green: 0, blue: 255)), .color(GlyphColor(red: 0, green: 0, blue: 102)),
            .color(GlyphColor(red: 0, green: 0, blue: 0)), .foreground,
        ])
        // Curve extrema differ from FontTools in the last digit, as in Docs/CT-T01L (Evidence).
        func near(_ b: GlyphBounds?, _ expected: [Double]) -> Bool {
            guard let b else { return false }
            return zip([b.minX, b.minY, b.maxX, b.maxY], expected).allSatisfy { abs($0 - $1) < 1e-9 }
        }
        #expect(near(g.layers[0].outline.bounds, [352.5076923076923, 391.859375, 841.8214285714286, 829.3265306122449]))
        #expect(near(g.bounds, [316.38461538461536, 17, 958.6153846153846, 829.3265306122449]))
    }

    @Test(arguments: [("🇩🇪", 4101, [16977, 17443]), ("👍🏽", 620, [7214])] as [(String, UInt16, [UInt16])])
    func sequencesDrawAsOneGlyph(text: String, id: UInt16, layers: [UInt16]) throws {
        let face = try ColorLayerFixture.face()
        let run = try face.shape(text, script: .emoji, language: nil)
        #expect(run.glyphs.map(\.glyphID) == [id])
        #expect(try face.colorGlyph(glyph: id).layers.map(\.outline.glyphID) == layers)
    }

    @Test func severalGlyphsKeepTheirOrder() throws {
        let face = try ColorLayerFixture.face(), ids: [UInt16] = [2028, 620, 2028, 4101]
        let all = try face.colorGlyphs(glyphs: ids)
        #expect(all.map(\.glyphID) == ids && all[0] == all[2])
        #expect(try all[1] == face.colorGlyph(glyph: 620))
        #expect(try face.colorGlyphs(glyphs: []).isEmpty)
    }

    @Test func aGlyphWithoutColoursIsItsForegroundOutline() throws {
        let face = try ColorLayerFixture.face()
        let space = try face.colorGlyph(for: " ")
        #expect(space.layers.isEmpty && space.bounds == nil && space.advance > 0 && !space.hasColorRecord)
        let layer = try face.colorGlyph(glyph: 9455)
        #expect(!layer.hasColorRecord && layer.layers.map(\.paint) == [.foreground] && layer.layers[0].outline.glyphID == 9455)
    }

    @Test func refusalsAreTyped() throws {
        let face = try ColorLayerFixture.face()
        #expect(refusal { () throws(ColorGlyphError) in try face.colorGlyph(for: "\u{4E00}") } == .geometry(.unmappedScalar(0x4E00)))
        #expect(refusal { () throws(ColorGlyphError) in try face.colorGlyph(glyph: 0) } == .geometry(.invalidGlyphID(0)))
        // Plain outlines of a colour face stay refused, as before.
        #expect(throws: GlyphGeometryError.unsupportedOutline(2028)) { try face.outline(glyph: 2028) }
        let v1 = try emoji("blobmoji-2"), bitmaps = try emoji("noto-3d-emoji")
        #expect(refusal { () throws(ColorGlyphError) in try v1.colorGlyph(for: "😀") } == .unsupportedFormat(formats: ["COLR v1"]))
        #expect(refusal { () throws(ColorGlyphError) in try bitmaps.colorGlyph(for: "😀") } == .unsupportedFormat(formats: ["sbix"]))
        let sans = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("source-sans-3"), size: 12))
        #expect(refusal { () throws(ColorGlyphError) in try sans.colorGlyph(for: "a") } == .unsupportedFormat(formats: []))
    }
}
