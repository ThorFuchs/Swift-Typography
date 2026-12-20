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

public enum FaceRequestError: Error, Hashable, Sendable {
    /// Weight outside 1…1000.
    case invalidWeight(Int)
    /// Size not finite and positive, or above 4096 pt.
    case invalidSize
}

/// One exact face request. R0 carries no variation axes, OpenType features or
/// fallback list: those are refused by the engine until qualified, so they are not
/// expressible here either.
public struct FaceRequest: Hashable, Sendable, Codable {
    public let query: FontQuery
    /// CSS / OpenType weight, 1…1000. Matched exactly, never to the nearest cut.
    public let weight: Int
    public let slope: FontSlope
    public let size: Double
    public let unit: FontSizeUnit
    public let resourceKind: FontResourceKind

    public init(_ query: FontQuery, weight: Int = 400, slope: FontSlope = .upright, size: Double,
                unit: FontSizeUnit = .point, resourceKind: FontResourceKind = .text) throws(FaceRequestError) {
        guard (1...1000).contains(weight) else { throw .invalidWeight(weight) }
        let points = unit == .cssPixel ? size * 0.75 : size
        guard size.isFinite, size > 0, points <= 4096 else { throw .invalidSize }
        self.query = query
        self.weight = weight
        self.slope = slope
        self.size = size
        self.unit = unit
        self.resourceKind = resourceKind
    }

    /// A legacy `FontReference` always names a family ID, at its own weight and italic flag.
    public init(_ legacy: FontReference, size: Double, unit: FontSizeUnit = .point) throws(FaceRequestError) {
        try self.init(.familyID(legacy.family), weight: legacy.weight, slope: legacy.italic ? .italic : .upright,
                      size: size, unit: unit)
    }

    /// Physical points.
    public var sizePoints: Double { unit == .cssPixel ? size * 0.75 : size }

    private enum Key: String, CodingKey { case query, weight, slope, size, unit, resourceKind }

    /// Decoding validates like the initializer; omitted fields take the documented defaults
    /// (weight 400, upright, points, text).
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        try self.init(try c.decode(FontQuery.self, forKey: .query),
                      weight: try c.decodeIfPresent(Int.self, forKey: .weight) ?? 400,
                      slope: try c.decodeIfPresent(FontSlope.self, forKey: .slope) ?? .upright,
                      size: try c.decode(Double.self, forKey: .size),
                      unit: try c.decodeIfPresent(FontSizeUnit.self, forKey: .unit) ?? .point,
                      resourceKind: try c.decodeIfPresent(FontResourceKind.self, forKey: .resourceKind) ?? .text)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(query, forKey: .query)
        try c.encode(weight, forKey: .weight)
        try c.encode(slope, forKey: .slope)
        try c.encode(size, forKey: .size)
        try c.encode(unit, forKey: .unit)
        try c.encode(resourceKind, forKey: .resourceKind)
    }

    func parameters() throws -> TextRunParameters {
        try TextRunParameters(weight: weight, slope: slope.internalSlope, size: size,
                              unit: unit == .cssPixel ? .cssPixel : .point)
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
    public let postScriptName: String
    public let weight: Int
    public let slope: FontSlope
    public let unitsPerEm: Int
    public let sizePoints: Double
    /// hhea metrics in points, baseline y-up (descender is negative). Not a line-height policy.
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
        weight = id.weight
        slope = FontSlope(id.slope)
        unitsPerEm = id.unitsPerEm
        sizePoints = s.parameters.sizePoints
        ascender = Double(s.face.raw.ascender) * scale
        descender = Double(s.face.raw.descender) * scale
        lineGap = Double(s.face.raw.lineGap) * scale
        xHeight = s.face.raw.xHeight.map { Double($0) * scale }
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
    case unsupportedResourceKind(familyID: String, requested: FontResourceKind, actual: FontResourceKind)
    /// No static face with exactly this weight and slope.
    case unavailableStyle(familyID: String, weight: Int, slope: FontSlope)
    /// The provider answer violates the contract.
    case invalidProvider(String)
    case unreadableFace(faceID: String)
    case invalidFaceBytes(faceID: String, FaceBytesProblem)

    init(_ f: FaceSelectionFailure, query: FontQuery) {
        switch f {
        case .unknown: self = .unknown(query)
        case .unavailable(let id, .catalogOnly): self = .catalogOnly(familyID: id)
        case .unavailable(let id, .sourceOnly): self = .sourceOnly(familyID: id)
        case .unsupportedResourceKind(let id, let r, let a): self = .unsupportedResourceKind(familyID: id, requested: r, actual: a)
        case .unavailableStyle(let id, let w, let s): self = .unavailableStyle(familyID: id, weight: w, slope: FontSlope(s))
        // The public request cannot express axes or features.
        case .unsupportedAxes(let face, _), .unsupportedFeatures(let face, _): self = .invalidProvider("unexpected axis/feature for \(face)")
        case .invalidProviderResult(let reason): self = .invalidProvider(reason)
        case .unreadableFace(let face): self = .unreadableFace(faceID: face)
        case .invalidFaceBytes(let face, let e):
            self = .invalidFaceBytes(faceID: face, e == .changedBytes ? .hashMismatch
                                     : e == .unsupportedFace ? .unsupportedFace : .identityMismatch)
        }
    }
}

/// Scripts the R0 shaper accepts, one per run.
public enum TextScript: String, Hashable, Sendable, CaseIterable {
    case latin, greek
    var internalScript: StaticTextScript { self == .latin ? .latin : .greek }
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

/// Resolves `FaceRequest`s against the Swift-Fonts runtime projection. Deterministic;
/// reads and verifies face bytes on each call (no cache yet).
public struct FaceResolver: Sendable {
    private let provider: FontCatalogFaceProvider

    /// Over a validated Swift-Fonts catalogue projection.
    public init(catalog: FontCatalog) { provider = FontCatalogFaceProvider(catalog: catalog) }

    /// Over the projection bundled with the pinned Swift-Fonts revision.
    public static func bundled() throws -> FaceResolver { FaceResolver(catalog: try FontCatalog.bundled()) }

    public func resolve(_ request: FaceRequest) throws(FaceSelectionError) -> ResolvedFace {
        ResolvedFace(try select(request), query: request.query)
    }

    /// Resolve, then shape one run of `text` in that face and report its width.
    public func measure(_ text: String, script: TextScript, with request: FaceRequest)
        throws(TextMeasurementError) -> TextMeasurement {
        let selected: SelectedStaticFace
        do { selected = try select(request) } catch { throw .selection(error) }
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

    private func select(_ request: FaceRequest) throws(FaceSelectionError) -> SelectedStaticFace {
        let parameters: TextRunParameters
        do { parameters = try request.parameters() } catch { throw .invalidProvider("request revalidation failed") }
        do {
            return try StaticFaceSelector.select(
                StaticFaceRequest(request.query.internalQuery, resourceKind: request.resourceKind, parameters: parameters),
                from: provider)
        } catch {
            throw FaceSelectionError(error, query: request.query)
        }
    }
}
