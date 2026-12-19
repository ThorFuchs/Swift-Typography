// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import SwiftTypographyGallery

private let row = #"{"id":"sample","selector":"sans.sample","family":"Sample","category":"sans","designStatus":"PROPOSED","sourceCustody":{"status":"NOT_VENDORED"},"runtime":{"status":"HOLD_NOT_ADMITTED"},"qualification":{"status":"NOT_STARTED"}}"#

@Test func showsPendingFamiliesAndRejectsDuplicateIdentities() throws {
    let single = Data(#"{"schemaVersion":1,"entries":[\#(row)]}"#.utf8)
    let catalogue = try GalleryCatalogue.read(single)
    #expect(catalogue.entries.count == 1)
    #expect(catalogue.entries.first?.runtime.status == "HOLD_NOT_ADMITTED")
    let duplicate = Data(#"{"schemaVersion":1,"entries":[\#(row),\#(row)]}"#.utf8)
    #expect(throws: GalleryCatalogue.CatalogueError.invalidIdentity) { try GalleryCatalogue.read(duplicate) }
}

@Test func changingFamilyPreservesProfileAndViceVersa() {
    var selection = GallerySelection()
    selection.familyID = "first"
    selection.study = .grid
    #expect(selection.familyID == "first")
    selection.familyID = "second"
    #expect(selection.study == .grid)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["GALLERY_CATALOGUE"] != nil))
func readExternalCatalogueWhenProvided() throws {
    guard let path = ProcessInfo.processInfo.environment["GALLERY_CATALOGUE"] else { return }
    let catalogue = try GalleryCatalogue.read(Data(contentsOf: URL(fileURLWithPath: path)))
    #expect(!catalogue.entries.isEmpty)
}
