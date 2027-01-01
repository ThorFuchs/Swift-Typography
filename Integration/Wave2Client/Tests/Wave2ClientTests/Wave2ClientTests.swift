// SPDX-License-Identifier: Apache-2.0
// One graph, one revision per package: the products of the typography platform used
// together from outside, through public API only (no @testable).
import DesignTokens
import DiagramEngines
import DiagramKit
import DiagramProjection
import DiagramRuntime
import Fonts
import Foundation
import Testing
import Typography
import TypographyDiagrams
import TypographyGraphics

let sourceSansRegular = "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6"
let sourceSansItalic = "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462"
let cascadiaRegular = "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1"
/// Projection of Swift-Fonts 0.3.2.
let selectedCatalogCommit = "2631dc216c8e21182fac8f427bc725b940acaa2a"

@Suite struct Wave2ClientTests {
    @Test func oneFontsProjectionAnswersEveryLayer() throws {
        let catalog = try FontCatalog.bundled()
        #expect(catalog.catalogRevision == "R1-VENDOR-R0" && catalog.catalogCommit == selectedCatalogCommit)
        #expect(try FaceResolver.bundled().projection.catalogCommit == selectedCatalogCommit)
        // The provider version names the native Typography release the adapter actually links.
        #expect(DiagramRegistry.typographyProviderVersion == "swift-typography.0.3.native")
    }

    /// The four semantic bindings of the `DesignTokens` module resolve to exact faces.
    @Test func fourSemanticBindingsResolveToExactFaces() throws {
        let theme = try DTCGResolver.typographyCandidate().resolve()
        let resolved = try theme.resolveTypography(bindings: FontBindings.candidate(), resolver: FaceResolver.bundled())
        let byRole = Dictionary(uniqueKeysWithValues: resolved.map { ($0.role.description, $0) })
        #expect(byRole["font.body"]?.face.sha256 == sourceSansRegular)
        #expect(byRole["font.emphasis"]?.face.sha256 == sourceSansItalic)
        #expect(byRole["font.code"]?.face.sha256 == cascadiaRegular)
        #expect(byRole["component.codeLabel.typography"]?.face.sha256 == cascadiaRegular)
        #expect(byRole["component.axisLabel.typography"]?.face == byRole["font.body"]?.face)
        #expect(byRole["font.body"]?.sizePoints == 12, "16 CSS px → 12 pt exactly once")
    }

    /// Document role → semantic token → typed binding → exact face → measurement →
    /// glyph geometry, with the face used at every step identified by digest and index.
    @Test func axisLabelFromRoleToGlyphs() throws {
        let theme = try DTCGResolver.typographyCandidate().resolve()
        let resolver = try FaceResolver.bundled()
        let label = try theme.resolveTypography("component.axisLabel.typography", bindings: FontBindings.candidate(),
                                                resolver: resolver)
        #expect(label.binding.query == .selector("sans.source"))
        #expect(label.request.size == 16 && label.request.unit == .cssPixel && label.sizePoints == 12)
        #expect(label.face.faceID == "source-sans-3/regular" && label.face.faceIndex == 0)

        let text = "Jan 2027"
        let measured = try resolver.measure(text, script: .latin, with: label.request)
        #expect(measured.face.sha256 == label.face.sha256 && measured.face.faceIndex == label.face.faceIndex)
        #expect(measured.width > 0 && measured.glyphCount == text.unicodeScalars.count)

        let scalars = Array(Set(text.unicodeScalars.filter { $0 != " " })).sorted { $0.value < $1.value }
            .map { String(format: "U+%04X", $0.value) }
        let snapshot = try NativeFontProvider.bundled().snapshot(
            for: TypographyGraphics.FontReference(ref: "sans.source", sha256: label.face.sha256, faceIndex: Int(label.face.faceIndex)),
            scalars: scalars)
        #expect(snapshot.identity.sha256 == label.face.sha256)
        #expect(snapshot.glyphs.map(\.scalar) == scalars, "every label scalar is mapped in the bound face")
    }

    /// The four shared gallery inputs (versioned copies of Swift-Typography-Graphics
    /// `Examples/Galleries`, see Galleries/SOURCE.json) drawn natively. Every expected
    /// scalar must be mapped; a wrong digest or face index fails.
    @Test(arguments: ["cascadia-mono-anatomy", "cascadia-mono-grid", "source-sans-3-anatomy", "source-sans-3-grid"])
    func sharedSpecimenDrawsWithTheSelectedProvider(_ name: String) throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Galleries/\(name).typography.json")
        let source = try String(contentsOf: url, encoding: .utf8)
        let options = TypographyDiagramOptions(provider: try NativeFontProvider.bundled(),
                                               providerVersion: DiagramRegistry.typographyProviderVersion)
        let language = DiagramLanguage(id: "typography")!
        let drawing = try TypographyDiagramEngine.drawing(for: DiagramRequest(language: language, source: source), options: options)
        #expect(drawing.svg.contains("<path"))
        #expect(!drawing.svg.contains("Unmapped") && !drawing.svg.contains("Not inspected"), "every expected scalar is mapped")
        #expect(drawing.provenance.providerVersion == "swift-typography.0.3.native")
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

    /// The engine's design-token theme path runs on Swift-Style-Engine. A theme gives a typography
    /// request its colours (ThemeReach.documentStyle) and leaves the source, with its face
    /// digest and scalars, untouched.
    @Test func engineThemesRunOnSwiftStyleEngine() throws {
        let projector = try Projector.bundled()
        let themes = projector.resolver.modifiers["theme"] ?? []
        #expect(themes.count >= 2)
        let source = #"{"font": {"sha256": "\#(sourceSansRegular)", "faceIndex": 0}, "scalars": [65, 97]}"#
        let request = DiagramRequest(language: DiagramLanguage(id: "typography")!, source: source)
        #expect(request.style == nil)
        for theme in themes {
            let themed = try projector.themedRequest(request, theme: ["theme": theme])
            #expect(themed.language == request.language && themed.source == request.source)
            #expect(themed.style != nil, "\(theme) reaches the drawing as a document style")
        }
    }
}
