// SPDX-License-Identifier: Apache-2.0
// CT-T01E: deterministic exact static face selection against an injected provider
// result. Swift-Fonts owns selectors, aliases, family IDs, admission state and face
// descriptors (CT-F01, Swift-Fonts#8). This file owns only the engine-side
// resolution mechanics and typed outcomes. It holds no catalogue and no alias table;
// `FontCatalogFaceProvider` adapts the Swift-Fonts `FontCatalog` to this seam.
import Foundation
// `FontResourceKind` is the Swift-Fonts type: an ordinary text request never resolves to another kind.
import Fonts

/// Explicitly tagged lookup key. A string is never classified by punctuation,
/// display name or file name: `ornaments.classic` passed as `.familyID` stays a
/// family ID even though it contains a dot.
enum FaceQuery: Hashable, Sendable {
    /// Semantic selector owned by Swift-Fonts, for example `sans.source`.
    case selector(String)
    /// Stable family asset ID owned by Swift-Fonts, for example `source-sans-3`.
    case familyID(String)
}

extension FontReference {
    /// A serialized legacy reference always names a Swift-Fonts family ID,
    /// including dotted ornament family IDs. Its encoding is unchanged.
    var faceQuery: FaceQuery { .familyID(family) }
    /// Legacy references cannot express oblique; `italic` means a real italic face.
    var requestedSlope: RequestedFontSlope { italic ? .italic : .upright }
}

/// Recognized-but-unusable states. Neither carries a face or a file path.
enum ProviderFamilyState: Hashable, Sendable {
    /// Known catalogue identity without verified source.
    case catalogOnly
    /// Source custodied in Swift-Fonts but not part of the runtime projection.
    case sourceOnly
    /// Runtime-present in the opt-in Swift-Fonts pack `pack`, which this process does not link.
    case packNotLinked(pack: String)
}

/// One immutable face of a runtime-present family, as the provider declares it.
/// The path/hash/index tuple is the identity; the PostScript name alone is not.
struct ProviderFaceDescriptor: Hashable, Sendable {
    let faceID: String
    /// Relative to the provider's validated resource root.
    let resourcePath: String
    let identity: StaticFaceIdentity
    /// Variation axis tags. Non-empty means a variable face, selected only through a named instance (CT-T01J).
    let variationAxes: [String]

    init(faceID: String, resourcePath: String, identity: StaticFaceIdentity, variationAxes: [String] = []) {
        self.faceID = faceID
        self.resourcePath = resourcePath
        self.identity = identity
        self.variationAxes = variationAxes
    }
}

struct ProviderFamily: Hashable, Sendable {
    let familyID: String
    /// The canonical selector the provider resolved, when the query was a selector or alias.
    let canonicalSelector: String?
    /// Upstream cut, for example `3.052R`.
    let version: String
    let resourceKind: FontResourceKind
    let faces: [ProviderFaceDescriptor]
}

enum ProviderLookup: Hashable, Sendable {
    case unknown
    case unavailable(familyID: String, canonicalSelector: String?, state: ProviderFamilyState)
    case runtime(ProviderFamily)
}

/// The seam Swift-Fonts will implement. Lookup is pure; byte loading is separate
/// so that a provider can never hand out bytes for a non-runtime family.
protocol StaticFaceProvider: Sendable {
    func lookup(_ query: FaceQuery) -> ProviderLookup
    func bytes(of face: ProviderFaceDescriptor, in family: ProviderFamily) throws -> Data
}

struct StaticFaceRequest: Hashable, Sendable {
    let query: FaceQuery
    let resourceKind: FontResourceKind
    let parameters: TextRunParameters
    /// A named face of the family (the part of the face ID after `<family>/`). When set,
    /// it selects exactly that face, and weight and slope are taken from it.
    let face: String?

    init(_ query: FaceQuery, resourceKind: FontResourceKind = .text, parameters: TextRunParameters, face: String? = nil) {
        self.query = query
        self.resourceKind = resourceKind
        self.parameters = parameters
        self.face = face
    }

    /// Legacy `FontReference` → family-ID request at the reference's own weight/italic.
    init(_ reference: FontReference, size: Double, unit: RequestSizeUnit = .point,
         resourceKind: FontResourceKind = .text) throws {
        self.init(reference.faceQuery, resourceKind: resourceKind,
                  parameters: try TextRunParameters(weight: reference.weight, slope: reference.requestedSlope,
                                                    size: size, unit: unit))
    }
}

