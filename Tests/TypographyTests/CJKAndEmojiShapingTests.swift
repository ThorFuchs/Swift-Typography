// SPDX-License-Identifier: Apache-2.0
// CT-T01K: CJK runs (Source Han Sans, regional faces of one collection, with the
// language selecting `locl` forms) and emoji presentation sequences (ZWJ, variation
// selectors, skin-tone modifiers, flags, keycaps) through the public resolver.
// Expected glyphs, clusters and advances come from HarfBuzz 11 / uharfbuzz 0.57 with
// the same script-run split (ShapingRunScript); both backends must report them.
import Foundation
import Testing
@testable import Typography

private let size = 100.0

private func shaped(_ request: FaceRequest, _ text: String, _ script: TextScript) throws -> StaticShapedRun {
    try FaceResolver.bundled().selectFace(request).shape(text, script: script.internalScript)
}

private let cjkCases: [(String, TextScript, String, [UInt16], [Int], Double)] = [
    ("sourcehansanssc-regular", TextScript.simplifiedChinese, "\u{76F4}\u{9AA8}\u{4ECA}\u{5929}\u{5929}\u{6C14}\u{5F88}\u{597D}\u{FF0C}ABC\u{3002}", [27881, 45129, 9796, 14099, 14099, 22970, 17403, 14246, 59066, 34, 35, 36, 1403], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], 11903),
    ("sourcehansanstc-regular", TextScript.traditionalChinese, "\u{76F4}\u{9AA8}\u{81FA}\u{7063}\u{7684}\u{5929}\u{6C23}\u{5F88}\u{597D}\u{3002}", [27881, 45130, 33326, 24828, 27707, 14099, 22993, 17403, 14247, 63159], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], 10000),
    ("sourcehansans-regular", TextScript.japanese, "\u{76F4}\u{9AA8}\u{300C}\u{65E5}\u{672C}\u{8A9E}\u{300D}\u{306E}\u{30C6}\u{30AD}\u{30B9}\u{30C8}\u{3001}ABC\u{3002}", [27880, 45128, 1413, 20230, 20765, 37865, 1414, 1510, 1596, 1571, 1583, 1598, 1402, 34, 35, 36, 1403], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16], 15853),
    ("sourcehansansk-regular", TextScript.korean, "\u{C9C1}\u{ACE8} \u{D55C}\u{AD6D}\u{C5B4} \u{D14D}\u{C2A4}\u{D2B8}, \u{76F4}\u{9AA8}.", [55236, 47851, 63121, 58207, 47984, 54199, 63121, 57168, 53415, 57531, 63127, 63121, 27880, 45128, 63129], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14], 10758),
    ("sourcehansanssc-bold", TextScript.simplifiedChinese, "\u{76F4}\u{9AA8}\u{4ECA}\u{5929}", [27881, 45129, 9796, 14099], [0, 1, 2, 3], 4000),
    ("sourcehansanssc-regular", TextScript.simplifiedChinese, "\u{76F4}\u{9AA8}", [27881, 45129], [0, 1], 2000),
    ("sourcehansanssc-regular", TextScript.traditionalChinese, "\u{76F4}\u{9AA8}", [27881, 45130], [0, 1], 2000),
    ("sourcehansanssc-regular", TextScript.japanese, "\u{76F4}\u{9AA8}", [27880, 45128], [0, 1], 2000),
    ("sourcehansanssc-regular", TextScript.korean, "\u{76F4}\u{9AA8}", [27880, 45128], [0, 1], 2000),
]

@Test(arguments: cjkCases)
func cjkRunsShapeExactlyInTheStatedLanguage(face: String, script: TextScript, text: String,
                                            ids: [UInt16], clusters: [Int], units: Double) throws {
    let request = try FaceRequest(.selector("language.cjk"), size: size, face: face)
    let run = try shaped(request, text, script)
    #expect(run.glyphs.map(\.id) == ids)
    #expect(run.glyphs.map(\.utf16Range.lowerBound) == clusters)
    #expect(abs(run.width - units * size / 1000) < 1e-3, "\(run.width)")
    let measured = try FaceResolver.bundled().measure(text, script: script, with: request)
    #expect(measured.glyphCount == ids.count && measured.width == run.width)
}

