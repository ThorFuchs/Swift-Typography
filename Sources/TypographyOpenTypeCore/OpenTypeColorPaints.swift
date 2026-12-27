// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// Bounded reader for COLR version 1 paint graphs at the face's default location. Shared
// subgraphs are expanded into a tree; nothing is approximated or painted here.
import Foundation

package indirect enum OpenTypePaint: Hashable, Sendable {
    package struct Color: Hashable, Sendable {
        /// Nil for palette index 0xFFFF, the text foreground colour.
        package let entry: OpenTypeColorLayers.Color?
        package let alpha: Double
        package init(entry: OpenTypeColorLayers.Color?, alpha: Double) { self.entry = entry; self.alpha = alpha }
    }
    package struct Stop: Hashable, Sendable {
        package let offset: Double
        package let color: Color
    }
    package enum Extend: Int, Sendable { case pad, `repeat`, reflect }
    /// `x' = xx·x + xy·y + dx`, `y' = yx·x + yy·y + dy`.
    package struct Matrix: Hashable, Sendable {
        package let xx, yx, xy, yy, dx, dy: Double
    }

    case layers([OpenTypePaint])
    case solid(Color)
    /// The points as stored: p0, p1 and the rotation point p2.
    case linear(x0: Double, y0: Double, x1: Double, y1: Double, x2: Double, y2: Double, [Stop], Extend)
    case radial(x0: Double, y0: Double, r0: Double, x1: Double, y1: Double, r1: Double, [Stop], Extend)
    /// Degrees, counter-clockwise from the positive x axis.
    case sweep(x: Double, y: Double, start: Double, end: Double, [Stop], Extend)
    case glyph(UInt16, OpenTypePaint)
    case transform(Matrix, OpenTypePaint)
    /// `mode` is the stored CompositeMode, 0...27.
    case composite(source: OpenTypePaint, mode: Int, backdrop: OpenTypePaint)
    case clipBox(OpenTypeColorPaints.Box, OpenTypePaint)
}

