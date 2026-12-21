// SPDX-License-Identifier: Apache-2.0
// The catalogue view over the bundled Swift-Fonts projection with every pack linked.
import Fonts
import Foundation
import Testing
import Typography
@testable import SwiftTypographyGallery

@Test func inventoryListsEveryIdentityWithItsState() throws {
    let inventory = try GalleryInventory.bundled()
    #expect(inventory.families.count == 149)
    #expect(Set(inventory.families.map(\.id)).count == 149 && Set(inventory.families.map(\.selector)).count == 149)
    let drawable = inventory.families.filter(\.availability.isDrawable)
    #expect(drawable.count == 146)
    #expect(inventory.families.filter { $0.availability == .sourceOnly }.map(\.id).sorted()
            == ["lete-sans-math", "monofett", "zilla-slab-highlight"])
    #expect(drawable.allSatisfy { !$0.faces.isEmpty })
    #expect(inventory.families.filter { !$0.availability.isDrawable }.allSatisfy { $0.faces.isEmpty })
    #expect(inventory.linkedPacks.count == 21 && inventory.categories.count == 23)
}

@Test func searchMatchesNameSelectorAndCategory() throws {
    let inventory = try GalleryInventory.bundled()
    #expect(inventory.search("source sans").map(\.id) == ["source-sans-3"])
    #expect(inventory.search("SANS.ROUNDED").count == 1)
    #expect(inventory.search("", category: "emoji").count == 5)
    #expect(inventory.search("garamond", category: "mono").isEmpty)
}

@Test func unlinkedPacksStayVisibleWithTheirPack() throws {
    let bundled = try FontCatalog.bundled()
    let data = try Data(contentsOf: FontLibrary.directory.appendingPathComponent("catalog-projection.json"))
    let coreOnly = GalleryInventory(catalog: try FontCatalog(projection: data, root: FontLibrary.directory))
    #expect(coreOnly.linkedPacks.isEmpty && !bundled.linkedPacks.isEmpty)
    let inter = try #require(coreOnly.families.first { $0.id == "inter" })
    #expect(inter.availability == .packNotLinked(pack: "sans") && !inter.faces.isEmpty)
    #expect(coreOnly.families.first { $0.id == "source-sans-3" }?.availability == .runtime(pack: nil))
    let resolver = FaceResolver(catalog: try FontCatalog(projection: data, root: FontLibrary.directory))
    var selection = GallerySelection()
    selection.select(family: inter)
    #expect(throws: FaceSelectionError.packNotLinked(familyID: "inter", pack: "sans")) {
        try GalleryFace.resolve(selection, in: inter, resolver: resolver)
    }
}

@Test func namedFacesSelectCollidingCutsExactly() throws {
    let inventory = try GalleryInventory.bundled()
    let resolver = try FaceResolver.bundled()
    let compagnon = try #require(inventory.families.first { $0.id == "compagnon" })
    #expect(compagnon.needsNamedFace)
    var faces = Set<String>()
    for option in compagnon.faces {
        let selection = GallerySelection(familyID: compagnon.id, faceName: option.name, weight: option.weight)
        let face = try GalleryFace.resolve(selection, in: compagnon, resolver: resolver)
        #expect(face.faceID == option.faceID)
        faces.insert(face.sha256 + "#\(face.faceIndex)")
    }
    #expect(faces.count == compagnon.faces.count)
    // Without a name, the shared weight and slope are refused, never picked.
    #expect(throws: FaceSelectionError.self) {
        try GalleryFace.resolve(selector: compagnon.selector, resolver: resolver)
    }
}

