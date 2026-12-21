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

/// R0 deliberately covers only separate LTR Western Latin or Greek runs.
enum StaticTextScript: Equatable, Sendable {
    case latin, greek
    var language: String { self == .latin ? "en" : "el" }
    func accepts(_ s: UInt32) -> Bool {
        let common = (0x20...0x40).contains(s) || (0x5B...0x60).contains(s) ||
            (0x7B...0x7E).contains(s) || (0xA0...0xBF).contains(s) ||
            (0x0300...0x036F).contains(s) || (0x2010...0x2027).contains(s)
        if common { return true }
        switch self {
        case .latin: return (0x41...0x5A).contains(s) || (0x61...0x7A).contains(s) ||
            (0xC0...0x024F).contains(s) || (0x1E00...0x1EFF).contains(s)
        case .greek: return (0x0370...0x03FF).contains(s) || (0x1F00...0x1FFF).contains(s)
        }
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

    /// Requested tags this face cannot honour, in request order.
    static func unsupported(_ features: [RequestedFeature], faceTags: Set<String>) -> [String] {
        features.filter { !qualified.contains($0.tag.rawValue) || !faceTags.contains($0.tag.rawValue) || $0.value > 1 }
            .map(\.tag.rawValue)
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

enum StaticTextShaper {
    static func shape(_ text: String, face: VerifiedStaticFace, parameters: TextRunParameters,
                      script: StaticTextScript) throws -> StaticShapedRun {
        guard parameters.sizePoints <= 4096, parameters.weight == face.effectiveWeight,
              parameters.slope == face.identity.slope,
              parameters.axes.allSatisfy({ face.instance?.value($0.tag.rawValue) == $0.value }),
              face.instance != nil || face.raw.variations == nil,
              StaticFeaturePolicy.unsupported(parameters.features, faceTags: face.raw.layoutFeatureTags).isEmpty,
              parameters.letterSpacingPoints == 0,
              text.utf16.count <= 1024 else { throw StaticTextError.unsupportedParameters }
        // Strict nominal mapping gate. R0 refuses missing scalars instead of choosing a
        // new face, silently normalizing, or allowing platform fallback.
        for scalar in text.unicodeScalars {
            guard script.accepts(scalar.value) else { throw StaticTextError.unsupportedScalar(scalar.value) }
            do { _ = try face.raw.glyph(for: scalar.value) }
            catch OpenTypeDecodeFailure.missing(_) { throw StaticTextError.missingGlyph(scalar.value) }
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
                                                  features: parameters.features)
        #elseif os(Linux)
        let (glyphs, width) = try shapeHarfBuzz(text, face: face, size: parameters.sizePoints, script: script,
                                                  features: parameters.features)
        #else
        throw StaticTextError.backendUnavailable
        #endif
        return try finish(text, face: face, size: parameters.sizePoints, backend: backend, raw: glyphs, width: width)
    }

    private static func finish(_ text: String, face: VerifiedStaticFace, size: Double,
                               backend: TextShapingBackend, raw: [RawPositionedTextGlyph],
                               width: Double) throws -> StaticShapedRun {
        let end = text.utf16.count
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
