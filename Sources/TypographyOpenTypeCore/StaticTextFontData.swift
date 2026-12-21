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
    /// OS/2 sCapHeight (version 2+); nil when absent or not positive.
    package let capHeight: Int?
    /// Best family / subfamily names from the name table (IDs 21→16→1 and 22→17→2).
    package let familyName: String?
    package let styleName: String?
    /// PostScript name (name ID 6), when recorded.
    package let postScriptName: String?
    package let weight: Int
    package let italic, oblique: Bool
    /// Feature tags listed in the GSUB and GPOS FeatureLists (any script/language).
    package let layoutFeatureTags: Set<String>
    /// `fvar` axes and named instances; nil for a static face.
    package let variations: OpenTypeVariations?
    private let cmap: OpenTypeCmap
    private let horizontal: OpenTypeCheckedReader
    private let metricCount: Int

    package init(bytes: [UInt8], faceIndex: Int = 0) throws {
        let sfnt = try OpenTypeSFNT(bytes: bytes, faceIndex: faceIndex)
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
        capHeight = version >= 2 ? try os2.i16(88) : nil
        let names = (try? OpenTypeNameTable(bytes: sfnt.table("name"))) ?? OpenTypeNameTable()
        familyName = names.best([21, 16, 1])
        styleName = names.best([22, 17, 2])
        postScriptName = names.best([6])
        weight = w; self.italic = italic; self.oblique = oblique
        cmap = map; horizontal = hmtx; metricCount = count
        var tags = Set<String>()
        for tag in ["GSUB", "GPOS"] where sfnt.tables.contains(where: { $0.tag == tag && $0.length > 0 }) {
            tags.formUnion(try Self.featureTags(OpenTypeCheckedReader(bytes: try sfnt.table(tag))))
        }
        layoutFeatureTags = tags
        variations = sfnt.tables.contains(where: { $0.tag == "fvar" })
            ? try OpenTypeVariations(fvar: try sfnt.table("fvar"),
                                     mvar: sfnt.tables.contains(where: { $0.tag == "MVAR" }) ? try sfnt.table("MVAR") : nil,
                                     names: names) : nil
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

/// Minimal `name` table reader: Windows Unicode BMP/full (3,1|10, en-US first) and
/// Mac Roman (1,0,0) ASCII records. Unreadable records are skipped, never guessed.
struct OpenTypeNameTable: Sendable {
    private var windows: [Int: String] = [:]
    private var windowsAny: [Int: String] = [:]
    private var mac: [Int: String] = [:]

    init() {}

    init(bytes: [UInt8]) throws {
        let r = OpenTypeCheckedReader(bytes: bytes)
        try r.span(0, 6)
        let count = try r.u16(2), storage = try r.u16(4)
        try r.span(6, otMultiply(count, 12))
        for i in 0..<count {
            let p = 6 + i * 12
            let platform = try r.u16(p), encoding = try r.u16(p + 2), language = try r.u16(p + 4)
            let id = try r.u16(p + 6), length = try r.u16(p + 8), offset = try r.u16(p + 10)
            let start = storage + offset
            guard start + length <= bytes.count else { continue }
            let raw = bytes[start..<(start + length)]
            if platform == 3, encoding == 1 || encoding == 10, length % 2 == 0 {
                var units: [UInt16] = []
                var j = raw.startIndex
                while j < raw.endIndex { units.append(UInt16(raw[j]) << 8 | UInt16(raw[j + 1])); j += 2 }
                guard let text = String(validating: units, as: UTF16.self), !text.isEmpty else { continue }
                if language == 0x409 { windows[id] = windows[id] ?? text }
                windowsAny[id] = windowsAny[id] ?? text
            } else if platform == 1, encoding == 0, language == 0, raw.allSatisfy({ $0 < 0x80 }) {
                if let text = String(validating: raw, as: UTF8.self), !text.isEmpty { mac[id] = mac[id] ?? text }
            }
        }
    }

    func best(_ ids: [Int]) -> String? {
        for id in ids { if let s = windows[id] ?? windowsAny[id] ?? mac[id] { return s } }
        return nil
    }
}
