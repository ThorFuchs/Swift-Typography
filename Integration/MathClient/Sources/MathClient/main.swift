// SPDX-License-Identifier: Apache-2.0
// External Math client. Opens the 38 unchanged font files of Swift Math Engine 1.0.1
// through public Typography API only, checks them against FontTools references,
// compares Math's own SVG glyph contours, and records everything a later backend
// comparison needs in dump.json (release and candidate, CoreText and HarfBuzz).
//
//   MATH_CLIENT_WORK   directory with samples.json, probe.json, cases.json; outputs go here
//   MATH_CLIENT_FONTS  the Math checkout's Sources directory (font bytes, read only)
import Foundation
import Fonts
import FontPackMath
import SwiftMathNative
import Typography

struct Sample: Decodable {
    let id, name, path, sha, postScriptName: String
    let math: Bool
    let upem: Int
    let cmap: [[Int]]
    let widths: [Int]
}

let environment = ProcessInfo.processInfo.environment
let work = URL(fileURLWithPath: environment["MATH_CLIENT_WORK"] ?? ".", isDirectory: true)
let fontsRoot = URL(fileURLWithPath: environment["MATH_CLIENT_FONTS"] ?? ".build/checkouts/Swift-Math-Engine/Sources",
                    isDirectory: true)

func input(_ name: String) throws -> Data { try Data(contentsOf: work.appendingPathComponent(name)) }
func output(_ data: Data, _ name: String) throws { try data.write(to: work.appendingPathComponent(name)) }
func fail(_ message: String) -> Never {
    print("FAIL", message)
    exit(1)
}

let samples = try JSONDecoder().decode([Sample].self, from: input("samples.json"))
guard samples.count == 38, samples.filter(\.math).count == 2 else { fail("expected 38 files, 2 math") }

// Math's own contract for caller-supplied STIX bytes (unchanged 1.0.1 behaviour).
try checkSuppliedFonts(in: fontsRoot.appendingPathComponent("SwiftMathOpenTypeResources/Resources"))

let local = FaceResolver(catalog: try FontCatalog(projection: input("probe.json"), root: fontsRoot))
let bundled = try FaceResolver.bundled()

// MARK: Dump records (compared across Typography versions and backends by diff_dumps.py)

struct GlyphRecord: Codable, Equatable {
    let advance: Double
    let bounds: [Double]?
    let path: String
}
struct ShapedRecord: Codable, Equatable {
    let glyph: UInt16
    let cluster: Int
    let utf16: [Int]
    let x, y, dx, dy: Double
}
struct FaceRecord: Codable {
    let name, sha256, postScriptName: String
    let familyName, styleName: String?
    let unitsPerEm: Int
    let metrics: [Double?]
    let cmap: Int
    let glyphs: [String: GlyphRecord]
    let shaping: [String: [ShapedRecord]]
    let shapingErrors: [String: String]
}
struct Dump: Codable {
    var typography: String
    var backend: String
    var faces: [FaceRecord] = []
    var svgGlyphs = 0
    var svgUniqueGlyphs = 0
    var avatar: [String: [Double]] = [:]
    var katexT: [String: Double] = [:]
    var suppliedFaces: Int?
}

func commands(_ path: [GlyphPathElement]) -> String {
    func xy(_ p: GlyphPoint) -> String { "\(p.x) \(p.y)" }
    return path.map {
        switch $0 {
        case .move(let p): "M\(xy(p))"
        case .line(let p): "L\(xy(p))"
        case .quadratic(let c, let p): "Q\(xy(c)) \(xy(p))"
        case .cubic(let a, let b, let p): "C\(xy(a)) \(xy(b)) \(xy(p))"
        case .close: "Z"
        }
    }.joined(separator: " ")
}

/// Latin strings shaped in every text face; unmapped text is recorded as the typed error.
let shapingStrings = ["AVATAR", "Wolf fi ffl", "x+1=2", "(a,b)", "Ta.Vo"]
#if TYPOGRAPHY_SUPPLIED_FACES
let typographyVariant = "candidate"
#else
let typographyVariant = "0.2.0"
#endif
var dump = Dump(typography: typographyVariant, backend: "")
var mappings = 0, glyphs = 0, empty = 0, matched = 0, issues = 0

