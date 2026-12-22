// SPDX-License-Identifier: Apache-2.0
// CT-T01F: public face-resolution API for Swift-DesignTokens (CT-D01) and other
// consumers. A thin, typed surface over the internal CT-T01E selection and the
// Swift-Fonts `FontCatalog` provider. Candidate API on a draft branch: names may
// still change before a qualified release. It exposes no file paths or URLs.
import Foundation
import Fonts

/// What a family is for, as Swift-Fonts declares it. Re-exported so consumers
/// can name it without importing `Fonts`.
public typealias FontResourceKind = Fonts.FontResourceKind

/// An explicitly tagged font lookup. A string is never classified by its
/// punctuation: `.familyID("ornaments.classic")` stays a family ID.
///
/// JSON form: `{"selector": "sans.source"}` or `{"familyID": "source-sans-3"}`.
public enum FontQuery: Hashable, Sendable, Codable {
    /// Swift-Fonts semantic selector (or published alias), for example `sans.source`.
    case selector(String)
    /// Swift-Fonts stable family ID, for example `source-sans-3`.
    case familyID(String)

    private enum Key: String, CodingKey { case selector, familyID }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        switch (try c.decodeIfPresent(String.self, forKey: .selector), try c.decodeIfPresent(String.self, forKey: .familyID)) {
        case (let s?, nil): self = .selector(s)
        case (nil, let id?): self = .familyID(id)
        default:
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath,
                debugDescription: "FontQuery needs exactly one of selector or familyID"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .selector(let s): try c.encode(s, forKey: .selector)
        case .familyID(let id): try c.encode(id, forKey: .familyID)
        }
    }

    var internalQuery: FaceQuery {
        switch self {
        case .selector(let s): .selector(s)
        case .familyID(let id): .familyID(id)
        }
    }
}

/// True style of a face. No style is ever synthesized from another.
public enum FontSlope: String, Hashable, Sendable, Codable, CaseIterable {
    case upright, italic, oblique

    var internalSlope: RequestedFontSlope {
        switch self {
        case .upright: .upright
        case .italic: .italic
        case .oblique: .oblique
        }
    }
    init(_ slope: RequestedFontSlope) {
        switch slope {
        case .upright: self = .upright
        case .italic: self = .italic
        case .oblique: self = .oblique
        }
    }
}

/// Size units. CSS pixels convert at 96 px = 72 pt.
public enum FontSizeUnit: String, Hashable, Sendable, Codable, CaseIterable {
    case point, cssPixel
}

/// One explicit OpenType feature setting: four-byte tag, 0 = off, 1 = on.
/// Qualified tags (CT-T01H): kern, liga, clig, dlig, hlig, calt, pnum, tnum, onum, lnum,
/// zero, case, smcp, c2sc, frac, sups, subs, sinf, ordn, numr, dnom, salt, titl, ss01–ss20,
/// cv01–cv99, and only where the exact face lists the tag.
public struct FontFeatureSetting: Hashable, Sendable, Codable {
    public let tag: String
    public let value: Int
    public init(_ tag: String, _ value: Int = 1) {
        self.tag = tag
        self.value = value
    }
}

public enum FaceRequestError: Error, Hashable, Sendable {
    /// Weight outside 1…1000.
    case invalidWeight(Int)
    /// Size not finite and positive, or above 4096 pt.
    case invalidSize
    /// Not four printable ASCII bytes, a duplicate tag, or a value other than 0 or 1.
    case invalidFeature(String)
    /// Not a face-name identifier (lowercase ASCII letters and digits joined by `-` or `.`).
    case invalidFace(String)
}

