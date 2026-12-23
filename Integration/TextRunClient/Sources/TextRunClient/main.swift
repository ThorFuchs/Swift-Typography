// SPDX-License-Identifier: Apache-2.0
// From a FaceRequest to the glyphs of "Office AV 0123", through public API only, against
// values that HarfBuzz and FontTools give for the same files (Swift-Typography#44).
//   swift run TextRunClient <reference.json> [<report.json>]
import Fonts
import Foundation
import Typography

let engine = "swift-typography 0.3.2"
/// Glyph IDs, clusters, advances and offsets must be equal. Bounds of curves are computed
/// from their extrema, in another order than FontTools does, so they may differ by noise.
let boundsTolerance = 1e-9  // font units

var failures = 0, checks = 0
@MainActor func check(_ condition: Bool, _ what: String) {
    checks += 1
    if !condition { failures += 1; FileHandle.standardOutput.write(Data("FAIL \(what)\n".utf8)) }
}
/// The error `body` throws, as text; nil when it succeeds.
func refusal(_ body: () throws -> Void) -> String? {
    do { try body(); return nil } catch { return "\(error)" }
}
func numbers(_ g: ShapedGlyph) -> [Double] { [Double(g.glyphID), Double(g.cluster), g.xAdvance, g.yAdvance, g.xOffset, g.yOffset] }
func numbers(_ b: GlyphBounds?) -> [Double]? { b.map { [$0.minX, $0.minY, $0.maxX, $0.maxY] } }
func deviation(_ a: [Double]?, _ b: [Double]?) -> Double {
    guard let a, let b, a.count == b.count else { return a == nil && b == nil ? 0 : .infinity }
    return zip(a, b).map { abs($0 - $1) }.max() ?? 0
}

/// Ink of a run in font units: each glyph's bounds at its pen position and offset.
func inkBounds(_ run: ShapedGlyphRun, in face: OutlineFace) throws -> GlyphBounds? {
    var pen = (x: 0.0, y: 0.0), box: GlyphBounds?
    for (glyph, outline) in zip(run.glyphs, try face.outlines(glyphs: run.glyphs.map(\.glyphID))) {
        if let b = outline.bounds {
            let x = pen.x + glyph.xOffset, y = pen.y + glyph.yOffset
            box = GlyphBounds(minX: min(box?.minX ?? .infinity, b.minX + x), minY: min(box?.minY ?? .infinity, b.minY + y),
                              maxX: max(box?.maxX ?? -.infinity, b.maxX + x), maxY: max(box?.maxY ?? -.infinity, b.maxY + y))
        }
        pen.x += glyph.xAdvance
        pen.y += glyph.yAdvance
    }
    return box
}

guard CommandLine.arguments.count > 1 else { print("usage: TextRunClient <reference.json> [<report.json>]"); exit(2) }
let reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let resolver = try FaceResolver.bundled()
let catalog = try FontCatalog.bundled()
let text = reference.text
var report: [[String: Any]] = [], backends = Set<String>(), largestBounds = 0.0, largestWidth = 0.0
var opened: [String: OutlineFace] = [:], keys = Set<TextRunKey>(), runCount = 0

check(resolver.projection == FontProjectionIdentity(catalogRevision: catalog.catalogRevision, catalogCommit: catalog.catalogCommit),
      "Typography and Fonts answer from one projection")

// MARK: Request, face, bytes, glyphs