package struct OpenTypeColorPaints: Sendable {
    package struct Box: Hashable, Sendable {
        package let xMin, yMin, xMax, yMax: Double
    }
    /// The deepest graph in the catalogue has 9 levels, the largest 6665 nodes.
    package static let maximumDepth = 64
    package static let maximumNodes = 65_536

    /// Version 0 records of the same table, for glyphs without a paint graph.
    package let versionZero: OpenTypeColorLayers
    /// The table varies its paints. They are read at the default location.
    package let isVariable: Bool

    private let r: OpenTypeCheckedReader
    private let glyphCount: Int
    private let baseList, baseCount, layerList, layerCount, clipList, clipCount: Int

    /// Throws `unsupported` for a version above 1.
    package init(colr bytes: [UInt8], cpal: [UInt8], glyphCount: Int) throws {
        versionZero = try OpenTypeColorLayers(colr: bytes, cpal: cpal, glyphCount: glyphCount, versionOneRecords: true)
        r = OpenTypeCheckedReader(bytes: bytes)
        self.glyphCount = glyphCount
        guard try r.u16(0) == 1 else {
            isVariable = false
            baseList = 0; baseCount = 0; layerList = 0; layerCount = 0; clipList = 0; clipCount = 0
            return
        }
        try r.span(0, 34)
        baseList = try r.u32(14); layerList = try r.u32(18); clipList = try r.u32(22)
        isVariable = try r.u32(30) != 0
        baseCount = baseList == 0 ? 0 : try r.u32(baseList)
        layerCount = layerList == 0 ? 0 : try r.u32(layerList)
        try r.span(baseList, otAdd(4, otMultiply(baseCount, 6)))
        try r.span(layerList, otAdd(4, otMultiply(layerCount, 4)))
        if clipList == 0 { clipCount = 0 } else {
            try otRequire(try r.u8(clipList) == 1, "COLR clip list format")
            clipCount = try r.u32(clipList + 1)
            try r.span(clipList, otAdd(5, otMultiply(clipCount, 7)))
        }
        var previous = -1
        for i in 0..<baseCount {
            let glyph = try r.u16(baseList + 4 + 6 * i)
            try otRequire(glyph > previous, "COLR paint record order")
            previous = glyph
        }
        previous = -1
        for i in 0..<clipCount {
            let p = clipList + 5 + 7 * i, first = try r.u16(p), last = try r.u16(p + 2)
            try otRequire(first > previous && last >= first, "COLR clip order")
            previous = last
        }
    }

    /// The paint graph of `glyph` without its own clip box; nil when it has none.
    package func paint(of glyph: UInt16) throws -> OpenTypePaint? {
        guard let start = try graph(of: Int(glyph)) else { return nil }
        var walk = Walk()
        walk.glyphs.insert(Int(glyph))
        return try paint(at: start, depth: 0, &walk)
    }

    /// The clip box of `glyph`; paint outside it is not drawn.
    package func clipBox(of glyph: UInt16) throws -> Box? {
        var low = 0, high = clipCount
        while low < high {
            let middle = (low + high) / 2
            if try r.u16(clipList + 5 + 7 * middle + 2) < Int(glyph) { low = middle + 1 } else { high = middle }
        }
        let p = clipList + 5 + 7 * low
        guard low < clipCount, try r.u16(p) <= Int(glyph) else { return nil }
        let box = try otAdd(clipList, r.u24(p + 4)), format = try r.u8(box)
        try otRequire(format == 1 || format == 2, "COLR clip box format")
        let result = Box(xMin: Double(try r.i16(box + 1)), yMin: Double(try r.i16(box + 3)),
                         xMax: Double(try r.i16(box + 5)), yMax: Double(try r.i16(box + 7)))
        try otRequire(result.xMin <= result.xMax && result.yMin <= result.yMax, "COLR clip box")
        return result
    }

    private func graph(of glyph: Int) throws -> Int? {
        var low = 0, high = baseCount
        while low < high {
            let middle = (low + high) / 2
            if try r.u16(baseList + 4 + 6 * middle) < glyph { low = middle + 1 } else { high = middle }
        }
        let p = baseList + 4 + 6 * low
        guard low < baseCount, try r.u16(p) == glyph else { return nil }
        return try otAdd(baseList, r.u32(p + 2))
    }

    private struct Walk {
        var nodes = 0
        /// Glyphs whose graphs enclose the current node.
        var glyphs = Set<Int>()
    }

    private func paint(at p: Int, depth: Int, _ walk: inout Walk) throws -> OpenTypePaint {
        walk.nodes += 1
        guard depth <= Self.maximumDepth, walk.nodes <= Self.maximumNodes else { throw OpenTypeDecodeFailure.budget("COLR paint graph") }
        func child(_ field: Int) throws -> OpenTypePaint {
            let offset = try r.u24(p + field)
            try otRequire(offset > 0, "null COLR paint offset")
            return try paint(at: otAdd(p, offset), depth: depth + 1, &walk)
        }
        func word(_ field: Int) throws -> Double { Double(try r.i16(p + field)) }
        func ratio(_ field: Int) throws -> Double { Double(try r.i16(p + field)) / 16384 }
        func about(_ field: Int, _ m: OpenTypePaint.Matrix) throws -> OpenTypePaint.Matrix {
            let x = try word(field), y = try word(field + 2)
            return .init(xx: m.xx, yx: m.yx, xy: m.xy, yy: m.yy,
                         dx: x - m.xx * x - m.xy * y, dy: y - m.yx * x - m.yy * y)
        }
        // A variable format is its static neighbour with a variation index behind the fields.
        let format = try r.u8(p)
        switch format {
        case 1:
            let count = try r.u8(p + 1), first = try r.u32(p + 2)
            try otRequire(first <= layerCount && count <= layerCount - first, "COLR layer list range")
            return .layers(try (first..<(first + count)).map { i in
                try paint(at: otAdd(layerList, r.u32(layerList + 4 + 4 * i)), depth: depth + 1, &walk)
            })
        case 2, 3:
            return .solid(try color(entry: p + 1))
        case 4...5:
            let (stops, extend) = try colorLine(p, variable: format == 5)
            return .linear(x0: try word(4), y0: try word(6), x1: try word(8), y1: try word(10), x2: try word(12), y2: try word(14), stops, extend)
        case 6...7:
            let (stops, extend) = try colorLine(p, variable: format == 7)
            return .radial(x0: try word(4), y0: try word(6), r0: Double(try r.u16(p + 8)),
                           x1: try word(10), y1: try word(12), r1: Double(try r.u16(p + 14)), stops, extend)
        case 8...9:
            let (stops, extend) = try colorLine(p, variable: format == 9)
            // Sweep angles are stored minus 180 degrees.
            return .sweep(x: try word(4), y: try word(6), start: (try ratio(8) + 1) * 180, end: (try ratio(10) + 1) * 180, stops, extend)
        case 10:
            let id = try r.u16(p + 4)
            try otRequire(id < glyphCount, "COLR paint glyph")
            return .glyph(UInt16(id), try child(1))
        case 11:
            let id = try r.u16(p + 1)
            guard walk.glyphs.insert(id).inserted else { throw OpenTypeDecodeFailure.invalid("COLR paint cycle") }
            defer { walk.glyphs.remove(id) }
            guard id < glyphCount, let start = try graph(of: id) else { throw OpenTypeDecodeFailure.invalid("COLR glyph reference") }
            let inner = try paint(at: start, depth: depth + 1, &walk)
            return try clipBox(of: UInt16(id)).map { .clipBox($0, inner) } ?? inner
        case 12, 13:
            let m = try otAdd(p, r.u24(p + 4))
            func fixed(_ i: Int) throws -> Double { Double(Int32(truncatingIfNeeded: try r.u32(m + 4 * i))) / 65536 }
            return .transform(.init(xx: try fixed(0), yx: try fixed(1), xy: try fixed(2), yy: try fixed(3), dx: try fixed(4), dy: try fixed(5)), try child(1))
        case 14, 15:
            return .transform(.init(xx: 1, yx: 0, xy: 0, yy: 1, dx: try word(4), dy: try word(6)), try child(1))
        case 16...23:
            let uniform = format >= 20, x = try ratio(4), y = uniform ? x : try ratio(6)
            let m = OpenTypePaint.Matrix(xx: x, yx: 0, xy: 0, yy: y, dx: 0, dy: 0)
            return .transform((format - 16) % 4 >= 2 ? try about(uniform ? 6 : 8, m) : m, try child(1))
        case 24...27:
            let angle = try ratio(4) * .pi, s = sin(angle), c = cos(angle)
            let m = OpenTypePaint.Matrix(xx: c, yx: s, xy: -s, yy: c, dx: 0, dy: 0)
            return .transform(format >= 26 ? try about(6, m) : m, try child(1))
        case 28...31:
            let m = OpenTypePaint.Matrix(xx: 1, yx: tan(try ratio(6) * .pi), xy: -tan(try ratio(4) * .pi), yy: 1, dx: 0, dy: 0)
            return .transform(format >= 30 ? try about(8, m) : m, try child(1))
        case 32:
            let mode = try r.u8(p + 4)
            try otRequire(mode <= 27, "COLR composite mode")
            return .composite(source: try child(1), mode: mode, backdrop: try child(5))
        default:
            throw OpenTypeDecodeFailure.invalid("COLR paint format")
        }
    }

    private func color(entry p: Int) throws -> OpenTypePaint.Color {
        let index = try r.u16(p), alpha = Double(try r.i16(p + 2)) / 16384
        try otRequire(index == 0xFFFF || index < versionZero.palette.count, "COLR palette index")
        return .init(entry: index == 0xFFFF ? nil : versionZero.palette[index], alpha: min(max(alpha, 0), 1))
    }

    private func colorLine(_ paint: Int, variable: Bool) throws -> ([OpenTypePaint.Stop], OpenTypePaint.Extend) {
        let offset = try r.u24(paint + 1)
        try otRequire(offset > 0, "null COLR colour line")
        let p = try otAdd(paint, offset), count = try r.u16(p + 1), size = variable ? 10 : 6
        guard let extend = OpenTypePaint.Extend(rawValue: try r.u8(p)), count > 0 else {
            throw OpenTypeDecodeFailure.invalid("COLR colour line")
        }
        try r.span(p + 3, otMultiply(count, size))
        let stops = try (0..<count).map { i in
            let s = p + 3 + size * i
            return OpenTypePaint.Stop(offset: Double(try r.i16(s)) / 16384, color: try color(entry: s + 2))
        }
        // Stops may be stored in any order; equal offsets keep theirs.
        let order = stops.indices.sorted { (stops[$0].offset, $0) < (stops[$1].offset, $1) }
        return (order.map { stops[$0] }, extend)
    }
}
