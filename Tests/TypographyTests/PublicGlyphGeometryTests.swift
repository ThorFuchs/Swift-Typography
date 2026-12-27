// SPDX-License-Identifier: Apache-2.0
// CT-T01I: public glyph geometry, exercised only through `import Typography`
// (no @testable), as Swift-Typography-Graphics' native provider would use it.
// Set TYPOGRAPHY_GEOMETRY_OUT to a directory to write the four gallery faces'
// geometry as JSON for Tools/compare_fonttools_geometry.py.
import Foundation
import Fonts
import Testing
import Typography

private let sourceSansRegular = "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6"
private let sourceSansItalic = "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462"
private let cascadiaRegular = "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1"
/// The scalars of the shared gallery requests (glyph grid; the anatomy glyph is U+0067).
private let galleryScalars: [UInt32] = [0x41, 0x67, 0xE4, 0x3B1, 0x30, 0x4F, 0x31, 0x6C]

@Test func exactIdentityResolvesThePinnedFaceOnly() throws {
    let resolver = try FaceResolver.bundled()
    let sans = try resolver.outlineFace(.selector("sans.source"), sha256: sourceSansRegular)
    #expect(sans.face.faceID == "source-sans-3/regular" && sans.face.sha256 == sourceSansRegular && sans.face.faceIndex == 0)
    #expect(sans.face.canonicalSelector == "sans.source" && sans.familyName == "Source Sans 3" && sans.styleName == "Regular")
    #expect(sans.metrics.unitsPerEm == 1000 && sans.metrics.xHeight == 486)
    #expect(sans.metrics.capHeight != nil && sans.metrics.ascender > 0 && sans.metrics.descender < 0)

    // Same family, other cut: the italic hash selects the italic face, never the regular one.
    let italic = try resolver.outlineFace(.familyID("source-sans-3"), sha256: sourceSansItalic)
    #expect(italic.face.faceID == "source-sans-3/italic" && italic.face.slope == .italic && italic.styleName == "Italic")
    #expect(italic.glyphID(for: "g") != nil)

    let mono = try resolver.outlineFace(.selector("mono.default"), sha256: cascadiaRegular)
    #expect(mono.face.faceID == "cascadia-mono/regular" && mono.metrics.unitsPerEm == 2048 && mono.familyName == "Cascadia Mono")

    // A style request reaches the same exact face and geometry.
    let byRequest = try resolver.outlineFace(FaceRequest(.selector("sans.source"), size: 16, unit: .cssPixel))
    #expect(byRequest.face.sha256 == sourceSansRegular)
    #expect(try byRequest.outline(for: "g") == sans.outline(for: "g"))
}

@Test func exactIdentityFailuresAreTypedAndNeverSubstitute() throws {
    let resolver = try FaceResolver.bundled()
    func failure(_ q: FontQuery, _ sha: String, _ index: UInt32 = 0) -> GlyphGeometryError? {
        do { _ = try resolver.outlineFace(q, sha256: sha, faceIndex: index); return nil } catch { return error }
    }
    // Cascadia's hash is not a Source Sans 3 face.
    #expect(failure(.selector("sans.source"), cascadiaRegular) ==
            .identityNotInFamily(familyID: "source-sans-3", sha256: cascadiaRegular, faceIndex: 0))
    #expect(failure(.selector("sans.source"), sourceSansRegular, 1) ==
            .identityNotInFamily(familyID: "source-sans-3", sha256: sourceSansRegular, faceIndex: 1))
    #expect(failure(.selector("sans.source"), String(repeating: "0", count: 64)) ==
            .identityNotInFamily(familyID: "source-sans-3", sha256: String(repeating: "0", count: 64), faceIndex: 0))
    #expect(failure(.selector("sans.source"), sourceSansRegular.uppercased()) == .invalidIdentity(sourceSansRegular.uppercased()))
    #expect(failure(.selector("sans.nope"), sourceSansRegular) == .selection(.unknown(.selector("sans.nope"))))
    #expect(failure(.selector("effects.highlight"), sourceSansRegular) == .selection(.sourceOnly(familyID: "zilla-slab-highlight")))
    // A stated resource kind must be the family's own; nil accepts it (see below).
    #expect(geometryFailure(try resolver.outlineFace(.familyID("ornaments.classic"), sha256: sourceSansRegular, resourceKind: .text)) == .selection(.unsupportedResourceKind(familyID: "ornaments.classic", requested: .text, actual: .unicodeOrnament)))
    // A static face has only its own weight.
    #expect(geometryFailure(try resolver.outlineFace(.selector("sans.source"), sha256: sourceSansRegular, weight: 700)) == .selection(.unavailableStyle(familyID: "source-sans-3", weight: 700, slope: .upright)))
}

private func geometryFailure(_ body: @autoclosure () throws(GlyphGeometryError) -> OutlineFace) -> GlyphGeometryError? {
    do { _ = try body(); return nil } catch { return error }
}