/// Distinct, stable selection outcomes. None of them falls back to another face.
enum FaceSelectionFailure: Error, Equatable, Sendable {
    case unknown(FaceQuery)
    case unavailable(familyID: String, state: ProviderFamilyState)
    case unsupportedResourceKind(familyID: String, requested: FontResourceKind, actual: FontResourceKind)
    case unavailableStyle(familyID: String, weight: Int, slope: RequestedFontSlope)
    /// The family has no face of that name.
    case unknownFace(familyID: String, face: String)
    /// Several static faces share this weight and slope; the request must name one.
    case ambiguousStyle(familyID: String, weight: Int, slope: RequestedFontSlope, faces: [String])
    case unsupportedAxes(faceID: String, tags: [String])
    case unsupportedFeatures(faceID: String, tags: [String])
    /// The provider answer itself violates the contract (duplicates, unsafe path, ambiguity).
    case invalidProviderResult(String)
    case unreadableFace(faceID: String)
    case invalidFaceBytes(faceID: String, StaticTextError)
}

/// The single exact face chosen for a request, with verified bytes.
struct SelectedStaticFace: Sendable {
    let query: FaceQuery
    let familyID: String
    let canonicalSelector: String?
    let familyVersion: String
    let faceID: String
    let resourcePath: String
    let face: VerifiedStaticFace
    let parameters: TextRunParameters

    var identity: StaticFaceIdentity { face.identity }

    func shape(_ text: String, script: StaticTextScript, run options: RunShapingOptions = .init()) throws -> StaticShapedRun {
        try StaticTextShaper.shape(text, face: face, parameters: parameters, script: script, run: options)
    }
}

enum StaticFaceSelector {
    /// Deterministic: same provider answer and request → same face or same failure.
    /// Order of checks: recognition, availability, resource kind, provider sanity,
    /// exact weight/slope, axes, byte verification, then features against the face's own tables.
    static func select(_ request: StaticFaceRequest, from provider: some StaticFaceProvider)
        throws(FaceSelectionFailure) -> SelectedStaticFace {
        let family: ProviderFamily
        switch provider.lookup(request.query) {
        case .unknown:
            throw .unknown(request.query)
        case .unavailable(let id, _, let state):
            throw .unavailable(familyID: id, state: state)
        case .runtime(let f):
            family = f
        }
        guard family.resourceKind == request.resourceKind else {
            throw .unsupportedResourceKind(familyID: family.familyID, requested: request.resourceKind,
                                           actual: family.resourceKind)
        }
        try validate(family, for: request.query)

        if let name = request.face {
            return try selectNamed(name, in: family, request, from: provider)
        }
        let p = request.parameters
        let matches = family.faces.filter {
            $0.variationAxes.isEmpty && $0.identity.weight == p.weight && $0.identity.slope == p.slope
        }
        if matches.count > 1 {
            throw .ambiguousStyle(familyID: family.familyID, weight: p.weight, slope: p.slope,
                                  faces: matches.map { faceName($0.faceID, of: family) })
        }
        if let descriptor = matches.first {
            guard p.axes.isEmpty else {
                throw .unsupportedAxes(faceID: descriptor.faceID, tags: p.axes.map(\.tag.rawValue))
            }
            let face = try verifiedFace(descriptor, in: family, from: provider)
            return try selected(face, descriptor, family, request)
        }
        // CT-T01J: no static cut, so the one variable face of this slope may serve the
        // weight through its own named instance; other axes stay at their defaults. A
        // variable face without `wght` serves only its own OS/2 weight, at its default.
        guard let descriptor = family.faces.first(where: {
            !$0.variationAxes.isEmpty && $0.identity.slope == p.slope
                && ($0.variationAxes.contains("wght") || $0.identity.weight == p.weight)
        }) else {
            throw .unavailableStyle(familyID: family.familyID, weight: p.weight, slope: p.slope)
        }
        let file = try verifiedFace(descriptor, in: family, from: provider)
        guard file.raw.variations?.axes.map(\.tag) == descriptor.variationAxes else {
            throw .invalidFaceBytes(faceID: descriptor.faceID, .invalidIdentity)
        }
        guard let face = file.namedInstance(weight: p.weight) else {
            throw .unavailableStyle(familyID: family.familyID, weight: p.weight, slope: p.slope)
        }
        let refused = p.axes.filter { face.instance?.value($0.tag.rawValue) != $0.value }
        guard refused.isEmpty else {
            throw .unsupportedAxes(faceID: descriptor.faceID, tags: refused.map(\.tag.rawValue))
        }
        return try selected(face, descriptor, family, request)
    }

