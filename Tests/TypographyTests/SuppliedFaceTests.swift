// SPDX-License-Identifier: Apache-2.0
// CT-T01K: exact font bytes supplied by a consumer. Exercised through `import Typography`
// only. The bytes come from Swift-Fonts runtime files; the same bytes resolved through
// the catalogue are the reference, so both paths must answer identically.
import Foundation
import Testing
import Fonts
import Typography
import TypographyDigest

private struct Pinned {
    let family: String
    let face: String
    let kind: FontResourceKind
    let bytes: Data
    let sha256: String
    let faceIndex: UInt32
    let postScriptName: String
}

private func pinned(_ family: String, _ face: String, kind: FontResourceKind = .text) throws -> Pinned {
    let catalog = try FontCatalog.bundled()
    guard case .runtime(let runtime, _) = catalog.lookup(.familyID(FontFamilyID(family))),
          let descriptor = runtime.face(FontFaceID("\(family)/\(face)")) else {
        throw FontCatalogError.faceNotInCatalog(FontFaceID("\(family)/\(face)"))
    }
    return Pinned(family: family, face: face, kind: kind, bytes: try catalog.verify(descriptor),
                  sha256: descriptor.sha256, faceIndex: descriptor.faceIndex, postScriptName: descriptor.postScriptName)
}

private func supplied(_ bytes: Data, _ sha: String, _ index: UInt32 = 0, name: String? = nil) -> SuppliedFaceError? {
    do { _ = try OutlineFace(bytes: bytes, identity: SuppliedFaceIdentity(sha256: sha, faceIndex: index, postScriptName: name)) }
    catch { return error }
    return nil
}

private func hex(_ data: Data) -> String {
    Digest.hex(Digest.sha256(data))
}

/// CFF and TrueType text faces plus the two math faces that Swift Math Engine also ships.
@Test(arguments: ["source-sans-3/regular", "cascadia-mono/regular", "stix-two-math/regular",
                  "ibm-plex-math/regular", "ibm-plex-sans-condensed/bold"])
func suppliedBytesAnswerLikeTheCatalogueFace(_ faceID: String) throws {
    let parts = faceID.split(separator: "/").map(String.init)
    let family = parts[0], face = parts[1]
    let kind: FontResourceKind = family.hasSuffix("-math") ? .math : .text
    let p = try pinned(family, face, kind: kind)
    let catalogue = try FaceResolver.bundled().outlineFace(.familyID(family), sha256: p.sha256, faceIndex: p.faceIndex,
                                                           resourceKind: kind)
    let own = try OutlineFace(bytes: p.bytes, identity: .init(sha256: p.sha256, faceIndex: p.faceIndex,
                                                               postScriptName: p.postScriptName))
    // Identity: the bytes, not a catalogue name.
    #expect(own.face.familyID == "sha256-" + p.sha256 && own.face.faceID == "sha256-\(p.sha256)/\(p.faceIndex)")
    #expect(own.face.query == .familyID("sha256-" + p.sha256) && own.face.canonicalSelector == nil)
    #expect(own.face.familyVersion == "supplied")
    #expect(own.face.sha256 == catalogue.face.sha256 && own.face.faceIndex == catalogue.face.faceIndex)
    #expect(own.face.postScriptName == catalogue.face.postScriptName && own.face.unitsPerEm == catalogue.face.unitsPerEm)
    #expect(own.face.weight == catalogue.face.weight && own.face.slope == catalogue.face.slope)
    #expect(own.face.variation.isEmpty && own.face.sizePoints == catalogue.face.sizePoints)
    #expect(own.metrics == catalogue.metrics && own.familyName == catalogue.familyName && own.styleName == catalogue.styleName)

    // Every Unicode mapping in the BMP and the math alphanumerics.
    var mapped = 0
    for scalar in (0x20...0xFFFF).compactMap(Unicode.Scalar.init) + (0x1D400...0x1D7FF).compactMap(Unicode.Scalar.init) {
        let id = own.glyphID(for: scalar)
        #expect(id == catalogue.glyphID(for: scalar))
        if id != nil { mapped += 1 }
    }
    #expect(mapped > 200)

    // Every glyph: physical advance, ink bounds and contour.
    let count = try glyphCount(p.bytes, faceIndex: Int(p.faceIndex))
    var glyphs = 0
    for start in stride(from: 1, to: count, by: 1024) {
        let ids = (start..<min(start + 1024, count)).map { UInt16($0) }
        let a = try own.outlines(glyphs: ids), b = try catalogue.outlines(glyphs: ids)
        #expect(a == b)
        glyphs += a.count
    }
    #expect(glyphs == count - 1)

    // Shaping positions, including kerning, are those of the catalogue face.
    let text = kind == .math ? "AVATAR x+1=2" : "AVATAR Wolf 0123"
    #expect(try own.shape(text, script: .latin) == catalogue.shape(text, script: .latin))
}