/// A pinned identity of a variable face binds a named instance: the default one, or the
/// stated weight. Outlines and advances are those of the instance, as by style request.
@Test func exactIdentityServesVariableFacesAtNamedInstances() throws {
    let resolver = try FaceResolver.bundled()
    let byStyle = try resolver.outlineFace(FaceRequest(.selector("sans.interface"), size: 12, face: "regular"))
    let sha = byStyle.face.sha256
    let pinned = try resolver.outlineFace(.selector("sans.interface"), sha256: sha)
    #expect(pinned.face.faceID == "inter/regular" && pinned.face.weight == byStyle.face.weight)
    #expect(pinned.face.variation == byStyle.face.variation && !pinned.face.variation.isEmpty)
    #expect(try pinned.outline(for: "g") == byStyle.outline(for: "g"))
    let bold = try resolver.outlineFace(.selector("sans.interface"), sha256: sha, weight: 700)
    let boldByStyle = try resolver.outlineFace(FaceRequest(.selector("sans.interface"), weight: 700, size: 12, face: "regular"))
    #expect(bold.face.sha256 == sha && bold.face.variation == boldByStyle.face.variation)
    #expect(try bold.outline(for: "g") == boldByStyle.outline(for: "g"))
    #expect(try bold.outline(for: "g") != pinned.outline(for: "g"))
    #expect(geometryFailure(try resolver.outlineFace(.selector("sans.interface"), sha256: sha, weight: 450)) == .selection(.unavailableStyle(familyID: "inter", weight: 450, slope: .upright)))
}

/// Without a stated kind, the identity path serves the family's own resource kind: math and
/// ornament faces outline; colour emoji faces are refused per glyph, not substituted.
@Test func exactIdentityServesTheFamilysOwnResourceKind() throws {
    let catalog = try FontCatalog.bundled()
    let resolver = FaceResolver(catalog: catalog)
    for (id, scalar) in [("stix-two-math", Unicode.Scalar(0x2211)!), ("ornaments.classic", Unicode.Scalar(0x2766)!)] {
        guard case .runtime(let family, _) = catalog.lookup(.familyID(FontFamilyID(id))) else { Issue.record("\(id)"); continue }
        let face = try resolver.outlineFace(.familyID(id), sha256: family.faces[0].sha256, faceIndex: family.faces[0].faceIndex)
        #expect(face.face.familyID == id)
        #expect(try !face.outline(for: scalar).path.isEmpty)
    }
    guard case .runtime(let emoji, _) = catalog.lookup(.familyID("noto-color-emoji")) else { Issue.record("emoji"); return }
    let face = try resolver.outlineFace(.familyID("noto-color-emoji"), sha256: emoji.faces[0].sha256)
    let id = try #require(face.glyphID(for: "😀"))
    #expect(throws: GlyphGeometryError.unsupportedOutline(id)) { try face.outline(for: "😀") }
}

