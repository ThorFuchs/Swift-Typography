// SPDX-License-Identifier: Apache-2.0
// CT-T01J: IBM Plex Sans (Swift-Fonts#28 candidate) through the named instances of its
// custodied variable cut. Expected advances come from HarfBuzz 11 / uharfbuzz 0.57 at
// wght = instance, wdth = 100, scale = unitsPerEm; both backends must report them.
import Foundation
import Testing
@testable import Typography

private let regularSHA = "3b031aa4216174205bd8471f88a49b91f093169e9e87bd5262242bc5967fe2e3"
private let italicSHA = "0b94c5e981993764db32bf9c610ecc60cbd34ad77ec2f10ba03c64ab75124d8e"
private let sample = "Kerning AV fi Typography"

@Test(arguments: [
    (400, FontSlope.upright, "IBMPlexSans-Regular", 11158.0),
    (600, .upright, "IBMPlexSans-SemiBold", 11615.0),
    (700, .upright, "IBMPlexSans-Bold", 11804.0),
    (400, .italic, "IBMPlexSans-Italic", 10961.0),
    (600, .italic, "IBMPlexSans-SemiBoldItalic", 11291.0),
    (700, .italic, "IBMPlexSans-BoldItalic", 11427.0),
])
func plexNamedInstancesResolveAndMeasureExactly(weight: Int, slope: FontSlope, instance: String, width: Double) throws {
    let resolver = try FaceResolver.bundled()
    let request = try FaceRequest(.selector("sans.plex"), weight: weight, slope: slope, size: 1000)
    let face = try resolver.resolve(request)
    #expect(face.familyID == "ibm-plex-sans" && face.familyVersion == "3.201")
    #expect(face.faceID == (slope == .italic ? "ibm-plex-sans/italic" : "ibm-plex-sans/regular"))
    #expect(face.sha256 == (slope == .italic ? italicSHA : regularSHA) && face.faceIndex == 0)
    #expect(face.postScriptName == (slope == .italic ? "IBMPlexSans-Italic" : "IBMPlexSans-Regular"))
    #expect(face.weight == weight && face.slope == slope)
    #expect(face.variation == [FontAxisValue("wght", Double(weight)), FontAxisValue("wdth", 100)])
    #expect(face.instancePostScriptName == instance)
    // MVAR varies xhgt; withheld away from the default instance, never guessed.
    #expect((face.xHeight == nil) == (weight != 400))
    let run = try resolver.measure(sample, script: .latin, with: request)
    #expect(run.width == width)
}

@Test func plexInstancesAreDistinctIdentities() throws {
    let resolver = try FaceResolver.bundled()
    let a = try resolver.resolve(try FaceRequest(.familyID("ibm-plex-sans"), weight: 600, size: 12))
    let b = try resolver.resolve(try FaceRequest(.familyID("ibm-plex-sans"), weight: 700, size: 12))
    #expect(a.sha256 == b.sha256 && a.faceID == b.faceID)
    #expect(a != b && a.variation != b.variation)
}

@Test(arguments: [(450, FontSlope.upright), (800, .upright), (50, .upright), (400, .oblique)])
func plexOffInstanceRequestsAreTypedFailures(weight: Int, slope: FontSlope) throws {
    let request = try FaceRequest(.selector("sans.plex"), weight: weight, slope: slope, size: 12)
    #expect(throws: FaceSelectionError.unavailableStyle(familyID: "ibm-plex-sans", weight: weight, slope: slope)) {
        try FaceResolver.bundled().resolve(request)
    }
}

@Test(arguments: [UInt32(0x0627), 0x6F22])
func plexMissingCoverageNeverFallsBack(scalar: UInt32) throws {
    let text = "A" + String(Character(Unicode.Scalar(scalar)!))
    let request = try FaceRequest(.selector("sans.plex"), weight: 600, size: 12)
    #expect(throws: TextMeasurementError.unsupportedScalar(scalar)) {
        try FaceResolver.bundled().measure(text, script: .latin, with: request)
    }
}

@Test func plexOutOfScopePUAIsRefused() throws {
    let request = try FaceRequest(.selector("sans.plex"), weight: 400, size: 12)
    #expect(throws: TextMeasurementError.unsupportedScalar(0xECE0)) {
        try FaceResolver.bundled().measure("A\u{ECE0}", script: .latin, with: request)
    }
}

