// SPDX-License-Identifier: Apache-2.0
// The two boxes CoreText reports as a glyph's ink: the stored `glyf` header box of a
// TrueType glyph, and the control box (every on-curve and control point) of a CFF glyph.
// Values from FontTools (`glyf` headers, `ControlBoundsPen`) of the Swift-Fonts custody files.
import Foundation
import Testing
@testable import Typography

struct GlyphBoxTests {
    /// family, weight, scalar, control box, stored box (nil for CFF).
    static let cases: [(String, Int, String, GlyphBounds, GlyphBounds?)] = [
        ("kalam", 700, "!", GlyphBounds(minX: 106, minY: 1, maxX: 374, maxY: 823), GlyphBounds(minX: 106, minY: 1, maxX: 374, maxY: 823)),
        ("kalam", 700, "g", GlyphBounds(minX: -23, minY: -259, maxX: 435, maxY: 528), GlyphBounds(minX: -23, minY: -259, maxX: 435, maxY: 528)),
        ("source-sans-3", 400, "!", GlyphBounds(minX: 85, minY: -12, maxX: 204, maxY: 670), nil),
        ("source-sans-3", 400, "g", GlyphBounds(minX: 45, minY: -224, maxX: 492, maxY: 498), nil),
        ("source-sans-3", 400, "S", GlyphBounds(minX: 42, minY: -12, maxX: 495, maxY: 668), nil),
    ]

    @Test(arguments: 0..<5)
    func boxesMatchFontTools(_ index: Int) throws {
        let (family, weight, scalar, control, stored) = Self.cases[index]
        let face = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID(family), weight: weight, size: 12))
        let outline = try face.outline(for: scalar.unicodeScalars.first!)
        #expect(outline.controlBounds == control, "\(family) \(scalar)")
        #expect(face.storedBounds(glyph: outline.glyphID) == stored, "\(family) \(scalar)")
        // The ink box lies inside the control box.
        let ink = try #require(outline.bounds)
        #expect(ink.minX >= control.minX && ink.minY >= control.minY && ink.maxX <= control.maxX && ink.maxY <= control.maxY)
    }

    @Test func zeroInkGlyphsHaveNoBoxes() throws {
        let face = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("kalam"), weight: 700, size: 12))
        let space = try face.outline(for: " ")
        #expect(space.controlBounds == nil)
        #expect(face.storedBounds(glyph: space.glyphID) == nil)
        #expect(face.storedBounds(glyph: UInt16.max) == nil)
    }
}
