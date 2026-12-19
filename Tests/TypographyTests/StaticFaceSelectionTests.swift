// SPDX-License-Identifier: Apache-2.0
// CT-T01E test-only provider. NOT a catalogue and NOT the production lookup:
// Swift-Fonts owns selectors, aliases, admission and descriptors (Swift-Fonts#8).
// Face values were read from the actual bytes at Swift-Fonts
// d7ea8b18820b9f7ec47a8f9b4ada144568e5847a; the first three match the verified
// identities in https://github.com/ThorFuchs/Swift-Fonts/issues/8#issuecomment-7870183295.
// Medium and Semibold Italic bracket the absent Medium Italic. `sans.plex` and
// `test.catalog-only` are state stubs only and carry no descriptor or path.
import Foundation
import Fonts
import Testing
@testable import Typography

private func face(_ id: String, _ path: String, _ sha: String, _ ps: String, upem: Int, glyphs: Int,
                  weight: Int, slope: RequestedFontSlope) -> ProviderFaceDescriptor {
    .init(faceID: id, resourcePath: path, identity: .init(sha256: sha, faceIndex: 0, postScriptName: ps,
          unitsPerEm: upem, glyphCount: glyphs, weight: weight, slope: slope))
}

private let sourceSans3Faces = [
    face("source-sans-3/regular", "SourceSans3/SourceSans3-Regular.otf",
         "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6", "SourceSans3-Regular",
         upem: 1000, glyphs: 2478, weight: 400, slope: .upright),
    face("source-sans-3/italic", "SourceSans3/SourceSans3-It.otf",
         "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462", "SourceSans3-It",
         upem: 1000, glyphs: 1998, weight: 400, slope: .italic),
    face("source-sans-3/medium", "SourceSans3/SourceSans3-Medium.otf",
         "02607dc31274d1589a996b8a78e71f256f56d1633a797fe8103dbd8fa9893db6", "SourceSans3-Medium",
         upem: 1000, glyphs: 2478, weight: 500, slope: .upright),
    face("source-sans-3/semibold-italic", "SourceSans3/SourceSans3-SemiboldIt.otf",
         "81204ed282543df2d93db214c98b5ec1c9ce735c4c82e4323d5ae5ee69c6b8b7", "SourceSans3-SemiboldIt",
         upem: 1000, glyphs: 1998, weight: 600, slope: .italic),
]
private let cascadiaMonoFaces = [
    face("cascadia-mono/regular", "CascadiaMono/CascadiaMono-Regular.otf",
         "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1", "CascadiaMono-Regular",
         upem: 2048, glyphs: 4319, weight: 400, slope: .upright),
]
private let ornamentsClassicFaces = [
    face("ornaments.classic/regular", "Ornaments/fonts/OrnamentsClassic-Regular.ttf",
         "fc11655cb19404b7cdbf8aa02742d3f031604ebc50ccd6a158842efac83f986d", "OrnamentsClassic-Regular",
         upem: 1000, glyphs: 64, weight: 400, slope: .upright),
]

/// Answers like the agreed R0 provider shape, backed by real runtime bytes from the pinned Fonts package.
private struct PinnedTestProvider: StaticFaceProvider {
    var faces: [String: [ProviderFaceDescriptor]] = [
        "source-sans-3": sourceSans3Faces, "cascadia-mono": cascadiaMonoFaces, "ornaments.classic": ornamentsClassicFaces,
    ]
    let versions = ["source-sans-3": "3.052R", "cascadia-mono": "2407.24", "ornaments.classic": "NotoSansSymbols2-v2.008"]
    let kinds: [String: FontResourceKind] = ["ornaments.classic": .unicodeOrnament]
    let selectors = ["sans.source": "source-sans-3", "mono.default": "cascadia-mono"]
    let stubs: [String: (String, ProviderFamilyState)] = [
        "sans.plex": ("ibm-plex-sans", .sourceOnly), "test.catalog-only": ("test-catalog-only", .catalogOnly),
    ]

