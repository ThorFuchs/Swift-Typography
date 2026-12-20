// SPDX-License-Identifier: Apache-2.0
// CT-T01F: exercises only the public API (no @testable), the way Swift-DesignTokens
// would. Runs against the Swift-Fonts runtime projection at the pinned revision.
import Foundation
import Testing
import Typography

@Test func publicResolverGivesTheSameExactFaceForSelectorAndFamilyID() throws {
    let resolver = try FaceResolver.bundled()
    let bySelector = try resolver.resolve(FaceRequest(.selector("sans.source"), size: 16, unit: .cssPixel))
    let byID = try resolver.resolve(FaceRequest(.familyID("source-sans-3"), size: 12))
    #expect(bySelector.faceID == "source-sans-3/regular" && byID.faceID == bySelector.faceID)
    #expect(bySelector.sha256 == "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6")
    #expect(bySelector.sha256 == byID.sha256 && bySelector.faceIndex == 0 && byID.postScriptName == "SourceSans3-Regular")
    #expect(bySelector.canonicalSelector == "sans.source" && byID.canonicalSelector == nil)
    #expect(bySelector.familyVersion == "3.052R" && bySelector.slope == .upright && bySelector.weight == 400)
    #expect(bySelector.sizePoints == 12 && byID.sizePoints == 12)
    #expect(bySelector.ascender == byID.ascender && bySelector.ascender > 0 && bySelector.descender < 0)
    #expect(bySelector.xHeight.map { abs($0 - 486 * 12 / 1000) < 1e-9 } == true)

    let italic = try resolver.resolve(FaceRequest(.selector("sans.source"), slope: .italic, size: 12))
    #expect(italic.faceID == "source-sans-3/italic" && italic.postScriptName == "SourceSans3-It")
    let mono = try resolver.resolve(FaceRequest(.selector("mono.default"), size: 12))
    #expect(mono.faceID == "cascadia-mono/regular" && mono.unitsPerEm == 2048 && mono.familyVersion == "2407.24")
}

@Test func publicResolverReturnsTypedFailuresAndNoFallback() throws {
    let resolver = try FaceResolver.bundled()
    func failure(_ r: FaceRequest) -> FaceSelectionError? {
        do { _ = try resolver.resolve(r); return nil } catch { return error }
    }
    #expect(failure(try FaceRequest(.selector("sans.nope"), size: 12)) == .unknown(.selector("sans.nope")))
    #expect(failure(try FaceRequest(.familyID("Source Sans 3"), size: 12)) == .unknown(.familyID("Source Sans 3")))
    #expect(failure(try FaceRequest(.selector("effects.highlight"), size: 12)) == .sourceOnly(familyID: "zilla-slab-highlight"))
    // Revision-dependent availability (blackletter.fraktur changed catalogOnly → sourceOnly at the same
    // catalogue revision string) is pinned per projection digest in CatalogAvailabilityTests.
    #expect(failure(try FaceRequest(.selector("sans.source"), weight: 500, slope: .italic, size: 12)) ==
            .unavailableStyle(familyID: "source-sans-3", weight: 500, slope: .italic))
    #expect(failure(try FaceRequest(.selector("mono.default"), weight: 700, size: 12)) ==
            .unavailableStyle(familyID: "cascadia-mono", weight: 700, slope: .upright))
    #expect(failure(try FaceRequest(.familyID("ornaments.classic"), size: 12)) ==
            .unsupportedResourceKind(familyID: "ornaments.classic", requested: .text, actual: .unicodeOrnament))
    #expect(try resolver.resolve(FaceRequest(.familyID("ornaments.classic"), size: 12, resourceKind: .unicodeOrnament)).faceID ==
            "ornaments.classic/regular")

    #expect(throws: FaceRequestError.invalidWeight(0)) { try FaceRequest(.selector("sans.source"), weight: 0, size: 12) }
    for size in [0, -1, .nan, .infinity, 5000] {
        #expect(throws: FaceRequestError.invalidSize) { try FaceRequest(.selector("sans.source"), size: size) }
    }
}

