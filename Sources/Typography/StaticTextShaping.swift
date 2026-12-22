// SPDX-License-Identifier: Apache-2.0
// CT-T01C provisional engine-internal static face/shaped-run boundary.
// Derived from Swift-Math-Engine@47fdc46db1fa1d6e52382c0d00e4e15fa4801d01:
// SwiftMathModel/Resources.swift and SharedTextShaping.swift. Fonts will own the
// authoritative descriptor; this adapter is not a registry or admission policy.
import Foundation
import TypographyOpenTypeCore
import TypographyDigest

struct StaticFaceIdentity: Hashable, Sendable {
    let sha256: String
    let faceIndex: UInt32
    let postScriptName: String
    let unitsPerEm: Int
    let glyphCount: Int
    let weight: Int
    let slope: RequestedFontSlope
}

enum StaticTextError: Error, Equatable, Sendable {
    case invalidIdentity, changedBytes, unsupportedFace, unsupportedParameters
    case unsupportedScalar(UInt32), missingGlyph(UInt32), substitutedFace
    case invalidShapedRun, backendUnavailable
}

/// A named instance of a verified variable face, taken from that face's own `fvar`.
/// Coordinates cover every axis, in `fvar` order; nothing is interpolated by request.
struct VariationInstance: Hashable, Sendable {
    struct Coordinate: Hashable, Sendable {
        let tag: String
        let value: Double
    }
    let coordinates: [Coordinate]
    /// The instance's own PostScript name, when the face records one.
    let postScriptName: String?
    let weight: Int
    /// Chosen by explicit coordinates (`OutlineFace.at`), not by a style request.
    var isExplicit = false

    func value(_ tag: String) -> Double? { coordinates.first { $0.tag == tag }?.value }
    /// True when every coordinate equals its axis default.
    func isDefault(of axes: [OpenTypeVariationAxis]) -> Bool {
        zip(axes, coordinates).allSatisfy { $0.defaultValue == $1.value }
    }
}

struct VerifiedStaticFace: Sendable {
    let identity: StaticFaceIdentity
    let bytes: Data
    let raw: StaticTextFontData
    /// Set only for a variable face; backends then apply exactly these coordinates.
    private(set) var instance: VariationInstance?

    /// OS/2 x-height, withheld for a non-default instance whose `MVAR` varies `xhgt`
    /// (IBM Plex Sans does): R0 does not apply `MVAR`.
    var unvariedXHeight: Int? {
        guard let instance, let variations = raw.variations, !instance.isDefault(of: variations.axes),
              variations.variedMetricTags.contains("xhgt") else { return raw.xHeight }
        return nil
    }

    /// OS/2 cap height, withheld in the same way at explicit coordinates.
    var unvariedCapHeight: Int? {
        guard let instance, instance.isExplicit, let variations = raw.variations, !instance.isDefault(of: variations.axes),
              variations.variedMetricTags.contains("cpht") else { return raw.capHeight }
        return nil
    }

    /// This variable face at `instance`, whose coordinates cover every axis in `fvar` order.
    func applying(_ instance: VariationInstance) -> VerifiedStaticFace {
        var copy = self
        copy.instance = instance
        return copy
    }

    /// Weight of what is drawn: the instance's `wght`, otherwise the face's OS/2 weight.
    var effectiveWeight: Int { instance?.weight ?? identity.weight }

