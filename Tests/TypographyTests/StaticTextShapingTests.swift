// SPDX-License-Identifier: Apache-2.0
// Test-only custody witness, not a runtime registry. Expected values independently
// inspected from the bundled OTF blobs at Swift-Fonts d7ea8b18820b9f7ec47a8f9b4ada144568e5847a.
import Foundation
import Fonts
import Testing
@testable import Typography

private struct PinnedStaticFixture: Sendable {
    let family: String
    let path: String
    let identity: StaticFaceIdentity
    func bytes() throws -> Data {
        guard let asset = try FontLibrary.family(id: family), asset.files.contains(path) else {
            throw StaticTextError.invalidIdentity
        }
        return try Data(contentsOf: FontLibrary.url(of: path))
    }
    func face() throws -> VerifiedStaticFace {
        try VerifiedStaticFace(bytes: bytes(), expected: identity)
    }
    func parameters(_ size: Double = 20) throws -> TextRunParameters {
        try TextRunParameters(weight: identity.weight, slope: identity.slope, size: size, unit: .point)
    }
}

private let fixtures: [PinnedStaticFixture] = [
    .init(family: "source-sans-3", path: "SourceSans3/SourceSans3-Regular.otf",
        identity: .init(sha256: "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6", faceIndex: 0, postScriptName: "SourceSans3-Regular",
                        unitsPerEm: 1000, glyphCount: 2478, weight: 400, slope: .upright)),
    .init(family: "source-sans-3", path: "SourceSans3/SourceSans3-It.otf",
        identity: .init(sha256: "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462", faceIndex: 0, postScriptName: "SourceSans3-It",
                        unitsPerEm: 1000, glyphCount: 1998, weight: 400, slope: .italic)),
    .init(family: "cascadia-mono", path: "CascadiaMono/CascadiaMono-Regular.otf",
        identity: .init(sha256: "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1", faceIndex: 0, postScriptName: "CascadiaMono-Regular",
                        unitsPerEm: 2048, glyphCount: 4319, weight: 400, slope: .upright))
]

@Test func pinnedStaticOTFsExposeCheckedMetricsAndIdentity() throws {
    for f in fixtures {
        let face = try f.face()
        #expect(face.identity == f.identity)
        #expect(face.raw.sfnt.outlineFormat == "CFF")
        #expect(face.raw.sfnt.unitsPerEm == f.identity.unitsPerEm)
        #expect(face.raw.xHeight.map { $0 > 0 } == true)
        for scalar in ["A", "α", "é", "0"] {
            let code = try #require(scalar.unicodeScalars.first).value
            let glyph = try face.raw.glyph(for: code)
            #expect(glyph != 0)
            #expect(try face.raw.advance(for: glyph) > 0)
        }
        var changed = try f.bytes()
        changed[changed.startIndex] ^= 1
        #expect(throws: StaticTextError.changedBytes) { try VerifiedStaticFace(bytes: changed, expected: f.identity) }
    }
}

@Test func exactStaticFacesShapeLatinGreekAndCombiningWithoutFallback() throws {
    for f in fixtures {
        let face = try f.face(), parameters = try f.parameters()
        for (text, script) in [("office AV München", StaticTextScript.latin), ("Αλφα", .greek), ("e\u{0301}", .latin)] {
            let run = try StaticTextShaper.shape(text, face: face, parameters: parameters, script: script)
            #expect(run.face == f.identity)
            #expect(run.text == text)
            #expect(run.sizePoints == 20)
            #expect(run.width > 0 && run.width.isFinite)
            #expect(!run.glyphs.isEmpty)
            #expect(run.glyphs.allSatisfy {
                $0.id > 0 && Int($0.id) < f.identity.glyphCount &&
                $0.utf16Range.lowerBound >= 0 && $0.utf16Range.upperBound <= text.utf16.count
            })
            #expect(run.glyphs.map(\.utf16Range.lowerBound).min() == 0)
            #expect(run.glyphs.map(\.utf16Range.upperBound).max() == text.utf16.count)
            #if os(Linux)
            #expect(run.backend == .harfBuzzFreeType)
            #else
            #expect(run.backend == .coreText)
            #endif
        }
    }
}