@Test func variableFacesAreDrawnAtTheirDefaultInstance() throws {
    let inventory = try GalleryInventory.bundled()
    let resolver = try FaceResolver.bundled()
    let inter = try #require(inventory.families.first { $0.id == "inter" })
    let regular = try #require(inter.faces.first { $0.name == "regular" })
    #expect(regular.isVariable && regular.weightRange?.contains(700) == true)
    var selection = GallerySelection(study: .grid)
    selection.select(family: inter)
    #expect(selection.faceName == "regular" && selection.weight == regular.weight)
    let face = try GalleryFace.resolve(selection, in: inter, resolver: resolver)
    // The request names file bytes and index; the instance is not part of the shared schema.
    let request = try JSONSerialization.jsonObject(with: Data(selection.request(for: face).utf8)) as? [String: Any]
    let font = (request?["data"] as? [String: Any])?["font"] as? [String: Any]
    #expect(Set(font?.keys.map { $0 } ?? []) == ["ref", "sha256", "faceIndex"])
}

@Test func everyRuntimeFamilyResolvesItsDefaultFaceOrRefusesWithAType() throws {
    let inventory = try GalleryInventory.bundled()
    let resolver = try FaceResolver.bundled()
    var resolved = 0
    var refused: [String: String] = [:]
    for family in inventory.families where family.availability.isDrawable {
        var selection = GallerySelection()
        selection.select(family: family)
        #expect(selection.familyID == family.id && selection.faceName != nil)
        do {
            _ = try GalleryFace.resolve(selection, in: family, resolver: resolver)
            resolved += 1
        } catch let error as FaceSelectionError {
            refused[family.id] = String(describing: error)
        }
    }
    print("GALLERY-SWEEP resolved=\(resolved) refused=\(refused.count) \(refused.sorted { $0.key < $1.key })")
    #expect(resolved + refused.count == 146)
    #expect(refused.isEmpty, "\(refused)")
}

@Test func changingFamilyKeepsTheStudy() throws {
    let inventory = try GalleryInventory.bundled()
    var selection = GallerySelection(study: .grid)
    selection.select(family: try #require(inventory.families.first { $0.id == "source-sans-3" }))
    #expect(selection.faceName == "regular")
    selection.select(family: try #require(inventory.families.first { $0.id == "compagnon" }))
    #expect(selection.study == .grid && selection.familyID == "compagnon")
}

/// Draws Glyph Anatomy and Glyph Grid for every runtime family's default face through the
/// shared adapter. Each cell either draws or fails with a typed reason; nothing is substituted.
@Test func everyRuntimeFamilyDrawsOrNamesWhyNot() throws {
    let inventory = try GalleryInventory.bundled()
    let resolver = try FaceResolver.bundled()
    let renderer = GallerySpecimenRenderer(resolver: resolver)
    var drawn: [GallerySelection.Study: Int] = [:]
    var reasons: [String: Int] = [:]
    for family in inventory.families where family.availability.isDrawable {
        for study in GallerySelection.Study.allCases {
            var selection = GallerySelection(study: study)
            selection.select(family: family)
            do {
                let face = try GalleryFace.resolve(selection, in: family, resolver: resolver)
                let drawing = try renderer.drawing(selection.request(for: face))
                #expect(drawing.provenance.faces.map(\.sha256) == [face.sha256])
                drawn[study, default: 0] += 1
            } catch {
                let reason = String(describing: error)
                let kind = reason.contains("exact identity") ? "variableFaceIdentity"
                    : reason.contains(": selection") ? "resourceKind"
                    : reason.contains("missing font evidence") ? "missingGlyph" : reason
                reasons[kind, default: 0] += 1
            }
        }
    }
    print("GALLERY-DRAW anatomy=\(drawn[.anatomy] ?? 0) grid=\(drawn[.grid] ?? 0) refusals=\(reasons.sorted { $0.key < $1.key })")
    #expect((drawn[.anatomy] ?? 0) + (drawn[.grid] ?? 0) + reasons.values.reduce(0, +) == 2 * 146)
    // Known gaps, pinned so a fix shows up here (see the gallery README):
    // - 38 variable families: the shared request names bytes, and the provider's exact-identity
    //   path serves static faces only;
    // - 11 emoji, math and ornament families: the provider asks for text faces;
    // - 5 cells: the face has no glyph for the profile's scalar (g or A), which is correct.
    #expect(drawn[.anatomy] == 93 && drawn[.grid] == 96)
    #expect(reasons == ["variableFaceIdentity": 76, "resourceKind": 22, "missingGlyph": 5])
}