    /// CT-T01J: the named instance with `wght` = `weight` whose other coordinates are all
    /// axis defaults. Nil when the face is static or has no such instance.
    ///
    /// A face without a `wght` axis (for example only `opsz`, or design axes such as
    /// `XROT`/`YROT`) serves exactly its OS/2 weight, at the default location: its named
    /// instance there if it has one, otherwise the unnamed default instance.
    func namedInstance(weight: Int) -> VerifiedStaticFace? {
        guard let variations = raw.variations else { return nil }
        let w = variations.axes.firstIndex(where: { $0.tag == "wght" })
        if w == nil, weight != identity.weight { return nil }
        let matches = variations.instances.filter { instance in
            instance.coordinates.indices.allSatisfy { i in
                i == w ? instance.coordinates[i] == Double(weight) : instance.coordinates[i] == variations.axes[i].defaultValue
            }
        }
        if w == nil, matches.isEmpty {
            var copy = self
            copy.instance = VariationInstance(coordinates: variations.axes.map { .init(tag: $0.tag, value: $0.defaultValue) },
                                              postScriptName: nil, weight: weight)
            return copy
        }
        guard matches.count == 1, let match = matches.first else { return nil }
        // hhea line metrics are reported unvaried; a face whose MVAR varies them is not
        // qualified away from its default instance.
        let isDefault = zip(variations.axes, match.coordinates).allSatisfy { $0.defaultValue == $1 }
        guard isDefault || variations.variedMetricTags.isDisjoint(with: ["hasc", "hdsc", "hlgp"]) else { return nil }
        var copy = self
        copy.instance = VariationInstance(
            coordinates: zip(variations.axes, match.coordinates).map { .init(tag: $0.tag, value: $1) },
            postScriptName: match.postScriptName, weight: weight)
        return copy
    }

    init(bytes: Data, expected: StaticFaceIdentity) throws {
        guard expected.sha256.utf8.count == 64,
              expected.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              !expected.postScriptName.isEmpty, (16...16384).contains(expected.unitsPerEm),
              (1...65535).contains(expected.glyphCount), (1...1000).contains(expected.weight) else {
            throw StaticTextError.invalidIdentity
        }
        guard expected.faceIndex < UInt32(OpenTypeDecodeLimits.maximumCollectionFaces), !bytes.isEmpty,
              bytes.count <= OpenTypeDecodeLimits.maximumFontBytes else {
            throw StaticTextError.unsupportedFace
        }
        guard Digest.hex(Digest.sha256(bytes)) == expected.sha256 else { throw StaticTextError.changedBytes }
        let raw = try StaticTextFontData(bytes: Array(bytes), faceIndex: Int(expected.faceIndex))
        let slope: RequestedFontSlope = raw.italic ? .italic : raw.oblique ? .oblique : .upright
        guard raw.sfnt.unitsPerEm == expected.unitsPerEm, raw.sfnt.glyphCount == expected.glyphCount,
              raw.weight == expected.weight, slope == expected.slope else { throw StaticTextError.invalidIdentity }
        self.bytes = bytes; self.identity = expected; self.raw = raw
    }
}

/// The writing systems a run may use. R0 covered separate LTR Latin or Greek runs;
/// CT-T01K adds CJK runs (Han, Kana, Hangul, Bopomofo, with Latin and common
/// punctuation inside them) in a stated language, and emoji runs with their
/// presentation sequences (ZWJ, variation selectors, modifiers, flags, keycaps, tags).
/// Every run is horizontal and left to right.
enum StaticTextScript: Equatable, Sendable {
    case latin, greek
    case cjk(CJKLanguage)
    case emoji
    /// The backend chooses the script; any mapped scalar; no language.
    case automatic

    enum CJKLanguage: String, Equatable, Sendable {
        case simplifiedChinese = "zh-Hans", traditionalChinese = "zh-Hant", japanese = "ja", korean = "ko"
    }

    /// The BCP 47 language passed to the backend; nil passes none.
    var language: String? {
        switch self {
        case .latin: "en"
        case .greek: "el"
        case .cjk(let language): language.rawValue
        case .emoji, .automatic: nil
        }
    }

    /// The script a run of only common characters is shaped in.
    var defaultRunScript: ShapingRunScript {
        switch self {
        case .latin: .latin
        case .greek: .greek
        case .cjk: .han
        case .emoji, .automatic: .common
        }
    }