/// The same two Han characters take their regional forms from the language alone.
@Test func cjkLanguageSelectsRegionalForms() throws {
    let request = try FaceRequest(.selector("language.cjk"), size: size, face: "sourcehansanssc-regular")
    let forms = try [TextScript.simplifiedChinese, .traditionalChinese, .japanese, .korean].map {
        try shaped(request, "\u{76F4}\u{9AA8}", $0).glyphs.map(\.id)
    }
    #expect(Set(forms.map { $0[1] }).count == 3)
}

@Test func cjkRunsRefuseScalarsOutsideCJK() throws {
    let request = try FaceRequest(.selector("language.cjk"), size: size, face: "sourcehansans-regular")
    #expect(throws: TextMeasurementError.unsupportedScalar(0x0627)) {
        try FaceResolver.bundled().measure("\u{65E5}\u{0627}", script: .japanese, with: request)
    }
    #expect(throws: TextMeasurementError.unsupportedScalar(0x65E5)) {
        try FaceResolver.bundled().measure("A\u{65E5}", script: .latin, with: request)
    }
}

private let emojiCases: [(String, String, [UInt16], [Int], Double, Double)] = [
    ("emoji.classic", "\u{1F600}", [884], [0], 512, 512),
    ("emoji.classic", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", [6223], [0], 512, 512),
    ("emoji.classic", "\u{1F1E9}\u{1F1EA}", [1956], [0], 512, 512),
    ("emoji.classic", "\u{1F44D}\u{1F3FD}", [5278], [0], 512, 512),
    ("emoji.classic", "1\u{FE0F}\u{20E3}", [14544], [0], 512, 512),
    ("emoji.classic", "\u{2764}\u{FE0F}", [167], [0], 512, 512),
    ("emoji.classic", "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}", [4759], [0], 512, 512),
    ("emoji.3d", "\u{1F600}", [884], [0], 2550, 2048),
    ("emoji.3d", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", [2032], [0], 2550, 2048),
    ("emoji.3d", "\u{1F1E9}\u{1F1EA}", [1606], [0], 2550, 2048),
    ("emoji.3d", "\u{1F44D}\u{1F3FD}", [1979], [0], 2550, 2048),
    ("emoji.3d", "1\u{FE0F}\u{20E3}", [1495], [0], 2550, 2048),
    ("emoji.3d", "\u{2764}\u{FE0F}", [168], [0], 2550, 2048),
    ("emoji.3d", "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}", [1921], [0], 2550, 2048),
    ("emoji.3d", "\u{1F600} \u{1F44D}\u{1F3FD}", [884, 3, 1979], [0, 2, 3], 7650, 2048),
    ("emoji.flat", "\u{1F600}", [1851], [0], 1275, 1024),
    ("emoji.flat", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", [1713, 1714, 1712], [0, 0, 0], 3825, 1024),
    ("emoji.flat", "\u{1F44D}\u{1F3FD}", [2348], [0], 1275, 1024),
    ("emoji.flat", "1\u{FE0F}\u{20E3}", [10], [0], 1275, 1024),
    ("emoji.flat", "\u{2764}\u{FE0F}", [2805], [0], 1275, 1024),
    ("emoji.flat", "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}", [138], [0], 1275, 1024),
    ("emoji.flat", "\u{1F600} \u{1F44D}\u{1F3FD}", [1851, 1, 2348], [0, 2, 3], 3825, 1024),
    ("emoji.editorial", "\u{1F600}", [2222], [0], 1320, 1024),
    ("emoji.editorial", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", [1268], [0], 1320, 1024),
    ("emoji.editorial", "\u{1F1E9}\u{1F1EA}", [140], [0], 1320, 1024),
    ("emoji.editorial", "\u{1F44D}\u{1F3FD}", [941], [0], 1320, 1024),
    ("emoji.editorial", "1\u{FE0F}\u{20E3}", [43], [0], 1320, 1024),
    ("emoji.editorial", "\u{2764}\u{FE0F}", [4120], [0], 1320, 1024),
    ("emoji.editorial", "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}", [739], [0], 1320, 1024),
    ("emoji.editorial", "\u{1F600} \u{1F44D}\u{1F3FD}", [2222, 1, 941], [0, 2, 3], 3915, 1024),
    ("emoji.playful", "\u{1F600}", [2028], [0], 1275, 1024),
    ("emoji.playful", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", [985], [0], 1275, 1024),
    ("emoji.playful", "\u{1F1E9}\u{1F1EA}", [4101], [0], 1275, 1024),
    ("emoji.playful", "\u{1F44D}\u{1F3FD}", [620], [0], 1275, 1024),
    ("emoji.playful", "1\u{FE0F}\u{20E3}", [20], [0], 1275, 1024),
    ("emoji.playful", "\u{2764}\u{FE0F}", [4019], [0], 1275, 1024),
    ("emoji.playful", "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}", [470], [0], 1275, 1024),
    ("emoji.playful", "\u{1F600} \u{1F44D}\u{1F3FD}", [2028, 1, 620], [0, 2, 3], 3825, 1024),
]

@Test(arguments: emojiCases)
func emojiSequencesShapeAsOneCluster(selector: String, text: String, ids: [UInt16], clusters: [Int],
                                      units: Double, unitsPerEm: Double) throws {
    let request = try FaceRequest(.selector(selector), size: size, resourceKind: .emoji)
    let run = try shaped(request, text, .emoji)
    #expect(run.glyphs.map(\.id) == ids)
    #expect(run.glyphs.map(\.utf16Range.lowerBound) == clusters)
    #expect(abs(run.width - units * size / unitsPerEm) < 1e-3, "\(run.width)")
}

/// A face without the sequence's parts refuses it; nothing falls back to another face.
@Test(arguments: [
    ("emoji.classic", "\u{1F600} \u{1F44D}\u{1F3FD}", 0x20),
    ("emoji.flat", "\u{1F1E9}\u{1F1EA}", 0x1F1E9),
])
func emojiWithoutAGlyphIsATypedFailure(selector: String, text: String, scalar: UInt32) throws {
    let request = try FaceRequest(.selector(selector), size: size, resourceKind: .emoji)
    #expect(throws: TextMeasurementError.missingGlyph(scalar)) {
        try FaceResolver.bundled().measure(text, script: .emoji, with: request)
    }
}

@Test func emojiRunsRefuseLetters() throws {
    let request = try FaceRequest(.selector("emoji.classic"), size: size, resourceKind: .emoji)
    #expect(throws: TextMeasurementError.unsupportedScalar(0x41)) {
        try FaceResolver.bundled().measure("A\u{1F600}", script: .emoji, with: request)
    }
}

/// Cross-backend comparison lines (compared offline from CI logs). A case that fails
/// prints its error instead, so one refusal does not hide the other lines.
@Test func cjkAndEmojiParityReport() throws {
    struct Line: Encodable {
        let backend: String, request: String, script: String, text: [String]
        let ids: [UInt16], clusters: [Int], x: [Double], advances: [Double], width: Double, error: String?
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    func r(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
    let probes = ["\u{2764}", "1\u{20E3}", "1\u{FE0F}", "\u{1F3F3}\u{200D}\u{1F308}", "\u{1F468}\u{200D}\u{1F469}"]
    let selectors = ["emoji.classic", "emoji.3d", "emoji.flat", "emoji.editorial", "emoji.playful"]
    let requests: [(FaceRequest, String, String, TextScript)] = try cjkCases.map {
        (try FaceRequest(.selector("language.cjk"), size: size, face: $0.0), $0.0, $0.2, $0.1)
    } + emojiCases.map { (try FaceRequest(.selector($0.0), size: size, resourceKind: .emoji), $0.0, $0.1, .emoji) }
      + selectors.flatMap { sel in probes.map { (try! FaceRequest(.selector(sel), size: size, resourceKind: .emoji), sel, $0, TextScript.emoji) } }
    for (request, name, text, script) in requests {
        let scalars = text.unicodeScalars.map { String($0.value, radix: 16, uppercase: true) }
        let line: Line
        do {
            let run = try shaped(request, text, script)
            line = Line(backend: run.backend.rawValue, request: name, script: script.rawValue, text: scalars,
                        ids: run.glyphs.map(\.id), clusters: run.glyphs.map(\.utf16Range.lowerBound),
                        x: run.glyphs.map { r($0.x) }, advances: run.glyphs.map { r($0.advanceX) }, width: r(run.width), error: nil)
        } catch {
            line = Line(backend: "", request: name, script: script.rawValue, text: scalars, ids: [], clusters: [], x: [],
                        advances: [], width: 0, error: String(describing: error))
        }
        print("CT-T01K-PARITY " + String(decoding: try encoder.encode(line), as: UTF8.self))
    }
}
