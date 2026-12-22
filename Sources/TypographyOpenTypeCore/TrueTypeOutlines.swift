// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// TrueType contours in unrounded font units, read from `glyf` and, at a location of a
// variable face, `gvar`. FreeType's unscaled outlines round every varied point and
// every point of a scaled component to whole units, CoreText does not; reading the
// tables here gives both platforms the same coordinates. Checked against FontTools.

/// A location on every axis, in `fvar` order, normalized to −1…1 with `avar` applied and
/// rounded to F2Dot14, as every OpenType consumer rounds it.
package struct OpenTypeNormalizedLocation: Hashable, Sendable {
    package let coordinates: [Double]
    package var isDefault: Bool { coordinates.allSatisfy { $0 == 0 } }

    package init(_ values: [Double], axes: [OpenTypeVariationAxis], sfnt: OpenTypeSFNT) throws {
        try otRequire(values.count == axes.count, "coordinate count")
        var normalized = zip(values, axes).map { v, a -> Double in
            if v == a.defaultValue { return 0 }
            return v < a.defaultValue ? (v - a.defaultValue) / (a.defaultValue - a.minimum)
                : (v - a.defaultValue) / (a.maximum - a.defaultValue)
        }
        if sfnt.tables.contains(where: { $0.tag == "avar" }) {
            let r = OpenTypeCheckedReader(bytes: try sfnt.table("avar"))
            guard try r.u16(0) == 1 else { throw OpenTypeDecodeFailure.unsupported("avar version") }
            try otRequire(try r.u16(6) == axes.count, "avar axis count")
            var p = 8
            for i in axes.indices {
                let count = try r.u16(p); p += 2
                try r.span(p, otMultiply(count, 4))
                let map = try (0..<count).map { (from: try r.f2dot14(p + 4 * $0), to: try r.f2dot14(p + 4 * $0 + 2)) }
                p += 4 * count
                normalized[i] = Self.map(normalized[i], map)
            }
        }
        coordinates = normalized.map { ($0 * 16384 + 0.5).rounded(.down) / 16384 }
    }

    private static func map(_ v: Double, _ segments: [(from: Double, to: Double)]) -> Double {
        guard let first = segments.first, let last = segments.last else { return v }
        if let exact = segments.first(where: { $0.from == v }) { return exact.to }
        if v < first.from { return v + first.to - first.from }
        if v > last.from { return v + last.to - last.from }
        guard let i = segments.firstIndex(where: { $0.from > v }), i > 0 else { return v }
        let a = segments[i - 1], b = segments[i]
        return a.to + (b.to - a.to) * (v - a.from) / (b.from - a.from)
    }
}

extension OpenTypeCheckedReader {
    func f2dot14(_ p: Int) throws -> Double { Double(try i16(p)) / 16384 }
}

