// SPDX-License-Identifier: Apache-2.0
// CT-T01D: detached typography geometry, not a graphics Region or scene model.
// Design provenance: Rhoe-Graphics@b2240e2ec10d810aa9935a8ae4da8353ab9e0e61
// tools/font-runtime/{TextLayout,TextExport,DetachedOutlines} and GlyphProbe.
// Native FreeType callback pattern from Swift-Math-Engine@47fdc46db1fa1d6e52382c0d00e4e15fa4801d01.
import Foundation
import TypographyOpenTypeCore

struct OutlinePoint: Equatable, Sendable {
    let x, y: Double
    var finite: Bool { x.isFinite && y.isFinite }
}
enum GlyphContourCommand: Equatable, Sendable {
    case move(OutlinePoint), line(OutlinePoint)
    case quad(control: OutlinePoint, end: OutlinePoint)
    case cubic(control1: OutlinePoint, control2: OutlinePoint, end: OutlinePoint)
    case close
}
enum StaticOutlineError: Error, Equatable, Sendable {
    case incompatibleRun, invalidContour, unsupportedOutline, limitExceeded
}
/// Local glyph coordinates, physical points, x-right/y-up; no placement or paint.
/// Empty contours represent a zero-ink glyph, not a missing glyph.
struct GlyphContour: Equatable, Sendable {
    /// Room for the largest packed glyph: the emblem of the Afghan flag in Noto Color Emoji has 13,667 points.
    static let maximumCommands = 32_768
    let commands: [GlyphContourCommand]
    init(_ commands: [GlyphContourCommand]) throws {
        guard commands.count <= Self.maximumCommands else { throw StaticOutlineError.limitExceeded }
        var open = false, hasSegment = false
        for command in commands {
            switch command {
            case .move(let p):
                guard !open, p.finite else { throw StaticOutlineError.invalidContour }
                open = true; hasSegment = false
            case .line(let p):
                guard open, p.finite else { throw StaticOutlineError.invalidContour }
                hasSegment = true
            case .quad(let c, let p):
                guard open, c.finite, p.finite else { throw StaticOutlineError.invalidContour }
                hasSegment = true
            case .cubic(let a, let b, let p):
                guard open, a.finite, b.finite, p.finite else { throw StaticOutlineError.invalidContour }
                hasSegment = true
            case .close:
                guard open, hasSegment else { throw StaticOutlineError.invalidContour }
                open = false
            }
        }
        guard !open else { throw StaticOutlineError.invalidContour }
        self.commands = commands
    }
}
struct PositionedGlyphContour: Sendable {
    let glyph: PositionedTextGlyph
    let contour: GlyphContour
}
struct StaticOutlinedRun: Sendable {
    let run: StaticShapedRun
    let outlines: [PositionedGlyphContour]
}

/// No new shaping, fallback, registration or ornament/color glyph admission.
/// The exact face identity and all positions come from the already shaped run.
enum StaticGlyphOutliner {
    static func outline(_ run: StaticShapedRun, face: VerifiedStaticFace) throws -> StaticOutlinedRun {
        guard run.face == face.identity, run.sizePoints.isFinite, run.sizePoints > 0,
              run.sizePoints <= 4096, run.glyphs.count <= 1024,
              run.glyphs.allSatisfy({ $0.id > 0 && Int($0.id) < face.identity.glyphCount &&
                  [$0.x, $0.y, $0.advanceX, $0.advanceY].allSatisfy(\.isFinite) &&
                  $0.utf16Range.lowerBound >= 0 && !$0.utf16Range.isEmpty &&
                  $0.utf16Range.upperBound <= run.text.utf16.count }) else {
            throw StaticOutlineError.incompatibleRun
        }
        // Color/bitmap/SVG artwork has independent paint semantics and policy.
        let excluded = Set(["COLR", "CBDT", "CBLC", "sbix", "SVG ", "EBDT", "EBLC"])
        guard !face.raw.sfnt.tables.contains(where: { excluded.contains($0.tag) }) else {
            throw StaticOutlineError.unsupportedOutline
        }
        #if canImport(CoreText) && canImport(CoreGraphics)
        guard run.backend == .coreText else { throw StaticOutlineError.incompatibleRun }
        let outlines = try coreTextOutlines(run, face: face)
        #elseif os(Linux)
        guard run.backend == .harfBuzzFreeType else { throw StaticOutlineError.incompatibleRun }
        let outlines = try freeTypeOutlines(run, face: face)
        #else
        throw StaticTextError.backendUnavailable
        #endif
        return StaticOutlinedRun(run: run, outlines: outlines)
    }

    /// Scoped per-run reuse; budget counts occurrences, including repeated glyphs.
    static func collect(_ run: StaticShapedRun, load: (UInt16) throws -> GlyphContour) throws -> [PositionedGlyphContour] {
        var cache: [UInt16: GlyphContour] = [:]
        var total = 0
        return try run.glyphs.map { glyph in
            let contour: GlyphContour
            if let cached = cache[glyph.id] { contour = cached }
            else { contour = try load(glyph.id); cache[glyph.id] = contour }
            guard contour.commands.count <= 100_000 - total else { throw StaticOutlineError.limitExceeded }
            total += contour.commands.count
            return .init(glyph: glyph, contour: contour)
        }
    }
}

/// A pure path fragment, not an SVG document renderer. The caller owns viewport,
/// paint (inherited), accessibility and complete-document export.
/// Baseline is in SVG points, x-right/y-down; one explicit y-axis reflection.
enum StaticOutlineSVG {
    static func fragment(_ outlined: StaticOutlinedRun, baseline: OutlinePoint) throws -> String {
        guard baseline.finite else { throw StaticOutlineError.invalidContour }
        var paths: [String] = []
        for occurrence in outlined.outlines where !occurrence.contour.commands.isEmpty {
            let g = occurrence.glyph
            guard g.x.isFinite, g.y.isFinite else { throw StaticOutlineError.invalidContour }
            let d = pathData(occurrence.contour)
            paths.append("<path transform=\"translate(\(number(g.x)) \(number(g.y)))\" d=\"\(d)\" fill-rule=\"nonzero\"/>")
        }
        return "<g transform=\"translate(\(number(baseline.x)) \(number(baseline.y))) scale(1 -1)\">" + paths.joined() + "</g>"
    }
    static func pathData(_ contour: GlyphContour) -> String {
        func p(_ point: OutlinePoint) -> String { number(point.x) + " " + number(point.y) }
        return contour.commands.map { command in
            switch command {
            case .move(let a): return "M" + p(a)
            case .line(let a): return "L" + p(a)
            case .quad(let a, let b): return "Q" + p(a) + " " + p(b)
            case .cubic(let a, let b, let c): return "C" + p(a) + " " + p(b) + " " + p(c)
            case .close: return "Z"
            }
        }.joined(separator: " ")
    }
    private static func number(_ value: Double) -> String { value == 0 ? "0" : String(value) }
}
