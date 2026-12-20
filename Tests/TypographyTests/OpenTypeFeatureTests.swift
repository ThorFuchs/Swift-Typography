// SPDX-License-Identifier: Apache-2.0
// CT-T01H: explicit OpenType features must have their documented effect on the
// backend under test (CoreText on Apple, HarfBuzz on Linux), checked against the
// face's own cmap/hmtx, and be refused where the face does not list them.
import Foundation
import Testing
@testable import Typography

private func selected(_ q: FaceQuery = .selector("sans.source"), slope: RequestedFontSlope = .upright,
                      size: Double = 20, features: [(String, UInt32)] = []) throws -> SelectedStaticFace {
    let p = try TextRunParameters(weight: 400, slope: slope, size: size, unit: .point,
                                  features: try features.map { .init(tag: try OpenTypeRequestTag($0.0), value: $0.1) })
    return try StaticFaceSelector.select(StaticFaceRequest(q, parameters: p), from: try FontCatalogFaceProvider.bundled())
}

private func nominal(_ s: SelectedStaticFace, _ text: String) throws -> [UInt16] {
    try text.unicodeScalars.map { try s.face.raw.glyph(for: $0.value) }
}

@Test func faceFeatureListsComeFromTheFontTables() throws {
    let regular = try selected().face.raw.layoutFeatureTags
    #expect(regular.isSuperset(of: ["kern", "liga", "pnum", "onum", "zero", "smcp", "locl", "mark"]))
    #expect(!regular.contains("tnum"))  // Source Sans 3 figures are tabular by default
    let italic = try selected(slope: .italic).face.raw.layoutFeatureTags
    #expect(!italic.contains("smcp"))
    let mono = try selected(.selector("mono.default")).face.raw.layoutFeatureTags
    #expect(mono.contains("zero") && mono.contains("calt") && !mono.contains("kern"))
}

@Test func numericFeaturesChangeFiguresOnTheBackend() throws {
    let digits = "0123456789"
    let base = try selected().shape(digits, script: .latin)
    let defaultAdvances = Set(base.glyphs.map(\.advanceX))
    #expect(defaultAdvances.count == 1)  // tabular by default
    let proportional = try selected(features: [("pnum", 1)]).shape(digits, script: .latin)
    #expect(Set(proportional.glyphs.map(\.advanceX)).count > 1)
    #expect(proportional.glyphs.map(\.id) != base.glyphs.map(\.id))
    let oldstyle = try selected(features: [("onum", 1)]).shape(digits, script: .latin)
    #expect(oldstyle.glyphs.map(\.id) != base.glyphs.map(\.id))
    for q in [FaceQuery.selector("sans.source"), .selector("mono.default")] {
        let s = try selected(q, features: [("zero", 1)])
        let run = try s.shape("0", script: .latin)
        let zeroGlyph = try nominal(s, "0")[0]
        #expect(run.glyphs.count == 1 && run.glyphs[0].id != zeroGlyph, "\(s.faceID)")
    }
}

@Test func smallCapsLigaturesAndKerningFollowTheRequest() throws {
    let smcp = try selected(features: [("smcp", 1)])
    let abc = try nominal(smcp, "abc")
    #expect(try smcp.shape("abc", script: .latin).glyphs.map(\.id) != abc)

    let ligated = try selected().shape("office", script: .latin)
    #expect(ligated.glyphs.count < 6)
    let noLiga = try selected(features: [("liga", 0)])
    let separate = try noLiga.shape("office", script: .latin)
    let office = try nominal(noLiga, "office")
    #expect(separate.glyphs.map(\.id) == office)

    let s = try selected(size: 100)
    let nominalWidth = try nominal(s, "AV").reduce(0.0) { $0 + Double(try s.face.raw.advance(for: $1)) / 10 }
    let kerned = try s.shape("AV", script: .latin)
    #expect(kerned.width < nominalWidth - 0.5)
    let unkerned = try selected(size: 100, features: [("kern", 0)]).shape("AV", script: .latin)
    #expect(abs(unkerned.width - nominalWidth) < 0.01)
}