/// One exact face request. Arbitrary variation coordinates and fallback lists are not
/// expressible: a variable face serves only the named instance whose `wght` equals
/// `weight`, with every other axis at its default (CT-T01J). Explicit OpenType
/// features are checked against the resolved face (CT-T01H).
public struct FaceRequest: Hashable, Sendable, Codable {
    public let query: FontQuery
    /// CSS / OpenType weight, 1…1000. Matched exactly, never to the nearest cut.
    public let weight: Int
    public let slope: FontSlope
    public let size: Double
    public let unit: FontSizeUnit
    public let resourceKind: FontResourceKind
    /// Sorted by tag; empty means the backend defaults.
    public let features: [FontFeatureSetting]
    /// A named face: the part of a Swift-Fonts face ID after `<family>/`, for example
    /// `graffititreatfront-regular`. It selects exactly that face; `weight` and `slope`
    /// are then the face's own (a variable face still uses `weight` for its instance).
    /// Needed only for families whose faces share a weight and slope.
    public let face: String?

    public init(_ query: FontQuery, weight: Int = 400, slope: FontSlope = .upright, size: Double,
                unit: FontSizeUnit = .point, resourceKind: FontResourceKind = .text,
                features: [FontFeatureSetting] = [], face: String? = nil) throws(FaceRequestError) {
        guard (1...1000).contains(weight) else { throw .invalidWeight(weight) }
        if let face {
            let parts = face.split(separator: ".", omittingEmptySubsequences: false)
                .flatMap { $0.split(separator: "-", omittingEmptySubsequences: false) }
            guard !face.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) || (97...122).contains($0) } })
            else { throw .invalidFace(face) }
        }
        var seen = Set<String>()
        for f in features {
            guard f.tag.utf8.count == 4, f.tag.utf8.allSatisfy({ (0x20...0x7E).contains($0) }),
                  (0...1).contains(f.value), seen.insert(f.tag).inserted else { throw .invalidFeature(f.tag) }
        }
        let points = unit == .cssPixel ? size * 0.75 : size
        guard size.isFinite, size > 0, points <= 4096 else { throw .invalidSize }
        self.query = query
        self.weight = weight
        self.slope = slope
        self.size = size
        self.unit = unit
        self.resourceKind = resourceKind
        self.features = features.sorted { $0.tag < $1.tag }
        self.face = face
    }

    /// A legacy `FontReference` always names a family ID, at its own weight and italic flag.
    public init(_ legacy: FontReference, size: Double, unit: FontSizeUnit = .point) throws(FaceRequestError) {
        try self.init(.familyID(legacy.family), weight: legacy.weight, slope: legacy.italic ? .italic : .upright,
                      size: size, unit: unit)
    }

    /// Physical points.
    public var sizePoints: Double { unit == .cssPixel ? size * 0.75 : size }

    private enum Key: String, CodingKey { case query, weight, slope, size, unit, resourceKind, features, face }

    /// Decoding validates like the initializer; omitted fields take the documented defaults
    /// (weight 400, upright, points, text).
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        try self.init(try c.decode(FontQuery.self, forKey: .query),
                      weight: try c.decodeIfPresent(Int.self, forKey: .weight) ?? 400,
                      slope: try c.decodeIfPresent(FontSlope.self, forKey: .slope) ?? .upright,
                      size: try c.decode(Double.self, forKey: .size),
                      unit: try c.decodeIfPresent(FontSizeUnit.self, forKey: .unit) ?? .point,
                      resourceKind: try c.decodeIfPresent(FontResourceKind.self, forKey: .resourceKind) ?? .text,
                      features: try c.decodeIfPresent([FontFeatureSetting].self, forKey: .features) ?? [],
                      face: try c.decodeIfPresent(String.self, forKey: .face))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(query, forKey: .query)
        try c.encode(weight, forKey: .weight)
        try c.encode(slope, forKey: .slope)
        try c.encode(size, forKey: .size)
        try c.encode(unit, forKey: .unit)
        try c.encode(resourceKind, forKey: .resourceKind)
        if !features.isEmpty { try c.encode(features, forKey: .features) }
        try c.encodeIfPresent(face, forKey: .face)
    }

    func parameters() throws -> TextRunParameters {
        try TextRunParameters(weight: weight, slope: slope.internalSlope, size: size,
                              unit: unit == .cssPixel ? .cssPixel : .point,
                              features: try features.map { .init(tag: try OpenTypeRequestTag($0.tag), value: UInt32($0.value)) })
    }
}