@Test func staticFaceScalesOneGlyphFromRawDesignUnits() throws {
    for f in fixtures {
        let face = try f.face()
        let rawGlyph = try face.raw.glyph(for: 65)
        let advance = try face.raw.advance(for: rawGlyph)
        for size in [12.0, 24.0, 36.0] {
            let run = try StaticTextShaper.shape("A", face: face, parameters: f.parameters(size), script: .latin)
            #expect(run.glyphs.count == 1)
            #expect(run.glyphs.first?.id == rawGlyph)
            #expect(abs(run.width - Double(advance) * size / Double(f.identity.unitsPerEm)) <= 0.1)
        }
    }
}

@Test func staticShaperRejectsMissingCoverageUnsupportedStyleAxesFeaturesAndTracking() throws {
    let f = fixtures[0], face = try f.face(), params = try f.parameters()
    #expect(throws: StaticTextError.missingGlyph(0x0378)) {
        try StaticTextShaper.shape("\u{0378}", face: face, parameters: params, script: .greek)
    }
    #expect(throws: StaticTextError.unsupportedScalar(0x4E00)) {
        try StaticTextShaper.shape("一", face: face, parameters: params, script: .latin)
    }
    let italic = try TextRunParameters(weight: 400, slope: .italic, size: 20, unit: .point)
    let axes = try TextRunParameters(weight: 400, slope: .upright, size: 20, unit: .point,
        axes: [.init(tag: .init("wght"), value: 400)])
    let feature = try TextRunParameters(weight: 400, slope: .upright, size: 20, unit: .point,
        features: [.init(tag: .init("tnum"), value: 1)])
    let tracking = try TextRunParameters(weight: 400, slope: .upright, size: 20, unit: .point, letterSpacingPoints: 1)
    for incompatible in [italic, axes, feature, tracking] {
        #expect(throws: StaticTextError.unsupportedParameters) {
            try StaticTextShaper.shape("A", face: face, parameters: incompatible, script: .latin)
        }
    }
}

@Test func staticShaperRejectsFalsePSIdentityAndOverBudgetInputsAndAllowsEmpty() throws {
    let f = fixtures[0]
    let id = f.identity
    let falsePS = StaticFaceIdentity(sha256: id.sha256, faceIndex: 0, postScriptName: "Wrong-PostScript-Name",
        unitsPerEm: id.unitsPerEm, glyphCount: id.glyphCount, weight: id.weight, slope: id.slope)
    let bad = try VerifiedStaticFace(bytes: f.bytes(), expected: falsePS)
    #expect(throws: StaticTextError.invalidIdentity) {
        try StaticTextShaper.shape("A", face: bad, parameters: f.parameters(), script: .latin)
    }
    let face = try f.face()
    let empty = try StaticTextShaper.shape("", face: face, parameters: f.parameters(), script: .latin)
    #expect(empty.width == 0 && empty.glyphs.isEmpty)
    #expect(throws: StaticTextError.unsupportedParameters) {
        try StaticTextShaper.shape(String(repeating: "A", count: 1025), face: face, parameters: f.parameters(), script: .latin)
    }
}

 
@Test func detachedGlyphContoursPreserveActualShapedOccurrencesAndWhitespace() throws {
    for f in fixtures {
        let face = try f.face()
        for (text, script) in [("O O", StaticTextScript.latin), ("office AV", .latin), ("Αλφα", .greek), ("e\u{0301}", .latin), ("", .latin)] {
            let run = try StaticTextShaper.shape(text, face: face, parameters: f.parameters(), script: script)
            let outlined = try StaticGlyphOutliner.outline(run, face: face)
            #expect(outlined.outlines.count == run.glyphs.count)
            for (occurrence, glyph) in zip(outlined.outlines, run.glyphs) {
                #expect(occurrence.glyph.id == glyph.id)
                #expect(occurrence.glyph.utf16Range == glyph.utf16Range)
                #expect(occurrence.glyph.x == glyph.x && occurrence.glyph.y == glyph.y)
                #expect(occurrence.glyph.advanceX == glyph.advanceX && occurrence.glyph.advanceY == glyph.advanceY)
            }
            if text == "O O" {
                #expect(outlined.outlines.count == 3)
                #expect(outlined.outlines[0].contour.commands.count > 4)
                #expect(outlined.outlines[1].contour.commands.isEmpty)
                #expect(outlined.outlines[1].glyph.advanceX > 0)
                #expect(outlined.outlines[0].contour == outlined.outlines[2].contour)
            }
            let svg = try StaticOutlineSVG.fragment(outlined, baseline: .init(x: 10, y: 30))
            #expect(svg.hasPrefix("<g transform=\"translate(10.0 30.0) scale(1 -1)\">"))
            #expect(!svg.contains("<text"))
            #expect(svg.components(separatedBy: "<path ").count - 1 == outlined.outlines.filter { !$0.contour.commands.isEmpty }.count)
        }
    }
}