@Test func unsupportedFeaturesAreTypedFailures() throws {
    func failure(_ q: FaceQuery = .selector("sans.source"), slope: RequestedFontSlope = .upright,
                 features: [(String, UInt32)]) -> FaceSelectionFailure? {
        do { _ = try selected(q, slope: slope, features: features); return nil } catch let e as FaceSelectionFailure { return e } catch { return nil }
    }
    #expect(failure(features: [("tnum", 1)]) == .unsupportedFeatures(faceID: "source-sans-3/regular", tags: ["tnum"]))
    #expect(failure(slope: .italic, features: [("smcp", 1)]) == .unsupportedFeatures(faceID: "source-sans-3/italic", tags: ["smcp"]))
    #expect(failure(.selector("mono.default"), features: [("kern", 0)]) == .unsupportedFeatures(faceID: "cascadia-mono/regular", tags: ["kern"]))
    #expect(failure(features: [("locl", 0)]) == .unsupportedFeatures(faceID: "source-sans-3/regular", tags: ["locl"]))
    #expect(failure(features: [("aalt", 1)]) == .unsupportedFeatures(faceID: "source-sans-3/regular", tags: ["aalt"]))
    #expect(failure(features: [("salt", 2)]) == .unsupportedFeatures(faceID: "source-sans-3/regular", tags: ["salt"]))
}

@Test func publicFeatureRequestsResolveAndMeasure() throws {
    let resolver = try FaceResolver.bundled()
    let figures = try FaceRequest(.selector("sans.source"), size: 20, features: [FontFeatureSetting("pnum")])
    let m = try resolver.measure("1111", script: .latin, with: figures)
    let tabular = try resolver.measure("1111", script: .latin, with: FaceRequest(.selector("sans.source"), size: 20))
    #expect(m.width < tabular.width)
    #expect(throws: FaceSelectionError.unsupportedFeatures(faceID: "source-sans-3/regular", tags: ["tnum"])) {
        try resolver.resolve(FaceRequest(.selector("sans.source"), size: 12, features: [FontFeatureSetting("tnum")]))
    }
    #expect(throws: FaceRequestError.invalidFeature("pnum")) {
        try FaceRequest(.selector("sans.source"), size: 12, features: [FontFeatureSetting("pnum"), FontFeatureSetting("pnum", 0)])
    }
    #expect(throws: FaceRequestError.invalidFeature("salt")) {
        try FaceRequest(.selector("sans.source"), size: 12, features: [FontFeatureSetting("salt", 2)])
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let json = String(decoding: try encoder.encode(figures), as: UTF8.self)
    #expect(json.contains(#""features":[{"tag":"pnum","value":1}]"#))
    #expect(try JSONDecoder().decode(FaceRequest.self, from: Data(json.utf8)) == figures)
}

/// Cross-backend comparison lines for feature runs (compared offline from CI logs).
@Test func featureParityReport() throws {
    struct Line: Encodable { let backend: String, face: String, features: String, ids: [UInt16], x: [Double], width: Double }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let cases: [(FaceQuery, [(String, UInt32)], String)] = [
        (.selector("sans.source"), [("pnum", 1)], "0123456789"), (.selector("sans.source"), [("onum", 1)], "0123456789"),
        (.selector("sans.source"), [("smcp", 1)], "Small Caps"), (.selector("sans.source"), [("liga", 0)], "office"),
        (.selector("sans.source"), [("kern", 0)], "AV To"), (.selector("mono.default"), [("zero", 1)], "1000"),
    ]
    for (q, features, text) in cases {
        let s = try selected(q, size: 24, features: features)
        let run = try s.shape(text, script: .latin)
        func r(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
        let line = Line(backend: run.backend.rawValue, face: s.faceID, features: features.map { "\($0.0)=\($0.1)" }.joined(separator: ","),
                        ids: run.glyphs.map(\.id), x: run.glyphs.map { r($0.x) }, width: r(run.width))
        print("CT-T01H-PARITY " + String(decoding: try encoder.encode(line), as: UTF8.self))
    }
}
