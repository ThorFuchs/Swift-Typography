// SPDX-License-Identifier: Apache-2.0
// Swift-Typography#44: the shared run "Office AV 0123" against the values HarfBuzz and
// FontTools give for the same files. The published packages are held to the same file by
// Integration/TextRunClient; this keeps the package under development to it.
import Fonts
import Foundation
import Testing
import Typography

private struct Reference: Decodable {
    struct Pair: Decodable {
        let tag: String, value: Double
        init(from decoder: any Decoder) throws {
            var c = try decoder.unkeyedContainer()
            tag = try c.decode(String.self)
            value = try c.decode(Double.self)
        }
    }
    struct Run: Decodable { let script: String, language: String?, features: [Pair], glyphs: [[Double]], advance: Double }
    struct Outline: Decodable { let glyph: UInt16, advance: Double, elements: Int, bounds: [Double]? }
    struct Face: Decodable {
        let name, query, sha256, postScriptName: String
        let weight: Int, slope: FontSlope, cssPixels, points: Double, faceIndex: UInt32
        let variation: [Pair], runs: [Run], outlines: [Outline]
    }
    let text: String, faces: [Face]

    static func load() throws -> Reference {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: root
            .appendingPathComponent("Integration/TextRunClient/Reference/office-av-0123.json")))
    }
}

struct ReferenceTextRunTests {
    @Test(arguments: ["source-sans-3-regular", "source-sans-3-bold", "source-sans-3-italic", "cascadia-mono-regular",
                      "ibm-plex-sans-regular", "ibm-plex-sans-bold", "ibm-plex-sans-450-87.5"])
    func requestLeadsToTheReferenceGlyphs(name: String) throws {
        let reference = try Reference.load(), resolver = try FaceResolver.bundled()
        let expected = try #require(reference.faces.first { $0.name == name })
        let request = try FaceRequest(.selector(expected.query), weight: expected.weight, slope: expected.slope,
                                      size: expected.cssPixels, unit: .cssPixel)
        let resolved = try resolver.resolve(request)
        #expect(resolved.sha256 == expected.sha256 && resolved.faceIndex == expected.faceIndex)
        #expect(resolved.postScriptName == expected.postScriptName && resolved.sizePoints == expected.points)
        var face = try resolver.outlineFace(request)
        if !expected.variation.isEmpty { face = try face.at(expected.variation.map { FontAxisValue($0.tag, $0.value) }) }
        #expect(face.face.sha256 == expected.sha256)
        for run in expected.runs {
            let shaped = try face.shape(reference.text, script: #require(TextScript(rawValue: run.script)), language: run.language,
                                        features: run.features.map { FontFeatureSetting($0.tag, Int($0.value)) })
            #expect(shaped.glyphs.map { [Double($0.glyphID), Double($0.cluster), $0.xAdvance, $0.yAdvance, $0.xOffset, $0.yOffset] } == run.glyphs)
            #expect(shaped.advance == run.advance)
        }
        for (outline, wanted) in zip(try face.outlines(glyphs: expected.outlines.map(\.glyph)), expected.outlines) {
            #expect(outline.advance == wanted.advance && outline.path.count == wanted.elements)
            let bounds = outline.bounds.map { [$0.minX, $0.minY, $0.maxX, $0.maxY] }
            #expect(bounds?.count == wanted.bounds?.count)
            // Curve extrema: floating-point noise only.
            #expect(zip(bounds ?? [], wanted.bounds ?? []).allSatisfy { abs($0 - $1) <= 1e-9 })
        }
    }

    /// A catalogue that promises another PostScript name than the file has is refused when
    /// the face is resolved, before anything reports the wrong name.
    @Test func resolvingChecksThePostScriptName() throws {
        let source = try String(contentsOf: FontLibrary.directory.appendingPathComponent("catalog-projection.json"), encoding: .utf8)
        let changed = source.replacingOccurrences(of: "\"SourceSans3-Regular\"", with: "\"SourceSans3-Other\"")
        #expect(changed != source)
        let resolver = FaceResolver(catalog: try FontCatalog(projection: Data(changed.utf8), root: FontLibrary.directory))
        #expect(throws: FaceSelectionError.invalidFaceBytes(faceID: "source-sans-3/regular", .identityMismatch)) {
            try resolver.resolve(FaceRequest(.selector("sans.source"), size: 12))
        }
        #expect(try resolver.resolve(FaceRequest(.selector("sans.source"), weight: 700, size: 12)).postScriptName == "SourceSans3-Bold")
    }
}
