// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import Typography
#if canImport(CoreText) && canImport(CoreGraphics)
import CoreText
import CoreGraphics
#endif

@Test func catalogResolvesAllOrnaments() throws {
    let catalog = try OrnamentCatalog()
    let references = catalog.references()
    #expect(references.count == 103)
    #expect(catalog.references(defaultPickerOnly: true).count == 83)
    #expect(Set(references).count == 103)
    let resolved = try references.map { try catalog.resolve($0) }
    #expect(resolved.filter(\.standardUnicode).count == 63)
    #expect(resolved.filter { !$0.standardUnicode }.count == 40)
    #expect(resolved.allSatisfy { $0.scalar.value > 0x7F })
    for ornament in resolved {
        let asset = try FontReference(family: ornament.familyID).asset()
        #expect(asset.files.contains("Ornaments/fonts/" + ornament.fontURL.lastPathComponent))
        #expect(FileManager.default.fileExists(atPath: ornament.fontURL.path))
        #expect(FileManager.default.fileExists(atPath: ornament.vectorURL.path))
        #expect(ornament.text.unicodeScalars.count == 1)
    }
}

@Test func unknownOrnamentFailsClosed() throws {
    let catalog = try OrnamentCatalog()
    #expect(throws: OrnamentError.unknownOrnament("ornament.unknown")) {
        try catalog.resolve(OrnamentReference(id: "ornament.unknown"))
    }
}

#if canImport(CoreText) && canImport(CoreGraphics)
@Test func coreTextResolvesEveryOrnamentWithoutFallback() throws {
    let catalog = try OrnamentCatalog()
    for reference in catalog.references() {
        let ornament = try catalog.resolve(reference)
        for size in [CGFloat(12), CGFloat(32), CGFloat(96)] {
            let line = try ornament.coreTextLine(size: size)
            #expect(CTLineGetGlyphCount(line) == 1)
            #expect(CTLineGetTypographicBounds(line, nil, nil, nil) > 0)
        }
    }
}

@Test func invalidOrnamentSizeFailsClosed() throws {
    let catalog = try OrnamentCatalog()
    let reference = try #require(catalog.references().first)
    let ornament = try catalog.resolve(reference)
    #expect(throws: OrnamentError.invalidSize) { try ornament.coreTextLine(size: 0) }
}
#endif