    func lookup(_ query: FaceQuery) -> ProviderLookup {
        switch query {
        case .selector(let s):
            if let (id, state) = stubs[s] { return .unavailable(familyID: id, canonicalSelector: s, state: state) }
            guard let id = selectors[s] else { return .unknown }
            return family(id, selector: s)
        case .familyID(let id):
            if let (_, state) = stubs.values.first(where: { $0.0 == id }) {
                return .unavailable(familyID: id, canonicalSelector: nil, state: state)
            }
            return family(id, selector: nil)
        }
    }

    private func family(_ id: String, selector: String?) -> ProviderLookup {
        guard let f = faces[id], let version = versions[id] else { return .unknown }
        return .runtime(.init(familyID: id, canonicalSelector: selector, version: version,
                              resourceKind: kinds[id] ?? .text, faces: f))
    }

    func bytes(of face: ProviderFaceDescriptor, in family: ProviderFamily) throws -> Data {
        guard let asset = try FontLibrary.family(id: family.familyID), asset.files.contains(face.resourcePath) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: FontLibrary.url(of: face.resourcePath))
    }
}

private func request(_ q: FaceQuery, weight: Int = 400, slope: RequestedFontSlope = .upright, size: Double = 20,
                     axes: [RequestedAxis] = [], features: [RequestedFeature] = [],
                     kind: FontResourceKind = .text) throws -> StaticFaceRequest {
    .init(q, resourceKind: kind, parameters: try TextRunParameters(weight: weight, slope: slope, size: size,
                                                                    unit: .point, axes: axes, features: features))
}

private func failure(_ r: StaticFaceRequest, _ p: some StaticFaceProvider = PinnedTestProvider()) -> FaceSelectionFailure? {
    do { _ = try StaticFaceSelector.select(r, from: p); return nil } catch { return error }
}

@Test func selectorAndFamilyIDResolveTheSameExactFaces() throws {
    let provider = PinnedTestProvider()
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
    let provider = PinnedTestProvider()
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
    #expect(failure(try StaticFaceRequest(decoded, size: 20)) ==
            .unsupportedResourceKind(familyID: "ornaments.classic", requested: .text, actual: .unicodeOrnament))
    #expect(failure(try request(.selector("ornaments.classic"))) == .unknown(.selector("ornaments.classic")))
    // The same family is selectable when the request names its resource kind.
    let ornament = try StaticFaceSelector.select(try request(.familyID("ornaments.classic"), kind: .unicodeOrnament), from: provider)
    #expect(ornament.faceID == "ornaments.classic/regular")
}

@Test func selectionReturnsDistinctTypedFailuresWithoutFallback() throws {
    // Unknown, including display names and file names in either namespace.
    for q in [FaceQuery.selector("sans.nope"), .familyID("Source Sans 3"), .familyID("SourceSans3-Regular.otf"),
              .selector("source-sans-3"), .familyID("sans.source")] {
        #expect(failure(try request(q)) == .unknown(q))
    }
    // Known, but no runtime face and no path.
    #expect(failure(try request(.selector("sans.plex"))) == .unavailable(familyID: "ibm-plex-sans", state: .sourceOnly))
    #expect(failure(try request(.familyID("ibm-plex-sans"))) == .unavailable(familyID: "ibm-plex-sans", state: .sourceOnly))
    #expect(failure(try request(.selector("test.catalog-only"))) ==
            .unavailable(familyID: "test-catalog-only", state: .catalogOnly))
    // Exact weight/slope only: no nearest cut, no synthetic italic or bold.
    #expect(failure(try request(.selector("sans.source"), weight: 500, slope: .italic)) ==
            .unavailableStyle(familyID: "source-sans-3", weight: 500, slope: .italic))
    #expect(failure(try request(.selector("sans.source"), weight: 450)) ==
            .unavailableStyle(familyID: "source-sans-3", weight: 450, slope: .upright))
    #expect(failure(try request(.selector("sans.source"), slope: .oblique)) ==
            .unavailableStyle(familyID: "source-sans-3", weight: 400, slope: .oblique))
    #expect(failure(try request(.familyID("cascadia-mono"), weight: 700)) ==
            .unavailableStyle(familyID: "cascadia-mono", weight: 700, slope: .upright))
    #expect(failure(try request(.familyID("cascadia-mono"), slope: .italic)) ==
            .unavailableStyle(familyID: "cascadia-mono", weight: 400, slope: .italic))
    // The neighbours of the missing Medium Italic do exist.
    let provider = PinnedTestProvider()
    #expect(try StaticFaceSelector.select(request(.selector("sans.source"), weight: 500), from: provider).faceID ==
            "source-sans-3/medium")
    #expect(try StaticFaceSelector.select(request(.selector("sans.source"), weight: 600, slope: .italic), from: provider).faceID ==
            "source-sans-3/semibold-italic")
    // Axes on a static face and explicit features are refused before any bytes are read.
    #expect(failure(try request(.selector("sans.source"), axes: [.init(tag: .init("wght"), value: 400)])) ==
            .unsupportedAxes(faceID: "source-sans-3/regular", tags: ["wght"]))
    #expect(failure(try request(.selector("mono.default"), features: [.init(tag: .init("tnum"), value: 1)])) ==
            .unsupportedFeatures(faceID: "cascadia-mono/regular", tags: ["tnum"]))
}

