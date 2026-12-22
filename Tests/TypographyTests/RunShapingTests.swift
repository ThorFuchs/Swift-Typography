// SPDX-License-Identifier: Apache-2.0
// Runs with a stated language and explicit features. Expected glyphs and positions come
// from uharfbuzz 0.57 (HarfBuzz 15); both backends must report them.
import Foundation
import Fonts
import Testing
@testable import Typography
import TypographyDigest
import TypographyOpenTypeCore
#if os(Linux)
import CTypographyHarfBuzz
#endif

private func face(_ id: String, weight: Int = 400) throws -> OutlineFace {
    try FaceResolver.bundled().outlineFace(FaceRequest(.familyID(id), weight: weight, size: 12))
}
private func refusal(_ body: () throws(RunShapingError) -> ShapedGlyphRun) -> RunShapingError? {
    do { _ = try body(); return nil } catch { return error }
}

struct RunShapingTests {
    @Test func currencyAndMathSignsBelongToLatinAndGreekRuns() throws {
        let sans = try face("source-sans-3")
        let run = try sans.shape("€ 5 ≠ 3", script: .latin)
        #expect(run.glyphs.map(\.glyphID) == [2118, 1, 1338, 1, 2175, 1, 1336])
        #expect(run.glyphs.map(\.xAdvance) == [497, 200, 497, 200, 497, 200, 497])
        #expect(run.glyphs.map(\.cluster) == [0, 3, 4, 5, 6, 9, 10])
        for sample in ["€ 12.345,67 · $ 890.50", "± × ÷ ≠ ≤ ≥ ∞ ≈"] {
            let latin = try sans.shape(sample, script: .latin, language: "en").glyphs
            #expect(try latin == sans.shape(sample, script: .automatic).glyphs)
        }
        #expect(try sans.shape("12 €", script: .greek).glyphs.count == 4)
        // Letters of another script stay outside, and an accepted sign still needs a glyph.
        #expect(refusal { () throws(RunShapingError) in try sans.shape("α", script: .latin, language: nil) } == .shaping(.unsupportedScalar(0x3B1)))
        #expect(refusal { () throws(RunShapingError) in try sans.shape("∥", script: .latin, language: nil) } == .shaping(.missingGlyph(0x2225)))
    }

    @Test(arguments: [
        ("en", "şţ", [475, 484]), ("ro", "şţ", [477, 484]), ("ro-MD", "şţ", [477, 484]),
        ("en", "l·l", [413, 749, 413]), ("ca", "l·l", [549, 413]), ("de", "fi", [919]), ("tr", "fi", [383, 903]),
        ("en", "ćńóśź", [351, 423, 431, 473, 533]), ("pl", "ćńóśź", [1176, 1177, 1178, 1179, 1180]),
    ] as [(String, String, [UInt16])])
    func languageSelectsLocalizedForms(language: String, text: String, ids: [UInt16]) throws {
        #expect(try face("roboto-serif").shape(text, script: .latin, language: language).glyphs.map(\.glyphID) == ids)
    }

    @Test func omittedLanguageAndFeaturesEqualThePlainCall() throws {
        let sans = try face("source-sans-3")
        for (text, script) in [("AV office e\u{301}", TextScript.latin), ("Αθήνα", .greek), ("x = α", .automatic)] {
            #expect(try sans.shape(text, script: script, language: nil, features: []) == sans.shape(text, script: script))
        }
        #expect(try sans.shape("ήλιος", script: .greek, language: "el") == sans.shape("ήλιος", script: .greek))
    }

