// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// CT-T01B staged transfer from ThorFuchs/Swift-Math-Engine@47fdc46db1fa1d6e52382c0d00e4e15fa4801d01
// Tests/SwiftMathFontDataTests/OpenTypeCmapAndUnitsTests.swift
// Upstream Git blob 21c7eb322d86656fc8316686bae49f0297717308; original project code, Apache-2.0.
import Testing
@testable import TypographyOpenTypeCore

private func otWords(_ values: [Int]) -> [UInt8] {
    values.flatMap { [UInt8(($0 & 0xffff) >> 8), UInt8($0 & 255)] }
}
private func otLongs(_ values: [Int]) -> [UInt8] {
    values.flatMap { [UInt8(($0 >> 24) & 255), UInt8(($0 >> 16) & 255), UInt8(($0 >> 8) & 255), UInt8($0 & 255)] }
}
private func otCmap12(_ groups: [Int]) -> [UInt8] {
    // One Windows full-Unicode subtable at12; length16+12*groupCount.
    otWords([0,1,3,10]) + otLongs([12]) + otWords([12,0]) +
        otLongs([16 + groups.count * 4,0,groups.count / 3]) + otLongs(groups)
}
private func otCmap4(rangeOffset: Int = 0, delta: Int = -58, extraGlyph: Int? = nil) -> [UInt8] {
    // Two segments: A and required FFFF end marker. A maps to7 by signed delta,
    // or to5+2 using a glyph-array word at32 (rangeOffset4 from position28).
    let table = [4,extraGlyph == nil ? 32 : 34,0,4,4,1,0,65,65535,0,65,65535,delta,1,rangeOffset,0]
    return otWords([0,1,3,1]) + otLongs([12]) + otWords(table + (extraGlyph.map { [$0] } ?? []))
}

@Test func openTypeCmap12UsesActualSupplementaryScalarsAndRejectsMissingGlyphs() throws {
    let map = try OpenTypeCmap(bytes:otCmap12([65,67,4,0x210e,0x210e,20,0x1d434,0x1d435,10]),glyphCount:64,limits:.init())
    #expect(try map.glyph(for:65) == 4)
    #expect(try map.glyph(for:67) == 6)
    #expect(try map.glyph(for:0x210e) == 20)
    #expect(try map.glyph(for:0x1d435) == 11)
    #expect(throws:OpenTypeDecodeFailure.missing("Unicode scalar in selected font")) { _ = try map.glyph(for:68) }
    #expect(throws:OpenTypeDecodeFailure.unsupported("non-Unicode scalar")) { _ = try map.glyph(for:0xd800) }
}
@Test func openTypeCmap12RangesBudgetAndEveryTruncatedPrefixFailClosed() throws {
    let bytes = otCmap12([65,67,4])
    for count in 0..<bytes.count {
        #expect(throws:(any Error).self) { _ = try OpenTypeCmap(bytes:Array(bytes.prefix(count)),glyphCount:64,limits:.init()) }
    }
    for bad in [[67,65,4], [65,67,63], [0xd800,0xd800,3], [65,65,2,65,65,3]] {
        #expect(throws:(any Error).self) { _ = try OpenTypeCmap(bytes:otCmap12(bad),glyphCount:64,limits:.init()) }
    }
    #expect(throws:OpenTypeDecodeFailure.budget("decoded entries")) {
        _ = try OpenTypeCmap(bytes:bytes,glyphCount:64,limits:.init(entries:1))
    }
}
@Test func openTypeCmap4SignedDeltaAndRelativeGlyphArrayHaveNoReplacementFallback() throws {
    let delta = try OpenTypeCmap(bytes:otCmap4(),glyphCount:64,limits:.init())
    let array = try OpenTypeCmap(bytes:otCmap4(rangeOffset:4,delta:2,extraGlyph:5),glyphCount:64,limits:.init())
    #expect(try delta.glyph(for:65) == 7)
    #expect(try array.glyph(for:65) == 7)
    #expect(throws:(any Error).self) { _ = try delta.glyph(for:0xffff) }
    #expect(throws:(any Error).self) { _ = try delta.glyph(for:0x1d434) }
    let missing = try OpenTypeCmap(bytes:otCmap4(rangeOffset:4,delta:2,extraGlyph:0),glyphCount:64,limits:.init())
    #expect(throws:(any Error).self) { _ = try missing.glyph(for:65) }
}
@Test func openTypeCmap4HeaderAliasAndEscapedRangesAreRejectedBeforeLookup() {
    for offset in [2,3,8,65534] {
        #expect(throws:(any Error).self) {
            _ = try OpenTypeCmap(bytes:otCmap4(rangeOffset:offset,delta:2,extraGlyph:5),glyphCount:64,limits:.init())
        }
    }
}

