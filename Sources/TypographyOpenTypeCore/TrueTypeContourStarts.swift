// SPDX-License-Identifier: Apache-2.0
// CT-T01K: exact start points of TrueType contours that begin between two
// off-curve points. Such a contour starts at the implied on-curve point, the
// midpoint of its last and first point, which can lie on a half font unit
// (547.5). CoreText reports that start point truncated toward zero (547), and
// only that point; the contour's off-curve points stay exact. Reading the `glyf`
// point flags tells an implied start apart from an explicit on-curve point that
// a font stores at a rounded midpoint, which no geometry heuristic can.

extension OpenTypeSFNT {
    /// For each contour of `glyph` in `glyf` order: the exact start point in font units
    /// when the contour begins between two off-curve points, otherwise nil. Composite
    /// glyphs are followed through components placed by plain x/y offsets; nil for the
    /// whole glyph when a component is scaled, transformed or attached by point numbers,
    /// for a face without `glyf`, or for damaged data. Empty for a glyph without contours.
    package func impliedContourStarts(glyph: UInt16) -> [(x: Double, y: Double)?]? {
        guard outlineFormat == "glyf", let glyf = tables.first(where: { $0.tag == "glyf" }),
              let loca = tables.first(where: { $0.tag == "loca" }),
              let head = tables.first(where: { $0.tag == "head" }) else { return nil }
        let r = OpenTypeCheckedReader(bytes: bytes)
        guard let longOffsets = try? r.i16(head.offset + 50) else { return nil }
        func range(_ id: Int) -> (start: Int, end: Int)? {
            let stride = longOffsets == 0 ? 2 : 4
            guard id >= 0, id < glyphCount, stride * (id + 2) <= loca.length else { return nil }
            let start: Int?, end: Int?
            if longOffsets == 0 {
                start = (try? r.u16(loca.offset + 2 * id)).map { $0 * 2 }
                end = (try? r.u16(loca.offset + 2 * id + 2)).map { $0 * 2 }
            } else {
                start = try? r.u32(loca.offset + 4 * id)
                end = try? r.u32(loca.offset + 4 * id + 4)
            }
            guard let start, let end, start <= end, end <= glyf.length else { return nil }
            return (glyf.offset + start, glyf.offset + end)
        }
        var budget = 4096
        func starts(_ id: Int, dx: Int, dy: Int, depth: Int) -> [(x: Double, y: Double)?]? {
            guard depth <= 8, let (start, end) = range(id) else { return nil }
            if start == end { return [] }
            guard let contours = try? r.i16(start) else { return nil }
            if contours >= 0 { return simple(start, end: end, contours: contours, dx: dx, dy: dy) }
            var result: [(x: Double, y: Double)?] = []
            var p = start + 10
            while true {
                budget -= 1
                guard budget > 0, let flags = try? r.u16(p), let child = try? r.u16(p + 2) else { return nil }
                let words = flags & 0x0001 != 0, xy = flags & 0x0002 != 0
                guard xy, flags & (0x0008 | 0x0040 | 0x0080) == 0 else { return nil }
                let x: Int, y: Int
                if words {
                    guard let a = try? r.i16(p + 4), let b = try? r.i16(p + 6) else { return nil }
                    x = a; y = b; p += 8
                } else {
                    guard p + 6 <= end else { return nil }
                    x = Int(Int8(bitPattern: bytes[p + 4])); y = Int(Int8(bitPattern: bytes[p + 5])); p += 6
                }
                guard let part = starts(child, dx: dx + x, dy: dy + y, depth: depth + 1) else { return nil }
                result += part
                if flags & 0x0020 == 0 { break }
            }
            return result
        }
        func simple(_ start: Int, end: Int, contours: Int, dx: Int, dy: Int) -> [(x: Double, y: Double)?]? {
            guard contours > 0 else { return [] }
            var ends: [Int] = []
            for i in 0..<contours {
                guard let e = try? r.u16(start + 10 + 2 * i), e >= (ends.last.map { $0 + 1 } ?? 0) else { return nil }
                ends.append(e)
            }
            let points = ends[ends.count - 1] + 1
            budget -= points
            guard budget > 0, let instructions = try? r.u16(start + 10 + 2 * contours) else { return nil }
            var p = start + 12 + 2 * contours + instructions
            var flags: [UInt8] = []
            flags.reserveCapacity(points)
            while flags.count < points {
                guard p < end else { return nil }
                let f = bytes[p]; p += 1
                flags.append(f)
                if f & 0x08 != 0 {
                    guard p < end else { return nil }
                    let repeats = Int(bytes[p]); p += 1
                    flags += Array(repeating: f, count: min(repeats, points - flags.count))
                }
            }
            func coordinates(short: UInt8, same: UInt8) -> [Int]? {
                var values: [Int] = [], v = 0
                values.reserveCapacity(points)
                for f in flags {
                    if f & short != 0 {
                        guard p < end else { return nil }
                        let d = Int(bytes[p]); p += 1
                        v += f & same != 0 ? d : -d
                    } else if f & same == 0 {
                        guard p + 2 <= end, let d = try? r.i16(p) else { return nil }
                        p += 2; v += d
                    }
                    values.append(v)
                }
                return values
            }
            guard let xs = coordinates(short: 0x02, same: 0x10), let ys = coordinates(short: 0x04, same: 0x20) else { return nil }
            var result: [(x: Double, y: Double)?] = []
            var first = 0
            for last in ends {
                if flags[first] & 0x01 == 0 && flags[last] & 0x01 == 0 {
                    result.append((Double(xs[first] + xs[last]) / 2 + Double(dx), Double(ys[first] + ys[last]) / 2 + Double(dy)))
                } else {
                    result.append(nil)
                }
                first = last + 1
            }
            return result
        }
        return starts(Int(glyph), dx: 0, dy: 0, depth: 0)
    }
}
