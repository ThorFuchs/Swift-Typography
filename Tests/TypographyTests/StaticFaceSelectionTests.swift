// SPDX-License-Identifier: Apache-2.0
// CT-T01E selection against the real Swift-Fonts provider API (`FontCatalog`,
// schema 1) at the Swift-Fonts revision pinned in Package.swift
// (projection availability per digest: CatalogAvailabilityTests). No fixture inventory: every family, selector, state and face
// descriptor comes from the bundled projection. Expected face IDs and hashes below
// are assertions, cross-checked with the independent values in
// https://github.com/ThorFuchs/Swift-Fonts/issues/8#issuecomment-7870183295.
// `Tampered` wraps the real provider only to inject contract violations.
import Foundation
import Fonts
import Testing
@testable import Typography

private func realProvider() throws -> FontCatalogFaceProvider { try .bundled() }

/// Real answers, with one family's faces replaced to simulate a broken provider.
private struct Tampered: StaticFaceProvider {
    let base: FontCatalogFaceProvider
    let familyID: String
    let faces: @Sendable ([ProviderFaceDescriptor]) -> [ProviderFaceDescriptor]
    func lookup(_ query: FaceQuery) -> ProviderLookup {
        guard case .runtime(let f) = base.lookup(query), f.familyID == familyID else { return base.lookup(query) }
        return .runtime(.init(familyID: f.familyID, canonicalSelector: f.canonicalSelector, version: f.version,
                              resourceKind: f.resourceKind, faces: faces(f.faces)))
    }
    /// Reads by path only, so a swapped path reaches the byte check.
    func bytes(of face: ProviderFaceDescriptor, in family: ProviderFamily) throws -> Data {
        guard StaticFaceSelector.isSafeRelativePath(face.resourcePath) else { throw CocoaError(.fileNoSuchFile) }
        return try Data(contentsOf: FontLibrary.url(of: face.resourcePath))
    }
}

private func with(_ d: ProviderFaceDescriptor, id: String? = nil, path: String? = nil, sha: String? = nil,
                  axes: [String]? = nil) -> ProviderFaceDescriptor {
    let i = d.identity
    return .init(faceID: id ?? d.faceID, resourcePath: path ?? d.resourcePath,
                 identity: .init(sha256: sha ?? i.sha256, faceIndex: i.faceIndex, postScriptName: i.postScriptName,
                                 unitsPerEm: i.unitsPerEm, glyphCount: i.glyphCount, weight: i.weight, slope: i.slope),
                 variationAxes: axes ?? d.variationAxes)
}

private func request(_ q: FaceQuery, weight: Int = 400, slope: RequestedFontSlope = .upright, size: Double = 20,
                     axes: [RequestedAxis] = [], features: [RequestedFeature] = [],
                     kind: FontResourceKind = .text) throws -> StaticFaceRequest {
    .init(q, resourceKind: kind, parameters: try TextRunParameters(weight: weight, slope: slope, size: size,
                                                                    unit: .point, axes: axes, features: features))
}

private func failure(_ r: StaticFaceRequest, _ p: (any StaticFaceProvider)? = nil) throws -> FaceSelectionFailure? {
    let provider: any StaticFaceProvider = try p ?? realProvider()
    do { _ = try StaticFaceSelector.select(r, from: provider); return nil } catch { return error }
}

@Test func selectorAndFamilyIDResolveTheSameExactFaces() throws {
    let provider = try realProvider()
    let cases: [(String, String, Int, RequestedFontSlope, String)] = [
        ("sans.source", "source-sans-3", 400, .upright, "source-sans-3/regular"),
        ("sans.source", "source-sans-3", 400, .italic, "source-sans-3/italic"),
        ("mono.default", "cascadia-mono", 400, .upright, "cascadia-mono/regular"),
    ]
    for (selector, id, weight, slope, faceID) in cases {
        let bySelector = try StaticFaceSelector.select(request(.selector(selector), weight: weight, slope: slope), from: provider)
        let byID = try StaticFaceSelector.select(request(.familyID(id), weight: weight, slope: slope), from: provider)
        #expect(bySelector.faceID == faceID && byID.faceID == faceID)
        #expect(bySelector.familyID == id && byID.familyID == id)
        #expect(bySelector.canonicalSelector == selector && byID.canonicalSelector == nil)
        #expect(bySelector.identity == byID.identity)
        #expect(bySelector.resourcePath == byID.resourcePath)
        #expect(bySelector.face.bytes == byID.face.bytes)
        for (text, script) in [("office AV München", StaticTextScript.latin), ("Αλφα", .greek), ("e\u{0301}", .latin)] {
            let a = try bySelector.shape(text, script: script), b = try byID.shape(text, script: script)
            #expect(a.face == b.face && a.width == b.width)
            #expect(a.glyphs.map(\.id) == b.glyphs.map(\.id))
            #expect(a.glyphs.map(\.x) == b.glyphs.map(\.x))
            #expect(a.glyphs.map(\.utf16Range) == b.glyphs.map(\.utf16Range))
            #expect(a.face.sha256 == bySelector.identity.sha256)
        }
        let outlined = try StaticGlyphOutliner.outline(try byID.shape("Ag", script: .latin), face: byID.face)
        #expect(outlined.outlines.count == 2 && outlined.outlines.allSatisfy { !$0.contour.commands.isEmpty })
    }
}

