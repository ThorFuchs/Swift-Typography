// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// CT-T01C: extracted math-neutral hhea/hmtx/OS/2 logic from
// Swift-Math-Engine@47fdc46db1fa1d6e52382c0d00e4e15fa4801d01,
// Sources/SwiftMathFontData/OpenTypeFontData.swift (blob 5062ded0ea764d5452a8bb286cfe2d2fd51ccab0).
// The MATH-table decoder, scaling policies, and mathematical layouts remain upstream.
import Foundation

/// A verified-by-caller, static-face raw metric/cmap snapshot. Parsing is not admission.
package struct StaticTextFontData: Sendable {
    package let sfnt: OpenTypeSFNT
    package let ascender, descender, lineGap: Int
    package let xHeight: Int?
    package let weight: Int
    package let italic, oblique: Bool
    /// Feature tags listed in the GSUB and GPOS FeatureLists (any script/language).
    package let layoutFeatureTags: Set<String>
    private let cmap: OpenTypeCmap
    private let horizontal: OpenTypeCheckedReader
    private let metricCount: Int

    package init(bytes: [UInt8]) throws {
        let sfnt = try OpenTypeSFNT(bytes: bytes)
        guard ["CFF", "glyf"].contains(sfnt.outlineFormat) else {
            throw OpenTypeDecodeFailure.unsupported("static CFF or TrueType outlines required")
        }
        let hhea = OpenTypeCheckedReader(bytes: try sfnt.table("hhea"))
        try hhea.span(0, 36)
        try otRequire(try hhea.u32(0) == 0x00010000, "hhea version")
        let count = try hhea.u16(34)
        try otRequire(count > 0 && count <= sfnt.glyphCount, "hhea numberOfHMetrics")
        let hmtx = OpenTypeCheckedReader(bytes: try sfnt.table("hmtx"))
        try hmtx.span(0, otAdd(otMultiply(count, 4), otMultiply(sfnt.glyphCount - count, 2)))
        let os2 = OpenTypeCheckedReader(bytes: try sfnt.table("OS/2"))
        try os2.span(0, 64)
        let version = try os2.u16(0)
        try otRequire((0...5).contains(version), "OS/2 version")
        let w = try os2.u16(4)
        try otRequire((1...1000).contains(w), "OS/2 weight")
        let flags = try os2.u16(62)
        let italic = flags & 1 != 0
        let oblique = version >= 4 && flags & (1 << 9) != 0
        try otRequire(!(italic && oblique), "conflicting OS/2 slope")
        let map = try OpenTypeCmap(bytes: sfnt.table("cmap"), glyphCount: sfnt.glyphCount)
        self.sfnt = sfnt
        ascender = try hhea.i16(4); descender = try hhea.i16(6); lineGap = try hhea.i16(8)
        xHeight = version >= 2 ? try os2.i16(86) : nil
        weight = w; self.italic = italic; self.oblique = oblique
        cmap = map; horizontal = hmtx; metricCount = count
        var tags = Set<String>()
        for tag in ["GSUB", "GPOS"] where sfnt.tables.contains(where: { $0.tag == tag && $0.length > 0 }) {
            tags.formUnion(try Self.featureTags(OpenTypeCheckedReader(bytes: try sfnt.table(tag))))
        }
        layoutFeatureTags = tags
    }

    /// GSUB/GPOS header → FeatureList → FeatureRecord tags. Bounded and checked.
    private static func featureTags(_ r: OpenTypeCheckedReader) throws -> Set<String> {
        try r.span(0, 10)
        let major = try r.u16(0)
        try otRequire(major == 1, "layout table version")
        let list = try r.u16(6)
        guard list > 0 else { return [] }
        let count = try r.u16(list)
        try otRequire(count <= 4096, "feature count")
        try r.span(list + 2, try otMultiply(count, 6))
        var tags = Set<String>()
        for i in 0..<count {
            let p = list + 2 + i * 6
            let raw = r.bytes[p..<(p + 4)]
            try otRequire(raw.allSatisfy { (0x20...0x7E).contains($0) }, "feature tag")
            tags.insert(String(decoding: raw, as: UTF8.self))
        }
        return tags
    }

    package func glyph(for scalar: UInt32) throws -> UInt16 { try cmap.glyph(for: scalar) }

    /// hmtx reuses its final advance for glyphs without their own long metric.
    package func advance(for glyph: UInt16) throws -> Int {
        let g = Int(glyph)
        guard g > 0, g < sfnt.glyphCount else { throw OpenTypeDecodeFailure.missing("invalid glyph ID") }
        return try horizontal.u16(min(g, metricCount - 1) * 4)
    }
}