/// Raw glyph count from `maxp`, read independently of Typography.
private func glyphCount(_ data: Data, faceIndex: Int) throws -> Int {
    let b = [UInt8](data)
    func u16(_ p: Int) -> Int { Int(b[p]) << 8 | Int(b[p + 1]) }
    func u32(_ p: Int) -> Int { u16(p) << 16 | u16(p + 2) }
    let start = u32(0) == 0x74746366 ? u32(12 + 4 * faceIndex) : 0
    for i in 0..<u16(start + 4) where u32(start + 12 + 16 * i) == 0x6D617870 {
        return u16(u32(start + 12 + 16 * i + 8) + 4)
    }
    throw SuppliedFaceError.malformedFace("no maxp")
}

@Test func physicalAdvancesAreTheFontUnitsUnrounded() throws {
    // The face reports what hmtx stores; it never snaps to a logical metric table.
    let p = try pinned("stix-two-math", "regular", kind: .math)
    let face = try OutlineFace(bytes: p.bytes, identity: .init(sha256: p.sha256))
    let b = [UInt8](p.bytes)
    func u16(_ o: Int) -> Int { Int(b[o]) << 8 | Int(b[o + 1]) }
    func u32(_ o: Int) -> Int { u16(o) << 16 | u16(o + 2) }
    func table(_ tag: String) -> Int {
        let t = tag.utf8.reduce(0) { $0 << 8 | Int($1) }
        return (0..<u16(4)).map { 12 + 16 * $0 }.first { u32($0) == t }.map { u32($0 + 8) }!
    }
    let metrics = u16(table("hhea") + 34), hmtx = table("hmtx")
    for scalar in "AVATRx+=1∑∫".unicodeScalars {
        let id = try #require(face.glyphID(for: scalar))
        let raw = Int(id) < metrics ? u16(hmtx + 4 * Int(id)) : u16(hmtx + 4 * (metrics - 1))
        #expect(try face.outline(glyph: id).advance == Double(raw))
    }
}

@Test func suppliedBytesFailWithTypedReasonsAndNeverSubstitute() throws {
    let stix = try pinned("stix-two-math", "regular", kind: .math)
    let plex = try pinned("ibm-plex-math", "regular", kind: .math)

    #expect(supplied(stix.bytes, stix.sha256.uppercased()) == .invalidIdentity(stix.sha256.uppercased()))
    #expect(supplied(stix.bytes, String(stix.sha256.dropLast())) == .invalidIdentity(String(stix.sha256.dropLast())))
    #expect(supplied(Data(), stix.sha256) == .emptyBytes)

    // One flipped byte, a truncated file, and the other math face under STIX's pin.
    var flipped = stix.bytes
    flipped[flipped.startIndex + 4096] ^= 1
    #expect(supplied(flipped, stix.sha256) == .hashMismatch(expected: stix.sha256, actual: hex(flipped)))
    let truncated = stix.bytes.prefix(stix.bytes.count / 2)
    #expect(supplied(truncated, stix.sha256) == .hashMismatch(expected: stix.sha256, actual: hex(truncated)))
    #expect(supplied(plex.bytes, stix.sha256) == .hashMismatch(expected: stix.sha256, actual: plex.sha256))

    // Right bytes, wrong face index or name.
    #expect(supplied(stix.bytes, stix.sha256, 1) == .faceIndexOutOfRange(faceIndex: 1, faceCount: 1))
    #expect(supplied(stix.bytes, stix.sha256, name: plex.postScriptName) ==
            .postScriptNameMismatch(expected: plex.postScriptName, actual: stix.postScriptName))

    // Damaged bytes pinned by their own hash are still refused as fonts.
    if case .malformedFace = supplied(Data(truncated), hex(truncated)) {} else {
        Issue.record("truncated font accepted or misclassified")
    }
    var noTables = stix.bytes.prefix(12)
    noTables[noTables.startIndex + 5] = 0  // numTables 0
    if case .malformedFace = supplied(Data(noTables), hex(noTables)) {} else { Issue.record("empty directory accepted") }
    let garbage = Data((0..<256).map { UInt8($0) })
    #expect(supplied(garbage, hex(garbage)) == .malformedFace("not an OpenType font or collection"))
    let woff2 = Data("wOF2".utf8) + Data(count: 60)
    #expect(supplied(woff2, hex(woff2)) == .unsupportedFace("WOFF or WOFF2 container"))
}

