// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A read-only view over the working Swift-Fonts catalogue.
/// Only a verified provider can authorize a face for a specimen.
struct GalleryCatalogue: Decodable, Sendable {
    struct Status: Decodable, Sendable { let status: String }
    struct Family: Decodable, Identifiable, Sendable {
        let id, selector, category, family, designStatus: String
        let sourceCustody, runtime, qualification: Status
    }
    let schemaVersion: Int
    let entries: [Family]

    enum CatalogueError: Error { case unsupportedSchema, invalidIdentity }

    static func read(_ bytes: Data) throws -> Self {
        let result = try JSONDecoder().decode(Self.self, from: bytes)
        guard result.schemaVersion == 1 else { throw CatalogueError.unsupportedSchema }
        let rows = result.entries
        guard !rows.isEmpty, rows.allSatisfy({ !$0.id.isEmpty && !$0.selector.isEmpty }),
              Set(rows.map(\.id)).count == rows.count,
              Set(rows.map(\.selector)).count == rows.count else { throw CatalogueError.invalidIdentity }
        return result
    }
}

/// Keep navigation axes independent. The shared request builder will bind the
/// selected family to an exact admitted face, plus compatible profile options.
struct GallerySelection {
    enum Study: String, CaseIterable {
        case anatomy = "typography.geometry.glyph-anatomy"
        case grid = "typography.repertoire.glyph-grid"
        var title: String {
            switch self {
            case .anatomy: "Glyph Anatomy"
            case .grid: "Glyph Grid"
            }
        }
    }
    var familyID: String?
    var study: Study = .anatomy
}
