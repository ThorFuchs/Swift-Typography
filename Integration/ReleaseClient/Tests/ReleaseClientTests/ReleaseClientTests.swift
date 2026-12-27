// SPDX-License-Identifier: Apache-2.0
// The published tags together, through public API only. What this graph cannot show
// (semantic font bindings, the diagram engine) is listed in README.md, not faked here.
import DesignTokens
import DiagramKit
import Fonts
import Foundation
import Testing
import Typography
import TypographyDiagrams
import TypographyGraphics

let sourceSansRegular = "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6"
let cascadiaRegular = "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1"
/// Provider evidence names the released Typography it links.
let providerVersion = "swift-typography.0.3.3.native"

@Suite struct ReleaseClientTests {
    /// Fonts 0.3.2's bundled projection is the one Typography 0.3.3 resolves against.
    @Test func oneProjectionForFontsAndTypography() throws {
        let catalog = try FontCatalog.bundled()
        let projection = try FaceResolver.bundled().projection
        #expect(projection.catalogCommit == catalog.catalogCommit && projection.catalogRevision == catalog.catalogRevision)
        print("projection", catalog.catalogRevision, catalog.catalogCommit)
        let face = try FaceResolver.bundled().resolve(FaceRequest(.selector("sans.source"), size: 16, unit: .cssPixel))
        #expect(face.sha256 == sourceSansRegular && face.faceID == "source-sans-3/regular" && face.sizePoints == 12)
    }

    /// The four shared gallery inputs (copies of Swift-Typography-Graphics 0.4.0
    /// `Examples/Galleries`, see Galleries/SOURCE.json) drawn by the released native
    /// provider over the released Typography. A wrong digest or face index fails.
    @Test(arguments: ["cascadia-mono-anatomy", "cascadia-mono-grid", "source-sans-3-anatomy", "source-sans-3-grid"])
    func sharedSpecimenDrawsFromTags(_ name: String) throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Galleries/\(name).typography.json")
        let source = try String(contentsOf: url, encoding: .utf8)
        let options = TypographyDiagramOptions(provider: try NativeFontProvider.bundled(), providerVersion: providerVersion)
        let language = DiagramLanguage(id: "typography")!
        let drawing = try TypographyDiagramEngine.drawing(for: DiagramRequest(language: language, source: source), options: options)
        #expect(drawing.svg.contains("<path"))
        #expect(!drawing.svg.contains("Unmapped") && !drawing.svg.contains("Not inspected"), "every expected scalar is mapped")
        #expect(drawing.provenance.providerVersion == providerVersion)
        let sha = name.hasPrefix("cascadia") ? cascadiaRegular : sourceSansRegular
        #expect(drawing.provenance.faces.map(\.sha256) == [sha])
        let other = sha == cascadiaRegular ? sourceSansRegular : cascadiaRegular
        for wrong in [source.replacingOccurrences(of: sha, with: other),
                      source.replacingOccurrences(of: "\"faceIndex\": 0", with: "\"faceIndex\": 1")] {
            #expect(wrong != source)
            #expect(throws: (any Error).self) {
                try TypographyDiagramEngine.drawing(for: DiagramRequest(language: language, source: wrong), options: options)
            }
        }
    }

    /// The `DesignTokens` module of Swift-Styles 1.0.0 carries the semantic font bindings: every bound role of the
    /// typography candidate resolves to an exact face of the released Typography and Fonts.
    @Test func stylesBindsRolesToExactFaces() throws {
        let theme = try DTCGResolver.typographyCandidate().resolve()
        let bindings = try FontBindings.candidate()
        let resolved = try theme.resolveTypography(bindings: bindings, resolver: FaceResolver.bundled())
        #expect(resolved.count == bindings.bindings.count)
        let body = try theme.resolveTypography("font.body", bindings: bindings, resolver: FaceResolver.bundled())
        #expect(body.face.faceID == "source-sans-3/regular" && body.face.sha256 == sourceSansRegular)
        let code = try theme.resolveTypography("font.code", bindings: bindings, resolver: FaceResolver.bundled())
        #expect(code.face.faceID == "cascadia-mono/regular" && code.face.sha256 == cascadiaRegular)
        print("Swift-Styles 1.0.0 bound roles:", resolved.map { "\($0.face.faceID) \($0.sizePoints) pt" }.joined(separator: "; "))
    }
}