@Test func outlinesAreFontUnitContoursWithInkBounds() throws {
    let sans = try FaceResolver.bundled().outlineFace(.selector("sans.source"), sha256: sourceSansRegular)
    for scalar in galleryScalars {
        let s = Unicode.Scalar(scalar)!
        let o = try sans.outline(for: s)
        #expect(o.glyphID == sans.glyphID(for: s) && o.advance > 0 && o.bounds != nil)
        guard case .move? = o.path.first, case .close? = o.path.last else {
            Issue.record("contour shape \(scalar)"); continue
        }
        // CFF outlines stay cubic.
        #expect(o.path.allSatisfy { if case .quadratic = $0 { false } else { true } })
    }
    let g = try sans.outline(for: "g")
    #expect(g.bounds!.minY < 0 && g.bounds!.maxY > 400 && g.bounds!.maxY < 600)  // descender and x-height, font units

    let space = try sans.outline(for: " ")
    #expect(space.path.isEmpty && space.bounds == nil && space.advance > 0)

    #expect(throws: GlyphGeometryError.unmappedScalar(0x4E00)) { try sans.outline(for: "\u{4E00}") }
    #expect(sans.glyphID(for: "\u{4E00}") == nil)
    #expect(throws: GlyphGeometryError.invalidGlyphID(0)) { try sans.outline(glyph: 0) }
    #expect(throws: GlyphGeometryError.invalidGlyphID(UInt16.max)) { try sans.outline(glyph: .max) }

    let mono = try FaceResolver.bundled().outlineFace(.selector("mono.default"), sha256: cascadiaRegular)
    for scalar in galleryScalars { #expect(try mono.outline(for: Unicode.Scalar(scalar)!).advance == 1200) }
}

@Test func shapedRunsReportUTF8ClustersAndFontUnitPositions() throws {
    let resolver = try FaceResolver.bundled()
    let sans = try resolver.outlineFace(.selector("sans.source"), sha256: sourceSansRegular)
    let greek = try sans.shape("αβγ δ", script: .greek)
    #expect(greek.glyphs.map(\.cluster) == [0, 2, 4, 6, 7])
    #expect(greek.glyphs.map(\.utf16Range) == [0..<1, 1..<2, 2..<3, 3..<4, 4..<5])
    #expect(greek.glyphs.map(\.glyphID) == "αβγ δ".unicodeScalars.map { sans.glyphID(for: $0)! })
    #expect(abs(greek.advance - greek.glyphs.reduce(0) { $0 + $1.xAdvance }) < 1e-9)
    #expect(try greek.glyphs[0].xAdvance == sans.outline(for: "α").advance)

    // Combining acute stays in the cluster of its base and is positioned by mark attachment.
    let mark = try sans.shape("e\u{301}x", script: .latin)
    #expect(mark.glyphs.first?.cluster == 0 && mark.glyphs.last?.cluster == 3)
    #expect(mark.glyphs.allSatisfy { [0, 3].contains($0.cluster) })

    let mono = try resolver.outlineFace(.selector("mono.default"), sha256: cascadiaRegular)
    let code = try mono.shape("a b", script: .latin)
    #expect(code.glyphs.map(\.xAdvance) == [1200, 1200, 1200] && code.advance == 3600)

    #expect(throws: GlyphGeometryError.shaping(.missingGlyph(0x1F00))) { try mono.shape("\u{1F00}", script: .greek) }
    #expect(throws: GlyphGeometryError.shaping(.unsupportedScalar(0x3B1))) { try sans.shape("α", script: .latin) }
}

@Test func galleryGeometryDumpForIndependentComparison() throws {
    guard let out = ProcessInfo.processInfo.environment["TYPOGRAPHY_GEOMETRY_OUT"] else { return }
    let resolver = try FaceResolver.bundled()
    let samples = ["office", "Agα", "e\u{301}", "a b"]
    for (name, query, sha) in [("source-sans-3-regular", FontQuery.selector("sans.source"), sourceSansRegular),
                               ("source-sans-3-italic", .familyID("source-sans-3"), sourceSansItalic),
                               ("cascadia-mono-regular", .selector("mono.default"), cascadiaRegular)] {
        let face = try resolver.outlineFace(query, sha256: sha)
        func point(_ p: GlyphPoint) -> [String: Double] { ["x": p.x, "y": p.y] }
        func commands(_ path: [GlyphPathElement]) -> [[String: Any]] {
            path.map {
                switch $0 {
                case .move(let a): ["kind": "move", "points": [point(a)]]
                case .line(let a): ["kind": "line", "points": [point(a)]]
                case .quadratic(let c, let e): ["kind": "quadratic", "points": [point(c), point(e)]]
                case .cubic(let a, let b, let e): ["kind": "cubic", "points": [point(a), point(b), point(e)]]
                case .close: ["kind": "close", "points": [[String: Double]]()]
                }
            }
        }
        var glyphs: [[String: Any]] = []
        for scalar in galleryScalars + [0x20, 0x66, 0x69] {
            let o = try face.outline(for: Unicode.Scalar(scalar)!)
            glyphs.append(["scalar": String(format: "U+%04X", scalar), "glyphID": Int(o.glyphID), "advance": o.advance,
                           "bounds": o.bounds.map { ["minX": $0.minX, "minY": $0.minY, "maxX": $0.maxX, "maxY": $0.maxY] } as Any,
                           "outline": commands(o.path)])
        }
        var runs: [[String: Any]] = []
        for text in samples {
            let script: TextScript = text.unicodeScalars.contains { (0x370...0x3FF).contains($0.value) } ? .greek : .latin
            guard let run = try? face.shape(text, script: script) else { continue }
            runs.append(["text": text, "backend": run.backend.rawValue,
                         "glyphs": run.glyphs.map { ["glyphID": Int($0.glyphID), "cluster": $0.cluster, "xAdvance": $0.xAdvance,
                                                     "yAdvance": $0.yAdvance, "xOffset": $0.xOffset, "yOffset": $0.yOffset] }])
        }
        let m = face.metrics
        let json: [String: Any] = ["sha256": face.face.sha256, "faceIndex": Int(face.face.faceIndex), "faceID": face.face.faceID,
                                   "family": face.familyName ?? "", "style": face.styleName ?? "", "unitsPerEm": m.unitsPerEm,
                                   "ascender": m.ascender, "descender": m.descender, "xHeight": m.xHeight as Any,
                                   "capHeight": m.capHeight as Any, "glyphs": glyphs, "shapedRuns": runs]
        let data = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .prettyPrinted])
        try data.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).json"))
    }
}

@Test func cascadiaOutlinesAreOnTheFontUnitGrid() throws {
    // CoreText reads Cascadia Mono's CFF FontMatrix in reduced precision; outlines must still be in exact units.
    let mono = try FaceResolver.bundled().outlineFace(.selector("mono.default"), sha256: cascadiaRegular)
    let a = try mono.outline(for: "A")
    #expect(a.bounds == GlyphBounds(minX: 45, minY: 0, maxX: 1155, maxY: 1420))
}
