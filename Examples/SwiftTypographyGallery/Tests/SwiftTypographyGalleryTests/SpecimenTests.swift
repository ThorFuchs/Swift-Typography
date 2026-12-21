// SPDX-License-Identifier: Apache-2.0
// The font-first path reproduces the Diagram Gallery's four shared requests and draws them
// natively with the same adapter and provider.
import Foundation
import Testing
import Typography
import TypographyGraphics
@testable import SwiftTypographyGallery

private func shared(_ name: String) throws -> String {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "SharedRequests"))
    return try String(contentsOf: url, encoding: .utf8)
}
private func object(_ json: String) throws -> NSDictionary {
    try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
}

@Test func fontFirstSelectionBuildsTheSharedRequests() throws {
    let resolver = try FaceResolver.bundled()
    let sans = try GalleryFace.resolve(selector: "sans.source", resolver: resolver)
    let mono = try GalleryFace.resolve(selector: "mono.default", resolver: resolver)
    #expect(sans.faceID == "source-sans-3/regular" && sans.title == "Source Sans 3 Regular")
    #expect(mono.faceID == "cascadia-mono/regular" && mono.title == "Cascadia Mono Regular")
    for (face, stem) in [(sans, "source-sans-3"), (mono, "cascadia-mono")] {
        var selection = GallerySelection()
        selection.study = .anatomy
        #expect(try object(selection.request(for: face)) == object(shared("\(stem)-anatomy.typography")))
        selection.study = .grid
        #expect(try object(selection.request(for: face)) == object(shared("\(stem)-grid.typography")))
    }
}

@Test func swappingTheFaceChangesOnlyDataFont() throws {
    let resolver = try FaceResolver.bundled()
    var selection = GallerySelection()
    selection.study = .grid
    let a = try object(selection.request(for: GalleryFace.resolve(selector: "sans.source", resolver: resolver))).mutableCopy() as! NSMutableDictionary
    let b = try object(selection.request(for: GalleryFace.resolve(selector: "mono.default", resolver: resolver))).mutableCopy() as! NSMutableDictionary
    #expect(a != b)
    for d in [a, b] {
        let data = (d["data"] as! NSDictionary).mutableCopy() as! NSMutableDictionary
        data.removeObject(forKey: "font")
        d["data"] = data
    }
    #expect(a == b)
}

@Test func drawsTheFourCellsNativelyLikeTheSharedFiles() throws {
    let resolver = try FaceResolver.bundled()
    let renderer = GallerySpecimenRenderer(resolver: resolver)
    for selector in ["sans.source", "mono.default"] {
        let face = try GalleryFace.resolve(selector: selector, resolver: resolver)
        for study in GallerySelection.Study.allCases {
            var selection = GallerySelection()
            selection.study = study
            let drawing = try renderer.drawing(selection.request(for: face))
            let stem = (selector == "sans.source" ? "source-sans-3" : "cascadia-mono") + (study == .anatomy ? "-anatomy" : "-grid")
            // The same SVG as the Diagram Gallery's file of this cell, through the same adapter.
            #expect(drawing.svg == (try renderer.drawing(shared(stem + ".typography")).svg), "\(stem)")
            #expect(drawing.provenance.faces.map(\.sha256) == [face.sha256])
            #expect(drawing.provenance.providerVersion == GallerySpecimenRenderer.providerVersion)
            #if canImport(CoreGraphics) && canImport(CoreText)
            #expect(try renderer.artwork(selection.request(for: face)).pdf.starts(with: Data("%PDF".utf8)))
            #endif
        }
    }
}

@Test func italicIsARealFaceAndMissingStylesFail() throws {
    let resolver = try FaceResolver.bundled()
    let italic = try GalleryFace.resolve(selector: "sans.source", slope: .italic, resolver: resolver)
    #expect(italic.faceID == "source-sans-3/italic" && italic.sha256 == "430b9f0eb1170be0981706d14b6cf87122efba9d86c373bbdf69daf276421462")
    #expect(throws: FaceSelectionError.unavailableStyle(familyID: "cascadia-mono", weight: 400, slope: .italic)) {
        try GalleryFace.resolve(selector: "mono.default", slope: .italic, resolver: resolver)
    }
    #expect(throws: FaceSelectionError.sourceOnly(familyID: "monofett")) {
        try GalleryFace.resolve(selector: "effects.enclosed", resolver: resolver)
    }
}