/// One coordinate of a variable face's named instance.
public struct FontAxisValue: Hashable, Sendable, Codable {
    public let tag: String
    public let value: Double
    public init(_ tag: String, _ value: Double) {
        self.tag = tag
        self.value = value
    }
}

/// The exact face a request resolved to, with its byte identity and its raw
/// vertical metrics scaled to the requested size. No path or URL is exposed.
public struct ResolvedFace: Hashable, Sendable {
    public let query: FontQuery
    public let familyID: String
    /// Set when the query went through the selector namespace.
    public let canonicalSelector: String?
    /// Upstream cut, for example `3.052R`.
    public let familyVersion: String
    /// Swift-Fonts face ID, for example `source-sans-3/regular`.
    public let faceID: String
    /// Lowercase hex SHA-256 of the face file; with `faceIndex` the exact identity.
    public let sha256: String
    public let faceIndex: UInt32
    /// PostScript name of the face file (name ID 6).
    public let postScriptName: String
    /// Weight of what is drawn: the face's own, or the named instance's `wght`.
    public let weight: Int
    public let slope: FontSlope
    /// CT-T01J: for a variable face, every axis coordinate of the applied named instance
    /// in `fvar` order; empty for a static face. With `faceID`/`sha256`/`faceIndex` this is
    /// the identity of what is drawn, so cache keys must include it.
    public let variation: [FontAxisValue]
    /// The named instance's own PostScript name (for example `IBMPlexSans-SemiBold`), when recorded.
    public let instancePostScriptName: String?
    public let unitsPerEm: Int
    public let sizePoints: Double
    /// hhea metrics in points, baseline y-up (descender is negative). Not a line-height policy.
    /// `xHeight` is nil for a named instance whose `MVAR` varies it (not applied in R0).
    public let ascender: Double
    public let descender: Double
    public let lineGap: Double
    public let xHeight: Double?

    init(_ s: SelectedStaticFace, query: FontQuery) {
        let id = s.identity, scale = s.parameters.sizePoints / Double(id.unitsPerEm)
        self.query = query
        familyID = s.familyID
        canonicalSelector = s.canonicalSelector
        familyVersion = s.familyVersion
        faceID = s.faceID
        sha256 = id.sha256
        faceIndex = id.faceIndex
        postScriptName = id.postScriptName
        weight = s.face.effectiveWeight
        slope = FontSlope(id.slope)
        variation = s.face.instance?.coordinates.map { FontAxisValue($0.tag, $0.value) } ?? []
        instancePostScriptName = s.face.instance?.postScriptName
        unitsPerEm = id.unitsPerEm
        sizePoints = s.parameters.sizePoints
        ascender = Double(s.face.raw.ascender) * scale
        descender = Double(s.face.raw.descender) * scale
        lineGap = Double(s.face.raw.lineGap) * scale
        xHeight = s.face.unvariedXHeight.map { Double($0) * scale }
    }
}

/// Why face bytes were rejected.
public enum FaceBytesProblem: String, Hashable, Sendable {
    case hashMismatch, identityMismatch, unsupportedFace
}

