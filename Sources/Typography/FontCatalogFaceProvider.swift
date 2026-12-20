// SPDX-License-Identifier: Apache-2.0
// CT-T01E production adapter over the Swift-Fonts CT-F01 provider API
// (`FontCatalog`, schema 1; Swift-Fonts#9 candidate). Fonts owns selectors, aliases,
// admission and descriptors; this adapter only translates its answer into the
// engine's selection seam. It holds no catalogue data of its own.
import Foundation
import Fonts

struct FontCatalogFaceProvider: StaticFaceProvider {
    let catalog: FontCatalog

    init(catalog: FontCatalog) { self.catalog = catalog }

    /// The projection bundled with the pinned Swift-Fonts revision.
    static func bundled() throws -> FontCatalogFaceProvider { .init(catalog: try FontCatalog.bundled()) }

    func lookup(_ query: FaceQuery) -> ProviderLookup {
        let fontsQuery: FontCatalogQuery
        switch query {
        case .selector(let s): fontsQuery = .selector(FontSelector(s))
        case .familyID(let id): fontsQuery = .familyID(FontFamilyID(id))
        }
        switch catalog.lookup(fontsQuery) {
        case .unknown:
            return .unknown
        case .catalogOnly(let entry, let match):
            return .unavailable(familyID: entry.familyID.rawValue, canonicalSelector: Self.selector(entry, match),
                                state: .catalogOnly)
        case .sourceOnly(let entry, let match):
            return .unavailable(familyID: entry.familyID.rawValue, canonicalSelector: Self.selector(entry, match),
                                state: .sourceOnly)
        case .packNotLinked(let family, let match):
            return .unavailable(familyID: family.entry.familyID.rawValue, canonicalSelector: Self.selector(family.entry, match),
                                state: .packNotLinked(pack: family.pack ?? family.entry.category))
        case .runtime(let family, let match):
            return .runtime(ProviderFamily(
                familyID: family.entry.familyID.rawValue, canonicalSelector: Self.selector(family.entry, match),
                version: family.version, resourceKind: family.entry.resourceKind,
                faces: family.faces.map(Self.descriptor)))
        }
    }

    /// Bytes come from the catalogue-derived URL of the exact runtime descriptor.
    /// Hash and identity are then checked by `VerifiedStaticFace`, so a mismatch is
    /// reported as `invalidFaceBytes` rather than hidden inside the provider.
    func bytes(of face: ProviderFaceDescriptor, in family: ProviderFamily) throws -> Data {
        guard case .runtime(let runtime, _) = catalog.lookup(.familyID(FontFamilyID(family.familyID))),
              let descriptor = runtime.face(FontFaceID(face.faceID)), descriptor.path == face.resourcePath else {
            throw FontCatalogError.faceNotInCatalog(FontFaceID(face.faceID))
        }
        return try Data(contentsOf: catalog.url(of: descriptor))
    }

    /// The canonical selector is reported only when the query went through the selector namespace.
    private static func selector(_ entry: FontCatalogEntry, _ match: FontCatalogMatch) -> String? {
        if case .familyID = match { return nil }
        return entry.selector.rawValue
    }

    static func descriptor(_ d: FontFaceDescriptor) -> ProviderFaceDescriptor {
        let slope: RequestedFontSlope = switch d.style {
        case .upright: .upright
        case .italic: .italic
        case .oblique: .oblique
        }
        return ProviderFaceDescriptor(
            faceID: d.faceID.rawValue, resourcePath: d.path,
            identity: StaticFaceIdentity(sha256: d.sha256, faceIndex: d.faceIndex, postScriptName: d.postScriptName,
                                         unitsPerEm: d.unitsPerEm, glyphCount: d.glyphCount, weight: d.weight, slope: slope),
            variationAxes: d.variationAxes.map(\.tag))
    }
}