@Test func publicMeasurementShapesInTheResolvedFaceOnly() throws {
    let resolver = try FaceResolver.bundled()
    let request = try FaceRequest(.selector("mono.default"), size: 12)
    let m = try resolver.measure("office AV", script: .latin, with: request)
    #expect(m.face.faceID == "cascadia-mono/regular" && m.glyphCount > 0)
    #expect(abs(m.width - 9 * 1200 * 12 / 2048) < 0.01)  // nine cells of the monospaced advance
    #if os(Linux)
    #expect(m.backend == .harfBuzzFreeType)
    #else
    #expect(m.backend == .coreText)
    #endif
    let greek = try resolver.measure("Αλφα", script: .greek, with: FaceRequest(.selector("sans.source"), size: 24))
    #expect(greek.width > 0)
    #expect(throws: TextMeasurementError.missingGlyph(0x0378)) {
        try resolver.measure("\u{0378}", script: .greek, with: request)
    }
    #expect(throws: TextMeasurementError.unsupportedScalar(0x4E00)) {
        try resolver.measure("一", script: .latin, with: request)
    }
    #expect(throws: TextMeasurementError.selection(.sourceOnly(familyID: "zilla-slab-highlight"))) {
        try resolver.measure("A", script: .latin, with: FaceRequest(.selector("effects.highlight"), size: 12))
    }
}

@Test func faceRequestJSONIsTaggedAndValidated() throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let body = try FaceRequest(.selector("sans.source"), size: 16, unit: .cssPixel)
    let json = String(decoding: try encoder.encode(body), as: UTF8.self)
    #expect(json == #"{"query":{"selector":"sans.source"},"resourceKind":"text","size":16,"slope":"upright","unit":"cssPixel","weight":400}"#)
    #expect(try JSONDecoder().decode(FaceRequest.self, from: Data(json.utf8)) == body)
    // Documented defaults for omitted fields.
    let minimal = try JSONDecoder().decode(FaceRequest.self, from: Data(#"{"query":{"familyID":"cascadia-mono"},"size":11}"#.utf8))
    #expect(minimal == (try FaceRequest(.familyID("cascadia-mono"), size: 11)))
    // Ambiguous or invalid input is rejected, never guessed.
    for bad in [#"{"query":{"selector":"a","familyID":"b"},"size":12}"#, #"{"query":{},"size":12}"#,
                #"{"query":{"selector":"sans.source"},"size":12,"weight":1001}"#,
                #"{"query":{"selector":"sans.source"},"size":-3}"#] {
        #expect(throws: (any Error).self) { try JSONDecoder().decode(FaceRequest.self, from: Data(bad.utf8)) }
    }
}

/// The smallest DesignTokens-shaped witness: role → tagged request → exact face → measured run.
@Test func designTokenRolesResolveEndToEnd() throws {
    let resolver = try FaceResolver.bundled()
    let roles: [String: FaceRequest] = [
        "font.body": try FaceRequest(.selector("sans.source"), size: 16, unit: .cssPixel),
        "font.emphasis": try FaceRequest(.selector("sans.source"), slope: .italic, size: 16, unit: .cssPixel),
        "font.code": try FaceRequest(.selector("mono.default"), size: 13, unit: .cssPixel),
        "font.legacy": try FaceRequest(FontReference(family: "source-sans-3", weight: 400), size: 12),
    ]
    let expected = ["font.body": "source-sans-3/regular", "font.emphasis": "source-sans-3/italic",
                    "font.code": "cascadia-mono/regular", "font.legacy": "source-sans-3/regular"]
    for (role, request) in roles.sorted(by: { $0.key < $1.key }) {
        let run = try resolver.measure("Axis 2026", script: .latin, with: request)
        #expect(run.face.faceID == expected[role], "\(role)")
        #expect(run.width > 0)
    }
}