package struct TrueTypeOutlineReader {
    package struct Point: Hashable, Sendable {
        package var x, y: Double
        package let onCurve: Bool
    }
    package typealias Contour = [Point]

    private let r: OpenTypeCheckedReader
    private let glyphCount: Int
    private let glyf, loca: OpenTypeSFNTTable
    private let longOffsets: Bool
    private let variations: GlyphVariations?

    /// `location` nil or default reads the stored outlines.
    package init(_ sfnt: OpenTypeSFNT, location: OpenTypeNormalizedLocation? = nil) throws {
        guard let glyf = sfnt.tables.first(where: { $0.tag == "glyf" }), let loca = sfnt.tables.first(where: { $0.tag == "loca" }),
              let head = sfnt.tables.first(where: { $0.tag == "head" }) else { throw OpenTypeDecodeFailure.missing("glyf") }
        r = OpenTypeCheckedReader(bytes: sfnt.bytes)
        self.glyf = glyf; self.loca = loca
        glyphCount = sfnt.glyphCount
        longOffsets = try r.i16(head.offset + 50) != 0
        try otRequire(loca.length >= (glyphCount + 1) * (longOffsets ? 4 : 2), "loca length")
        if let location, !location.isDefault, sfnt.tables.contains(where: { $0.tag == "gvar" }) {
            variations = try GlyphVariations(sfnt.table("gvar"), glyphCount: glyphCount, location: location.coordinates)
        } else { variations = nil }
    }

    /// Contours of `glyph` in font units, y-up; empty for a glyph without ink.
    package func contours(of glyph: UInt16) throws -> [Contour] {
        var budget = 65_536
        return try contours(Int(glyph), depth: 0, budget: &budget)
    }

    private func contours(_ id: Int, depth: Int, budget: inout Int) throws -> [Contour] {
        try otRequire(id >= 0 && id < glyphCount && depth <= 8, "component glyph")
        let start = try offset(id), end = try offset(id + 1)
        try otRequire(start <= end && end <= glyf.length, "loca range")
        if start == end { return [] }
        let p = glyf.offset + start, limit = glyf.offset + end
        let count = try r.i16(p)
        return count >= 0 ? try simple(id, p, limit, contours: count, budget: &budget)
            : try composite(id, p, limit, depth: depth, budget: &budget)
    }

    private func offset(_ i: Int) throws -> Int {
        longOffsets ? try r.u32(loca.offset + 4 * i) : try r.u16(loca.offset + 2 * i) * 2
    }

    private func simple(_ id: Int, _ start: Int, _ limit: Int, contours count: Int, budget: inout Int) throws -> [Contour] {
        guard count > 0 else { return [] }
        var ends: [Int] = []
        for i in 0..<count {
            let e = try r.u16(start + 10 + 2 * i)
            try otRequire(e >= (ends.last.map { $0 + 1 } ?? 0), "contour end points")
            ends.append(e)
        }
        let points = ends[count - 1] + 1
        budget -= points
        guard budget > 0 else { throw OpenTypeDecodeFailure.budget("outline points") }
        var p = start + 12 + 2 * count + (try r.u16(start + 10 + 2 * count))
        func byte() throws -> UInt8 {
            try otRequire(p < limit, "glyph data")
            defer { p += 1 }
            return r.bytes[p]
        }
        var flags: [UInt8] = []
        flags.reserveCapacity(points)
        while flags.count < points {
            let f = try byte()
            flags.append(f)
            if f & 0x08 != 0 { flags += Array(repeating: f, count: min(Int(try byte()), points - flags.count)) }
        }
        func coordinates(short: UInt8, same: UInt8) throws -> [Double] {
            var v = 0
            return try flags.map { f in
                if f & short != 0 {
                    let d = Int(try byte())
                    v += f & same != 0 ? d : -d
                } else if f & same == 0 {
                    try otRequire(p + 2 <= limit, "glyph data")
                    v += try r.i16(p); p += 2
                }
                return Double(v)
            }
        }
        var xs = try coordinates(short: 0x02, same: 0x10), ys = try coordinates(short: 0x04, same: 0x20)
        try variations?.apply(glyph: id, x: &xs, y: &ys, contourEnds: ends)
        var first = 0
        return ends.map { last in
            defer { first = last + 1 }
            return (first...last).map { Point(x: xs[$0], y: ys[$0], onCurve: flags[$0] & 0x01 != 0) }
        }
    }

    private struct Component {
        var glyph = 0, flags = 0
        var xx = 1.0, xy = 0.0, yx = 0.0, yy = 1.0
        /// Point numbers when the component is attached by points.
        var parentPoint = 0, childPoint = 0
    }

    private func composite(_ id: Int, _ start: Int, _ limit: Int, depth: Int, budget: inout Int) throws -> [Contour] {
        var components: [Component] = [], xs: [Double] = [], ys: [Double] = []
        var p = start + 10
        while true {
            budget -= 1
            guard budget > 0 else { throw OpenTypeDecodeFailure.budget("outline components") }
            var c = Component()
            c.flags = try r.u16(p); c.glyph = try r.u16(p + 2); p += 4
            let words = c.flags & 0x0001 != 0, offsets = c.flags & 0x0002 != 0
            let a: Int, b: Int
            if words {
                a = offsets ? try r.i16(p) : try r.u16(p); b = offsets ? try r.i16(p + 2) : try r.u16(p + 2); p += 4
            } else {
                try r.span(p, 2)
                a = offsets ? Int(Int8(bitPattern: r.bytes[p])) : Int(r.bytes[p])
                b = offsets ? Int(Int8(bitPattern: r.bytes[p + 1])) : Int(r.bytes[p + 1]); p += 2
            }
            if offsets { xs.append(Double(a)); ys.append(Double(b)) }
            else { c.parentPoint = a; c.childPoint = b; xs.append(0); ys.append(0) }
            if c.flags & 0x0008 != 0 {
                c.xx = try r.f2dot14(p); c.yy = c.xx; p += 2
            } else if c.flags & 0x0040 != 0 {
                c.xx = try r.f2dot14(p); c.yy = try r.f2dot14(p + 2); p += 4
            } else if c.flags & 0x0080 != 0 {
                c.xx = try r.f2dot14(p); c.xy = try r.f2dot14(p + 2); c.yx = try r.f2dot14(p + 4); c.yy = try r.f2dot14(p + 6); p += 8
            }
            try otRequire(p <= limit, "component data")
            // Offsets scaled with the component are an old Apple convention that rasterizers read differently.
            if c.flags & 0x0800 != 0, (c.xx, c.xy, c.yx, c.yy) != (1, 0, 0, 1), offsets {
                throw OpenTypeDecodeFailure.unsupported("scaled component offset")
            }
            components.append(c)
            if c.flags & 0x0020 == 0 { break }
        }
        try variations?.apply(glyph: id, x: &xs, y: &ys, contourEnds: nil)
        var result: [Contour] = []
        for (i, c) in components.enumerated() {
            var part = try contours(c.glyph, depth: depth + 1, budget: &budget).map { $0.map {
                Point(x: c.xx * $0.x + c.yx * $0.y, y: c.xy * $0.x + c.yy * $0.y, onCurve: $0.onCurve)
            } }
            var dx = xs[i], dy = ys[i]
            if c.flags & 0x0002 == 0 {
                let parent = Array(result.joined()), child = Array(part.joined())
                try otRequire(c.parentPoint < parent.count && c.childPoint < child.count, "component attachment point")
                dx = parent[c.parentPoint].x - child[c.childPoint].x
                dy = parent[c.parentPoint].y - child[c.childPoint].y
            }
            for k in part.indices { for j in part[k].indices { part[k][j].x += dx; part[k][j].y += dy } }
            result += part
        }
        return result
    }
}

