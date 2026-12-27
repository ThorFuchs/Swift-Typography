// SPDX-License-Identifier: Apache-2.0
// A COLR version 1 table built with FontTools 4.69 (colorLib): glyphs 1...19 use one paint
// format each. Two palette entries: opaque red, blue with alpha 128.
import Foundation
import Testing
@testable import TypographyOpenTypeCore

private let colr = [UInt8](Data(base64Encoded: """
AAEAAAAAAAAAAAAAAAAAAAAiAAABfQAAAZ8AAAAAAAAAAAAAABMAAQAAAHYAAgAAAHwAAwAAAIwABAAAAJwABQAAALcABgAAANYABwAAAN4ACAAAAOYA\
CQAAAPIACgAAAPgACwAAAQIADAAAAQgADQAAARIADgAAARoADwAAASYAEAAAATMAEQAAATYAEgAAAT8AEwAAAUIBAgAAAAAEAAAsAAAAAABkADIAAABk\
BgAAHAABAAIAAwAEAAUABggAAAwACgAU4AAgAAIAAkAAAAEgAAAAAABAAAwAALYAAAcAAYAAAABAAP//gAAAAgAAAAoAAP/sAAAOAACXAAf/+BAAAI8g\
AKAAEgAAhyAAoAAAZADIFAAAeyAAFgAAdSAAAGQAyBgAAGsgABoAAGUgAABkAMgcAABbEAAAAB4AAFMAABAAAGQAyCAAAEcFAAAIAgABQAALAAYDAAEQ\
AAAAAAALABIEAAAQAAAAAABkADIAAABkAAABIAAAAUAAAAAAAgAAAAwAAAAXCgAABgAeAgAAQAAKAAAGAB8C//8gAAEAAAACAAYABgAAEwAHAAgAABwB\
AAEAAgADAAQBAAAAAAAJAAk=
""")!)
private let cpal = [UInt8](Data(base64Encoded: "AAAAAgABAAIAAAAOAAAAAP///wAAgA==")!)
private let red = OpenTypePaint.Color(entry: .init(red: 255, green: 0, blue: 0, alpha: 255), alpha: 1)
private func blue(_ alpha: Double) -> OpenTypePaint.Color { .init(entry: .init(red: 0, green: 0, blue: 255, alpha: 128), alpha: alpha) }
private func paints(_ bytes: [UInt8] = colr) throws -> OpenTypeColorPaints { try .init(colr: bytes, cpal: cpal, glyphCount: 40) }

struct ColorPaintTests {
    @Test func layersAndFills() throws {
        let t = try paints()
        #expect(try t.paint(of: 1) == .layers([.glyph(30, .solid(red)), .glyph(31, .solid(.init(entry: nil, alpha: 0.5)))]))
        // Stored with the last stop first.
        let stops = [OpenTypePaint.Stop(offset: 0, color: red), .init(offset: 1, color: blue(0.5))]
        #expect(try t.paint(of: 2) == .linear(x0: 0, y0: 0, x1: 100, y1: 50, x2: 0, y2: 100, stops, .reflect))
        #expect(try t.paint(of: 3) == .radial(x0: 1, y0: 2, r0: 3, x1: 4, y1: 5, r1: 6, stops, .reflect))
        #expect(try t.paint(of: 4) == .sweep(x: 10, y: 20, start: 90, end: 270, stops, .reflect))
        #expect(try t.paint(of: 15) == .composite(source: .solid(red), mode: 5, backdrop: .solid(blue(1))))
        #expect(try t.paint(of: 17) == .solid(blue(0.25)))
        #expect(try t.paint(of: 0) == nil && t.paint(of: 20) == nil)
    }

    /// Glyph, then xx, yx, xy, yy, dx, dy. The centre is (100, 200) where there is one.
    @Test(arguments: [
        (5, [1.5, 0.25, -0.5, 2, 10, -20]), (6, [1, 0, 0, 1, 7, -8]),
        (7, [0.5, 0, 0, -1.5, 0, 0]), (8, [0.5, 0, 0, -1.5, 50, 500]),
        (9, [0.5, 0, 0, 0.5, 0, 0]), (10, [0.5, 0, 0, 0.5, 50, 100]),
        (11, [0, 1, -1, 0, 0, 0]), (12, [0, 1, -1, 0, 300, 100]),
        (13, [1, 0, -1, 1, 0, 0]), (14, [1, 1, 0, 1, 0, -100]),
    ] as [(UInt16, [Double])])
    func transforms(glyph: UInt16, expected: [Double]) throws {
        guard case .transform(let m, .solid(red)) = try paints().paint(of: glyph) else { Issue.record("no transform"); return }
        for (a, b) in zip([m.xx, m.yx, m.xy, m.yy, m.dx, m.dy], expected) { #expect(abs(a - b) < 1e-9) }
    }

    @Test func clipBoxesAndReferencedGlyphs() throws {
        let t = try paints()
        #expect(try t.clipBox(of: 6) == .init(xMin: 1, yMin: 2, xMax: 3, yMax: 4))
        #expect(try t.clipBox(of: 8) == .init(xMin: 0, yMin: 0, xMax: 9, yMax: 9))
        #expect(try t.clipBox(of: 5) == nil && t.clipBox(of: 9) == nil)
        // A referenced glyph brings its own box.
        #expect(try t.paint(of: 16) == .clipBox(.init(xMin: 1, yMin: 2, xMax: 3, yMax: 4), t.paint(of: 6)!))
        #expect(throws: OpenTypeDecodeFailure.invalid("COLR paint cycle")) { try t.paint(of: 18) }
    }

    /// Glyph 3 has layers that name their own list again and again: 2 to the power of depth nodes.
    @Test func repeatedLayersAreBounded() throws {
        func be(_ values: (Int, Int)...) -> [UInt8] { values.flatMap { v, size in (0..<size).reversed().map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } } }
        let bytes = be((1, 2), (0, 2), (0, 4), (0, 4), (0, 2), (34, 4), (50, 4), (0, 4), (0, 4), (0, 4))
            + be((1, 4), (3, 2), (10, 4)) + be((1, 1), (2, 1), (0, 4)) + be((2, 4), (12, 4), (12, 4)) + be((1, 1), (2, 1), (0, 4))
        #expect(throws: OpenTypeDecodeFailure.budget("COLR paint graph")) { try paints(bytes).paint(of: 3) }
    }

    @Test func damagedTablesAreRefusedWithoutTrapping() throws {
        for cut in 0..<colr.count {
            #expect(throws: OpenTypeDecodeFailure.self) {
                let t = try paints(Array(colr.prefix(cut)))
                for g in UInt16(0)..<18 { _ = try t.paint(of: g); _ = try t.clipBox(of: g) }
            }
        }
        for i in colr.indices {
            for value in [0, 0x7F, 0xFF] as [UInt8] {
                var bytes = colr
                bytes[i] = value
                guard let t = try? paints(bytes) else { continue }
                for g in UInt16(0)..<40 { _ = try? t.paint(of: g); _ = try? t.clipBox(of: g) }
            }
        }
    }
}
