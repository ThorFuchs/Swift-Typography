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
let providerVersion = "swift-typography.0.2.0.native"

@Suite struct ReleaseClientTests {
    /// Fonts 0.3.0's bundled projection is the one Typography 0.2.0 resolves against.
    @Test func oneProjectionForFontsAndTypography() throws {
        let catalog = try FontCatalog.bundled()
        let projection = try FaceResolver.bundled().projection
        #expect(projection.catalogCommit == catalog.catalogCommit && projection.catalogRevision == catalog.catalogRevision)
        print("projection", catalog.catalogRevision, catalog.catalogCommit)
        let face = try FaceResolver.bundled().resolve(FaceRequest(.selector("sans.source"), size: 16, unit: .cssPixel))
        #expect(face.sha256 == sourceSansRegular && face.faceID == "source-sans-3/regular" && face.sizePoints == 12)
    }

    /// The four shared gallery inputs (copies of Swift-Typography-Graphics 0.1.0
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

    /// DesignTokens 0.2.1 predates the semantic font bindings (Wave 2, unreleased). Its
    /// themes still resolve; its legacy `.font` values go through Typography 0.2.0's
    /// legacy request and either name an exact face or fail with a typed reason. Family
    /// names in `fontFamily` and typography values have no exact face in this release.
    @Test func designTokens021ResolvesOnTypography020() throws {
        let resolver = try FaceResolver.bundled()
        let tokens = try DTCGResolver.candidate()
        var outcomes: [String] = [], families = Set<String>()
        for theme in tokens.modifiers["theme"] ?? [""] {
            let resolved = try tokens.resolve(context: theme.isEmpty ? [:] : ["theme": theme])
            for (path, value) in resolved.values.sorted(by: { "\($0.key)" < "\($1.key)" }) {
                if case .fontFamily(let name) = value { families.insert(name) }
                if case .typography(let style) = value { families.insert(style.fontFamily) }
                guard case .font(let reference) = value else { continue }
                do {
                    let face = try resolver.resolve(try FaceRequest(reference, size: 12))
                    outcomes.append("\(theme) \(path) → \(face.faceID)")
                } catch {
                    outcomes.append("\(theme) \(path) → \(error)")
                }
            }
            #expect(!resolved.values.isEmpty)
        }
        print("DesignTokens 0.2.1 font values:", outcomes.isEmpty ? "none" : outcomes.joined(separator: "; "),
              "| family names without a face binding:", families.sorted().joined(separator: ", "))
    }
}