/// Distinct, stable resolution outcomes. None falls back to another face.
public enum FaceSelectionError: Error, Hashable, Sendable {
    case unknown(FontQuery)
    /// Known to Swift-Fonts as catalogue-only.
    case catalogOnly(familyID: String)
    /// Source custodied in Swift-Fonts but not in the runtime projection.
    case sourceOnly(familyID: String)
    /// Runtime-present in the opt-in Swift-Fonts product `FontPack<Category>` for `pack`,
    /// which this process does not link. Link that product; nothing is substituted.
    case packNotLinked(familyID: String, pack: String)
    case unsupportedResourceKind(familyID: String, requested: FontResourceKind, actual: FontResourceKind)
    /// No static face, and no variable face's named instance, with exactly this weight and slope.
    case unavailableStyle(familyID: String, weight: Int, slope: FontSlope)
    /// `FaceRequest.face` names no face of this family.
    case unknownFace(familyID: String, face: String)
    /// Several faces of the family (layers, regional or mislabelled cuts) share this weight
    /// and slope. Name one with `FaceRequest.face`; nothing is picked.
    case ambiguousStyle(familyID: String, weight: Int, slope: FontSlope, faces: [String])
    /// The face does not list these feature tags, or they are not qualified on both backends.
    case unsupportedFeatures(faceID: String, tags: [String])
    /// The provider answer violates the contract.
    case invalidProvider(String)
    case unreadableFace(faceID: String)
    case invalidFaceBytes(faceID: String, FaceBytesProblem)

    init(_ f: FaceSelectionFailure, query: FontQuery) {
        switch f {
        case .unknown: self = .unknown(query)
        case .unavailable(let id, .catalogOnly): self = .catalogOnly(familyID: id)
        case .unavailable(let id, .sourceOnly): self = .sourceOnly(familyID: id)
        case .unavailable(let id, .packNotLinked(let pack)): self = .packNotLinked(familyID: id, pack: pack)
        case .unsupportedResourceKind(let id, let r, let a): self = .unsupportedResourceKind(familyID: id, requested: r, actual: a)
        case .unavailableStyle(let id, let w, let s): self = .unavailableStyle(familyID: id, weight: w, slope: FontSlope(s))
        case .unknownFace(let id, let face): self = .unknownFace(familyID: id, face: face)
        case .ambiguousStyle(let id, let w, let s, let faces):
            self = .ambiguousStyle(familyID: id, weight: w, slope: FontSlope(s), faces: faces)
        case .unsupportedFeatures(let face, let tags): self = .unsupportedFeatures(faceID: face, tags: tags)
        // The public request cannot express axes.
        case .unsupportedAxes(let face, _): self = .invalidProvider("unexpected axis for \(face)")
        case .invalidProviderResult(let reason): self = .invalidProvider(reason)
        case .unreadableFace(let face): self = .unreadableFace(faceID: face)
        case .invalidFaceBytes(let face, let e):
            self = .invalidFaceBytes(faceID: face, e == .changedBytes ? .hashMismatch
                                     : e == .unsupportedFace ? .unsupportedFace : .identityMismatch)
        }
    }
}

/// The writing system of a measured run, one per call. CJK cases name the language,
/// which selects the face's regional forms (`locl`): the same Han character can take a
/// different glyph in Simplified Chinese, Traditional Chinese, Japanese and Korean.
/// Latin and Greek runs may contain common punctuation and symbols (`€`, `≠`, `→`, `№`).
/// A CJK run may contain Latin letters and CJK punctuation; an emoji run holds emoji
/// and their sequences (ZWJ, variation selectors, skin-tone modifiers, flags, keycaps).
/// An automatic run leaves the script to the backend: HarfBuzz guesses it from the text
/// (`hb_buffer_guess_segment_properties`), CoreText itemizes the line itself, and no
/// language is passed. It accepts every scalar the face maps, for text that mixes
/// scripts and symbols, such as a formula's text. It must still be left to right.
public enum TextScript: String, Hashable, Sendable, CaseIterable {
    case latin, greek
    case simplifiedChinese, traditionalChinese, japanese, korean
    case emoji
    case automatic

    var internalScript: StaticTextScript {
        switch self {
        case .latin: .latin
        case .greek: .greek
        case .simplifiedChinese: .cjk(.simplifiedChinese)
        case .traditionalChinese: .cjk(.traditionalChinese)
        case .japanese: .cjk(.japanese)
        case .korean: .cjk(.korean)
        case .emoji: .emoji
        case .automatic: .automatic
        }
    }
}