    func accepts(_ s: UInt32) -> Bool {
        let common = (0x20...0x40).contains(s) || (0x5B...0x60).contains(s) ||
            (0x7B...0x7E).contains(s) || (0xA0...0xBF).contains(s) ||
            (0x0300...0x036F).contains(s) || (0x2010...0x2027).contains(s) || Self.isCommonSymbol(s)
        switch self {
        case .latin: return common || Self.isLatinLetter(s)
        case .greek: return common || (0x0370...0x03FF).contains(s) || (0x1F00...0x1FFF).contains(s)
        case .cjk: return common || Self.isLatinLetter(s) || ShapingRunScript.of(s) != .common || Self.isCJKCommon(s)
        case .emoji: return Self.isEmojiScalar(s)
        case .automatic: return s >= 0x20 && !(0x7F...0x9F).contains(s)
        }
    }

    /// Symbols that running Latin or Greek text uses and that belong to no script (Unicode
    /// `Script=Common`): general punctuation, superscript and subscript figures, currency
    /// signs, №, ℗ and ™, fractions, arrows, mathematical operators and geometric shapes. A face
    /// still has to map each one. Letterlike signs that decompose to a Latin or Greek
    /// letter (Å, K, Ω) are not among them.
    static func isCommonSymbol(_ s: UInt32) -> Bool {
        (0x2030...0x205E).contains(s) || s == 0x2070 || (0x2074...0x207E).contains(s) || (0x2080...0x208E).contains(s) ||
            (0x20A0...0x20C0).contains(s) || (0x2116...0x2117).contains(s) || s == 0x2122 ||
            (0x2150...0x215F).contains(s) || (0x2190...0x22FF).contains(s) || (0x25A0...0x25FF).contains(s)
    }

    static func isLatinLetter(_ s: UInt32) -> Bool {
        (0x41...0x5A).contains(s) || (0x61...0x7A).contains(s) || (0xC0...0x024F).contains(s) || (0x1E00...0x1EFF).contains(s)
    }

    /// CJK punctuation, symbols and full- and half-width forms that belong to no one script.
    static func isCJKCommon(_ s: UInt32) -> Bool {
        (0x3000...0x303F).contains(s) || (0x3099...0x309C).contains(s) || s == 0x30A0 || (0x30FB...0x30FC).contains(s) ||
            (0x3190...0x319F).contains(s) || (0x31C0...0x31EF).contains(s) || (0x3200...0x33FF).contains(s) ||
            (0xFE30...0xFE4F).contains(s) || (0xFF01...0xFFEF).contains(s) || s == 0x00B7 || (0x2030...0x205E).contains(s)
    }

    /// Emoji and the parts of emoji sequences (UTS #51): pictographs, symbols, digits,
    /// `#` and `*` for keycaps, ZWJ, variation selectors, regional indicators, tags.
    static func isEmojiScalar(_ s: UInt32) -> Bool {
        s == 0x20 || s == 0x23 || s == 0x2A || (0x30...0x39).contains(s) || s == 0xA9 || s == 0xAE ||
            s == 0x200D || s == 0x20E3 || (0xFE0E...0xFE0F).contains(s) || s == 0x203C || s == 0x2049 ||
            s == 0x2122 || s == 0x2139 || (0x2194...0x21AA).contains(s) || (0x2300...0x23FF).contains(s) ||
            s == 0x24C2 || (0x25AA...0x25FE).contains(s) || (0x2600...0x27BF).contains(s) ||
            (0x2934...0x2935).contains(s) || (0x2B05...0x2B55).contains(s) || s == 0x3030 || s == 0x303D ||
            s == 0x3297 || s == 0x3299 || (0x1F000...0x1FAFF).contains(s) || (0xE0020...0xE007F).contains(s)
    }

    /// Unicode default-ignorable code points that a face may leave unmapped: they take
    /// part in a sequence (ZWJ, variation selectors, tags) or are invisible formatting.
    static func isDefaultIgnorable(_ s: UInt32) -> Bool {
        s == 0x00AD || s == 0x034F || (0x180B...0x180F).contains(s) || (0x200B...0x200F).contains(s) ||
            (0x202A...0x202E).contains(s) || (0x2060...0x206F).contains(s) || (0xFE00...0xFE0F).contains(s) ||
            s == 0xFEFF || (0xE0000...0xE0FFF).contains(s)
    }
}

