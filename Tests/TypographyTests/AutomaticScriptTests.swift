// SPDX-License-Identifier: Apache-2.0
// An automatic run leaves the script to the backend and accepts every mapped scalar,
// for text that mixes scripts and symbols. Values from uharfbuzz 0.57 with
// guess_segment_properties and monotone grapheme clusters (Source Sans 3 Regular).
import Foundation
import Testing
@testable import Typography

struct AutomaticScriptTests {
    static func face() throws -> OutlineFace {
        try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("source-sans-3"), weight: 400, size: 12))
    }

    /// Absolute pen positions (font units) of each glyph: offsets added to the advances
    /// before it. Backends may split a base's advance between base and mark differently.
    static func positions(_ run: ShapedGlyphRun) -> [Double] {
        var pen = 0.0
        return run.glyphs.map { g in defer { pen += g.xAdvance }; return pen + g.xOffset }
    }

    @Test func mixedLatinGreekAndSymbolsShapeInOneRun() throws {
        let run = try Self.face().shape("x = α + β † é", script: .automatic)
        #expect(run.script == .automatic)
        #expect(run.glyphs.map(\.utf16Range.lowerBound) == Array(0...12))
        #if os(Linux)
        // HarfBuzz guesses Latin for the whole buffer (the first letter's script).
        #expect(run.glyphs.map(\.glyphID) == [51, 1, 2167, 1, 591, 1, 2162, 1, 594, 1, 1453, 1, 371])
        #expect(run.glyphs.map(\.xAdvance) == [446, 200, 497, 200, 560, 200, 497, 200, 565, 200, 454, 200, 496])
        #expect(run.advance == 4715)
        #else
        // CoreText itemizes α and β as Greek and may pick the face's Greek-script forms.
        let latin = [0, 1, 2, 3, 5, 7, 9, 10, 11, 12]
        #expect(latin.map { run.glyphs[$0].glyphID } == [51, 1, 2167, 1, 1, 1, 1, 1453, 1, 371])
        #endif
        // The same text is outside a Latin run.
        #expect(throws: GlyphGeometryError.shaping(.unsupportedScalar(0x03B1))) {
            try Self.face().shape("x = α", script: .latin)
        }
    }

    @Test func combiningMarksStayInTheirGrapheme() throws {
        let run = try Self.face().shape("f\u{0301}i", script: .automatic)
        #expect(run.glyphs.map(\.glyphID) == [33, 2304, 36])
        #expect(run.glyphs.map(\.utf16Range) == [0..<2, 0..<2, 2..<3])
        // HarfBuzz: mark advance 0, offset (-74, 50) after the base's 292. CoreText may split
        // the base's advance differently; the absolute x of every glyph is the same.
        #expect(Self.positions(run) == [0, 218, 292])
        #if os(Linux)
        #expect(run.glyphs[1].xAdvance == 0)
        #expect(run.glyphs[1].yOffset == 50)
        #endif
    }

    #if os(Linux)
    /// HarfBuzz takes the script of the first letter for the whole buffer.
    @Test func harfBuzzGuessesOneScriptForTheBuffer() throws {
        let run = try Self.face().shape("Ταυ office AVATAR", script: .automatic)
        #expect(run.glyphs.map(\.glyphID) == [813, 829, 848, 1, 42, 687, 36, 30, 32, 1, 2, 23, 2, 21, 2, 19])
        #expect(run.glyphs.map(\.xAdvance) == [470, 560, 510, 200, 542, 577, 246, 435, 496, 200, 530, 501, 489, 496, 544, 569])
    }
    #endif

    @Test func controlCharactersAndUnmappedScalarsAreRefused() throws {
        #expect(throws: GlyphGeometryError.shaping(.unsupportedScalar(0x07))) {
            try Self.face().shape("a\u{07}b", script: .automatic)
        }
        #expect(throws: GlyphGeometryError.shaping(.missingGlyph(0x2225))) {
            try Self.face().shape("a ∥ b", script: .automatic)
        }
    }
}
