// SPDX-License-Identifier: Apache-2.0
// Exercises the public API as the native typography profiles would, checks the typed
// refusals, and writes every answer as JSON for Tools/compare_reference.py.
//   swift run --package-path Integration/ProfileClient ProfileClient <output.json>
import Foundation
import Fonts
import Typography

var failures = 0
@MainActor func check(_ condition: Bool, _ what: String) {
    if !condition { failures += 1; FileHandle.standardOutput.write(Data("FAIL \(what)\n".utf8)) }  // unbuffered, so a later trap keeps it
}
/// The error `body` throws, as text; nil when it succeeds.
func refusal(_ body: () throws -> Void) -> String? {
    do { try body(); return nil } catch { return "\(error)" }
}

let resolver = try FaceResolver.bundled()
let catalog = try FontCatalog.bundled()

func family(_ id: String) -> [(sha256: String, index: UInt32, faceID: String)] {
    guard case .runtime(let f, _) = catalog.lookup(.familyID(FontFamilyID(id))) else { return [] }
    return f.faces.map { ($0.sha256, $0.faceIndex, "\($0.faceID)") }
}
func faces(_ id: String) throws -> [OutlineFace] {
    try family(id).map { try resolver.outlineFace(.familyID(id), sha256: $0.sha256, faceIndex: $0.index) }
}

// MARK: JSON forms

func elements(_ path: [GlyphPathElement]) -> [[Any]] {
    path.map {
        switch $0 {
        case .move(let a): ["M", a.x, a.y]
        case .line(let a): ["L", a.x, a.y]
        case .quadratic(let c, let e): ["Q", c.x, c.y, e.x, e.y]
        case .cubic(let a, let b, let e): ["C", a.x, a.y, b.x, b.y, e.x, e.y]
        case .close: ["Z"]
        }
    }
}
func box(_ b: GlyphBounds?) -> Any { b.map { [$0.minX, $0.minY, $0.maxX, $0.maxY] } ?? NSNull() }
func json(_ o: GlyphOutline) -> [String: Any] {
    ["glyph": Int(o.glyphID), "advance": o.advance, "bounds": box(o.bounds), "path": elements(o.path)]
}
func json(_ v: [FontAxisValue]) -> [[Any]] { v.map { [$0.tag, $0.value] } }

// MARK: Shaping

var runs: [[String: Any]] = []
@MainActor func shape(_ face: OutlineFace, _ text: String, _ script: TextScript, _ language: String?, _ features: [FontFeatureSetting] = []) {
    var entry: [String: Any] = [
        "sha256": face.face.sha256, "index": Int(face.face.faceIndex), "variation": json(face.face.variation), "text": text,
        "script": script.rawValue, "language": language ?? "", "features": features.map { [$0.tag, $0.value] as [Any] },
    ]
    do {
        let run = try face.shape(text, script: script, language: language, features: features)
        entry["backend"] = run.backend.rawValue
        entry["advance"] = run.advance
        entry["glyphs"] = run.glyphs.map { [Int($0.glyphID), $0.cluster, $0.xAdvance, $0.yAdvance, $0.xOffset, $0.yOffset] as [Any] }
    } catch {
        entry["error"] = "\(error)"
        check(false, "\(face.face.faceID) \(text) \(features): \(error)")
    }
    runs.append(entry)
}

let latinSamples = ["AV To Ty LT WA P. r, «A»", "office affluent fjord fi fl", "0123456789 10:45 1/2",
                    "€ 12.345,67 · $ 890.50", "± × ÷ ≠ ≤ ≥ ∞ ≈", "Größe Straße naïve Ångström", "Stand № 7 → 25 % ™"]
