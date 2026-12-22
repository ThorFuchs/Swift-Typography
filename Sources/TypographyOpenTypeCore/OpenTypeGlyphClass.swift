// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs

extension OpenTypeSFNT {
    /// True when the `GDEF` glyph class definition calls `glyph` a mark (class 3), the
    /// glyphs whose advance a shaper zeroes. False without `GDEF` or for damaged data.
    package func isMarkGlyph(_ glyph: UInt16) -> Bool {
        guard let gdef = tables.first(where: { $0.tag == "GDEF" }), gdef.length >= 12 else { return false }
        let r = OpenTypeCheckedReader(bytes: bytes), id = Int(glyph), end = gdef.offset + gdef.length
        guard let relative = try? r.u16(gdef.offset + 4), relative > 0 else { return false }
        let p = gdef.offset + relative
        guard p + 6 <= end, let format = try? r.u16(p) else { return false }
        if format == 1 {
            guard let first = try? r.u16(p + 2), let count = try? r.u16(p + 4), id >= first, id < first + count,
                  p + 8 + 2 * (id - first) <= end else { return false }
            return (try? r.u16(p + 6 + 2 * (id - first))) == 3
        }
        guard format == 2, let count = try? r.u16(p + 2), p + 4 + 6 * count <= end else { return false }
        var low = 0, high = count  // first range that ends at or after the glyph
        while low < high {
            let middle = (low + high) / 2
            guard let last = try? r.u16(p + 4 + 6 * middle + 2) else { return false }
            if last < id { low = middle + 1 } else { high = middle }
        }
        guard low < count, let first = try? r.u16(p + 4 + 6 * low), first <= id else { return false }
        return (try? r.u16(p + 4 + 6 * low + 4)) == 3
    }
}