/// The script one shaping run is given. CoreText itemizes a line by script itself;
/// the HarfBuzz backend splits the text the same way, so that each run selects the
/// face's lookups for its own script (Latin kerning inside a Japanese line, for example).
/// Characters of no single script join the run before them, or the first run.
enum ShapingRunScript: Equatable, Sendable {
    case common, latin, greek, han, hiragana, katakana, hangul, bopomofo

    static func of(_ s: UInt32) -> ShapingRunScript {
        switch s {
        case 0x41...0x5A, 0x61...0x7A, 0xC0...0xD6, 0xD8...0xF6, 0xF8...0x024F, 0x1E00...0x1EFF,
             0xFF21...0xFF3A, 0xFF41...0xFF5A: return .latin
        case 0x0370...0x03FF, 0x1F00...0x1FFF: return .greek
        case 0x2E80...0x2FDF, 0x3005, 0x3007, 0x3021...0x3029, 0x3038...0x303B, 0x3400...0x4DBF,
             0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3134F: return .han
        case 0x3041...0x3096, 0x309D...0x309F: return .hiragana
        case 0x30A1...0x30FA, 0x30FD...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF6F, 0xFF71...0xFF9D: return .katakana
        case 0x1100...0x11FF, 0x3131...0x318E, 0xA960...0xA97F, 0xAC00...0xD7A3, 0xD7B0...0xD7FF,
             0xFFA0...0xFFDC: return .hangul
        case 0x3105...0x312F, 0x31A0...0x31BF: return .bopomofo
        default: return .common
        }
    }

    /// Splits `text` into runs: (UTF-16 offset, UTF-16 length, script).
    static func runs(_ text: String, default fallback: ShapingRunScript) -> [(start: Int, length: Int, script: ShapingRunScript)] {
        var runs: [(start: Int, length: Int, script: ShapingRunScript)] = []
        var offset = 0
        for scalar in text.unicodeScalars {
            let width = scalar.value > 0xFFFF ? 2 : 1
            let script = of(scalar.value)
            if let last = runs.last, script == .common || script == last.script {
                runs[runs.count - 1].length += width
            } else if let last = runs.last, last.script == .common {
                // Leading common characters join the first run of a script.
                runs[runs.count - 1] = (last.start, last.length + width, script)
            } else {
                runs.append((offset, width, script))
            }
            offset += width
        }
        return runs.map { $0.script == .common ? ($0.start, $0.length, fallback) : $0 }
    }
}

enum TextShapingBackend: String, Sendable { case coreText, harfBuzzFreeType }

/// CT-T01H: explicit OpenType features qualified on CoreText and HarfBuzz.
/// A feature must be listed in the exact face's GSUB/GPOS FeatureList and be on
/// this list, with value 0 (off) or 1 (on). Required shaping features (ccmp, locl,
/// mark, mkmk, rlig, init/medi/fina, ...) and alternates > 1 are refused, because
/// backends do not honour them consistently (CoreText ignores `locl` = 0).
enum StaticFeaturePolicy {
    static let qualified: Set<String> = {
        var s: Set<String> = ["kern", "liga", "clig", "dlig", "hlig", "calt", "pnum", "tnum", "onum", "lnum",
                              "zero", "case", "smcp", "c2sc", "frac", "sups", "subs", "sinf", "ordn", "numr",
                              "dnom", "salt", "titl"]
        for i in 1...20 { s.insert(String(format: "ss%02d", i)) }
        for i in 1...99 { s.insert(String(format: "cv%02d", i)) }
        return s
    }()

    /// Mark attachment, which a run (not a face request) may switch off: HarfBuzz honours
    /// the setting; for CoreText the features are emptied in a copy of the verified GPOS.
    static let markPositioning: Set<String> = ["mark", "mkmk"]

    /// Requested tags this face cannot honour, in request order.
    static func unsupported(_ features: [RequestedFeature], face raw: StaticTextFontData, inRun: Bool = false) -> [String] {
        let available = requestable(raw, inRun: inRun)
        return features.filter { !available.contains($0.tag.rawValue) || $0.value > 1 }.map(\.tag.rawValue)
    }