@Test func legacyFontReferenceStaysAFamilyIDWithUnchangedEncoding() throws {
    let provider = try realProvider()
    let reference = FontReference(family: "source-sans-3", weight: 400, italic: true)
    let selected = try StaticFaceSelector.select(StaticFaceRequest(reference, size: 24), from: provider)
    #expect(selected.query == .familyID("source-sans-3"))
    #expect(selected.faceID == "source-sans-3/italic")
    #expect(selected.parameters.sizePoints == 24)
    // CSS px conversion stays explicit.
    #expect(try StaticFaceRequest(reference, size: 32, unit: .cssPixel).parameters.sizePoints == 24)

    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let json = String(decoding: try encoder.encode(FontReference(family: "ornaments.classic")), as: UTF8.self)
    #expect(json == #"{"family":"ornaments.classic","italic":false,"weight":400}"#)
    let decoded = try JSONDecoder().decode(FontReference.self, from: Data(json.utf8))
    #expect(decoded.faceQuery == .familyID("ornaments.classic"))
    // A dotted legacy family ID is never reinterpreted as a selector, and an ornament
    // family is not an ordinary text face.
    #expect(try failure(try StaticFaceRequest(decoded, size: 20)) ==
            .unsupportedResourceKind(familyID: "ornaments.classic", requested: .text, actual: .unicodeOrnament))
    // In the projection the ornament family's selector equals its ID; the kind gate still holds.
    #expect(try failure(try request(.selector("ornaments.classic"))) ==
            .unsupportedResourceKind(familyID: "ornaments.classic", requested: .text, actual: .unicodeOrnament))
    // The same family is selectable when the request names its resource kind.
    let ornament = try StaticFaceSelector.select(try request(.familyID("ornaments.classic"), kind: .unicodeOrnament), from: provider)
    #expect(ornament.faceID == "ornaments.classic/regular")
}

@Test func selectionReturnsDistinctTypedFailuresWithoutFallback() throws {
    // Unknown, including display names and file names in either namespace.
    for q in [FaceQuery.selector("sans.nope"), .familyID("Source Sans 3"), .familyID("SourceSans3-Regular.otf"),
              .selector("source-sans-3"), .familyID("sans.source")] {
        #expect(try failure(try request(q)) == .unknown(q))
    }
    // Known, but no runtime face and no path.
    #expect(try failure(try request(.selector("effects.highlight"))) == .unavailable(familyID: "zilla-slab-highlight", state: .sourceOnly))
    #expect(try failure(try request(.familyID("zilla-slab-highlight"))) == .unavailable(familyID: "zilla-slab-highlight", state: .sourceOnly))
    // Revision-dependent availability (blackletter.fraktur changed catalogOnly → sourceOnly at the same
    // catalogue revision string) is pinned per projection digest in CatalogAvailabilityTests.
    // Exact weight/slope only: no nearest cut, no synthetic italic or bold.
    #expect(try failure(try request(.selector("sans.source"), weight: 500, slope: .italic)) ==
            .unavailableStyle(familyID: "source-sans-3", weight: 500, slope: .italic))
    #expect(try failure(try request(.selector("sans.source"), weight: 450)) ==
            .unavailableStyle(familyID: "source-sans-3", weight: 450, slope: .upright))
    #expect(try failure(try request(.selector("sans.source"), slope: .oblique)) ==
            .unavailableStyle(familyID: "source-sans-3", weight: 400, slope: .oblique))
    #expect(try failure(try request(.familyID("cascadia-mono"), weight: 700)) ==
            .unavailableStyle(familyID: "cascadia-mono", weight: 700, slope: .upright))
    #expect(try failure(try request(.familyID("cascadia-mono"), slope: .italic)) ==
            .unavailableStyle(familyID: "cascadia-mono", weight: 400, slope: .italic))
    // The neighbours of the missing Medium Italic do exist.
    let provider = try realProvider()
    #expect(try StaticFaceSelector.select(request(.selector("sans.source"), weight: 500), from: provider).faceID ==
            "source-sans-3/medium")
    #expect(try StaticFaceSelector.select(request(.selector("sans.source"), weight: 600, slope: .italic), from: provider).faceID ==
            "source-sans-3/semibold-italic")
    // Axes on a static face and explicit features are refused before any bytes are read.
    #expect(try failure(try request(.selector("sans.source"), axes: [.init(tag: .init("wght"), value: 400)])) ==
            .unsupportedAxes(faceID: "source-sans-3/regular", tags: ["wght"]))
    #expect(try failure(try request(.selector("mono.default"), features: [.init(tag: .init("tnum"), value: 1)])) ==
            .unsupportedFeatures(faceID: "cascadia-mono/regular", tags: ["tnum"]))
}