for expected in reference.faces {
    let name = expected.name
    let request = try FaceRequest(.selector(expected.query), weight: expected.weight, slope: expected.slope,
                                  size: expected.cssPixels, unit: .cssPixel)
    let face = try resolver.resolve(request)

    // Fonts' own answer to the same query, and its bytes, which `verify` hashes itself.
    guard case .runtime(let family, _) = catalog.lookup(.selector(FontSelector(expected.query))),
          let descriptor = family.face(FontFaceID(face.faceID)) else { check(false, "\(name): no runtime face"); continue }
    let bytes = try catalog.verify(descriptor)
    check(face.familyID == family.entry.familyID.rawValue && face.familyVersion == family.version
          && face.canonicalSelector == expected.query, "\(name): family")
    check(face.sha256 == expected.sha256 && descriptor.sha256 == expected.sha256, "\(name): SHA-256")
    check(face.faceIndex == expected.faceIndex && descriptor.faceIndex == expected.faceIndex, "\(name): face index")
    check(face.postScriptName == expected.postScriptName && descriptor.postScriptName == expected.postScriptName, "\(name): PostScript name")
    check(face.weight == expected.weight && face.slope == expected.slope && face.unitsPerEm == expected.unitsPerEm, "\(name): style")
    check(face.sizePoints == expected.points, "\(name): \(expected.cssPixels) px are \(face.sizePoints) pt")
    let scale = expected.points / Double(expected.unitsPerEm)
    check(face.ascender == expected.ascender * scale && face.descender == expected.descender * scale
          && face.lineGap == expected.lineGap * scale, "\(name): line metrics")

    // Repeatable, and a size already in points is not converted again.
    check(try resolver.resolve(request) == face, "\(name): second call")
    let inPoints = try FaceRequest(.selector(expected.query), weight: expected.weight, slope: expected.slope, size: expected.points)
    check(try resolver.resolve(inPoints) == face, "\(name): points stay points")

    let byRequest = try resolver.outlineFace(request)
    let pinned = try resolver.outlineFace(.familyID(face.familyID), sha256: face.sha256, faceIndex: face.faceIndex, weight: face.weight)
    let drawn: OutlineFace, sources: [(String, OutlineFace)]
    if expected.variation.isEmpty {
        // The bytes that were just hashed, opened without the catalogue, must draw the same.
        let supplied = try OutlineFace(bytes: bytes, identity: SuppliedFaceIdentity(
            sha256: expected.sha256, faceIndex: expected.faceIndex, postScriptName: expected.postScriptName))
        drawn = byRequest
        sources = [("pinned identity", pinned), ("supplied bytes", supplied)]
    } else {
        drawn = try byRequest.at(expected.location)
        sources = drawn.face.variation == byRequest.face.variation ? [("request", byRequest), ("pinned identity", pinned)] : []
        check(drawn.face.variation == expected.location, "\(name): coordinates")
    }
    check(FaceKey(drawn.face) == FaceKey(byRequest.face) || !expected.variation.isEmpty, "\(name): drawn identity")
    opened[name] = drawn

    var runs: [[String: Any]] = []
    for run in expected.runs {
        let script = TextScript(rawValue: run.script)!
        let shaped = try drawn.shape(text, script: script, language: run.language, features: run.features)
        let label = "\(name) \(run.script)/\(run.language ?? "-") \(run.features.map { "\($0.tag)=\($0.value)" })"
        backends.insert(shaped.backend.rawValue)
        runCount += 1
        check(shaped.glyphs.map(numbers) == run.glyphs, "\(label): glyphs \(shaped.glyphs.map(numbers))")
        check(shaped.advance == run.advance, "\(label): advance \(shaped.advance)")
        let ink = try inkBounds(shaped, in: drawn), off = deviation(numbers(ink), run.inkBounds)
        largestBounds = max(largestBounds, off)
        check(off <= boundsTolerance, "\(label): ink \(ink as Any)")
        for (source, other) in sources {
            check(try other.shape(text, script: script, language: run.language, features: run.features) == shaped, "\(label): \(source) shapes alike")
        }
        let key = TextRunKey(text, script: script, language: run.language, features: run.features, face: drawn.face, engine: engine)
        check(keys.insert(key).inserted, "\(label): key is new")
        runs.append(["script": run.script, "language": run.language ?? NSNull(), "features": run.features.map { [$0.tag, $0.value] as [Any] },
                     "glyphs": shaped.glyphs.map(numbers), "advance": shaped.advance, "inkBounds": numbers(ink) ?? NSNull()])
    }

    // `measure` is the plain Latin run in points.
    if let plain = expected.runs.first(where: { $0.script == "latin" && $0.language == nil && $0.features.isEmpty }),
       drawn.face.variation == byRequest.face.variation {
        let off = abs(try resolver.measure(text, script: .latin, with: request).width - plain.advance * scale)
        largestWidth = max(largestWidth, off)
        check(off <= 1e-9, "\(name): measured width")
    }

    var outlines: [[String: Any]] = []
    let ours = try drawn.outlines(glyphs: expected.outlines.map(\.glyph))
    for (outline, wanted) in zip(ours, expected.outlines) {
        let off = deviation(numbers(outline.bounds), wanted.bounds)
        largestBounds = max(largestBounds, off)
        check(outline.advance == wanted.advance && outline.path.count == wanted.elements && off <= boundsTolerance,
              "\(name) glyph \(wanted.name): \(outline.advance) \(outline.path.count) \(outline.bounds as Any)")
        outlines.append(["glyph": Int(outline.glyphID), "advance": outline.advance, "elements": outline.path.count,
                         "bounds": numbers(outline.bounds) ?? NSNull()])
    }
    for (source, other) in sources {
        let theirs = try other.outlines(glyphs: expected.outlines.map(\.glyph))
        if expected.variation.isEmpty { check(theirs == ours, "\(name): \(source) draws alike") }
        else {
            // Outlines by weight are compared below, for every named instance.
            check(FaceKey(other.face) == FaceKey(drawn.face) && theirs.map(\.advance) == ours.map(\.advance), "\(name): \(source) is the same instance")
        }
    }
    report.append(["name": name, "familyID": face.familyID, "familyVersion": face.familyVersion, "faceID": face.faceID,
                   "sha256": drawn.face.sha256, "faceIndex": Int(drawn.face.faceIndex), "postScriptName": drawn.face.postScriptName,
                   "instance": drawn.face.instancePostScriptName ?? NSNull(), "variation": drawn.face.variation.map { [$0.tag, $0.value] as [Any] },
                   "points": face.sizePoints, "runs": runs, "outlines": outlines])
}