@Test func variableFacesNeedTheCatalogueInstancePath() throws {
    let plexSans = try pinned("ibm-plex-sans", "regular")
    #expect(supplied(plexSans.bytes, plexSans.sha256) == .unsupportedFace("variable face"))
}

@Test func collectionFacesAreSelectedByIndexOnly() throws {
    let catalog = try FontCatalog.bundled()
    guard case .runtime(let han, _) = catalog.lookup(.familyID("adobe-source-han-sans")) else {
        Issue.record("Source Han Sans pack not linked")
        return
    }
    let file = try #require(han.faces.first { $0.path.hasSuffix("SourceHanSans-Bold.ttc") }).path
    let faces = han.faces.filter { $0.path == file }.sorted { $0.faceIndex < $1.faceIndex }
    #expect(faces.count > 2)
    let bytes = try catalog.verify(faces[0])
    for descriptor in [faces[0], faces[2]] {
        let own = try OutlineFace(bytes: bytes, identity: .init(sha256: descriptor.sha256, faceIndex: descriptor.faceIndex,
                                                                 postScriptName: descriptor.postScriptName))
        #expect(own.face.postScriptName == descriptor.postScriptName && own.face.faceIndex == descriptor.faceIndex)
        let catalogue = try FaceResolver.bundled().outlineFace(.familyID("adobe-source-han-sans"), sha256: descriptor.sha256,
                                                               faceIndex: descriptor.faceIndex)
        let han = Unicode.Scalar(0x9AA8)!  // 骨: regional forms differ between faces
        #expect(own.glyphID(for: han) == catalogue.glyphID(for: han))
        let id = try #require(own.glyphID(for: han))
        #expect(try own.outline(glyph: id) == catalogue.outline(glyph: id))
    }
    // A name from another face of the same file is a mismatch, not a lookup.
    #expect(supplied(bytes, faces[0].sha256, 0, name: faces[1].postScriptName) ==
            .postScriptNameMismatch(expected: faces[1].postScriptName, actual: faces[0].postScriptName))
    let count = UInt32(faces.count)
    #expect(supplied(bytes, faces[0].sha256, count) == .faceIndexOutOfRange(faceIndex: count, faceCount: faces.count))
}

@Test func unmappedTextFailsInsteadOfFallingBack() throws {
    let stix = try pinned("stix-two-math", "regular", kind: .math)
    let face = try OutlineFace(bytes: stix.bytes, identity: .init(sha256: stix.sha256))
    #expect(face.glyphID(for: "中") == nil)
    #expect(throws: GlyphGeometryError.unmappedScalar(0x4E2D)) { try face.outline(for: "中") }
    #expect(throws: GlyphGeometryError.invalidGlyphID(0)) { try face.outline(glyph: 0) }
    #expect(throws: GlyphGeometryError.shaping(.missingGlyph(0x4E2D))) { try face.shape("中", script: .simplifiedChinese) }
}