@MainActor
func check(_ sample: Sample) throws {
    let face = try local.outlineFace(.familyID(sample.id), sha256: sample.sha, resourceKind: sample.math ? .math : .text)
    let pack = sample.math ? try bundled.outlineFace(.familyID(sample.id), sha256: sample.sha, resourceKind: .math) : nil
    guard face.metrics.unitsPerEm == sample.upem, pack == nil || pack?.metrics == face.metrics,
          face.face.postScriptName == sample.postScriptName else {
        print(sample.name, "metrics or name mismatch")
        issues += 1
        return
    }
    var cmapOK = 0
    for pair in sample.cmap {
        guard let scalar = Unicode.Scalar(pair[0]), face.glyphID(for: scalar) == UInt16(pair[1]) else {
            print(sample.name, "cmap mismatch", pair)
            issues += 1
            continue
        }
        cmapOK += 1
    }
    mappings += cmapOK
    var records: [String: GlyphRecord] = [:]
    // ID zero is .notdef and outside the public outline contract.
    for start in stride(from: 1, to: sample.widths.count, by: 128) {
        let ids = (start..<min(start + 128, sample.widths.count)).map { UInt16($0) }
        let paths = try face.outlines(glyphs: ids)
        guard paths.count == ids.count else {
            print(sample.name, "incomplete batch", start)
            issues += 1
            continue
        }
        if let pack {
            if try pack.outlines(glyphs: ids) == paths { matched += ids.count } else {
                print(sample.name, "pack mismatch", start)
                issues += 1
            }
        }
        for (id, path) in zip(ids, paths) {
            if path.glyphID != id || path.advance != Double(sample.widths[Int(id)]) {
                print(sample.name, "advance or ID mismatch", id, path.advance, sample.widths[Int(id)])
                issues += 1
            }
            if path.path.isEmpty { empty += 1 }
            glyphs += 1
            let b = path.bounds.map { [$0.minX, $0.minY, $0.maxX, $0.maxY] }
            records[String(id)] = GlyphRecord(advance: path.advance, bounds: b, path: commands(path.path))
        }
    }
    var shaped: [String: [ShapedRecord]] = [:], errors: [String: String] = [:]
    if !sample.math {
        for text in shapingStrings {
            do {
                let run = try face.shape(text, script: .latin)
                dump.backend = "\(run.backend)"
                shaped[text] = run.glyphs.map {
                    ShapedRecord(glyph: $0.glyphID, cluster: $0.cluster,
                                 utf16: [$0.utf16Range.lowerBound, $0.utf16Range.upperBound],
                                 x: $0.xAdvance, y: $0.yAdvance, dx: $0.xOffset, dy: $0.yOffset)
                }
            } catch { errors[text] = "\(error)" }
        }
    }
    let m = face.metrics
    dump.faces.append(FaceRecord(name: sample.name, sha256: sample.sha, postScriptName: face.face.postScriptName,
                                 familyName: face.familyName, styleName: face.styleName, unitsPerEm: m.unitsPerEm,
                                 metrics: [m.ascender, m.descender, m.lineGap, m.xHeight, m.capHeight],
                                 cmap: cmapOK, glyphs: records, shaping: shaped, shapingErrors: errors))
}

for sample in samples {
    do { try check(sample) } catch {
        print(sample.name, error)
        issues += 1
    }
}
print("cmap", mappings, "outlines", glyphs, "empty", empty, "pack matches", matched, "issues", issues)
if issues != 0 || mappings != 28002 || glyphs != 38229 || matched != 13850 { fail("font file checks") }

// MARK: Math SVG output against Typography contours (fallback disabled)