@Test func glyphContoursRefuseWrongFaceAndInvalidGeometry() throws {
    let a = try fixtures[0].face(), b = try fixtures[1].face()
    let run = try StaticTextShaper.shape("O", face: a, parameters: fixtures[0].parameters(), script: .latin)
    #expect(throws: StaticOutlineError.incompatibleRun) { try StaticGlyphOutliner.outline(run, face: b) }
    let p = OutlinePoint(x: 1, y: 2), q = OutlinePoint(x: 3, y: 4)
    let malformedContours: [[GlyphContourCommand]] = [[.line(p)], [.move(p), .line(q)], [.move(p), .close],
        [.move(.init(x: .infinity, y: 0)), .line(q), .close], [.move(p), .move(q), .line(p), .close]]
    for malformed in malformedContours {
        #expect(throws: StaticOutlineError.invalidContour) { try GlyphContour(malformed) }
    }
    #expect(throws: StaticOutlineError.limitExceeded) {
        try GlyphContour(Array(repeating: .close, count: GlyphContour.maximumCommands + 1))
    }
    let valid = try GlyphContour([.move(.init(x: -0.0, y: 0)), .quad(control: p, end: q), .cubic(control1: q, control2: p, end: .init(x: 0, y: 0)), .close])
    #expect(StaticOutlineSVG.pathData(valid) == "M0 0 Q1.0 2.0 3.0 4.0 C3.0 4.0 1.0 2.0 0 0 Z")
    let outlined = try StaticGlyphOutliner.outline(run, face: a)
    #expect(throws: StaticOutlineError.invalidContour) {
        try StaticOutlineSVG.fragment(outlined, baseline: .init(x: .nan, y: 0))
    }
}

@Test func staticOutlinesScaleWithoutReshapingOrFitting() throws {
    let f = fixtures[0], face = try f.face()
    let small = try StaticGlyphOutliner.outline(StaticTextShaper.shape("O", face: face, parameters: f.parameters(20), script: .latin), face: face)
    let large = try StaticGlyphOutliner.outline(StaticTextShaper.shape("O", face: face, parameters: f.parameters(40), script: .latin), face: face)
    let a = try #require(small.outlines.first), b = try #require(large.outlines.first)
    #expect(a.glyph.id == b.glyph.id)
    #expect(a.contour.commands.count == b.contour.commands.count)
    func points(_ command: GlyphContourCommand) -> [OutlinePoint] {
        switch command {
        case .move(let a), .line(let a): return [a]
        case .quad(let a, let b): return [a, b]
        case .cubic(let a, let b, let c): return [a, b, c]
        case .close: return []
        }
    }
    for (small, large) in zip(a.contour.commands, b.contour.commands) {
        #expect(points(small).count == points(large).count)
        for (s, l) in zip(points(small), points(large)) {
            #expect(abs(s.x * 2 - l.x) < 0.1)
            #expect(abs(s.y * 2 - l.y) < 0.1)
        }
    }
}