private func runtimeFamily(_ p: FontCatalogFaceProvider, _ id: String) -> ProviderFamily? {
    if case .runtime(let f) = p.lookup(.familyID(id)) { return f }
    return nil
}
private func sourceSansFace(_ p: FontCatalogFaceProvider, _ faceID: String) -> ProviderFaceDescriptor? {
    runtimeFamily(p, "source-sans-3")?.faces.first { $0.faceID == faceID }
}

@Test func realProviderDescriptorsMatchIndependentlyVerifiedIdentities() throws {
    let p = try realProvider()
    let expected: [(String, String, String, Int, Int)] = [
        ("source-sans-3/regular", "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6", "SourceSans3-Regular", 1000, 2478),
        ("source-sans-3/italic", "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462", "SourceSans3-It", 1000, 1998),
        ("cascadia-mono/regular", "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1", "CascadiaMono-Regular", 2048, 4319),
    ]
    for (faceID, sha, ps, upem, glyphs) in expected {
        let familyID = String(faceID.prefix { $0 != "/" })
        let d = try #require(runtimeFamily(p, familyID)?.faces.first { $0.faceID == faceID })
        #expect(d.identity.sha256 == sha && d.identity.postScriptName == ps)
        #expect(d.identity.unitsPerEm == upem && d.identity.glyphCount == glyphs && d.identity.faceIndex == 0)
        #expect(d.variationAxes.isEmpty)
    }
    #expect(runtimeFamily(p, "source-sans-3")?.version == "3.052R")
    #expect(runtimeFamily(p, "cascadia-mono")?.version == "2407.24")
    #expect(runtimeFamily(p, "source-sans-3")?.faces.count == 7)
    #expect(runtimeFamily(p, "cascadia-mono")?.faces.map(\.faceID) == ["cascadia-mono/regular"])
    // Every runtime face of the two text families verifies through the engine's own byte checks.
    for id in ["source-sans-3", "cascadia-mono"] {
        let family = try #require(runtimeFamily(p, id))
        for face in family.faces {
            _ = try VerifiedStaticFace(bytes: p.bytes(of: face, in: family), expected: face.identity)
        }
    }
}

