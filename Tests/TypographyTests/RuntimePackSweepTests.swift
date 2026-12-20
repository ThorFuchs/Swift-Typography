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
                    // R0 bounds a face at 16 MiB; the two large bitmap/SVG emoji cuts exceed it.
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
    #expect(unsupported == ["fluent-flat", "noto-3d-emoji"], "\(unsupported)")
    #expect(color == ["bubblez-graffiti"], "\(color)")   // the emoji faces have no "H" probe glyph
    #expect(rows.filter { $0.resolved.isEmpty }.map(\.familyID).sorted() == ["fluent-flat", "noto-3d-emoji"])
    for row in rows where !row.errors.isEmpty {
        Issue.record("\(row.familyID): \(row.errors.prefix(3).joined(separator: "; "))")
    }
}