    /// A face selected by name: exactly that descriptor, at its own weight and slope. A
    /// variable face serves its named instance at the requested weight, as by style.
    private static func selectNamed(_ name: String, in family: ProviderFamily, _ request: StaticFaceRequest,
                                    from provider: some StaticFaceProvider) throws(FaceSelectionFailure) -> SelectedStaticFace {
        guard let descriptor = family.faces.first(where: { $0.faceID == "\(family.familyID)/\(name)" }) else {
            throw .unknownFace(familyID: family.familyID, face: name)
        }
        let p = request.parameters
        let weight = descriptor.variationAxes.isEmpty ? descriptor.identity.weight : p.weight
        let parameters: TextRunParameters
        do {
            parameters = try TextRunParameters(weight: weight, slope: descriptor.identity.slope, size: p.sizePoints,
                                               unit: .point, letterSpacingPoints: p.letterSpacingPoints,
                                               axes: p.axes, features: p.features)
        } catch { throw .invalidProviderResult("named face \(descriptor.faceID) out of range") }
        let named = StaticFaceRequest(request.query, resourceKind: request.resourceKind, parameters: parameters)
        let file = try verifiedFace(descriptor, in: family, from: provider)
        if descriptor.variationAxes.isEmpty {
            guard parameters.axes.isEmpty else {
                throw .unsupportedAxes(faceID: descriptor.faceID, tags: parameters.axes.map(\.tag.rawValue))
            }
            return try selected(file, descriptor, family, named)
        }
        guard file.raw.variations?.axes.map(\.tag) == descriptor.variationAxes else {
            throw .invalidFaceBytes(faceID: descriptor.faceID, .invalidIdentity)
        }
        guard let face = file.namedInstance(weight: weight) else {
            throw .unavailableStyle(familyID: family.familyID, weight: weight, slope: descriptor.identity.slope)
        }
        let refused = parameters.axes.filter { face.instance?.value($0.tag.rawValue) != $0.value }
        guard refused.isEmpty else { throw .unsupportedAxes(faceID: descriptor.faceID, tags: refused.map(\.tag.rawValue)) }
        return try selected(face, descriptor, family, named)
    }

    private static func faceName(_ faceID: String, of family: ProviderFamily) -> String {
        String(faceID.dropFirst(family.familyID.count + 1))
    }

    private static func verifiedFace(_ descriptor: ProviderFaceDescriptor, in family: ProviderFamily,
                                     from provider: some StaticFaceProvider) throws(FaceSelectionFailure) -> VerifiedStaticFace {
        let bytes: Data
        do { bytes = try provider.bytes(of: descriptor, in: family) }
        catch { throw .unreadableFace(faceID: descriptor.faceID) }
        do { return try VerifiedStaticFace(bytes: bytes, expected: descriptor.identity) }
        catch let error as StaticTextError { throw .invalidFaceBytes(faceID: descriptor.faceID, error) }
        catch { throw .invalidFaceBytes(faceID: descriptor.faceID, .invalidIdentity) }
    }

    private static func selected(_ face: VerifiedStaticFace, _ descriptor: ProviderFaceDescriptor, _ family: ProviderFamily,
                                 _ request: StaticFaceRequest) throws(FaceSelectionFailure) -> SelectedStaticFace {
        // CT-T01H: features are checked against the verified face's own GSUB/GPOS lists.
        let p = request.parameters
        let unsupported = StaticFeaturePolicy.unsupported(p.features, face: face.raw)
        guard unsupported.isEmpty else { throw .unsupportedFeatures(faceID: descriptor.faceID, tags: unsupported) }
        return SelectedStaticFace(query: request.query, familyID: family.familyID,
                                  canonicalSelector: family.canonicalSelector, familyVersion: family.version,
                                  faceID: descriptor.faceID, resourcePath: descriptor.resourcePath,
                                  face: face, parameters: p)
    }

