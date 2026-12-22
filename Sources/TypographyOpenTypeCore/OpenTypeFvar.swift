// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// Minimal, bounded `fvar` reader: axes and named instances, nothing else.
// Selecting and applying an instance is the engine's job; this only decodes.

/// One variation axis as the face declares it.
package struct OpenTypeVariationAxis: Hashable, Sendable {
    package let tag: String
    package let minimum, defaultValue, maximum: Double
    /// The axis name from the `name` table, when readable.
    package let name: String?
    /// The face asks user interfaces not to show this axis (`HIDDEN_AXIS`).
    package let isHidden: Bool
}

/// One `fvar` named instance: a coordinate for every axis, in axis order.
package struct OpenTypeNamedInstance: Hashable, Sendable {
    package let coordinates: [Double]
    package let subfamilyName: String?
    /// From the instance's own PostScript name ID, when the face records one.
    package let postScriptName: String?
}

package struct OpenTypeVariations: Hashable, Sendable {
    package let axes: [OpenTypeVariationAxis]
    package let instances: [OpenTypeNamedInstance]
    /// Value tags that `MVAR` varies (for example `xhgt`, `hasc`); empty without `MVAR`.
    package let variedMetricTags: Set<String>

    init(fvar bytes: [UInt8], mvar: [UInt8]?, names: OpenTypeNameTable) throws {
        let r = OpenTypeCheckedReader(bytes: bytes)
        try r.span(0, 16)
        try otRequire(try r.u16(0) == 1 && r.u16(2) == 0, "fvar version")
        let axesOffset = try r.u16(4), axisCount = try r.u16(8), axisSize = try r.u16(10)
        let instanceCount = try r.u16(12), instanceSize = try r.u16(14)
        try otRequire((1...64).contains(axisCount) && axisSize == 20, "fvar axes")
        try otRequire(instanceCount <= 512, "fvar instance count")
        let plain = try otAdd(4, otMultiply(axisCount, 4))
        try otRequire(instanceSize == plain || instanceSize == plain + 2, "fvar instance size")
        func fixed(_ p: Int) throws -> Double {
            let raw = try r.u32(p)
            return Double(raw >= 0x8000_0000 ? raw - 0x1_0000_0000 : raw) / 65536
        }
        try r.span(axesOffset, otMultiply(axisCount, axisSize))
        var axes: [OpenTypeVariationAxis] = [], tags = Set<String>()
        for i in 0..<axisCount {
            let p = axesOffset + i * axisSize
            let raw = r.bytes[p..<(p + 4)]
            try otRequire(raw.allSatisfy { (0x20...0x7E).contains($0) }, "fvar axis tag")
            let tag = String(decoding: raw, as: UTF8.self)
            let axis = OpenTypeVariationAxis(tag: tag, minimum: try fixed(p + 4), defaultValue: try fixed(p + 8),
                                             maximum: try fixed(p + 12), name: names.best([try r.u16(p + 18)]),
                                             isHidden: try r.u16(p + 16) & 0x0001 != 0)
            try otRequire(axis.minimum <= axis.defaultValue && axis.defaultValue <= axis.maximum, "fvar axis range")
            try otRequire(tags.insert(tag).inserted, "duplicate fvar axis")
            axes.append(axis)
        }
        let instancesOffset = try otAdd(axesOffset, otMultiply(axisCount, axisSize))
        try r.span(instancesOffset, otMultiply(instanceCount, instanceSize))
        var instances: [OpenTypeNamedInstance] = []
        for i in 0..<instanceCount {
            let p = instancesOffset + i * instanceSize
            let coordinates = try (0..<axisCount).map { try fixed(p + 4 + $0 * 4) }
            let psID = instanceSize == plain + 2 ? try r.u16(p + plain) : 0xFFFF
            instances.append(.init(coordinates: coordinates, subfamilyName: names.best([try r.u16(p)]),
                                   postScriptName: psID == 0xFFFF ? nil : names.best([psID])))
        }
        self.axes = axes
        self.instances = instances
        var varied = Set<String>()
        if let mvar {
            let m = OpenTypeCheckedReader(bytes: mvar)
            try m.span(0, 12)
            try otRequire(try m.u16(0) == 1, "MVAR version")
            let size = try m.u16(6), count = try m.u16(8)
            try otRequire(size >= 8 && count <= 256, "MVAR records")
            try m.span(12, otMultiply(count, size))
            for i in 0..<count {
                let raw = m.bytes[(12 + i * size)..<(16 + i * size)]
                try otRequire(raw.allSatisfy { (0x20...0x7E).contains($0) }, "MVAR tag")
                varied.insert(String(decoding: raw, as: UTF8.self))
            }
        }
        variedMetricTags = varied
    }
}