let marks = "e\u{301} o\u{308}\u{304} n\u{303} q\u{301}\u{306} x\u{302}\u{301}"
for id in ["source-sans-3", "cascadia-mono"] {
    for face in try faces(id) {
        let listed = Set(face.layoutFeatures.requestable)
        func mapped(_ s: String) -> Bool { s.unicodeScalars.allSatisfy { face.glyphID(for: $0) != nil } }
        for text in latinSamples where mapped(text) {
            for language in [nil, "en", "de"] { shape(face, text, .latin, language) }
            shape(face, text, .automatic, nil)
            // The study trials of the profiles, reduced to what the face offers.
            for trial: [(String, Int)] in [
                [("liga", 0), ("clig", 0), ("dlig", 0)], [("liga", 1), ("clig", 1), ("dlig", 1)], [("kern", 0)], [("kern", 1)],
                [("lnum", 1), ("onum", 0), ("pnum", 0), ("tnum", 1)], [("lnum", 1), ("onum", 0), ("pnum", 1), ("tnum", 0)],
                [("lnum", 0), ("onum", 1), ("pnum", 0), ("tnum", 1)], [("lnum", 0), ("onum", 1), ("pnum", 1), ("tnum", 0)],
                [("smcp", 1)], [("zero", 1)], [("frac", 1)], [("calt", 0)], [("ss01", 1)], [("case", 1)], [("sups", 1)],
            ] {
                let settings = trial.filter { listed.contains($0.0) }.map { FontFeatureSetting($0.0, $0.1) }
                if !settings.isEmpty { shape(face, text, .latin, "en", settings) }
            }
        }
        for language in ["ca", "nl", "pl", "ro", "tr", "ro-MD"] {
            shape(face, "paral·lel ij́ ćńóśź şţ fi iıİ", .latin, language)
        }
        for language in [nil, "el"] { shape(face, "Αθήνα ήλιος 12 €", .greek, language) }
        if mapped(marks), listed.isSuperset(of: ["mark", "mkmk"]) {
            shape(face, marks, .latin, "en")
            for (mark, mkmk) in [(0, 0), (1, 1), (0, 1), (1, 0)] {
                shape(face, marks, .latin, "en", [FontFeatureSetting("mark", mark), FontFeatureSetting("mkmk", mkmk)])
            }
        }
    }
}
// Localized forms, where the face has them and where it has not.
for face in try faces("roboto-serif") + faces("ibm-plex-sans") + faces("alegreya") {
    for language in ["en", "de", "ro", "ca", "tr", "nl", "pl", "vi", "ro-MD"] {
        for script in [TextScript.latin, .automatic] { shape(face, "şţ l·l fi iı íj ij ćńóśź", script, language) }
    }
}
// Legacy `kern` table without GPOS kerning.
for face in try faces("arvo") {
    check(face.layoutFeatures.hasKernTable && face.layoutFeatures.requestable.contains("kern"), "arvo kern table")
    for value in [0, 1] { shape(face, "AV To Ty", .latin, "en", [FontFeatureSetting("kern", value)]) }
}

// MARK: Feature lists, axes and instances of every linked face

var listings: [[String: Any]] = []
let linked: Set = ["sans", "serif", "slab", "effects", "emoji"]
for f in catalog.allRuntimeFamilies where f.pack.map(linked.contains) ?? true {
    for descriptor in f.faces {
        let id = f.entry.familyID.rawValue
        let face = try resolver.outlineFace(.familyID(id), sha256: descriptor.sha256, faceIndex: descriptor.faceIndex)
        let l = face.layoutFeatures
        let axes = face.variationAxes.map { a -> [Any] in [a.tag, a.name ?? "", a.minimum, a.defaultValue, a.maximum, a.isHidden] }
        let instances = face.namedInstances.map { i -> [Any] in [i.index, i.name ?? "", i.postScriptName ?? "", i.coordinates.map { $0.value }] }
        var entry: [String: Any] = ["sha256": face.face.sha256, "index": Int(face.face.faceIndex), "axes": axes, "instances": instances]
        entry["gsub"] = l.substitution
        entry["gpos"] = l.positioning
        entry["kern"] = l.hasKernTable
        listings.append(entry)
    }
}

// MARK: Variable faces