public enum TextMeasurementError: Error, Hashable, Sendable {
    case selection(FaceSelectionError)
    /// Outside the requested script, or outside R0 coverage.
    case unsupportedScalar(UInt32)
    /// The selected face has no glyph; no other face is tried.
    case missingGlyph(UInt32)
    /// Text longer than 1024 UTF-16 units, or a request R0 cannot shape.
    case unsupportedRequest
    /// The backend returned something inconsistent with the selected face.
    case backendFailure
}

public enum TextShapingBackendName: String, Hashable, Sendable { case coreText, harfBuzzFreeType }

/// A measured single-line run in the exact resolved face.
public struct TextMeasurement: Hashable, Sendable {
    public let face: ResolvedFace
    public let text: String
    /// Advance width in points.
    public let width: Double
    public let glyphCount: Int
    public let backend: TextShapingBackendName
}

/// The Swift-Fonts projection a resolver answers from. Availability (runtime,
/// source-only, catalogue-only) belongs to this concrete projection: the catalogue
/// revision string alone names several projections with different availability, so
/// keys and evidence that depend on availability use `catalogCommit` as well.
public struct FontProjectionIdentity: Hashable, Sendable, Codable {
    /// Source catalogue revision, for example `R1-VENDOR-R0`.
    public let catalogRevision: String
    /// Commit of the source catalogue the projection was built from.
    public let catalogCommit: String

    public init(catalogRevision: String, catalogCommit: String) {
        self.catalogRevision = catalogRevision
        self.catalogCommit = catalogCommit
    }
}

/// Resolves `FaceRequest`s against the Swift-Fonts runtime projection. Deterministic;
/// reads and verifies face bytes on each call (no cache yet).
public struct FaceResolver: Sendable {
    private let provider: FontCatalogFaceProvider

    /// The projection whose availability this resolver reports.
    public var projection: FontProjectionIdentity {
        FontProjectionIdentity(catalogRevision: provider.catalog.catalogRevision, catalogCommit: provider.catalog.catalogCommit)
    }

    /// Over a validated Swift-Fonts catalogue projection.
    public init(catalog: FontCatalog) { provider = FontCatalogFaceProvider(catalog: catalog) }

    /// Over the projection bundled with the pinned Swift-Fonts revision.
    public static func bundled() throws -> FaceResolver { FaceResolver(catalog: try FontCatalog.bundled()) }

    public func resolve(_ request: FaceRequest) throws(FaceSelectionError) -> ResolvedFace {
        ResolvedFace(try selectFace(request), query: request.query)
    }

    /// Resolve, then shape one run of `text` in that face and report its width.
    public func measure(_ text: String, script: TextScript, with request: FaceRequest)
        throws(TextMeasurementError) -> TextMeasurement {
        let selected: SelectedStaticFace
        do { selected = try selectFace(request) } catch { throw .selection(error) }
        do {
            let run = try selected.shape(text, script: script.internalScript)
            return TextMeasurement(face: ResolvedFace(selected, query: request.query), text: text, width: run.width,
                                   glyphCount: run.glyphs.count,
                                   backend: run.backend == .coreText ? .coreText : .harfBuzzFreeType)
        } catch let error as StaticTextError {
            switch error {
            case .unsupportedScalar(let s): throw .unsupportedScalar(s)
            case .missingGlyph(let s): throw .missingGlyph(s)
            case .unsupportedParameters: throw .unsupportedRequest
            default: throw .backendFailure
            }
        } catch {
            throw .backendFailure
        }
    }

    var catalogProvider: FontCatalogFaceProvider { provider }

    func selectFace(_ request: FaceRequest) throws(FaceSelectionError) -> SelectedStaticFace {
        let parameters: TextRunParameters
        do { parameters = try request.parameters() } catch { throw .invalidProvider("request revalidation failed") }
        do {
            return try StaticFaceSelector.select(
                StaticFaceRequest(request.query.internalQuery, resourceKind: request.resourceKind, parameters: parameters,
                                  face: request.face),
                from: provider)
        } catch {
            throw FaceSelectionError(error, query: request.query)
        }
    }
}
