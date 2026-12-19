// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// CT-T01B staged transfer from ThorFuchs/Swift-Math-Engine@47fdc46db1fa1d6e52382c0d00e4e15fa4801d01
// Sources/SwiftMathFontData/OpenTypeFontData.swift
// Upstream Git blob 5062ded0ea764d5452a8bb286cfe2d2fd51ccab0; original project code, Apache-2.0.
// Transferred only the Unicode cmap implementation; the math-specific FontData stays upstream.
import Foundation

/// Single-font Unicode cmap lookup. Format12 is preferred to4; no system lookup,
/// shaping, replacement glyph or secondary-face fallback. Storage and requests bounded.
package struct OpenTypeCmap: Sendable {
    private let table: [UInt8]
    private let format: Int
    private let glyphCount: Int
    private let entries: Int

    package init(bytes: [UInt8], glyphCount: Int, limits: OpenTypeDecodeLimits = .init()) throws {
        guard bytes.count <= OpenTypeDecodeLimits.maximumFontBytes else { throw OpenTypeDecodeFailure.budget("cmap bytes") }
        try otRequire((1...65_536).contains(glyphCount), "cmap glyph count")
        let reader = OpenTypeCheckedReader(bytes: bytes)
        try otRequire(try reader.u16(0) == 0, "cmap version")
        let count = try reader.u16(2), budget = try OpenTypeDecodeBudget(limits.entries)
        try otRequire((1...256).contains(count), "cmap encoding count")
        try reader.array(4, count: count, stride: 8, budget: budget)
        var choices: [(rank: Int, offset: Int, format: Int)] = []
        for i in 0..<count {
            let p = 4 + 8 * i, platform = try reader.u16(p), encoding = try reader.u16(p + 2)
            let offset = try reader.u32(p + 4)
            try otRequire(offset >= 4 + 8 * count, "cmap subtable overlaps encoding records")
            let f = try reader.u16(offset)
            let unicode = platform == 0 || (platform == 3 && [1, 10].contains(encoding))
            guard unicode && [4, 12].contains(f) else { continue }
            let rank = (f == 12 ? 0 : 2) + (platform == 3 ? 0 : 1)
            choices.append((rank, offset, f))
        }
        guard let choice = choices.min(by: { ($0.rank, $0.offset) < ($1.rank, $1.offset) }) else {
            throw OpenTypeDecodeFailure.unsupported("Unicode cmap4/12 absent")
        }
        let length: Int
        if choice.format == 12 { length = try reader.u32(choice.offset + 4) }
        else { length = try reader.u16(choice.offset + 2) }
        try reader.span(choice.offset, length)
        let selected = Array(bytes[choice.offset..<(choice.offset + length)]), r = OpenTypeCheckedReader(bytes: selected)
        let n: Int
        if choice.format == 12 {
            try r.span(0, 16); try otRequire(try r.u16(2) == 0, "cmap12 reserved")
            n = try r.u32(12); try r.array(16, count: n, stride: 12, budget: budget)
            var previous = -1
            for i in 0..<n {
                let p = 16 + 12 * i, first = try r.u32(p), last = try r.u32(p + 4), glyph = try r.u32(p + 8)
                try otRequire(first > previous && first <= last && last <= 0x10ffff &&
                    !(first <= 0xdfff && last >= 0xd800), "cmap12 scalar range/order")
                try otRequire(glyph < glyphCount && last - first < glyphCount - glyph, "cmap12 glyph range")
                previous = last
            }
        } else {
            try r.span(0, 16)
            let segBytes = try r.u16(6); try otRequire(segBytes > 0 && segBytes % 2 == 0, "cmap4 segCount")
            n = segBytes / 2; try r.array(14, count: n, stride: 8, budget: budget)
            try r.span(0, 16 + 8 * n); try otRequire(try r.u16(14 + 2 * n) == 0, "cmap4 reserved")
            var previous = -1
            for i in 0..<n {
                let end = try r.u16(14 + 2 * i), start = try r.u16(16 + 2 * n + 2 * i)
                try otRequire(start > previous && start <= end, "cmap4 range/order")
                let offset = try r.u16(16 + 6 * n + 2 * i)
                if offset != 0 {
                    try otRequire(offset % 2 == 0, "cmap4 odd range offset")
                    let first = try otAdd(16 + 6 * n + 2 * i, offset)
                    try otRequire(first >= 16 + 8 * n, "cmap4 glyphs overlap segments")
                    try r.span(first, otMultiply(end - start + 1, 2))
                }
                previous = end
            }
            try otRequire(previous == 0xffff, "cmap4 sentinel")
        }
        table = selected; format = choice.format; self.glyphCount = glyphCount; entries = n
    }

    package func glyph(for scalar: UInt32) throws -> UInt16 {
        guard scalar <= 0x10ffff && !(0xd800...0xdfff).contains(scalar) else { throw OpenTypeDecodeFailure.unsupported("non-Unicode scalar") }
        let s = Int(scalar), r = OpenTypeCheckedReader(bytes: table)
        var low = 0, high = entries
        while low < high {
            let mid = low + (high - low) / 2
            let end: Int
            if format == 12 { end = try r.u32(20 + 12 * mid) }
            else { end = try r.u16(14 + 2 * mid) }
            if end < s { low = mid + 1 } else { high = mid }
        }
        guard low < entries else { throw OpenTypeDecodeFailure.missing("Unicode scalar in selected font") }
        let id: Int
        if format == 12 {
            let p = 16 + 12 * low, start = try r.u32(p)
            guard s >= start else { throw OpenTypeDecodeFailure.missing("Unicode scalar in selected font") }
            id = try r.u32(p + 8) + s - start
        } else {
            guard s <= 0xffff, s >= (try r.u16(16 + 2 * entries + 2 * low)) else {
                throw OpenTypeDecodeFailure.missing("Unicode scalar in selected font")
            }
            let delta = try r.i16(16 + 4 * entries + 2 * low), offsetPosition = 16 + 6 * entries + 2 * low
            let offset = try r.u16(offsetPosition)
            if offset == 0 { id = (s + delta) & 0xffff }
            else {
                let start = try r.u16(16 + 2 * entries + 2 * low)
                let raw = try r.u16(offsetPosition + offset + 2 * (s - start))
                id = raw == 0 ? 0 : (raw + delta) & 0xffff
            }
        }
        guard id > 0 && id < glyphCount else { throw OpenTypeDecodeFailure.missing("zero/out-of-range selected glyph") }
        return UInt16(id)
    }
}
