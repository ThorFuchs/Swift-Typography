// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// Bounded reader for COLR version 0 layers and the first CPAL palette. COLR version 1
// paint graphs are read by OpenTypeColorPaints; nothing is approximated.

package struct OpenTypeColorLayers: Sendable {
    package struct Color: Hashable, Sendable {
        package let red, green, blue, alpha: UInt8
    }
    package struct Layer: Hashable, Sendable {
        package let glyph: UInt16
        /// Nil for palette index 0xFFFF, the text foreground colour.
        package let color: Color?
    }

    private let colr: OpenTypeCheckedReader
    private let baseCount, baseOffset, layerOffset, layerCount, glyphCount: Int
    /// First palette, sRGB, not premultiplied.
    let palette: [Color]

    /// `versionOneRecords` also accepts a version 1 table and reads its version 0 records.
    package init(colr bytes: [UInt8], cpal: [UInt8], glyphCount: Int, versionOneRecords: Bool = false) throws {
        let r = OpenTypeCheckedReader(bytes: bytes)
        try r.span(0, 14)
        let version = try r.u16(0)
        guard version == 0 || version == 1 && versionOneRecords else { throw OpenTypeDecodeFailure.unsupported("COLR version \(version)") }
        baseCount = try r.u16(2); baseOffset = try r.u32(4); layerOffset = try r.u32(8); layerCount = try r.u16(12)
        try r.span(baseOffset, otMultiply(baseCount, 6))
        try r.span(layerOffset, otMultiply(layerCount, 4))
        colr = r
        self.glyphCount = glyphCount
        var previous = -1
        for i in 0..<baseCount {
            let glyph = try r.u16(baseOffset + 6 * i)
            try otRequire(glyph > previous, "COLR base glyph order")
            previous = glyph
        }

        let c = OpenTypeCheckedReader(bytes: cpal)
        try c.span(0, 14)
        try otRequire(try c.u16(0) <= 1, "CPAL version")
        let entries = try c.u16(2), palettes = try c.u16(4), records = try c.u16(6), start = try c.u32(8)
        let first = try c.u16(12)
        try otRequire(palettes >= 1 && first + entries <= records, "CPAL palette")
        try c.span(start, otMultiply(records, 4))
        palette = (0..<entries).map { i in
            let p = start + 4 * (first + i)  // BGRA
            return Color(red: cpal[p + 2], green: cpal[p + 1], blue: cpal[p], alpha: cpal[p + 3])
        }
    }

    /// Layers of `glyph`, bottom first; nil when it has no colour record.
    package func layers(of glyph: UInt16) throws -> [Layer]? {
        var low = 0, high = baseCount
        while low < high {
            let middle = (low + high) / 2
            if try colr.u16(baseOffset + 6 * middle) < Int(glyph) { low = middle + 1 } else { high = middle }
        }
        guard low < baseCount, try colr.u16(baseOffset + 6 * low) == Int(glyph) else { return nil }
        let first = try colr.u16(baseOffset + 6 * low + 2), count = try colr.u16(baseOffset + 6 * low + 4)
        try otRequire(first + count <= layerCount, "COLR layer range")
        return try (first..<(first + count)).map { i in
            let id = try colr.u16(layerOffset + 4 * i), index = try colr.u16(layerOffset + 4 * i + 2)
            try otRequire(id > 0 && id < glyphCount, "COLR layer glyph")
            try otRequire(index == 0xFFFF || index < palette.count, "COLR palette index")
            return Layer(glyph: UInt16(id), color: index == 0xFFFF ? nil : palette[index])
        }
    }
}