    /// Tags that may be set for this face: listed by it and qualified on both backends.
    /// `kern` also counts for a face whose only kerning is a legacy `kern` table.
    static func requestable(_ raw: StaticTextFontData, inRun: Bool) -> Set<String> {
        var tags = raw.layoutFeatureTags.intersection(qualified)
        if raw.hasKernTable { tags.insert("kern") }
        if inRun { tags.formUnion(raw.positioning.features.intersection(markPositioning)) }
        return tags
    }
}

struct PositionedTextGlyph: Sendable {
    let id: UInt16
    let utf16Range: Range<Int>
    /// Absolute position from origin, physical points, baseline y-up.
    let x, y, advanceX, advanceY: Double
}

struct RawPositionedTextGlyph {
    let id: UInt16
    let cluster: Int
    let x, y, advanceX, advanceY: Double
}

struct StaticShapedRun: Sendable {
    let face: StaticFaceIdentity
    /// The applied named instance of a variable face.
    let instance: VariationInstance?
    let backend: TextShapingBackend
    let text: String
    let sizePoints: Double
    let glyphs: [PositionedTextGlyph]
    let width: Double
    /// Raw hhea metrics scaled once, not backend-implied line layout.
    let ascender, descender, lineGap: Double
    let xHeight: Double?
}

/// What one run asks for beyond its face, text and script.
struct RunShapingOptions: Sendable {
    /// Nil keeps the script's own language.
    var language: ShapingLanguage?
    var features: [RequestedFeature] = []
}

enum StaticTextShaper {
    static func shape(_ text: String, face: VerifiedStaticFace, parameters: TextRunParameters,
                      script: StaticTextScript, run options: RunShapingOptions = .init()) throws -> StaticShapedRun {
        // Settings of the run take the place of the face request's own for the same tag.
        let features = parameters.features.filter { own in !options.features.contains { $0.tag == own.tag } } + options.features
        guard parameters.sizePoints <= 4096, parameters.weight == face.effectiveWeight,
              parameters.slope == face.identity.slope,
              parameters.axes.allSatisfy({ face.instance?.value($0.tag.rawValue) == $0.value }),
              face.instance != nil || face.raw.variations == nil,
              StaticFeaturePolicy.unsupported(parameters.features, face: face.raw).isEmpty,
              StaticFeaturePolicy.unsupported(options.features, face: face.raw, inRun: true).isEmpty,
              parameters.letterSpacingPoints == 0,
              text.utf16.count <= 1024 else { throw StaticTextError.unsupportedParameters }
        // Strict nominal mapping gate. R0 refuses missing scalars instead of choosing a
        // new face, silently normalizing, or allowing platform fallback.
        for scalar in text.unicodeScalars {
            guard script.accepts(scalar.value) else { throw StaticTextError.unsupportedScalar(scalar.value) }
            do { _ = try face.raw.glyph(for: scalar.value) }
            catch OpenTypeDecodeFailure.missing(_) {
                // CT-T01K: a default-ignorable scalar (ZWJ, a variation selector, a tag) may be
                // unmapped; it shapes into a sequence or disappears, and never asks for a glyph.
                guard StaticTextScript.isDefaultIgnorable(scalar.value) else { throw StaticTextError.missingGlyph(scalar.value) }
            }
        }
        #if canImport(CoreText) && canImport(CoreGraphics)
        let backend: TextShapingBackend = .coreText
        #elseif os(Linux)
        let backend: TextShapingBackend = .harfBuzzFreeType
        #else
        throw StaticTextError.backendUnavailable
        #endif
        if text.isEmpty {
            return try finish(text, face: face, size: parameters.sizePoints, backend: backend, raw: [], width: 0)
        }
        #if canImport(CoreText) && canImport(CoreGraphics)
        let (glyphs, width) = try shapeCoreText(text, face: face, size: parameters.sizePoints, script: script,
                                                  language: options.language, features: features)
        #elseif os(Linux)
        let (glyphs, width) = try shapeHarfBuzz(text, face: face, size: parameters.sizePoints, script: script,
                                                  language: options.language, features: features)
        #else
        throw StaticTextError.backendUnavailable
        #endif
        return try finish(text, face: face, size: parameters.sizePoints, backend: backend, raw: glyphs, width: width)
    }

