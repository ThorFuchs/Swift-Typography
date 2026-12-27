// SPDX-License-Identifier: Apache-2.0
// No packed face has a COLR version 0 table any more. This one is Blobmoji 2 with such a table
// in place of its own; glyphs, palette and shaping are untouched. Integration/ProfileClient
// checks version 0 on a real font, OpenMoji in Swift-Fonts 0.3.2.
import Foundation
import Testing
@testable import Typography
import TypographyDigest
import TypographyOpenTypeCore

enum ColorLayerFixture {
    /// Base glyph and its layers: glyph and palette entry, bottom first.
    static let records: [(UInt16, [(UInt16, UInt16)])] = [
        (620, [(7214, 1)]),                                      // 👍🏽
        (2028, [(9455, 5), (9456, 1), (10422, 0), (10423, 0xFFFF)]),  // 😀
        (4101, [(16977, 0), (17443, 5)]),                        // 🇩🇪
    ]

    static func face() throws -> OutlineFace {
        let original = try FaceResolver.bundled().selectFace(FaceRequest(.familyID("blobmoji-2"), size: 12, resourceKind: .emoji)).face.raw.sfnt
        func be(_ value: Int, _ size: Int) -> [UInt8] { (0..<size).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        let layers = records.flatMap(\.1), layerStart = 14 + 6 * records.count
        var table = be(0, 2) + be(records.count, 2) + be(14, 4) + be(layerStart, 4) + be(layers.count, 2), first = 0
        for (glyph, own) in records {
            table += be(Int(glyph), 2) + be(first, 2) + be(own.count, 2)
            first += own.count
        }
        for (glyph, entry) in layers { table += be(Int(glyph), 2) + be(Int(entry), 2) }
        table += try [UInt8](repeating: 0, count: original.table("COLR").count - table.count)
        let bytes = Data(try #require(original.fileBytes(replacing: "COLR", with: table)))
        return try OutlineFace(bytes: bytes, identity: .init(sha256: Digest.hex(Digest.sha256(bytes))))
    }
}
