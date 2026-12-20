// SPDX-License-Identifier: Apache-2.0
// CT-T01G diagnostic: which CoreText language input applies Source Sans 3's
// polytonic-only `locl` (grek/PGR, lookup 44: etatonos 865 → uni1F75 994) to
// modern Greek. HarfBuzz with language `el` keeps 865. Prints one line per variant.
#if canImport(CoreText) && canImport(CoreGraphics)
import CoreText
import Foundation
import Testing
@testable import Typography

@Test func coreTextGreekLanguageVariantsForEtaTonos() throws {
    let resolver = try FontCatalogFaceProvider.bundled()
    let request = StaticFaceRequest(.selector("sans.source"),
                                    parameters: try TextRunParameters(weight: 400, slope: .upright, size: 12, unit: .point))
    let selected = try StaticFaceSelector.select(request, from: resolver)
    let font = try verifiedCoreTextFont(selected.face, size: 12)
    let noLocl = CTFontCreateCopyWithAttributes(font, 12, nil, CTFontDescriptorCreateWithAttributes([
        kCTFontFeatureSettingsAttribute: [[kCTFontOpenTypeFeatureTag: "locl", kCTFontOpenTypeFeatureValue: 0]]
    ] as CFDictionary))
    let variants: [(String, CTFont, String?)] = [
        ("none", font, nil), ("el", font, "el"), ("el-GR", font, "el-GR"), ("ell", font, "ell"),
        ("en", font, "en"), ("und", font, "und"), ("grc", font, "grc"), ("el+locl0", noLocl, "el"),
    ]
    for (name, f, language) in variants {
        var attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): f]
        if let language { attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "βήτα", attributes: attributes))
        var ids: [CGGlyph] = []
        for case let run as CTRun in CTLineGetGlyphRuns(line) as NSArray {
            var g = [CGGlyph](repeating: 0, count: CTRunGetGlyphCount(run))
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &g)
            ids += g
        }
        print("CT-T01G-LOCL \(name) \(ids)")
        #expect(ids.count == 4)
    }
}
#endif
