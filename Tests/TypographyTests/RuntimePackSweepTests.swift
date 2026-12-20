// SPDX-License-Identifier: Apache-2.0
// Sweep over every runtime-present family of the bundled projection, core and packs
// (the tests link AllFontPacks). For each family it asks the public resolver for every
// weight 100…900 in both slopes, measures a short Latin probe and loads the outline
// face. Every outcome must be either a success or a typed, expected refusal; contract
// or backend failures are errors. `TYPOGRAPHY_SWEEP_REPORT=<path>` writes the
// per-family outcome table as JSON for the admission gate tables.
import Foundation
import Fonts
import Testing
@testable import Typography

struct SweepRow: Codable, Sendable {
    var familyID: String
    var category: String
    var pack: String?
    var resolved: [String] = []        // "<weight><u|i>"
    var measured: Int = 0
    var outlined: Int = 0
    var refusals: [String: Int] = [:]  // typed refusal → count
    var errors: [String] = []          // anything that is not a typed refusal
}

@Test func everyRuntimeFamilyResolvesOrRefusesWithATypedReason() throws {
    let catalog = try FontCatalog.bundled()
    let resolver = FaceResolver(catalog: catalog)
    var rows: [SweepRow] = []
    for family in catalog.runtimeFamilies {
        var row = SweepRow(familyID: family.entry.familyID.rawValue, category: family.entry.category, pack: family.pack)
        let kind = family.entry.resourceKind
        for slope in [FontSlope.upright, .italic] {
            for weight in stride(from: 100, through: 900, by: 100) {
                let request = try FaceRequest(.familyID(family.entry.familyID.rawValue), weight: weight, slope: slope,
                                              size: 12, resourceKind: kind)
                do {
                    _ = try resolver.resolve(request)
                    row.resolved.append("\(weight)\(slope == .upright ? "u" : "i")")
                } catch {
                    switch error {
                    case .unavailableStyle: break
                    // Faces sharing weight and slope are reached by name below.
                    case .ambiguousStyle: row.refusals["ambiguousStyle", default: 0] += 1
                    // A face beyond the decode bounds (64 MiB, 256 collection faces).
                    case .invalidFaceBytes(_, .unsupportedFace): row.refusals["unsupportedFace", default: 0] += 1
                    default: row.errors.append("resolve \(weight)\(slope): \(error)")
                    }
                    continue
                }
                do {
                    _ = try resolver.measure("Hamburgefonstiv", script: .latin, with: request)
                    row.measured += 1
                } catch {
                    switch error {
                    case .missingGlyph: row.refusals["missingGlyph", default: 0] += 1
                    case .unsupportedScalar: row.refusals["unsupportedScalar", default: 0] += 1
                    default: row.errors.append("measure \(weight)\(slope): \(error)")
                    }
                }
                do {
                    let face = try resolver.outlineFace(request)
                    if let id = face.glyphID(for: "H") { _ = try face.outline(glyph: id) }
                    row.outlined += 1
                } catch {
                    // Faces with COLR/CPAL, SVG or bitmap glyph tables have no outline-only
                    // geometry contract; the refusal is typed and deliberate.
                    if case .unsupportedOutline? = error as? GlyphGeometryError { row.refusals["colorGlyphTables", default: 0] += 1 }
                    else { row.errors.append("outline \(weight)\(slope): \(error)") }
                }
            }
        }
        // Families whose faces share a weight and slope: every face by its name.
        if row.refusals["ambiguousStyle"] != nil || family.faces.contains(where: { $0.faceIndex > 0 }) {
            for descriptor in family.faces {
                let name = String(descriptor.faceID.rawValue.dropFirst(family.entry.familyID.rawValue.count + 1))
                let request = try FaceRequest(.familyID(family.entry.familyID.rawValue), size: 12, resourceKind: kind, face: name)
                do {
                    let resolved = try resolver.resolve(request)
                    #expect(resolved.faceID == descriptor.faceID.rawValue && resolved.weight == descriptor.weight)
                    row.resolved.append("face:\(name)")
                } catch {
                    if case .invalidFaceBytes(_, .unsupportedFace) = error { row.refusals["unsupportedFace", default: 0] += 1 }
                    else { row.errors.append("resolve face \(name): \(error)") }
                    continue
                }
                do { _ = try resolver.measure("Hamburgefonstiv", script: .latin, with: request); row.measured += 1 }
                catch {
                    if case .missingGlyph = error { row.refusals["missingGlyph", default: 0] += 1 }
                    else { row.errors.append("measure face \(name): \(error)") }
                }
                do {
                    let face = try resolver.outlineFace(request)
                    if let id = face.glyphID(for: "H") { _ = try face.outline(glyph: id) }
                    row.outlined += 1
                } catch {
                    if case .unsupportedOutline? = error as? GlyphGeometryError { row.refusals["colorGlyphTables", default: 0] += 1 }
                    else { row.errors.append("outline face \(name): \(error)") }
                }
            }
        }
        if row.resolved.isEmpty && row.refusals.isEmpty { row.errors.append("no weight/slope resolves") }
        rows.append(row)
    }
    if let path = ProcessInfo.processInfo.environment["TYPOGRAPHY_SWEEP_REPORT"] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(rows).write(to: URL(fileURLWithPath: path))
    }
    #expect(rows.count == catalog.runtimeFamilies.count)
    // The refusals are pinned, so a change in what the engine accepts is a deliberate update.
    let refused = Dictionary(uniqueKeysWithValues: rows.filter { !$0.refusals.isEmpty }
        .map { ($0.familyID, $0.refusals.keys.sorted()) })
    let unsupported = refused.filter { $0.value.contains("unsupportedFace") }.keys.sorted()
    let color = refused.filter { $0.value.contains("colorGlyphTables") }.keys.sorted()
    #expect(unsupported.isEmpty, "\(unsupported)")
    let ambiguous = refused.filter { $0.value.contains("ambiguousStyle") }.keys.sorted()
    #expect(ambiguous == ["adobe-source-han-sans", "compagnon", "eb-garamond-initials", "graffiti-treat"], "\(ambiguous)")
    #expect(color == ["bubblez-graffiti"], "\(color)")   // the emoji faces have no "H" probe glyph
    #expect(rows.filter { $0.resolved.isEmpty }.isEmpty)
    for row in rows where !row.errors.isEmpty {
        Issue.record("\(row.familyID): \(row.errors.prefix(3).joined(separator: "; "))")
    }
}