@Test func plexAxesBeyondTheInstanceAreRefused() throws {
    let provider = try FontCatalogFaceProvider.bundled()
    func select(_ axes: [(String, Double)]) throws(FaceSelectionFailure) -> SelectedStaticFace {
        let parameters = try! TextRunParameters(weight: 600, slope: .upright, size: 12, unit: .point,
                                                axes: axes.map { RequestedAxis(tag: try! OpenTypeRequestTag($0.0), value: $0.1) })
        return try StaticFaceSelector.select(StaticFaceRequest(.selector("sans.plex"), parameters: parameters), from: provider)
    }
    // Restating the instance's own coordinates is accepted.
    #expect(try select([("wdth", 100), ("wght", 600)]).face.instance?.weight == 600)
    #expect(throws: FaceSelectionFailure.unsupportedAxes(faceID: "ibm-plex-sans/regular", tags: ["wdth"])) {
        try select([("wdth", 90)])
    }
    #expect(throws: FaceSelectionFailure.unsupportedAxes(faceID: "ibm-plex-sans/regular", tags: ["opsz"])) {
        try select([("opsz", 14)])
    }
}

@Test func variableFileIsNeverUsedWithoutAnInstance() throws {
    let provider = try FontCatalogFaceProvider.bundled()
    guard case .runtime(let family) = provider.lookup(.familyID("ibm-plex-sans")) else {
        Issue.record("ibm-plex-sans must be runtime-present"); return
    }
    let descriptor = try #require(family.faces.first)
    let file = try VerifiedStaticFace(bytes: try provider.bytes(of: descriptor, in: family), expected: descriptor.identity)
    #expect(file.instance == nil && file.raw.variations?.instances.count == 7)
    let parameters = try TextRunParameters(weight: 400, slope: .upright, size: 12, unit: .point)
    #expect(throws: StaticTextError.unsupportedParameters) {
        try StaticTextShaper.shape("A", face: file, parameters: parameters, script: .latin)
    }
}

/// Outlines and advances of a named instance equal the fontTools instancer
/// (`instantiateVariableFont(wght=…, wdth=100)`) in font units.
@Test(arguments: [(400, "K", 634.0, GlyphBounds(minX: 93, minY: 0, maxX: 612, maxY: 698)),
                  (400, "e", 549.0, GlyphBounds(minX: 47, minY: -12, maxX: 502, maxY: 528)),
                  (700, "K", 696.0, GlyphBounds(minX: 77, minY: 0, maxX: 684, maxY: 698)),
                  (700, "e", 562.0, GlyphBounds(minX: 36, minY: -12, maxX: 526, maxY: 537))])
func plexInstanceGeometryMatchesTheInstancer(weight: Int, character: Character, advance: Double, bounds: GlyphBounds) throws {
    let face = try FaceResolver.bundled().outlineFace(try FaceRequest(.selector("sans.plex"), weight: weight, size: 12))
    #expect(face.face.variation.first == FontAxisValue("wght", Double(weight)))
    let outline = try face.outline(for: character.unicodeScalars.first!)
    #expect(outline.advance == advance)
    #expect(outline.bounds == bounds)
}

/// Cross-backend comparison lines for intermediate instances (compared offline from CI logs).
@Test func plexInstanceParityReport() throws {
    struct Line: Encodable { let backend: String, weight: Int, kern: Int, ids: [UInt16], x: [Double], adv: [Double], width: Double }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    for weight in [400, 600, 700] {
        for kern in [UInt32(1), 0] {
            let p = try TextRunParameters(weight: weight, slope: .upright, size: 1000, unit: .point,
                                          features: [.init(tag: try OpenTypeRequestTag("kern"), value: kern)])
            let s = try StaticFaceSelector.select(StaticFaceRequest(.selector("sans.plex"), parameters: p),
                                                  from: try FontCatalogFaceProvider.bundled())
            let run = try s.shape(sample, script: .latin)
            func r(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
            let line = Line(backend: run.backend.rawValue, weight: weight, kern: Int(kern), ids: run.glyphs.map(\.id),
                            x: run.glyphs.map { r($0.x) }, adv: run.glyphs.map { r($0.advanceX) }, width: r(run.width))
            print("CT-T01J-PARITY " + String(decoding: try encoder.encode(line), as: UTF8.self))
        }
    }
}