let renderer = FormulaRenderer(textFallback: .disabled)
var cases = try JSONDecoder().decode([String: String].self, from: input("cases.json"))
cases["digits"] = "1+2=3"
var candidates: [String: String] = [:]
for font: MathFont in [.stixTwo, .ibmPlex, .kaTeXFonts] {
    for name in cases.keys.sorted() {
        let svg = try renderer.render(.init(tex: cases[name]!, mode: .display, output: .svg(font), pointSize: 18, padding: 4))
        let string = String(decoding: svg.data, as: UTF8.self)
        let refs = string.matches(of: /data-font-sha256="([a-f0-9]{64})" data-glyph="([0-9]+)"/)
        guard svg.mediaType == "image/svg+xml", !refs.isEmpty else { fail("no glyphs in \(font) \(name)") }
        dump.svgGlyphs += refs.count
        for match in refs {
            let hash = String(match.1), key = hash + ":" + match.2
            if candidates[key] != nil { continue }
            guard let sample = samples.first(where: { $0.sha == hash }), let id = UInt16(match.2) else {
                fail("unknown Math glyph \(key)")
            }
            let face = try local.outlineFace(.familyID(sample.id), sha256: hash, resourceKind: sample.math ? .math : .text)
            candidates[key] = commands(try face.outline(glyph: id).path)
        }
        try output(svg.data, "\(font.rawValue)-\(name).svg")
    }
}
dump.svgUniqueGlyphs = candidates.count
try output(try JSONEncoder().encode(candidates), "paths.json")
print("SVGs", cases.count * 3, "glyph uses", dump.svgGlyphs, "unique glyphs", candidates.count)

// MARK: Logical KaTeX positions are Math's; physical advances are the font's

for font: MathFont in [.stixTwo, .ibmPlex, .kaTeXFonts] {
    let svg = try renderer.render(.init(tex: #"\text{AVATAR}"#, mode: .display, output: .svg(font), pointSize: 18, padding: 4))
    let string = String(decoding: svg.data, as: UTF8.self)
    let refs = string.matches(of: /data-font-sha256="([a-f0-9]{64})" data-glyph="([0-9]+)" transform="translate\(([^ ]+) ([^)]+)\)"/)
    guard refs.count == 6, let first = refs.first, let sample = samples.first(where: { $0.sha == first.1 }) else {
        fail("AVATAR glyphs in \(font)")
    }
    let face = try local.outlineFace(.familyID(sample.id), sha256: sample.sha)
    let run = try face.shape("AVATAR", script: .latin)
    guard run.glyphs.count == refs.count else { fail("AVATAR run length in \(font)") }
    let scale = 18.0 / Double(sample.upem)
    var pen = 0.0, deltas: [Double] = []
    for (i, glyph) in run.glyphs.enumerated() {
        let ref = refs[i]
        guard sample.sha == ref.1, glyph.glyphID == UInt16(ref.2), let x = Double(ref.3), let y = Double(ref.4),
              abs(y - glyph.yOffset * scale) < 1e-8, glyph.yAdvance == 0 else { fail("AVATAR glyph \(i) in \(font)") }
        let delta = x - (pen + glyph.xOffset) * scale
        deltas.append(delta)
        // Regression fixture, not a tolerance: Math places A and R after T at the logical
        // KaTeX width 0.72222 em; the font's physical advance is 0.722 em.
        let expected = font == .kaTeXFonts && i >= 4 ? 0.00396 : 0
        if abs(delta - expected) > 1e-8 { issues += 1 }
        pen += glyph.xAdvance
    }
    dump.avatar[font.rawValue] = deltas
    if font == .kaTeXFonts {
        let t = try require(face.glyphID(for: "T"))
        let advance = try face.outline(glyph: t).advance
        dump.katexT = ["unitsPerEm": Double(sample.upem), "advance": advance, "em": advance / Double(sample.upem)]
        if advance != 722 || sample.upem != 1000 { fail("KaTeX Main T advance \(advance)/\(sample.upem)") }
    }
    print(font, sample.name, run.backend, "Math minus Typography in pt", deltas)
}
if issues != 0 { fail("AVATAR positions") }

#if TYPOGRAPHY_SUPPLIED_FACES
dump.suppliedFaces = try checkSuppliedFaces(samples, against: local)
#endif

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try output(try encoder.encode(dump), "dump.json")
print("dump", dump.typography, dump.backend, dump.faces.count, "faces")

func require<T>(_ value: T?) throws -> T {
    guard let value else { fail("missing value") }
    return value
}