@Test func namedFacesSelectExactlyAndStyleRequestsAmongThemAreRefused() throws {
    let resolver = try FaceResolver.bundled()
    let front = try resolver.resolve(try FaceRequest(.selector("graffiti.angular"), size: 12, face: "graffititreatfront-regular"))
    #expect(front.faceID == "graffiti-treat/graffititreatfront-regular" && front.postScriptName == "GraffitiTreatFront-Regular")
    // Named: weight and slope are the face's own, whatever the request carried.
    let bold = try resolver.resolve(try FaceRequest(.familyID("compagnon"), weight: 100, slope: .italic, size: 12,
                                                    face: "compagnon-bold"))
    #expect(bold.faceID == "compagnon/compagnon-bold" && bold.weight == 700 && bold.slope == .upright)
    #expect(throws: FaceSelectionError.unknownFace(familyID: "graffiti-treat", face: "graffititreatside-regular")) {
        try resolver.resolve(try FaceRequest(.selector("graffiti.angular"), size: 12, face: "graffititreatside-regular"))
    }
    #expect(throws: FaceSelectionError.ambiguousStyle(familyID: "graffiti-treat", weight: 400, slope: .upright,
            faces: ["graffititreat-regular", "graffititreatback-regular", "graffititreatfront-regular"])) {
        try resolver.resolve(try FaceRequest(.selector("graffiti.angular"), size: 12))
    }
    #expect(throws: FaceRequestError.invalidFace("Front")) { try FaceRequest(.selector("graffiti.angular"), size: 12, face: "Front") }
    // Codable round trip keeps the face name.
    let request = try FaceRequest(.familyID("compagnon"), size: 12, face: "compagnon-roman")
    let decoded = try JSONDecoder().decode(FaceRequest.self, from: JSONEncoder().encode(request))
    #expect(decoded == request && decoded.face == "compagnon-roman")
}

@Test func collectionFacesResolveByIndexOnEveryBackend() throws {
    let resolver = try FaceResolver.bundled()
    // Source Han Sans: two .ttc files of ten regional faces each; face index 2 is SC.
    let sc = try resolver.resolve(try FaceRequest(.selector("language.cjk"), size: 12, face: "sourcehansanssc-bold"))
    #expect(sc.faceIndex == 2 && sc.postScriptName == "SourceHanSansSC-Bold" && sc.weight == 700)
    let k = try resolver.resolve(try FaceRequest(.selector("language.cjk"), size: 12, face: "sourcehansansk-regular"))
    #expect(k.faceIndex == 1 && k.postScriptName == "SourceHanSansK-Regular" && k.sha256 != sc.sha256)
    // Shaping and outlines run on the indexed face, not on face 0 of the file.
    let latin = try resolver.measure("Han", script: .latin, with: try FaceRequest(.selector("language.cjk"), size: 12,
                                                                                    face: "sourcehansanssc-bold"))
    #expect(latin.face.faceIndex == 2 && latin.glyphCount == 3 && latin.width > 0)
    let outline = try resolver.outlineFace(try FaceRequest(.selector("language.cjk"), size: 12, face: "sourcehansanssc-bold"))
    let h = try #require(outline.glyphID(for: "H"))
    #expect(try !outline.outline(glyph: h).path.isEmpty)
}