@Test func selectionRejectsWrongBytesAndInvalidProviderAnswers() throws {
    let real = try realProvider()
    // Wrong hash: the descriptor no longer matches the bytes the provider serves.
    let wrongHash = Tampered(base: real, familyID: "source-sans-3") { faces in
        faces.map { $0.faceID == "source-sans-3/regular" ? with($0, sha: String(repeating: "0", count: 64)) : $0 }
    }
    #expect(try failure(try request(.selector("sans.source")), wrongHash) ==
            .invalidFaceBytes(faceID: "source-sans-3/regular", .changedBytes))
    // Swapped path: the italic bytes under the regular descriptor.
    // (With the italic still listed, the shared path is already a provider contract error.)
    let sharedPath = Tampered(base: real, familyID: "source-sans-3") { faces in
        faces.map { $0.faceID == "source-sans-3/regular" ? with($0, path: "SourceSans3/SourceSans3-It.otf") : $0 }
    }
    guard case .invalidProviderResult = try failure(try request(.selector("sans.source")), sharedPath) else {
        Issue.record("duplicate path must be a provider error"); return
    }
    let swapped = Tampered(base: real, familyID: "source-sans-3") { faces in
        faces.filter { $0.faceID == "source-sans-3/regular" }.map { with($0, path: "SourceSans3/SourceSans3-It.otf") }
    }
    #expect(try failure(try request(.selector("sans.source")), swapped) ==
            .invalidFaceBytes(faceID: "source-sans-3/regular", .changedBytes))
    // The real adapter only serves paths the catalogue itself lists for that face.
    let regular = try #require(sourceSansFace(real, "source-sans-3/regular"))
    let family = try #require(runtimeFamily(real, "cascadia-mono"))
    #expect(throws: (any Error).self) {
        try real.bytes(of: with(regular, id: "cascadia-mono/regular"), in: family)
    }
    // Contract violations in the provider answer.
    let duplicate = Tampered(base: real, familyID: "cascadia-mono") { faces in
        faces + [with(faces[0], id: "cascadia-mono/regular-2", path: "CascadiaMono/Copy.otf")]
    }
    // Two static faces with one weight and slope: a style request names none of them and
    // is refused; nothing is picked (Swift-Fonts names such faces by PostScript name).
    #expect(try failure(try request(.selector("mono.default")), duplicate) ==
            .ambiguousStyle(familyID: "cascadia-mono", weight: 400, slope: .upright, faces: ["regular", "regular-2"]))
    let samePath = Tampered(base: real, familyID: "cascadia-mono") { faces in
        faces + [with(faces[0], id: "cascadia-mono/regular-2")]
    }
    guard case .invalidProviderResult = try failure(try request(.selector("mono.default")), samePath) else {
        Issue.record("one file and face index under two face IDs must be a provider error"); return
    }
    for unsafe in ["/etc/passwd", "../x.otf", "a//b.otf", "a/./b.otf", "file:///x.otf", "a\\b.otf", ""] {
        #expect(!StaticFaceSelector.isSafeRelativePath(unsafe))
    }
    #expect(StaticFaceSelector.isSafeRelativePath("SourceSans3/SourceSans3-Regular.otf"))
    // A descriptor that claims axes the file does not have is caught at the bytes (CT-T01J).
    let variable = Tampered(base: real, familyID: "cascadia-mono") { faces in faces.map { with($0, axes: ["wght"]) } }
    #expect(try failure(try request(.selector("mono.default")), variable) ==
            .invalidFaceBytes(faceID: "cascadia-mono/regular", .invalidIdentity))
    // A variable descriptor without `wght` serves only its own weight, and its claimed axes
    // are still checked against the bytes.
    let widthOnly = Tampered(base: real, familyID: "cascadia-mono") { faces in faces.map { with($0, axes: ["wdth"]) } }
    #expect(try failure(try request(.selector("mono.default")), widthOnly) ==
            .invalidFaceBytes(faceID: "cascadia-mono/regular", .invalidIdentity))
    #expect(try failure(try request(.selector("mono.default"), weight: 700), widthOnly) ==
            .unavailableStyle(familyID: "cascadia-mono", weight: 700, slope: .upright))
    #expect(StaticFaceSelector.isSafeRelativePath("deftone-stylus/Deftone Stylus.otf"))
    #expect(!StaticFaceSelector.isSafeRelativePath("a/ b.otf") && !StaticFaceSelector.isSafeRelativePath("a /b.otf"))
}

@Test func selectionIsDeterministicAcrossRepeatedCalls() throws {
    let provider = try realProvider()
    let r = try request(.selector("sans.source"), weight: 400, slope: .italic)
    let first = try StaticFaceSelector.select(r, from: provider)
    for _ in 0..<5 {
        let again = try StaticFaceSelector.select(r, from: provider)
        #expect(again.faceID == first.faceID && again.identity == first.identity)
        #expect(try again.shape("Αλφα", script: .greek).glyphs.map(\.x) == first.shape("Αλφα", script: .greek).glyphs.map(\.x))
    }
}

/// Emits one JSON line per face/size/sample so Apple and Linux CI logs can be compared
/// offline. It asserts structural validity only: no cross-backend tolerance is chosen here.
@Test func parityReportForSelectedFaces() throws {
    let provider = try realProvider()
    let samples: [(String, String, StaticTextScript)] = [
        ("latin", "office AV München", .latin), ("greek", "Αλφα βήτα", .greek), ("combining", "e\u{0301}a\u{0308}", .latin),
    ]
    struct Line: Encodable {
        let backend: String, face: String, size: Double, sample: String
        let ids: [UInt16], clusters: [Int], x: [Double], y: [Double], advances: [Double], width: Double
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    for (q, weight, slope) in [(FaceQuery.selector("sans.source"), 400, RequestedFontSlope.upright),
                               (.selector("sans.source"), 400, .italic), (.selector("mono.default"), 400, .upright)] {
        for size in [12.0, 24.0, 36.0] {
            let selected = try StaticFaceSelector.select(request(q, weight: weight, slope: slope, size: size), from: provider)
            for (name, text, script) in samples {
                let run = try selected.shape(text, script: script)
                #expect(!run.glyphs.isEmpty && run.width > 0)
                func r(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
                let line = Line(backend: run.backend.rawValue, face: selected.faceID, size: size, sample: name,
                    ids: run.glyphs.map(\.id), clusters: run.glyphs.map(\.utf16Range.lowerBound),
                    x: run.glyphs.map { r($0.x) }, y: run.glyphs.map { r($0.y) },
                    advances: run.glyphs.map { r($0.advanceX) }, width: r(run.width))
                print("CT-T01E-PARITY " + String(decoding: try encoder.encode(line), as: UTF8.self))
            }
        }
    }
}