    @Test func markAttachmentCanBeSwitchedOff() throws {
        let sans = try face("source-sans-3")
        func offsets(_ mark: Int, _ mkmk: Int) throws -> [[Double]] {
            let run = try sans.shape("x\u{302}\u{301}", script: .latin, language: "en",
                                     features: [FontFeatureSetting("mark", mark), FontFeatureSetting("mkmk", mkmk)])
            #expect(run.glyphs.map(\.glyphID) == [51, 2400] && run.glyphs.map(\.xAdvance) == [446, 0])
            return run.glyphs.map { [$0.xOffset, $0.yOffset] }
        }
        #expect(try offsets(1, 1) == [[0, 0], [-223, 0]])
        #expect(try offsets(0, 0) == [[0, 0], [0, 0]])
        #expect(try offsets(0, 1) == [[0, 0], [0, 0]])
        #expect(try offsets(1, 0) == [[0, 0], [-223, 0]])
        // A face request keeps refusing them.
        #expect(throws: FaceSelectionError.unsupportedFeatures(faceID: "source-sans-3/regular", tags: ["mark"])) {
            try FaceResolver.bundled().resolve(FaceRequest(.familyID("source-sans-3"), size: 12, features: [.init("mark", 0)]))
        }
    }

    /// The CoreText form of "f" + acute, and what both backends report for it.
    @Test func attachedMarksLeaveTheAdvanceToTheirBase() throws {
        let sfnt = try face("source-sans-3").selected.face.raw.sfnt
        #expect(sfnt.isMarkGlyph(2304) && sfnt.isMarkGlyph(2400) && !sfnt.isMarkGlyph(33) && !sfnt.isMarkGlyph(.max))
        let split = [RawPositionedTextGlyph(id: 33, cluster: 0, x: 0, y: 0, advanceX: 218, advanceY: 50),
                     RawPositionedTextGlyph(id: 2304, cluster: 0, x: 218, y: 50, advanceX: 74, advanceY: -50),
                     RawPositionedTextGlyph(id: 36, cluster: 2, x: 292, y: 0, advanceX: 246, advanceY: 0)]
        let whole = CommonRunForm.attachingMarks(split) { sfnt.isMarkGlyph($0) }
        #expect(whole.map(\.advanceX) == [292, 0, 246] && whole.map(\.advanceY) == [0, 0, 0])
        #expect(whole.map(\.x) == [0, 218, 292] && whole.map(\.y) == [0, 50, 0])
    }

    @Test func accentsComposeAsFarAsTheFaceMaps() {
        func composed(_ text: String, _ mapped: Set<Unicode.Scalar>) -> [String] {
            CommonRunForm.composing(text.unicodeScalars.enumerated().map { ($0.element, $0.offset) }) { mapped.contains($0) }
                .map { "\(String($0.scalar.value, radix: 16)):\($0.offset)" }
        }
        #expect(composed("o\u{308}\u{304}x", ["\u{F6}"]) == ["f6:0", "304:2", "78:3"])
        #expect(composed("o\u{308}\u{304}", ["\u{F6}", "\u{22B}"]) == ["22b:0"])
        #expect(composed("q\u{301}\u{306}", ["\u{F6}"]) == ["71:0", "301:1", "306:2"])
        // A mark of the same class in between blocks composition; one of another class does not.
        #expect(composed("o\u{304}\u{308}", ["\u{F6}"]) == ["6f:0", "304:1", "308:2"])
        #expect(composed("q\u{323}\u{308}", ["\u{F6}"]) == ["71:0", "323:1", "308:2"])
        #expect(composed("o\u{323}\u{308}", ["\u{F6}"]) == ["f6:0", "323:1"])
    }

    /// Marks that CoreText places by its own estimate return to the pen; `mkmk` still stacks.
    @Test func estimatedMarksReturnToThePen() {
        let run = [RawPositionedTextGlyph(id: 1, cluster: 0, x: 0, y: 0, advanceX: 555, advanceY: 0),
                   RawPositionedTextGlyph(id: 9, cluster: 0, x: 242.5, y: 25.2, advanceX: 0, advanceY: 0),
                   RawPositionedTextGlyph(id: 9, cluster: 0, x: 277.5, y: 273.7, advanceX: 0, advanceY: 0)]
        let plain = CommonRunForm.withoutEstimatedMarks(run, isMark: { $0 == 9 }) { _ in nil }
        #expect(plain.map(\.x) == [0, 555, 555] && plain.map(\.y) == [0, 0, 0])
        let stacked = CommonRunForm.withoutEstimatedMarks(run, isMark: { $0 == 9 }) { _ in (-70, 350) }
        #expect(stacked.map(\.x) == [0, 555, 485] && stacked.map(\.y) == [0, 0, 350])
        // The first mark at the pen: `mkmk` alone, which stays as reported.
        let attached = [run[0], run[1].moved(x: 555, y: 0), run[2]]
        #expect(CommonRunForm.withoutEstimatedMarks(attached, isMark: { $0 == 9 }) { _ in nil }.map(\.x) == [0, 555, 277.5])
    }

    /// Arvo "AV" as CoreText and HarfBuzz divide a legacy kerning value of −102, and an odd one.
    @Test func legacyKerningIsSharedByThePair() {
        func shared(_ kern: Double) -> [RawPositionedTextGlyph] {
            CommonRunForm.sharingLegacyKerning([.init(id: 1, cluster: 0, x: 0, y: 0, advanceX: 1542 + kern, advanceY: 0),
                                                .init(id: 2, cluster: 1, x: 1542 + kern, y: 0, advanceX: 1485, advanceY: 0)],
                                               unit: 1, isMark: { _ in false }) { $0 == 1 ? 1542 : 1485 }
        }
        #expect(shared(-102).map(\.advanceX) == [1491, 1434] && shared(-102).map(\.x) == [0, 1440])
        #expect(shared(-5).map(\.advanceX) == [1539, 1483] && shared(0).map(\.advanceX) == [1542, 1485])
    }

    @Test func runFeaturesTakePrecedenceOverTheRequest() throws {
        let request = try FaceRequest(.familyID("source-sans-3"), size: 12, features: [.init("liga", 0), .init("zero", 1)])
        let requested = try FaceResolver.bundled().outlineFace(request)
        let plain = try face("source-sans-3")
        let both = [FontFeatureSetting("liga", 1), FontFeatureSetting("zero", 1)]
        #expect(try requested.shape("office 0", script: .latin, language: "en", features: [.init("liga", 1)]).glyphs
                == plain.shape("office 0", script: .latin, language: "en", features: both).glyphs)
    }

    @Test func layoutFeaturesNameWhatTheFaceHas() throws {
        let sans = try face("source-sans-3").layoutFeatures
        #expect(!sans.hasKernTable && sans.positioning.contains("kern") && sans.substitution.contains("onum"))
        #expect(Set(sans.requestable).isSuperset(of: ["kern", "liga", "onum", "pnum", "mark", "mkmk"]))
        #expect(Set(sans.requestable).isDisjoint(with: ["clig", "lnum", "tnum", "locl", "ccmp"]))
        #expect(sans.requestable == sans.requestable.sorted())
        // Arvo kerns through a legacy table only.
        let arvo = try face("arvo")
        #expect(arvo.layoutFeatures.hasKernTable && !arvo.layoutFeatures.positioning.contains("kern"))
        func advances(_ kern: Int) throws -> [Double] {
            try arvo.shape("AV", script: .latin, language: "en", features: [.init("kern", kern)]).glyphs.map(\.xAdvance)
        }
        #expect(try advances(0) == [1542, 1485])
        #expect(try advances(1).reduce(0, +) == 1542 + 1485 - 102)
    }

    @Test func refusalsAreTyped() throws {
        let sans = try face("source-sans-3")
        func shaped(_ language: String? = nil, _ features: [FontFeatureSetting] = [], _ script: TextScript = .latin) -> RunShapingError? {
            refusal { () throws(RunShapingError) in try sans.shape("1", script: script, language: language, features: features) }
        }
        #expect(shaped(nil, [.init("clig"), .init("onum"), .init("tnum", 0)]) == .unsupportedFeatures(["clig", "tnum"]))
        #expect(shaped(nil, [.init("locl", 0)]) == .unsupportedFeatures(["locl"]))
        #expect(shaped(nil, [.init("onum", 2)]) == .invalidFeature("onum"))
        #expect(shaped(nil, [.init("onum"), .init("onum", 0)]) == .invalidFeature("onum"))
        #expect(shaped(nil, [.init("on")]) == .invalidFeature("on"))
        for language in ["", "xx", "de_DE", "de-", "de-Latn-DE", "zh", "ja"] { #expect(shaped(language) == .unsupportedLanguage(language)) }
        #expect(shaped("en", [], .japanese) == .unsupportedLanguage("en"))
        #expect(shaped("ja", [], .japanese) == nil && shaped("zh-Hant", [], .automatic) == nil && shaped("DE-at") == nil)
    }

    /// CoreText shapes with a GPOS whose mark features are emptied. Every runtime face must
    /// allow that, and HarfBuzz must read such a table as `mark` = `mkmk` = 0.
    @Test func emptiedMarkFeaturesEqualDisabledOnes() throws {
        let catalog = try FontCatalog.bundled(), resolver = FaceResolver(catalog: catalog)
        var checked = 0
        for family in catalog.allRuntimeFamilies {
            guard let descriptor = family.faces.first else { continue }
            let id = family.entry.familyID.rawValue
            let raw = try resolver.outlineFace(.familyID(id), sha256: descriptor.sha256, faceIndex: descriptor.faceIndex).selected.face.raw
            let tags = raw.positioning.features.intersection(["mark", "mkmk"])
            for set in [tags, ["mark"], ["mkmk"]] where !set.isEmpty && set.isSubset(of: tags) {
                let table = try raw.sfnt.table("GPOS")
                let emptied = try #require(try OpenTypeLayoutDirectory.emptying(set, in: table), "\(id)")
                #expect(emptied.count == table.count && emptied != table)
                checked += 1
            }
        }
        #expect(checked > 100)

        let sans = try face("source-sans-3").selected
        let table = try #require(try OpenTypeLayoutDirectory.emptying(["mark", "mkmk"], in: sans.face.raw.sfnt.table("GPOS")))
        let bytes = Data(try #require(sans.face.raw.sfnt.fileBytes(replacing: "GPOS", with: table)))
        let copy = try OutlineFace(bytes: bytes, identity: SuppliedFaceIdentity(sha256: Digest.hex(Digest.sha256(bytes))))
        let off = [FontFeatureSetting("mark", 0), FontFeatureSetting("mkmk", 0)]
        for text in ["e\u{301} q\u{301}\u{306} x\u{302}\u{301}", "AV To"] {
            #expect(try copy.shape(text, script: .latin).glyphs == OutlineFace(sans).shape(text, script: .latin, language: nil, features: off).glyphs)
        }
    }

    #if os(Linux)
    @Test func languageTagsAreHarfBuzzs() {
        for (language, expected) in ShapingLanguage.table.merging(ShapingLanguage.cjk.values.map { ($0.tag, $0.openType) }, uniquingKeysWith: { a, _ in a }) {
            var count: UInt32 = 3, scripts: UInt32 = 0
            var tags = [hb_tag_t](repeating: 0, count: 3)
            hb_ot_tags_from_script_and_language(HB_SCRIPT_LATIN, hb_language_from_string(language, -1), &scripts, nil, &count, &tags)
            let names = tags.prefix(Int(count)).map { tag in String(decoding: (0..<4).map { UInt8(truncatingIfNeeded: tag >> (24 - 8 * UInt32($0))) }, as: UTF8.self) }
            #expect(names.first == expected, "\(language): \(names)")
        }
    }
    #endif
}
