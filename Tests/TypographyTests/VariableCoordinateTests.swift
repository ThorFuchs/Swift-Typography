// SPDX-License-Identifier: Apache-2.0
// Variable faces at arbitrary coordinates. Expected values come from the FontTools 4.69
// instancer (outlines, bounds, advances) and uharfbuzz 0.57 (shaping).
import Foundation
import Testing
@testable import Typography
#if canImport(CoreText)
import CoreText
#endif

private func variable(_ id: String) throws -> OutlineFace {
    let resolver = try FaceResolver.bundled()
    guard case .runtime(let family) = resolver.catalogProvider.lookup(.familyID(id)),
          let face = family.faces.first(where: { $0.identity.slope == .upright }) else { throw FaceSelectionError.unknown(.familyID(id)) }
    return try resolver.outlineFace(.familyID(id), sha256: face.identity.sha256, faceIndex: face.identity.faceIndex)
}
private func refusal(_ body: () throws(FontVariationError) -> OutlineFace) -> FontVariationError? {
    do { _ = try body(); return nil } catch { return error }
}

struct VariableCoordinateTests {
    @Test func axesAndNamedInstancesComeFromTheFace() throws {
        let plex = try variable("ibm-plex-sans")
        #expect(plex.variationAxes == [
            FontVariationAxis(tag: "wght", name: "Weight", minimum: 100, defaultValue: 400, maximum: 700, isHidden: false),
            FontVariationAxis(tag: "wdth", name: "Width", minimum: 75, defaultValue: 100, maximum: 100, isHidden: false),
        ])
        #expect(plex.namedInstances.map(\.index) == Array(0..<7))
        let bold = try #require(plex.namedInstances.last)
        #expect(bold.name == "Bold" && bold.postScriptName == "IBMPlexSans-Bold")
        #expect(bold.coordinates == [FontAxisValue("wght", 700), FontAxisValue("wdth", 100)])
        #expect(try variable("roboto-serif").variationAxes.map(\.tag) == ["wdth", "opsz", "wght", "GRAD"])
        #expect(try variable("tilt-prism").variationAxes.map(\.minimum) == [-45, -45])
        let sans = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("source-sans-3"), size: 12))
        #expect(sans.variationAxes.isEmpty && sans.namedInstances.isEmpty)
    }

    @Test(arguments: [
        ("ibm-plex-sans", [("wght", 450), ("wdth", 87.5)], "g", 507, [36.180419921875, -212, 501.4932861328125, 591.9481811523438]),
        ("ibm-plex-sans", [("wdth", 87.5), ("wght", 450)], "ä", 515, [39.685699462890625, -12, 486.80230712890625, 725.1338806152344]),
        ("tilt-prism", [("XROT", -20), ("YROT", 12.5)], "A", 583, [-13.911265612715429, 0.61090087890625, 593.2566546956268, 641.33447265625]),
        ("roboto-serif", [("wdth", 80), ("opsz", 36), ("wght", 350), ("GRAD", 40)], "g", 524,
         [16.891333010424205, -236.63214636765497, 516.8622583602064, 529.1166944635006]),
    ] as [(String, [(String, Double)], Character, Double, [Double])])
    func geometryFollowsTheCoordinates(id: String, place: [(String, Double)], character: Character, advance: Double, box: [Double]) throws {
        let face = try variable(id).at(place.map { FontAxisValue($0.0, $0.1) })
        #expect(Dictionary(uniqueKeysWithValues: face.face.variation.map { ($0.tag, $0.value) })
                == Dictionary(uniqueKeysWithValues: place))
        let outline = try face.outline(for: character.unicodeScalars.first!)
        let b = try #require(outline.bounds)
        #expect(outline.advance == advance)
        #expect(zip([b.minX, b.minY, b.maxX, b.maxY], box).allSatisfy { abs($0 - $1) < 1e-9 }, "\(b)")
    }

    @Test func shapingFollowsTheCoordinates() throws {
        let plex = try variable("ibm-plex-sans").at([FontAxisValue("wght", 450), FontAxisValue("wdth", 87.5)])
        let run = try plex.shape("AV To", script: .latin, language: "en")
        #expect(run.glyphs.map(\.glyphID) == [30, 51, 1001, 49, 18])
        #expect(run.glyphs.map(\.xAdvance) == [573, 588, 224, 484, 533])
        #expect(plex.face.weight == 450 && plex.metrics.xHeight == nil && plex.face.instancePostScriptName == nil)
        let tilt = try variable("tilt-prism").at([FontAxisValue("XROT", -20), FontAxisValue("YROT", 12.5)])
        #expect(try tilt.shape("AV", script: .latin, language: "en").glyphs.map(\.xAdvance) == [513, 568])
    }

    @Test func omittedAxesTakeTheirDefaultFromAnyLocation() throws {
        let plex = try variable("ibm-plex-sans")
        let there = try plex.at([FontAxisValue("wght", 650), FontAxisValue("wdth", 80)])
        #expect(try there.at([]).face.variation == [FontAxisValue("wght", 400), FontAxisValue("wdth", 100)])
        #expect(try there.at([FontAxisValue("wdth", 75)]).face.variation == [FontAxisValue("wght", 400), FontAxisValue("wdth", 75)])
        // The default location draws what the face stores.
        for scalar in "Kegä".unicodeScalars { #expect(try there.at([]).outline(for: scalar) == plex.outline(for: scalar)) }
    }

    /// A named instance is the same location however it is reached. Style requests keep their
    /// whole-unit outlines on Linux, so coordinates may differ by rounding there, nothing else.
    @Test func namedInstancesAgreeWithStyleRequests() throws {
        let plex = try variable("ibm-plex-sans")
        for instance in plex.namedInstances {
            let there = try plex.at(namedInstance: instance.index)
            let weight = Int(instance.coordinates[0].value)
            let styled = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("ibm-plex-sans"), weight: weight, size: 12))
            #expect(there.face.variation == styled.face.variation && there.face.weight == weight)
            #expect(there.face.instancePostScriptName == styled.face.instancePostScriptName)
            #expect(try there.shape("Kerning AV", script: .latin).glyphs == styled.shape("Kerning AV", script: .latin).glyphs)
            for scalar in "Keg8&ä".unicodeScalars {
                let a = try there.outline(for: scalar), b = try styled.outline(for: scalar)
                #expect(a.path.count == b.path.count && abs(a.advance - b.advance) <= 0.5)
                let boxes = try (#require(a.bounds), #require(b.bounds))
                #expect(abs(boxes.0.minX - boxes.1.minX) <= 1 && abs(boxes.0.maxX - boxes.1.maxX) <= 1
                        && abs(boxes.0.minY - boxes.1.minY) <= 1 && abs(boxes.0.maxY - boxes.1.maxY) <= 1, "\(weight) \(scalar)")
            }
        }
    }

    @Test func refusalsAreTypedAndNeverClamp() throws {
        let plex = try variable("ibm-plex-sans")
        func at(_ values: (String, Double)...) -> FontVariationError? {
            let coordinates = values.map { FontAxisValue($0.0, $0.1) }
            return refusal { () throws(FontVariationError) in try plex.at(coordinates) }
        }
        #expect(at(("opsz", 12)) == .unknownAxis(tag: "opsz"))
        #expect(at(("WGHT", 400)) == .unknownAxis(tag: "WGHT"))
        #expect(at(("wght", 400), ("wght", 500)) == .duplicateAxis(tag: "wght"))
        #expect(at(("wght", 700.001)) == .coordinateOutOfRange(tag: "wght", value: 700.001, minimum: 100, maximum: 700))
        #expect(at(("wdth", 74.9)) == .coordinateOutOfRange(tag: "wdth", value: 74.9, minimum: 75, maximum: 100))
        #expect(at(("wght", .infinity)) == .coordinateOutOfRange(tag: "wght", value: .infinity, minimum: 100, maximum: 700))
        #expect(at(("wght", 100), ("wdth", 75)) == nil && at(("wght", 700)) == nil)
        #expect(refusal { () throws(FontVariationError) in try plex.at(namedInstance: 7) } == .unknownInstance(index: 7, count: 7))
        #expect(refusal { () throws(FontVariationError) in try plex.at(namedInstance: -1) } == .unknownInstance(index: -1, count: 7))
        let sans = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("source-sans-3"), size: 12))
        #expect(refusal { () throws(FontVariationError) in try sans.at([]) } == .staticFace(faceID: "source-sans-3/regular"))
    }

    /// IBM Plex Sans "rö": −5 at the default, +1.5 at the location.
    @Test func variedAdjustmentsRoundTheVariationAlone() {
        #expect(CommonRunForm.adjustment(-3.5) { -5 } == -3)
        #expect(CommonRunForm.adjustment(-3.5) { nil } == -4)
        #expect(CommonRunForm.adjustment(3.5) { 5 } == 3)
        #expect(CommonRunForm.adjustment(-3.4) { Issue.record("not a tie"); return 0 } == -3)
        #expect(CommonRunForm.coordinate(538.5999999999999) == 538.6)
        #expect(CommonRunForm.coordinate(20.789999999999992) == 20.79 && CommonRunForm.coordinate(107.416) == 107.416)
        #expect(CommonRunForm.coordinate(-12.5) == -12.5 && CommonRunForm.coordinate(400) == 400)
        for step in 0..<1000 {
            let value = 100 + Double(step) * 0.6180339887
            #expect((CommonRunForm.coordinate(value) * 65_536).rounded() == (value * 65_536).rounded())
        }
    }

    /// What CoreText applies for the face's coordinates, to explain a refusal.
    static func applied(_ face: VerifiedStaticFace) -> String {
        #if canImport(CoreText)
        guard let descriptor = (CTFontManagerCreateFontDescriptorsFromData(face.bytes as CFData) as? [CTFontDescriptor])?.first,
              let instance = face.instance else { return "no descriptor" }
        let variation = Dictionary(uniqueKeysWithValues: instance.coordinates.map { c in
            (NSNumber(value: c.tag.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }), NSNumber(value: CommonRunForm.coordinate(c.value)))
        })
        let font = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(
            descriptor, [kCTFontVariationAttribute: variation as NSDictionary] as CFDictionary), 1000, nil)
        return "asked \(variation), CoreText applies \(CTFontCopyVariation(font) as NSDictionary? ?? [:]) as \(CTFontCopyPostScriptName(font))"
        #else
        return ""
        #endif
    }

    /// The backend opens every location, corners and fractions alike, and confirms its coordinates.
    @Test(arguments: ["ibm-plex-sans", "roboto-serif", "tilt-prism"])
    func theBackendOpensEveryLocation(id: String) throws {
        let face = try variable(id)
        for step in [0.0, 0.137, 0.5, 0.731, 1.0] {
            func value(_ a: FontVariationAxis) -> FontAxisValue { FontAxisValue(a.tag, a.minimum + step * (a.maximum - a.minimum)) }
            for place in face.variationAxes.map({ [value($0)] }) + [face.variationAxes.map(value)] {
                let there = try face.at(place).selected.face
                do { _ = try GlyphGeometryBackend.instanceAdvances(there, glyphs: [3]) }
                catch { Issue.record("\(id) \(place): \(error); \(Self.applied(there))") }
            }
        }
    }

    /// Reading `glyf` and `gvar` agrees with the platform backend, which rounds to whole units.
    @Test(arguments: ["ibm-plex-sans", "roboto-serif", "tilt-prism", "inter", "alegreya"])
    func exactOutlinesAgreeWithTheBackend(id: String) throws {
        let face = try variable(id)
        let place = face.variationAxes.map { FontAxisValue($0.tag, $0.minimum + 0.37 * ($0.maximum - $0.minimum)) }
        let there = try face.at(place)
        let ids = "AQaegß8&%äÅ".unicodeScalars.compactMap { there.glyphID(for: $0) }
        let exact = try there.contours(glyphs: ids, limit: 100_000, exact: true)
        let backend = try there.contours(glyphs: ids, limit: 100_000, exact: false)
        for (a, b) in zip(exact, backend) {
            #expect(a.path.count == b.path.count && a.advance == b.advance, "\(id) \(a.glyphID)")
            let boxes = try (#require(a.controlBounds), #require(b.controlBounds))
            #expect(abs(boxes.0.minX - boxes.1.minX) <= 1 && abs(boxes.0.maxY - boxes.1.maxY) <= 1, "\(id) \(a.glyphID)")
        }
    }
}