/// Point deltas of `gvar` at one location.
private struct GlyphVariations {
    let r: OpenTypeCheckedReader
    let glyphCount, sharedCount, sharedOffset, dataOffset: Int
    let longOffsets: Bool
    let location: [Double]

    init(_ table: [UInt8], glyphCount: Int, location: [Double]) throws {
        r = OpenTypeCheckedReader(bytes: table)
        try r.span(0, 20)
        try otRequire(try r.u16(0) == 1 && r.u16(4) == location.count && r.u16(12) == glyphCount, "gvar header")
        sharedCount = try r.u16(6); sharedOffset = try r.u32(8)
        longOffsets = try r.u16(14) & 1 != 0
        dataOffset = try r.u32(16)
        try r.span(sharedOffset, otMultiply(sharedCount, 2 * location.count))
        try r.span(20, otMultiply(glyphCount + 1, longOffsets ? 4 : 2))
        self.glyphCount = glyphCount
        self.location = location
    }

    private func offset(_ i: Int) throws -> Int { longOffsets ? try r.u32(20 + 4 * i) : try r.u16(20 + 2 * i) * 2 }

    /// Adds the deltas of every applicable tuple. `contourEnds` is nil for a composite glyph,
    /// whose "points" are its component offsets.
    func apply(glyph: Int, x: inout [Double], y: inout [Double], contourEnds: [Int]?) throws {
        let start = try offset(glyph), end = try offset(glyph + 1)
        guard start != end else { return }
        let base = try otAdd(dataOffset, start), limit = try otAdd(dataOffset, end)
        try otRequire(start < end, "gvar offsets"); try r.span(base, end - start)
        let axes = location.count, points = x.count + 4  // and four phantom points
        let head = try r.u16(base), count = head & 0x0FFF
        var data = base + (try r.u16(base + 2)), header = base + 4
        let shared = head & 0x8000 != 0 ? try packedPoints(&data, limit, points) : nil
        let originalX = x, originalY = y
        for _ in 0..<count {
            let size = try r.u16(header), index = try r.u16(header + 2)
            header += 4
            func tuple(_ p: Int) throws -> [Double] { try (0..<axes).map { try r.f2dot14(p + 2 * $0) } }
            let peak: [Double]
            if index & 0x8000 != 0 { peak = try tuple(header); header += 2 * axes }
            else {
                try otRequire(index & 0x0FFF < sharedCount, "gvar shared tuple")
                peak = try tuple(sharedOffset + (index & 0x0FFF) * 2 * axes)
            }
            var region: (start: [Double], end: [Double])?
            if index & 0x4000 != 0 { region = (try tuple(header), try tuple(header + 2 * axes)); header += 4 * axes }
            var p = data
            let next = try otAdd(data, size)
            try otRequire(next <= limit, "gvar tuple data")
            data = next
            let scalar = self.scalar(peak, region)
            guard scalar != 0 else { continue }
            let own = index & 0x2000 != 0 ? try packedPoints(&p, next, points) : shared ?? nil
            let numbers = own ?? Array(0..<points)
            let dx = try packedDeltas(&p, next, numbers.count), dy = try packedDeltas(&p, next, numbers.count)
            if let ends = contourEnds, own != nil {
                var tx = [Double?](repeating: nil, count: points), ty = tx
                for (i, n) in numbers.enumerated() { tx[n] = dx[i]; ty[n] = dy[i] }
                var first = 0
                for last in ends {
                    Self.interpolate(&tx, originalX, first...last)
                    Self.interpolate(&ty, originalY, first...last)
                    first = last + 1
                }
                for i in x.indices { x[i] += (tx[i] ?? 0) * scalar; y[i] += (ty[i] ?? 0) * scalar }
            } else {
                for (i, n) in numbers.enumerated() where n < x.count { x[n] += dx[i] * scalar; y[n] += dy[i] * scalar }
            }
        }
    }

