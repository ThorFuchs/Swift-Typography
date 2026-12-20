// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// CT-T01B staged transfer from ThorFuchs/Swift-Math-Engine@47fdc46db1fa1d6e52382c0d00e4e15fa4801d01
// Sources/SwiftMathFontData/OpenTypeCheckedReader.swift
// Upstream Git blob 2233a84c1f1b441f7158cb332dac81cac3eba366; original project code, Apache-2.0.
// C16 production-owned transfer of reviewed P15 source; no Research target dependency.
// Original: 6f91b574a6e963d6d570ea3d0a3454f7c95066ef:Research/Performance/P15/OpenTypeMath/Prototype/Sources/OpenTypeMathPrototype/CheckedReader.swift
// Original SHA256: 6fca06c2f2ffdd5463d6772fe05d59d6dea471efea27b76348415e9ae34dce43
import Foundation

package enum OpenTypeDecodeFailure: Error, Equatable, CustomStringConvertible {
    case missing(String), unsupported(String), invalid(String), budget(String)
    package var description: String {
        switch self {
        case .missing(let s): "missing: \(s)"
        case .unsupported(let s): "unsupported: \(s)"
        case .invalid(let s): "invalid: \(s)"
        case .budget(let s): "budget: \(s)"
        }
    }
}
func otRequire(_ condition: Bool, _ message: String) throws {
    guard condition else { throw OpenTypeDecodeFailure.invalid(message) }
}
func otAdd(_ a: Int, _ b: Int) throws -> Int {
    let (v, overflow) = a.addingReportingOverflow(b)
    try otRequire(!overflow && a >= 0 && b >= 0, "offset addition")
    return v
}
func otMultiply(_ a: Int, _ b: Int) throws -> Int {
    let (v, overflow) = a.multipliedReportingOverflow(by: b)
    try otRequire(!overflow && a >= 0 && b >= 0, "count multiplication")
    return v
}
package struct OpenTypeDecodeLimits: Sendable {
    package static let maximumFontBytes = 16 * 1024 * 1024
    package let entries: Int
    package init(entries: Int = 100_000) { self.entries = entries }
}
final class OpenTypeDecodeBudget {
    private var remaining: Int
    init(_ maximum: Int) throws {
        try otRequire((1...100_000).contains(maximum), "entry budget configuration")
        remaining = maximum
    }
    func consume(_ n: Int) throws {
        guard n >= 0 && n <= remaining else { throw OpenTypeDecodeFailure.budget("decoded entries") }
        remaining -= n
    }
}
struct OpenTypeCheckedReader {
    let bytes: [UInt8]
    func span(_ p: Int, _ count: Int) throws {
        try otRequire(p >= 0 && count >= 0 && p <= bytes.count && count <= bytes.count - p,
                    "table bounds at \(p), length \(count)")
    }
    func u16(_ p: Int) throws -> Int {
        try span(p, 2)
        return Int(bytes[p]) << 8 | Int(bytes[p + 1])
    }
    func i16(_ p: Int) throws -> Int {
        let n = try u16(p)
        return n >= 0x8000 ? n - 0x10000 : n
    }
    func u32(_ p: Int) throws -> Int {
        try span(p, 4)
        return Int(bytes[p]) << 24 | Int(bytes[p + 1]) << 16 | Int(bytes[p + 2]) << 8 | Int(bytes[p + 3])
    }
    func array(_ p: Int, count: Int, stride: Int, budget: OpenTypeDecodeBudget) throws {
        try span(p, otMultiply(count, stride)); try budget.consume(count)
    }
    /// A child offset that must be present: a null offset throws.
    func required(_ base: Int, field: Int, minimum: Int) throws -> Int {
        guard let p = try child(base, field: field, minimum: minimum) else {
            throw OpenTypeDecodeFailure.invalid("null required offset")
        }
        return p
    }
    func child(_ base: Int, field: Int, minimum: Int, required: Bool = true) throws -> Int? {
        let relative = try u16(otAdd(base, field))
        if relative == 0 {
            if required { throw OpenTypeDecodeFailure.invalid("null required offset") }
            return nil
        }
        try otRequire(relative >= minimum, "child inside parent records")
        let p = try otAdd(base, relative); try span(p, 2)
        return p
    }
}
package struct OpenTypeSFNTTable: Encodable, Sendable {
    package let tag: String
    package let offset, length: Int
    package let checksum: UInt32
}
/// Static single-face envelope. Full font conformance, checksum and outline validation are deferred.
/// No MATH-table requirement or math-specific byte budget. Not an admission authority.
package struct OpenTypeSFNT: Sendable {
    package let bytes: [UInt8]
    package let tables: [OpenTypeSFNTTable]
    package let unitsPerEm, glyphCount: Int
    package let outlineFormat: String
    package init(bytes: [UInt8]) throws {
        guard bytes.count <= OpenTypeDecodeLimits.maximumFontBytes else { throw OpenTypeDecodeFailure.budget("font bytes") }
        let r = OpenTypeCheckedReader(bytes: bytes), version = try r.u32(0)
        guard version == 0x4F54544F || version == 0x00010000 else {
            throw OpenTypeDecodeFailure.unsupported("only static single-face OTTO/TrueType; TTC/WOFF deferred")
        }
        let count = try r.u16(4)
        try otRequire((1...256).contains(count), "OpenTypeSFNT table count")
        let directoryEnd = try otAdd(12, otMultiply(count, 16)); try r.span(0, directoryEnd)
        var records: [OpenTypeSFNTTable] = [], previous = -1
        for i in 0..<count {
            let p = 12 + 16 * i, tag = try r.u32(p)
            try otRequire(tag > previous, "duplicate/unsorted OpenTypeSFNT tags"); previous = tag
            let offset = try r.u32(p + 8), length = try r.u32(p + 12)
            try otRequire(offset >= directoryEnd && offset % 4 == 0, "OpenTypeSFNT offset/alignment")
            try r.span(offset, length)
            let raw = Array(bytes[p..<(p + 4)])
            try otRequire(raw.allSatisfy { (32...126).contains($0) }, "OpenTypeSFNT tag encoding")
            records.append(.init(tag: String(decoding: raw, as: UTF8.self), offset: offset,
                                 length: length, checksum: UInt32(try r.u32(p + 4))))
        }
        let sorted = records.filter { $0.length > 0 }.sorted { $0.offset < $1.offset }
        for i in sorted.indices.dropFirst() {
            try otRequire(sorted[i - 1].offset + sorted[i - 1].length <= sorted[i].offset, "overlapping OpenTypeSFNT tables")
        }
        guard !records.contains(where: { $0.tag == "fvar" }) else { throw OpenTypeDecodeFailure.unsupported("variable instances") }
        guard let head = records.first(where: { $0.tag == "head" }), head.length >= 54,
              let maxp = records.first(where: { $0.tag == "maxp" }), maxp.length >= 6 else {
            throw OpenTypeDecodeFailure.invalid("missing/short head/maxp")
        }
        let headVersion = try r.u32(head.offset), magic = try r.u32(head.offset + 12)
        try otRequire(headVersion == 0x00010000 && magic == 0x5F0F3CF5, "head version/magic")
        let upem = try r.u16(head.offset + 18), glyphs = try r.u16(maxp.offset + 4)
        try otRequire((16...16384).contains(upem) && glyphs > 0, "upem/glyph count")
        self.bytes = bytes; tables = records; unitsPerEm = upem; glyphCount = glyphs
        outlineFormat = records.contains(where: { $0.tag == "CFF " }) ? "CFF" :
            records.contains(where: { $0.tag == "CFF2" }) ? "CFF2" :
            records.contains(where: { $0.tag == "glyf" }) ? "glyf" : "missingOutlineTable"
    }
    package func table(_ tag: String) throws -> [UInt8] {
        guard let t = tables.first(where: { $0.tag == tag }) else { throw OpenTypeDecodeFailure.missing(tag) }
        return Array(bytes[t.offset..<(t.offset + t.length)])
    }
}
