// SPDX-License-Identifier: Apache-2.0
// The bounding box a TrueType face stores in each glyph's `glyf` header. CoreText
// reports it as the glyph's ink for TrueType faces, also where it differs from the
// contours (a stale box written by an older tool, or one widened on purpose).

extension OpenTypeSFNT {
    /// The `glyf` header box (xMin, yMin, xMax, yMax) of `glyph` in font units; nil for a
    /// face without `glyf`, a glyph without contours, an invalid glyph ID or damaged data.
    package func storedGlyphBox(glyph: UInt16) -> (xMin: Int, yMin: Int, xMax: Int, yMax: Int)? {
        guard outlineFormat == "glyf", let glyf = tables.first(where: { $0.tag == "glyf" }),
              let loca = tables.first(where: { $0.tag == "loca" }),
              let head = tables.first(where: { $0.tag == "head" }) else { return nil }
        let r = OpenTypeCheckedReader(bytes: bytes)
        let id = Int(glyph)
        guard id < glyphCount, let longOffsets = try? r.i16(head.offset + 50) else { return nil }
        let stride = longOffsets == 0 ? 2 : 4
        guard stride * (id + 2) <= loca.length else { return nil }
        let start: Int?, end: Int?
        if longOffsets == 0 {
            start = (try? r.u16(loca.offset + 2 * id)).map { $0 * 2 }
            end = (try? r.u16(loca.offset + 2 * id + 2)).map { $0 * 2 }
        } else {
            start = try? r.u32(loca.offset + 4 * id)
            end = try? r.u32(loca.offset + 4 * id + 4)
        }
        guard let start, let end, start < end, end <= glyf.length, end - start >= 10 else { return nil }
        let o = glyf.offset + start
        guard let x0 = try? r.i16(o + 2), let y0 = try? r.i16(o + 4),
              let x1 = try? r.i16(o + 6), let y1 = try? r.i16(o + 8) else { return nil }
        return (x0, y0, x1, y1)
    }
}