    /// CoreText places an attached mark by splitting the advance of its base: `f` with an
    /// acute reports 218 and 74 units where HarfBuzz reports 292, 0 and an offset of −74.
    /// This gives the base the whole advance and the mark none, as HarfBuzz does. Every
    /// glyph keeps its absolute position and the run its width.
    static func attachingMarks(_ glyphs: [RawPositionedTextGlyph], isMark: (UInt16) -> Bool) -> [RawPositionedTextGlyph] {
        var out = glyphs, base: Int?
        for i in glyphs.indices {
            guard let b = base, isMark(glyphs[i].id) else { base = i; continue }
            let g = glyphs[i], h = out[b]
            out[b] = .init(id: h.id, cluster: h.cluster, x: h.x, y: h.y, advanceX: h.advanceX + g.advanceX, advanceY: h.advanceY + g.advanceY)
            out[i] = .init(id: g.id, cluster: g.cluster, x: g.x, y: g.y, advanceX: 0, advanceY: 0)
        }
        return out
    }

    private static func finish(_ text: String, face: VerifiedStaticFace, size: Double,
                               backend: TextShapingBackend, raw: [RawPositionedTextGlyph],
                               width: Double) throws -> StaticShapedRun {
        let end = text.utf16.count
        // CT-T01K: clusters are grapheme clusters on every backend. HarfBuzz merges them
        // (MONOTONE_GRAPHEMES); CoreText reports the string index of each glyph's character,
        // so a ZWJ sequence that a face does not ligate is brought to its grapheme start here.
        var graphemeStarts: [Int] = [], graphemeOffset = 0
        for character in text {
            graphemeStarts.append(graphemeOffset)
            graphemeOffset += character.utf16.count
        }
        let raw = raw.map { g in
            let start = graphemeStarts.last(where: { $0 <= g.cluster }) ?? g.cluster
            return RawPositionedTextGlyph(id: g.id, cluster: start, x: g.x, y: g.y, advanceX: g.advanceX, advanceY: g.advanceY)
        }
        let starts = Set(raw.map(\.cluster)).sorted()
        guard width.isFinite, width >= 0, raw.count <= 1024,
              (text.isEmpty ? raw.isEmpty : starts.first == 0),
              starts.allSatisfy({ $0 >= 0 && $0 < end }) else { throw StaticTextError.invalidShapedRun }
        var scalarStarts: Set<Int> = [], cursor = 0
        for scalar in text.unicodeScalars {
            scalarStarts.insert(cursor)
            cursor += scalar.value > 0xFFFF ? 2 : 1
        }
        guard starts.allSatisfy({ scalarStarts.contains($0) }) else { throw StaticTextError.invalidShapedRun }
        let following = Dictionary(uniqueKeysWithValues: zip(starts, Array(starts.dropFirst()) + (starts.isEmpty ? [] : [end])))
        let glyphs: [PositionedTextGlyph] = try raw.map { g in
            guard g.id > 0, Int(g.id) < face.identity.glyphCount,
                  [g.x, g.y, g.advanceX, g.advanceY].allSatisfy(\.isFinite),
                  let next = following[g.cluster] else { throw StaticTextError.invalidShapedRun }
            return PositionedTextGlyph(id: g.id, utf16Range: g.cluster..<next,
                                       x: g.x, y: g.y, advanceX: g.advanceX, advanceY: g.advanceY)
        }
        let scale = size / Double(face.identity.unitsPerEm)
        return StaticShapedRun(face: face.identity, instance: face.instance, backend: backend, text: text, sizePoints: size, glyphs: glyphs,
            width: width, ascender: Double(face.raw.ascender) * scale, descender: Double(face.raw.descender) * scale,
            lineGap: Double(face.raw.lineGap) * scale, xHeight: face.unvariedXHeight.map { Double($0) * scale })
    }
}
