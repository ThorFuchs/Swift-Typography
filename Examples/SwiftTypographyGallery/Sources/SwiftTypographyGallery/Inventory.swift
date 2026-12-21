// SPDX-License-Identifier: Apache-2.0
// The gallery's catalogue is the Swift-Fonts runtime projection, read through `FontCatalog`.
// It lists every catalogue identity with its state and, for runtime families, every exact face.
// Nothing is synthesized: a family that cannot be drawn shows why.
import Fonts
import Foundation
import Typography

/// Where a catalogue family stands for this process.
public enum GalleryAvailability: Hashable, Sendable {
    /// Runtime-present and readable; `pack` is the Swift-Fonts pack, or nil for the core bundle.
    case runtime(pack: String?)
    /// Runtime-present in a pack this process does not link.
    case packNotLinked(pack: String)
    /// Source custodied in Swift-Fonts, not in the runtime projection.
    case sourceOnly
    /// Known to the catalogue only.
    case catalogOnly

    public var title: String {
        switch self {
        case .runtime(nil): "Runtime · core"
        case .runtime(let pack?): "Runtime · \(pack) pack"
        case .packNotLinked(let pack): "Pack \(pack) not linked"
        case .sourceOnly: "Source only"
        case .catalogOnly: "Catalogue only"
        }
    }
    public var isDrawable: Bool { if case .runtime = self { true } else { false } }
}

/// One exact face of a runtime family, as the face picker offers it.
public struct GalleryFaceOption: Hashable, Sendable, Identifiable {
    /// Swift-Fonts face ID, `<family>/<name>`.
    public let faceID: String
    /// The part after `<family>/`; `FaceRequest.face` takes it.
    public let name: String
    public let postScriptName: String
    public let weight: Int
    public let slope: FontSlope
    /// The `wght` range of a variable face; nil for a static face.
    public let weightRange: ClosedRange<Double>?
    public var id: String { faceID }

    public var isVariable: Bool { weightRange != nil }
}

/// One catalogue identity.
public struct GalleryFamily: Hashable, Sendable, Identifiable {
    public let id: String
    public let selector: String
    public let displayName: String
    public let category: String
    public let designStatus: String
    public let resourceKind: FontResourceKind
    public let availability: GalleryAvailability
    public let faces: [GalleryFaceOption]
    /// True when two faces share a weight and slope; only a named face selects them.
    public var needsNamedFace: Bool {
        Set(faces.map { "\($0.weight)/\($0.slope.rawValue)" }).count != faces.count
    }
}

/// The gallery's read-only view of a Swift-Fonts catalogue.
public struct GalleryInventory: Sendable {
    public let catalogRevision: String
    public let catalogCommit: String
    public let families: [GalleryFamily]
    public let linkedPacks: [String]

    public init(catalog: FontCatalog) {
        catalogRevision = catalog.catalogRevision
        catalogCommit = catalog.catalogCommit
        linkedPacks = catalog.linkedPacks
        families = catalog.entries.map { entry in
            let availability: GalleryAvailability
            var faces: [FontFaceDescriptor] = []
            switch catalog.lookup(.familyID(entry.familyID)) {
            case .runtime(let family, _):
                availability = .runtime(pack: family.pack)
                faces = family.faces
            case .packNotLinked(let family, _):
                availability = .packNotLinked(pack: family.pack ?? "")
                faces = family.faces
            case .sourceOnly: availability = .sourceOnly
            case .catalogOnly, .unknown: availability = .catalogOnly
            }
            let prefix = entry.familyID.rawValue + "/"
            return GalleryFamily(
                id: entry.familyID.rawValue, selector: entry.selector.rawValue, displayName: entry.displayName,
                category: entry.category, designStatus: entry.designStatus, resourceKind: entry.resourceKind,
                availability: availability,
                faces: faces.map { face in
                    let wght = face.variationAxes.first { $0.tag == "wght" }
                    return GalleryFaceOption(
                        faceID: face.faceID.rawValue,
                        name: face.faceID.rawValue.hasPrefix(prefix) ? String(face.faceID.rawValue.dropFirst(prefix.count)) : face.faceID.rawValue,
                        postScriptName: face.postScriptName, weight: face.weight,
                        slope: FontSlope(rawValue: face.style.rawValue) ?? .upright,
                        weightRange: wght.map { $0.minimum...$0.maximum })
                })
        }
    }

    /// The bundled projection with every pack this process links.
    public static func bundled() throws -> GalleryInventory { GalleryInventory(catalog: try FontCatalog.bundled()) }

    /// Catalogue categories in catalogue order.
    public var categories: [String] {
        var seen = Set<String>()
        return families.map(\.category).filter { seen.insert($0).inserted }
    }

    /// Families whose name, selector, ID or category contains `text` (case-insensitive),
    /// optionally limited to one category.
    public func search(_ text: String, category: String? = nil) -> [GalleryFamily] {
        let needle = text.trimmingCharacters(in: .whitespaces).lowercased()
        return families.filter { family in
            (category == nil || family.category == category)
                && (needle.isEmpty || [family.displayName, family.selector, family.id, family.category]
                    .contains { $0.lowercased().contains(needle) })
        }
    }
}

/// Keep navigation axes independent: the family, its exact face and weight, and the study
/// (profile with its properties and scalars) change separately.
public struct GallerySelection: Hashable, Sendable {
    public enum Study: String, CaseIterable, Sendable {
        case anatomy = "typography.geometry.glyph-anatomy"
        case grid = "typography.repertoire.glyph-grid"
        public var title: String {
            switch self {
            case .anatomy: "Glyph Anatomy"
            case .grid: "Glyph Grid"
            }
        }
    }
    public var familyID: String?
    /// The selected face's name (after `<family>/`); nil resolves the selector at `weight`.
    public var faceName: String?
    /// The face's own weight (for a variable face, its default instance).
    public var weight: Int = 400
    public var study: Study = .anatomy

    public init(familyID: String? = nil, faceName: String? = nil, weight: Int = 400, study: Study = .anatomy) {
        self.familyID = familyID
        self.faceName = faceName
        self.weight = weight
        self.study = study
    }

    /// Move to another family and keep the study. The face resets to that family's regular
    /// upright face where it has one, because face names belong to one family.
    ///
    /// A variable face is drawn at its default instance: the shared specimen request names a
    /// face by `ref`, `sha256` and `faceIndex` only, so it cannot carry an instance yet.
    public mutating func select(family: GalleryFamily) {
        familyID = family.id
        let option = family.faces.first { $0.weight == 400 && $0.slope == .upright }
            ?? family.faces.first { $0.slope == .upright }
            ?? family.faces.first
        faceName = option?.name
        weight = option?.weight ?? 400
    }
}