var located: [[String: Any]] = []
let letters: [Unicode.Scalar] = ["A", "K", "e", "g", "o", "s", "ä", "8", "&", "%"]
for id in ["ibm-plex-sans", "roboto-serif", "tilt-prism"] {
    for face in try faces(id) {
        var places: [[FontAxisValue]] = [[]]
        for fraction in [0.0, 0.137, 0.5, 0.731, 1.0] {
            for axis in face.variationAxes { places.append([FontAxisValue(axis.tag, axis.minimum + fraction * (axis.maximum - axis.minimum))]) }
            places.append(face.variationAxes.map { FontAxisValue($0.tag, $0.minimum + fraction * ($0.maximum - $0.minimum)) })
        }
        if id == "ibm-plex-sans" { places.append([FontAxisValue("wght", 450), FontAxisValue("wdth", 87.5)]) }
        for place in places {
            let there = try face.at(place)
            for text in ["Kerning AV To fi", "Größe 12"] { shape(there, text, .latin, "en") }
            do {
                let outlines = try there.outlines(glyphs: letters.compactMap { there.glyphID(for: $0) })
                located.append(["sha256": there.face.sha256, "index": Int(there.face.faceIndex),
                                "variation": json(there.face.variation), "glyphs": outlines.map(json)])
            } catch { check(false, "\(there.face.faceID) \(place): \(error)") }
        }
        for instance in face.namedInstances {
            let there = try face.at(namedInstance: instance.index)
            check(there.face.variation == instance.coordinates && there.face.instancePostScriptName == instance.postScriptName,
                  "\(id) instance \(instance.index)")
        }
    }
}

// MARK: Colour layers

let emoji = try faces("openmoji-color")[0]
check(emoji.face.sha256.hasPrefix("8376fee0"), "OpenMoji hash")
let sequences = ["😀", "❤️", "👍🏽", "👨‍👩‍👧", "🏳️‍🌈", "👩🏽‍🚀", "🇩🇪", "🇯🇵", "🇪🇺", "1️⃣", "🏴󠁧󠁢󠁳󠁣󠁴󠁿", "🧑‍💻", "☺️", "🌍"]
for text in sequences { shape(emoji, text, .emoji, nil) }
var ids: [UInt16] = []
for text in sequences {
    let run = try emoji.shape(text, script: .emoji, language: nil)
    check(run.glyphs.count == 1, "one glyph for \(text)")
    ids += run.glyphs.map(\.glyphID)
}
ids += stride(from: UInt16(5), to: 4400, by: 23)
let colour = try emoji.colorGlyphs(glyphs: ids).map { g -> [String: Any] in
    ["glyph": Int(g.glyphID), "advance": g.advance, "bounds": box(g.bounds), "record": g.hasColorRecord, "layers": g.layers.map { layer -> [String: Any] in
        let paint: Any = switch layer.paint {
        case .foreground: "foreground"
        case .color(let c): [Int(c.red), Int(c.green), Int(c.blue), Int(c.alpha)]
        }
        return ["paint": paint, "outline": json(layer.outline)]
    }]
}

// MARK: Paint operations

func json(_ c: GlyphPaintColor) -> [Any] {
    switch c.paint {
    case .foreground: ["foreground", c.alpha]
    case .color(let v): [[Int(v.red), Int(v.green), Int(v.blue), Int(v.alpha)], c.alpha]
    }
}
func json(_ stops: [GlyphGradientStop]) -> [[Any]] { stops.map { [$0.offset, json($0.color)] } }
func json(_ node: GlyphPaintNode) -> [Any] {
    switch node {
    case .layers(let children): ["layers", children.map { json($0) }]
    case .fill(.solid(let c)): ["solid", json(c)]
    case .fill(.linear(let a, let b, let stops, let extend)): ["linear", [a.x, a.y, b.x, b.y], json(stops), "\(extend)"]
    case .fill(.radial(let a, let r, let b, let s, let stops, let extend)): ["radial", [a.x, a.y, r, b.x, b.y, s], json(stops), "\(extend)"]
    case .fill(.sweep(let c, let start, let end, let stops, let extend)): ["sweep", [c.x, c.y, start, end], json(stops), "\(extend)"]
    case .clip(let outline, let child): ["clip", json(outline), json(child)]
    case .clipBox(let b, let child): ["clipBox", box(b), json(child)]
    case .transform(let m, let child): ["transform", [m.xx, m.yx, m.xy, m.yy, m.dx, m.dy], json(child)]
    case .composite(let source, let mode, let backdrop): ["composite", mode.rawValue, json(source), json(backdrop)]
    }
}
var painted: [[String: Any]] = []
for (id, step) in [("blobmoji-2", 41), ("fluent-flat", 47), ("openmoji-color", 311)] {
    guard case .runtime(let packed, _) = catalog.lookup(.familyID(FontFamilyID(id))) else { check(false, "\(id) missing"); continue }
    let face = try faces(id)[0], all = Array(1..<UInt16(clamping: packed.faces[0].glyphCount))
    // Every glyph of the face is read; a sample is written.
    var records = 0
    for start in stride(from: 0, to: all.count, by: 256) {
        for g in try face.paintings(glyphs: Array(all[start..<min(start + 256, all.count)])) where g.hasColorRecord {
            records += 1
            guard records % step == 1 else { continue }
            painted.append(["sha256": face.face.sha256, "glyph": Int(g.glyphID), "advance": g.advance, "clipBox": box(g.clipBox),
                            "root": g.root.map { json($0) } ?? NSNull()])
        }
    }
    check(records > 3000, "\(id) paint records: \(records)")
}