    private func scalar(_ peak: [Double], _ region: (start: [Double], end: [Double])?) -> Double {
        var scalar = 1.0
        for (i, v) in location.enumerated() {
            let p = peak[i]
            if p == 0 || v == p { continue }
            let low = region?.start[i] ?? min(p, 0), high = region?.end[i] ?? max(p, 0)
            if region != nil, low > p || p > high || (low < 0 && high > 0) { continue }
            if v <= low || v >= high { return 0 }
            scalar *= v < p ? (v - low) / (p - low) : (v - high) / (p - high)
        }
        return scalar
    }

    /// Nil means every point.
    private func packedPoints(_ p: inout Int, _ limit: Int, _ points: Int) throws -> [Int]? {
        func byte() throws -> Int { try otRequire(p < limit, "gvar points"); defer { p += 1 }; return Int(r.bytes[p]) }
        var count = try byte()
        if count & 0x80 != 0 { count = (count & 0x7F) << 8 | (try byte()) }
        if count == 0 { return nil }
        try otRequire(count <= points, "gvar point count")
        var numbers: [Int] = [], n = 0
        while numbers.count < count {
            let control = try byte()
            for _ in 0...(control & 0x7F) {
                n += control & 0x80 != 0 ? (try byte()) << 8 | (try byte()) : try byte()
                try otRequire(n < points && numbers.count < count, "gvar point number")
                numbers.append(n)
            }
        }
        return numbers
    }

    private func packedDeltas(_ p: inout Int, _ limit: Int, _ count: Int) throws -> [Double] {
        var deltas: [Double] = []
        deltas.reserveCapacity(count)
        while deltas.count < count {
            try otRequire(p < limit, "gvar deltas")
            let control = Int(r.bytes[p]); p += 1
            let run = (control & 0x3F) + 1, size = [1, 2, 0, 4][control >> 6]
            try otRequire(deltas.count + run <= count && p + run * size <= limit, "gvar delta run")
            for _ in 0..<run {
                switch size {
                case 0: deltas.append(0)
                case 1: deltas.append(Double(Int8(bitPattern: r.bytes[p])))
                case 2: deltas.append(Double(try r.i16(p)))
                default: deltas.append(Double(Int32(truncatingIfNeeded: try r.u32(p))))
                }
                p += size
            }
        }
        return deltas
    }

    /// Deltas of the untouched points of one contour, from the touched ones around them.
    private static func interpolate(_ deltas: inout [Double?], _ original: [Double], _ contour: ClosedRange<Int>) {
        let touched = contour.filter { deltas[$0] != nil }
        guard !touched.isEmpty, touched.count < contour.count else { return }
        for (k, a) in touched.enumerated() {
            let b = touched[(k + 1) % touched.count]
            var x1 = original[a], x2 = original[b], d1 = deltas[a]!, d2 = deltas[b]!
            if x1 > x2 { swap(&x1, &x2); swap(&d1, &d2) }
            var i = a == contour.upperBound ? contour.lowerBound : a + 1
            while i != b {
                let x = original[i]
                deltas[i] = if x1 == x2 { d1 == d2 ? d1 : 0 }
                    else if x <= x1 { d1 }
                    else if x >= x2 { d2 }
                    else { d1 + (x - x1) * (d2 - d1) / (x2 - x1) }
                i = i == contour.upperBound ? contour.lowerBound : i + 1
            }
        }
    }
}
