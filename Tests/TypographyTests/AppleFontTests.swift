// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import Typography
import TypographyDigest
import TypographySwiftUI
#if canImport(CoreText)
import CoreText
import SwiftUI
#endif

@Test(arguments: [("Source Sans 3", "source-sans-3"), ("inter", "inter"), ("mono.default", "cascadia-mono"), ("ibm-plex-sans", "ibm-plex-sans")])
func aFamilyIsFoundByTheNameInAStyle(name: String, id: String) throws {
    #expect(try FaceResolver.bundled().query(familyNamed: name) == .familyID(id))
}

@Test func anUnknownFamilyNameIsNotReplaced() throws {
    let resolver = try FaceResolver.bundled()
    #expect(resolver.query(familyNamed: "Helvetica Neue") == nil && resolver.query(familyNamed: "") == nil)
}

@Test func fontDataIsTheVerifiedFile() throws {
    let face = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("inter"), weight: 600, size: 12))
    #expect(Digest.sha256(face.fontData).map { String(format: "%02x", $0) }.joined() == face.face.sha256)
}

#if canImport(CoreText)
/// Core Text lays out a line with the loaded font in the width that the package measures, at any size and weight.
@Test(arguments: [("source-sans-3", 400), ("inter", 400), ("inter", 600), ("cascadia-mono", 400)], [11.0, 48.0])
func coreTextFontMeasuresLikeThePackage(family: (id: String, weight: Int), size: Double) throws {
    let resolver = try FaceResolver.bundled(), text = "Hamburgefonstiv AV 2026"
    let request = try FaceRequest(.familyID(family.id), weight: family.weight, size: size)
    let font = try resolver.outlineFace(request).coreTextFont(size: size)
    #expect(Double(CTFontGetSize(font)) == size)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
    let measured = try resolver.measure(text, script: .latin, with: request).width
    #expect(abs(CTLineGetTypographicBounds(line, nil, nil, nil) - measured) < size * 0.01)
}

/// A font that a view keeps stays intact while others are loaded and dropped.
@Test func aKeptFontSurvivesTheLoadingOfOthers() throws {
    let resolver = try FaceResolver.bundled()
    func font(_ family: String) throws -> CTFont { try resolver.outlineFace(FaceRequest(.familyID(family), size: 11)).coreTextFont(size: 11) }
    func width(_ font: CTFont) -> Double {
        CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: "Hamburgefonstiv AV 2026", attributes: [.init(kCTFontAttributeName as String): font])), nil, nil, nil)
    }
    let kept = try font("inter"), before = width(kept)
    for _ in 0..<50 {
        try autoreleasepool { _ = width(try font("cascadia-mono")) }
        #expect(width(kept) == before)
    }
}

@Test func swiftUITakesACatalogueFace() throws {
    let face = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("inter"), weight: 600, size: 17))
    _ = try Font(face, size: 17)
    #expect(throws: GlyphGeometryError.self) { try Font(face, size: 0) }
}

/// `Text` really draws the face: its natural width is that of the measured line, not that of the system font.
@MainActor @Test func textIsDrawnInTheCatalogueFace() throws {
    let resolver = try FaceResolver.bundled(), text = "Hamburgefonstiv"
    let request = try FaceRequest(.familyID("cascadia-mono"), size: 40)
    let renderer = ImageRenderer(content: Text(verbatim: text).font(try Font(try resolver.outlineFace(request), size: 40)).fixedSize())
    let image = try #require(renderer.cgImage)
    let measured = try resolver.measure(text, script: .latin, with: request).width
    #expect(abs(Double(image.width) - measured) <= 2)
}
#endif
