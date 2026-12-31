// SPDX-License-Identifier: Apache-2.0
import Testing
import Typography

private func stack(_ family: String = "inter", weight: Int = 500) throws -> FontStack {
    try FaceResolver.bundled().fontStack(FaceRequest(.familyID(family), weight: weight, size: 12))
}

@Test func aFallbackServesOnlyWhatTheFontLacks() throws {
    let stack = try stack()
    #expect(stack.runs(in: "Label 1").map(\.text) == ["Label 1"] && stack.faces(for: ["Label 1"]).count == 1)
    let runs = stack.runs(in: "A 多言語 ⚭ B")
    #expect(runs.map(\.text) == ["A ", "多言語", " ", "⚭", " B"])
    #expect(runs.map(\.face.face.familyID) == ["inter", "adobe-source-han-sans", "inter", "libertinus-sans", "inter"])
    // Not the Arabic and Hebrew fonts, which were only asked.
    #expect(stack.faces(for: ["多言語", "A ⚭"]).map(\.face.familyID) == ["inter", "libertinus-sans", "adobe-source-han-sans"])
    #expect(stack.runs(in: "عربية").map(\.face.face.familyID) == ["ibm-plex-sans-arabic"])
}

@Test func theWidthIsTheSumOfItsRuns() throws {
    let stack = try stack()
    // Six ideographs and kana of one em each.
    #expect(try abs(stack.width(of: "多言語ラベル", size: 12) - 72) < 0.001)
    let mixed = try stack.width(of: "Ab多", size: 12), latin = try stack.width(of: "Ab", size: 12)
    #expect(abs(mixed - latin - 12) < 0.001)
}

@Test func whatNoFontHasIsAnError() throws {
    #expect(throws: GlyphGeometryError.self) { try stack().width(of: "\u{10FFFD}", size: 12) }
}

@Test func theNearestWeightIsTaken() throws {
    let resolver = try FaceResolver.bundled()
    #expect(try resolver.nearestFace(.familyID("libertinus-sans"), weight: 500).face.weight == 400)
    #expect(try resolver.nearestFace(.familyID("libertinus-sans"), weight: 600).face.weight == 700)
    #expect(throws: FaceSelectionError.self) { try resolver.nearestFace(.familyID("no-such-family"), weight: 400) }
}

@Test func arabicIsMeasuredWithItsJoinedForms() throws {
    let stack = try stack()
    let word = try stack.width(of: "عربية", size: 12), letters = try "عربية".map { try stack.width(of: String($0), size: 12) }.reduce(0, +)
    // 1976 units of 1000 per em, as uharfbuzz shapes it with IBMPlexSansArabic-Medium.
    #expect(abs(word - 1976 * 0.012) < 0.001 && word < letters)
    #expect(try stack.width(of: "שלום", size: 12) > 0)
}

@Test func aFamilyIsFoundByTheNameInItsFile() throws {
    let resolver = try FaceResolver.bundled()
    for query in FontStack.defaultFallbacks {
        #expect(try resolver.nearestFace(query, weight: 400).familyName.flatMap(resolver.query(familyNamed:)) == query)
    }
}