@Test func selectionRejectsWrongBytesAndInvalidProviderAnswers() throws {
    // Wrong hash: the descriptor no longer matches the bytes the provider serves.
    var wrongHash = PinnedTestProvider()
    let r = sourceSans3Faces[0]
    wrongHash.faces["source-sans-3"] = [face(r.faceID, r.resourcePath, String(repeating: "0", count: 64),
        r.identity.postScriptName, upem: 1000, glyphs: 2478, weight: 400, slope: .upright)] + sourceSans3Faces.dropFirst()
    #expect(failure(try request(.selector("sans.source")), wrongHash) ==
            .invalidFaceBytes(faceID: "source-sans-3/regular", .changedBytes))
    // Swapped path: the italic bytes under the regular descriptor.
    var swapped = PinnedTestProvider()
    swapped.faces["source-sans-3"] = [face(r.faceID, "SourceSans3/SourceSans3-It.otf", r.identity.sha256,
        r.identity.postScriptName, upem: 1000, glyphs: 2478, weight: 400, slope: .upright)]
    #expect(failure(try request(.selector("sans.source")), swapped) ==
            .invalidFaceBytes(faceID: "source-sans-3/regular", .changedBytes))
    // Path outside the family's manifest files cannot be read.
    var foreign = PinnedTestProvider()
    foreign.faces["cascadia-mono"] = [face("cascadia-mono/regular", "SourceSans3/SourceSans3-Regular.otf",
        r.identity.sha256, r.identity.postScriptName, upem: 1000, glyphs: 2478, weight: 400, slope: .upright)]
    #expect(failure(try request(.selector("mono.default")), foreign) == .unreadableFace(faceID: "cascadia-mono/regular"))
    // Contract violations in the provider answer.
    var duplicate = PinnedTestProvider()
    duplicate.faces["cascadia-mono"] = cascadiaMonoFaces + [face("cascadia-mono/regular-2", "CascadiaMono/Copy.otf",
        cascadiaMonoFaces[0].identity.sha256, "CascadiaMono-Regular", upem: 2048, glyphs: 4319, weight: 400, slope: .upright)]
    guard case .invalidProviderResult = failure(try request(.selector("mono.default")), duplicate) else {
        Issue.record("ambiguous static style must be a provider error"); return
    }
    for unsafe in ["/etc/passwd", "../x.otf", "a//b.otf", "a/./b.otf", "file:///x.otf", "a\\b.otf", ""] {
        #expect(!StaticFaceSelector.isSafeRelativePath(unsafe))
    }
    #expect(StaticFaceSelector.isSafeRelativePath("SourceSans3/SourceSans3-Regular.otf"))
    // A variable descriptor is never chosen for a static request.
    var variable = PinnedTestProvider()
    let c = cascadiaMonoFaces[0]
    variable.faces["cascadia-mono"] = [.init(faceID: c.faceID, resourcePath: c.resourcePath, identity: c.identity,
                                             variationAxes: ["wght"])]
    #expect(failure(try request(.selector("mono.default")), variable) ==
            .unavailableStyle(familyID: "cascadia-mono", weight: 400, slope: .upright))
}

@Test func selectionIsDeterministicAcrossRepeatedCalls() throws {
    let provider = PinnedTestProvider()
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
    let provider = PinnedTestProvider()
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