// MARK: Typed refusals

let sans = try resolver.outlineFace(.familyID("source-sans-3"), sha256: family("source-sans-3")[0].sha256)
let plex = try faces("ibm-plex-sans")[0]
let zeros = String(repeating: "0", count: 64)
for (what, actual, expected) in [
    ("wrong hash", refusal { _ = try resolver.outlineFace(.familyID("source-sans-3"), sha256: zeros) },
     "\(GlyphGeometryError.identityNotInFamily(familyID: "source-sans-3", sha256: zeros, faceIndex: 0))"),
    ("unknown axis", refusal { _ = try plex.at([FontAxisValue("opsz", 12)]) }, "\(FontVariationError.unknownAxis(tag: "opsz"))"),
    ("duplicate axis", refusal { _ = try plex.at([FontAxisValue("wght", 400), FontAxisValue("wght", 500)]) },
     "\(FontVariationError.duplicateAxis(tag: "wght"))"),
    ("value above range", refusal { _ = try plex.at([FontAxisValue("wght", 700.5)]) },
     "\(FontVariationError.coordinateOutOfRange(tag: "wght", value: 700.5, minimum: 100, maximum: 700))"),
    ("static face", refusal { _ = try sans.at([]) }, "\(FontVariationError.staticFace(faceID: sans.face.faceID))"),
    ("unknown instance", refusal { _ = try plex.at(namedInstance: 7) }, "\(FontVariationError.unknownInstance(index: 7, count: 7))"),
    ("missing glyph", refusal { _ = try sans.shape("a∥b", script: .latin, language: "en") },
     "\(RunShapingError.shaping(.missingGlyph(0x2225)))"),
    ("absent features", refusal { _ = try sans.shape("1", script: .latin, language: "en", features: [.init("tnum"), .init("lnum", 0)]) },
     "\(RunShapingError.unsupportedFeatures(["tnum", "lnum"]))"),
    ("feature value", refusal { _ = try sans.shape("1", script: .latin, language: "en", features: [.init("zero", 2)]) },
     "\(RunShapingError.invalidFeature("zero"))"),
    ("language", refusal { _ = try sans.shape("1", script: .latin, language: "tlh") }, "\(RunShapingError.unsupportedLanguage("tlh"))"),
    ("no colour", refusal { _ = try sans.colorGlyph(for: "a") }, "\(ColorGlyphError.unsupportedFormat(formats: []))"),
    ("COLR v1", refusal { _ = try faces("blobmoji-2")[0].colorGlyph(for: "😀") }, "\(ColorGlyphError.unsupportedFormat(formats: ["COLR v1"]))"),
    ("bitmap emoji", refusal { _ = try faces("noto-3d-emoji")[0].painting(for: "😀") }, "\(ColorGlyphError.unsupportedFormat(formats: ["sbix"]))"),
    ("unmapped emoji", refusal { _ = try emoji.colorGlyph(for: "\u{4E00}") }, "\(ColorGlyphError.geometry(.unmappedScalar(0x4E00)))"),
] {
    check(actual == expected, "\(what): \(actual ?? "accepted"), expected \(expected)")
}

if CommandLine.arguments.count > 1 {
    let all: [String: Any] = ["runs": runs, "listings": listings, "located": located, "color": ["sha256": emoji.face.sha256, "glyphs": colour], "painted": painted]
    try JSONSerialization.data(withJSONObject: all, options: [.sortedKeys]).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
print("PROFILE CLIENT", failures == 0 ? "PASS" : "FAIL", "\(runs.count) runs, \(listings.count) faces listed, \(located.count) locations, \(colour.count) colour glyphs, \(painted.count) paintings")
exit(failures == 0 ? 0 : 1)