    /// CT-T01I: the static face of a runtime family whose SHA-256 and face index
    /// equal the given identity. Nothing is chosen by style or name; no other face
    /// is tried. `nil` (after the family passed all checks) means no such face.
    static func selectExact(_ query: FaceQuery, resourceKind: FontResourceKind?, sha256: String, faceIndex: UInt32,
                            weight: Int? = nil, from provider: some StaticFaceProvider)
        throws(FaceSelectionFailure) -> SelectedStaticFace? {
        let family: ProviderFamily
        switch provider.lookup(query) {
        case .unknown: throw .unknown(query)
        case .unavailable(let id, _, let state): throw .unavailable(familyID: id, state: state)
        case .runtime(let f): family = f
        }
        if let resourceKind, family.resourceKind != resourceKind {
            throw .unsupportedResourceKind(familyID: family.familyID, requested: resourceKind, actual: family.resourceKind)
        }
        try validate(family, for: query)
        guard let descriptor = family.faces.first(where: {
            $0.identity.sha256 == sha256 && $0.identity.faceIndex == faceIndex
        }) else { return nil }
        let file = try verifiedFace(descriptor, in: family, from: provider)
        let instanceWeight = weight ?? descriptor.identity.weight
        let face: VerifiedStaticFace
        if descriptor.variationAxes.isEmpty {
            guard instanceWeight == descriptor.identity.weight else {
                throw .unavailableStyle(familyID: family.familyID, weight: instanceWeight, slope: descriptor.identity.slope)
            }
            face = file
        } else {
            // CT-T01J: a variable file is never used without a named instance.
            guard file.raw.variations?.axes.map(\.tag) == descriptor.variationAxes else {
                throw .invalidFaceBytes(faceID: descriptor.faceID, .invalidIdentity)
            }
            guard let instance = file.namedInstance(weight: instanceWeight) else {
                throw .unavailableStyle(familyID: family.familyID, weight: instanceWeight, slope: descriptor.identity.slope)
            }
            face = instance
        }
        // Geometry is reported in font units: one em at its own unit count where the
        // engine size limit allows, so shaping positions need no rescaling.
        let parameters: TextRunParameters
        do {
            parameters = try TextRunParameters(weight: instanceWeight, slope: descriptor.identity.slope,
                                               size: Double(min(descriptor.identity.unitsPerEm, 4096)), unit: .point)
        } catch { throw .invalidProviderResult("face metrics out of range for \(descriptor.faceID)") }
        return SelectedStaticFace(query: query, familyID: family.familyID, canonicalSelector: family.canonicalSelector,
                                  familyVersion: family.version, faceID: descriptor.faceID,
                                  resourcePath: descriptor.resourcePath, face: face, parameters: parameters)
    }

    private static func validate(_ family: ProviderFamily, for query: FaceQuery) throws(FaceSelectionFailure) {
        guard !family.familyID.isEmpty, !family.faces.isEmpty else {
            throw .invalidProviderResult("empty family")
        }
        if case .familyID(let id) = query, id != family.familyID {
            throw .invalidProviderResult("family ID query \(id) answered with \(family.familyID)")
        }
        if case .selector = query, family.canonicalSelector?.isEmpty ?? true {
            throw .invalidProviderResult("selector answer without canonical selector")
        }
        var faceIDs = Set<String>(), paths = Set<String>(), styles = Set<String>()
        var variableSlopes = Set<RequestedFontSlope>()
        for face in family.faces {
            guard !face.faceID.isEmpty, faceIDs.insert(face.faceID).inserted else {
                throw .invalidProviderResult("duplicate or empty face ID \(face.faceID)")
            }
            // A collection contributes one descriptor per face index of the same file.
            guard isSafeRelativePath(face.resourcePath),
                  paths.insert("\(face.resourcePath)#\(face.identity.faceIndex)").inserted else {
                throw .invalidProviderResult("unsafe or duplicate path for \(face.faceID)")
            }
            guard face.faceID.hasPrefix("\(family.familyID)/"), face.faceID.count > family.familyID.count + 1 else {
                throw .invalidProviderResult("face \(face.faceID) outside family \(family.familyID)")
            }
            if face.variationAxes.isEmpty {
                // Equal static styles are allowed: Swift-Fonts then names every face of the
                // family, and a style request among them is `ambiguousStyle`, never a pick.
                styles.insert("\(face.identity.weight)/\(face.identity.slope)")
            } else {
                guard variableSlopes.insert(face.identity.slope).inserted else {
                    throw .invalidProviderResult("ambiguous variable face for \(face.identity.slope)")
                }
            }
        }
    }

    /// Relative, slash-separated, no traversal, no scheme, no backslash or control bytes.
    static func isSafeRelativePath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains(":"),
              path.utf8.allSatisfy({ $0 >= 0x20 && $0 < 0x7F && $0 != 0x5C }) else { return false }
        // Inner spaces occur in upstream file names ("Deftone Stylus.otf"); a component
        // never starts or ends with one.
        return parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." && $0.first != " " && $0.last != " " }
    }
}
