// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// Bounded reader for what a GSUB or GPOS table lists: feature tags and the language
// systems of each script. It interprets no lookup.

package struct OpenTypeLayoutDirectory: Hashable, Sendable {
    /// Tags of the FeatureList, for any script and language.
    package let features: Set<String>
    /// Script tag → LangSys tags that script records besides its default.
    package let languageSystems: [String: Set<String>]

    package init() { features = []; languageSystems = [:] }

    package init(table bytes: [UInt8]) throws {
        let r = OpenTypeCheckedReader(bytes: bytes)
        try r.span(0, 10)
        try otRequire(try r.u16(0) == 1, "layout table version")
        features = Set(try Self.featureRecords(r).map(\.tag))
        var systems: [String: Set<String>] = [:]
        let scripts = try r.u16(4)
        if scripts > 0 {
            let count = try r.u16(scripts)
            try otRequire(count <= 512, "script count")
            try r.span(scripts + 2, otMultiply(count, 6))
            for i in 0..<count {
                let record = scripts + 2 + i * 6
                let script = try otAdd(scripts, r.u16(record + 4))
                let languages = try r.u16(script + 2)
                try otRequire(languages <= 1024, "language system count")
                try r.span(script + 4, otMultiply(languages, 6))
                systems[try Self.tag(r, record), default: []]
                    .formUnion(try (0..<languages).map { try Self.tag(r, script + 4 + $0 * 6) })
            }
        }
        languageSystems = systems
    }

    private static func tag(_ r: OpenTypeCheckedReader, _ p: Int) throws -> String {
        try r.span(p, 4)
        let raw = r.bytes[p..<(p + 4)]
        try otRequire(raw.allSatisfy { (0x20...0x7E).contains($0) }, "layout tag")
        return String(decoding: raw, as: UTF8.self)
    }

    private static func featureRecords(_ r: OpenTypeCheckedReader) throws -> [(tag: String, table: Int)] {
        let list = try r.u16(6)
        guard list > 0 else { return [] }
        let count = try r.u16(list)
        try otRequire(count <= 4096, "feature count")
        try r.span(list + 2, otMultiply(count, 6))
        return try (0..<count).map { i in
            let p = list + 2 + i * 6
            return (try tag(r, p), try otAdd(list, r.u16(p + 4)))
        }
    }

    /// `table` with the features `tags` emptied: their lookup counts are set to zero, so
    /// a shaper that applies them finds nothing to do. Length, offsets and every other
    /// feature stay as they are. Nil when that cannot be expressed exactly: a feature
    /// table shared with another tag, or feature variations, which could replace it.
    package static func emptying(_ tags: Set<String>, in table: [UInt8]) throws -> [UInt8]? {
        let r = OpenTypeCheckedReader(bytes: table)
        try r.span(0, 10)
        if try r.u16(2) >= 1, try r.u32(10) != 0 { return nil }
        let records = try featureRecords(r)
        let targets = Set(records.filter { tags.contains($0.tag) }.map(\.table))
        guard !records.contains(where: { !tags.contains($0.tag) && targets.contains($0.table) }) else { return nil }
        var out = table
        for p in targets {
            try r.span(p, 4)
            out[p + 2] = 0; out[p + 3] = 0
        }
        return out
    }
}

extension OpenTypeSFNT {
    /// The whole file with `replacement` in place of table `tag` (same length) and that
    /// table's directory checksum updated; nil when the length differs or the tag is absent.
    package func fileBytes(replacing tag: String, with replacement: [UInt8], faceIndex: Int = 0) -> [UInt8]? {
        guard let entry = tables.first(where: { $0.tag == tag }), entry.length == replacement.count else { return nil }
        let r = OpenTypeCheckedReader(bytes: bytes)
        guard let magic = try? r.u32(0),
              let start = magic == 0x74746366 ? try? r.u32(12 + 4 * faceIndex) : 0,
              let index = tables.firstIndex(where: { $0.tag == tag }) else { return nil }
        var out = bytes
        out.replaceSubrange(entry.offset..<(entry.offset + entry.length), with: replacement)
        var sum: UInt32 = 0
        for (i, byte) in replacement.enumerated() { sum &+= UInt32(byte) << UInt32(24 - 8 * (i % 4)) }
        for i in 0..<4 { out[start + 12 + 16 * index + 4 + i] = UInt8(truncatingIfNeeded: sum >> UInt32(24 - 8 * i)) }
        return out
    }
}