@Test func staticSFNTEnvelopeDoesNotRequireMathTable() throws {
    var bytes = [UInt8](repeating: 0, count: 106)
    func put16(_ n: Int, _ p: Int, _ b: inout [UInt8]) {
        b[p] = UInt8((n >> 8) & 255)
        b[p+1] = UInt8(n & 255)
    }
    func put32(_ n: Int, _ p: Int, _ b: inout [UInt8]) {
        put16((n >> 16) & 0xffff, p, &b)
        put16(n & 0xffff, p+2, &b)
    }
    put32(0x4f54544f, 0, &bytes); put16(2, 4, &bytes)
    put32(0x68656164, 12, &bytes); put32(44, 20, &bytes); put32(54, 24, &bytes)
    put32(0x6d617870, 28, &bytes); put32(100, 36, &bytes); put32(6, 40, &bytes)
    put32(0x10000, 44, &bytes); put32(0x5f0f3cf5, 56, &bytes); put16(1000, 62, &bytes)
    put32(0x5000, 100, &bytes); put16(16, 104, &bytes)
    let font = try OpenTypeSFNT(bytes: bytes)
    #expect(font.unitsPerEm == 1000 && font.glyphCount == 16)
    #expect(font.tables.map(\.tag) == ["head", "maxp"])
    #expect(try font.table("head").count == 54)
    #expect(throws: OpenTypeDecodeFailure.missing("MATH")) { _ = try font.table("MATH") }
    for count in 0..<bytes.count {
        #expect(throws: (any Error).self) { _ = try OpenTypeSFNT(bytes: Array(bytes.prefix(count))) }
    }
    var overlap = bytes; put32(96, 36, &overlap)
    #expect(throws: OpenTypeDecodeFailure.invalid("overlapping OpenTypeSFNT tables")) { _ = try OpenTypeSFNT(bytes: overlap) }
    var duplicate = bytes; put32(0x68656164, 28, &duplicate)
    #expect(throws: OpenTypeDecodeFailure.invalid("duplicate/unsorted OpenTypeSFNT tags")) { _ = try OpenTypeSFNT(bytes: duplicate) }
    // The same face inside a one-face collection: header, offset table, then the face
    // with every table offset moved by the 16-byte header.
    var collection = [UInt8](repeating: 0, count: 16) + bytes
    put32(0x74746366, 0, &collection); put16(1, 4, &collection); put32(1, 8, &collection); put32(16, 12, &collection)
    put32(44 + 16, 16 + 20, &collection); put32(100 + 16, 16 + 36, &collection)
    let member = try OpenTypeSFNT(bytes: collection, faceIndex: 0)
    #expect(member.unitsPerEm == 1000 && member.glyphCount == 16 && member.tables.map(\.tag) == ["head", "maxp"])
    #expect(throws: OpenTypeDecodeFailure.invalid("collection face index")) { _ = try OpenTypeSFNT(bytes: collection, faceIndex: 1) }
    #expect(throws: OpenTypeDecodeFailure.invalid("face index of a single font")) { _ = try OpenTypeSFNT(bytes: bytes, faceIndex: 1) }
    var notAFont = bytes; put32(0x774f4646, 0, &notAFont)  // "wOFF"
    #expect(throws: OpenTypeDecodeFailure.unsupported("only OTTO/TrueType faces; WOFF deferred")) { _ = try OpenTypeSFNT(bytes: notAFont) }
}

@Test func cmapRejectsInvalidStandaloneGlyphCount() throws {
    let bytes = otCmap12([65, 65, 4])
    for count in [0, -1, 65_537] {
        #expect(throws: OpenTypeDecodeFailure.invalid("cmap glyph count")) {
            _ = try OpenTypeCmap(bytes: bytes, glyphCount: count)
        }
    }
}