// MARK: Distinct identities

let sans = opened["source-sans-3-regular"]!, bold = opened["source-sans-3-bold"]!
let plex = opened["ibm-plex-sans-regular"]!, plexBold = opened["ibm-plex-sans-bold"]!, between = opened["ibm-plex-sans-450-87.5"]!
check(FaceKey(sans.face) != FaceKey(bold.face) && sans.face.sha256 != bold.face.sha256, "400 and 700 are two faces")
check(Set([plex, plexBold, between].map(\.face.sha256)).count == 1 && Set([plex, plexBold, between].map(\.face.postScriptName)).count == 1,
      "three instances, one file and one PostScript name")
check(Set([plex, plexBold, between].map { FaceKey($0.face) }).count == 3, "three instances, three keys")
check(plexBold.face.instancePostScriptName == "IBMPlexSans-Bold" && between.face.instancePostScriptName == nil, "instance names")
let instance = plex.namedInstances.first { $0.postScriptName == "IBMPlexSans-Bold" }!
check(try FaceKey(plex.at(namedInstance: instance.index).face) == FaceKey(plexBold.face), "named instance and coordinates agree")
// The same key for both ways to an instance, although their outlines can differ by the
// backend's rounding: a renderer that uses both must keep them apart, or use `at` only.
var routes: [String] = []
for weight in [100, 200, 300, 400, 500, 600, 700] {
    let byWeight = try resolver.outlineFace(FaceRequest(.selector("sans.plex"), weight: weight, size: 12))
    let byPlace = try plex.at([.init("wght", Double(weight))])
    let used = Array(Set(try byPlace.shape(text, script: .latin, language: "en").glyphs.map(\.glyphID))).sorted()
    let a = try byWeight.outlines(glyphs: used), b = try byPlace.outlines(glyphs: used)
    let off = zip(a, b).map { deviation(numbers($0.bounds), numbers($1.bounds)) }.max() ?? 0
    check(FaceKey(byWeight.face) == FaceKey(byPlace.face) && off <= 1, "wght \(weight): bounds off by \(off)")
    check(try byWeight.shape(text, script: .latin, language: "en") == byPlace.shape(text, script: .latin, language: "en"), "wght \(weight): one run")
    routes.append("\(weight): \(a == b ? "equal" : "bounds off by \(off)")")
}
print("IBM Plex Sans outlines, by weight against at(_:):", routes.joined(separator: ", "))
// Equal widths do not mean equal faces, and equal strings do not mean equal runs.
let mono = opened["cascadia-mono-regular"]!
check(try mono.shape(text, script: .latin).advance == mono.shape("office av 9999", script: .latin).advance, "a monospaced width names nothing")
func key(_ text: String) -> TextRunKey { TextRunKey(text, script: .latin, language: "en", features: [], face: sans.face, engine: engine) }
check("caf\u{E9}" == "cafe\u{301}" && key("caf\u{E9}") != key("cafe\u{301}"), "keys compare text by its bytes")

// MARK: Typed refusals

func resolve(_ query: FontQuery, weight: Int = 400, slope: FontSlope = .upright, features: [FontFeatureSetting] = [],
             from resolver: FaceResolver = resolver) -> String? {
    refusal { _ = try resolver.resolve(FaceRequest(query, weight: weight, slope: slope, size: 12, features: features)) }
}
/// The bundled projection with one text replaced: a catalogue that promises something else than the files hold.
func altered(_ old: String, _ new: String) throws -> FaceResolver {
    let url = FontLibrary.directory.appendingPathComponent("catalog-projection.json")
    let source = try String(contentsOf: url, encoding: .utf8), changed = source.replacingOccurrences(of: old, with: new)
    precondition(source != changed)
    return FaceResolver(catalog: try FontCatalog(projection: Data(changed.utf8), root: FontLibrary.directory))
}
let regularBytes: Data = try {
    guard case .runtime(let f, _) = catalog.lookup(.familyID("source-sans-3")) else { return Data() }
    return try catalog.verify(f.face("source-sans-3/regular")!)
}()
func supplied(_ sha256: String, index: UInt32 = 0, name: String? = nil) -> String? {
    refusal { _ = try OutlineFace(bytes: regularBytes, identity: SuppliedFaceIdentity(sha256: sha256, faceIndex: index, postScriptName: name)) }
}
let regular = sans.face.sha256, zeros = String(repeating: "0", count: 64)
var refusals: [[String]] = []
for (what, actual, expected) in [
    ("pack not linked", resolve(.selector("serif.roboto")), "\(FaceSelectionError.packNotLinked(familyID: "roboto-serif", pack: "serif"))"),
    ("unknown family", resolve(.familyID("source-sans-4")), "\(FaceSelectionError.unknown(.familyID("source-sans-4")))"),
    ("family name as selector", resolve(.selector("Source Sans 3")), "\(FaceSelectionError.unknown(.selector("Source Sans 3")))"),
    ("weight without a face", resolve(.selector("mono.default"), weight: 700),
     "\(FaceSelectionError.unavailableStyle(familyID: "cascadia-mono", weight: 700, slope: .upright))"),
    ("italic without a face", resolve(.selector("mono.default"), slope: .italic),
     "\(FaceSelectionError.unavailableStyle(familyID: "cascadia-mono", weight: 400, slope: .italic))"),
    ("weight between instances", resolve(.selector("sans.plex"), weight: 450),
     "\(FaceSelectionError.unavailableStyle(familyID: "ibm-plex-sans", weight: 450, slope: .upright))"),
    ("feature in a request", resolve(.selector("sans.source"), features: [.init("tnum")]),
     "\(FaceSelectionError.unsupportedFeatures(faceID: "source-sans-3/regular", tags: ["tnum"]))"),
    ("feature in a run", refusal { _ = try sans.shape(text, script: .latin, language: "en", features: [.init("tnum")]) },
     "\(RunShapingError.unsupportedFeatures(["tnum"]))"),
    ("malformed feature", refusal { _ = try sans.shape(text, script: .latin, language: "en", features: [.init("kerning")]) },
     "\(RunShapingError.invalidFeature("kerning"))"),
    ("feature value", refusal { _ = try sans.shape(text, script: .latin, language: "en", features: [.init("zero", 2)]) },
     "\(RunShapingError.invalidFeature("zero"))"),
    ("language", refusal { _ = try sans.shape(text, script: .latin, language: "tlh") }, "\(RunShapingError.unsupportedLanguage("tlh"))"),
    ("missing glyph", refusal { _ = try sans.shape("Office \u{2225}", script: .latin, language: "en") },
     "\(RunShapingError.shaping(.missingGlyph(0x2225)))"),
    ("unknown axis", refusal { _ = try plex.at([.init("opsz", 12)]) }, "\(FontVariationError.unknownAxis(tag: "opsz"))"),
    ("axis out of range", refusal { _ = try plex.at([.init("wght", 701)]) },
     "\(FontVariationError.coordinateOutOfRange(tag: "wght", value: 701, minimum: 100, maximum: 700))"),
    ("axis of a static face", refusal { _ = try sans.at([.init("wght", 400)]) }, "\(FontVariationError.staticFace(faceID: "source-sans-3/regular"))"),
    ("unknown instance", refusal { _ = try plex.at(namedInstance: 7) }, "\(FontVariationError.unknownInstance(index: 7, count: 7))"),
    ("pinned digest of no face", refusal { _ = try resolver.outlineFace(.familyID("source-sans-3"), sha256: zeros) },
     "\(GlyphGeometryError.identityNotInFamily(familyID: "source-sans-3", sha256: zeros, faceIndex: 0))"),
    ("pinned digest of another family", refusal { _ = try resolver.outlineFace(.familyID("source-sans-3"), sha256: mono.face.sha256) },
     "\(GlyphGeometryError.identityNotInFamily(familyID: "source-sans-3", sha256: mono.face.sha256, faceIndex: 0))"),
    ("pinned face index", refusal { _ = try resolver.outlineFace(.familyID("source-sans-3"), sha256: regular, faceIndex: 1) },
     "\(GlyphGeometryError.identityNotInFamily(familyID: "source-sans-3", sha256: regular, faceIndex: 1))"),
    ("supplied bytes, wrong digest", supplied(bold.face.sha256), "\(SuppliedFaceError.hashMismatch(expected: bold.face.sha256, actual: regular))"),
    ("supplied bytes, wrong index", supplied(regular, index: 1), "\(SuppliedFaceError.faceIndexOutOfRange(faceIndex: 1, faceCount: 1))"),
    ("supplied bytes, wrong name", supplied(regular, name: "SourceSans3-Bold"),
     "\(SuppliedFaceError.postScriptNameMismatch(expected: "SourceSans3-Bold", actual: "SourceSans3-Regular"))"),
    ("catalogue digest that the file does not have", resolve(.selector("sans.source"), from: try altered(regular, zeros)),
     "\(FaceSelectionError.invalidFaceBytes(faceID: "source-sans-3/regular", .hashMismatch))"),
    // 0.3.2 compares the name when the backend opens the face, not yet in `resolve`.
    ("catalogue name that the file does not have", refusal {
        let other = try altered("\"SourceSans3-Regular\"", "\"SourceSans3-Other\"")
        _ = try other.outlineFace(FaceRequest(.selector("sans.source"), size: 12)).shape(text, script: .latin, language: "en")
    }, "\(RunShapingError.shaping(.backendFailure))"),
] {
    check(actual == expected, "\(what): \(actual ?? "accepted"), expected \(expected)")
    refusals.append([what, actual ?? "accepted"])
}

if CommandLine.arguments.count > 2 {
    let all: [String: Any] = ["engine": engine, "backend": backends.sorted(), "text": text, "faces": report, "refusals": refusals,
                              "projection": [resolver.projection.catalogRevision, resolver.projection.catalogCommit]]
    try JSONSerialization.data(withJSONObject: all, options: [.sortedKeys, .prettyPrinted]).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
print("projection \(resolver.projection.catalogRevision) \(resolver.projection.catalogCommit)")
print("largest deviation: ink bounds \(largestBounds) units, measured width \(largestWidth) pt; glyphs, clusters, advances and offsets compared exactly")
print("TEXT RUN CLIENT \(failures == 0 ? "PASS" : "FAIL") \(backends.sorted().joined(separator: "+")): \(reference.faces.count) faces, \(runCount) runs, \(refusals.count) refusals, \(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
