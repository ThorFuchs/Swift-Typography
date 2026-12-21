// SPDX-License-Identifier: Apache-2.0
// Rhoe-Graphics TextLayout.swift:292–309 and TextExport.swift:24–48 inform the
// empty-ink check and M/L/Q/C/Z extraction; keep local y-up point geometry.
#if canImport(CoreText) && canImport(CoreGraphics)
import CoreText
import CoreGraphics

extension StaticGlyphOutliner {
    static func coreTextOutlines(_ run: StaticShapedRun, face: VerifiedStaticFace) throws -> [PositionedGlyphContour] {
        try withCoreTextContourLoader(face, size: run.sizePoints) { try collect(run, load: $0) }
    }

    /// CT-T01J: advance of a glyph at the face's named instance, in font units (CTFont at
    /// one em = unitsPerEm points, so CoreText's HVAR-applied advance needs no rescaling).
    static func coreTextInstanceAdvances(_ face: VerifiedStaticFace, glyphs: [UInt16]) throws -> [UInt16: Double] {
        let font = try verifiedCoreTextFont(face, size: Double(face.identity.unitsPerEm))
        var result: [UInt16: Double] = [:]
        for id in Set(glyphs) {
            var glyph = CGGlyph(id), advance = CGSize.zero
            _ = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            result[id] = Double(advance.width)
        }
        return result
    }

    /// One verified CTFont at `size` points; the loader returns local y-up contours in points.
    static func withCoreTextContourLoader<T>(_ face: VerifiedStaticFace, size: Double,
                                             _ body: ((UInt16) throws -> GlyphContour) throws -> T) throws -> T {
        let font = try verifiedCoreTextFont(face, size: size)
        let scale = size / Double(face.identity.unitsPerEm)
        return try body { id in
            guard let path = CTFontCreatePathForGlyph(font, CGGlyph(id), nil), !path.isEmpty else {
                var glyph = CGGlyph(id), rect = CGRect.zero
                _ = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, &rect, 1)
                guard rect.isEmpty else { throw StaticOutlineError.unsupportedOutline }
                return try GlyphContour([])
            }
            var commands: [GlyphContourCommand] = []
            var failure: StaticOutlineError?
            path.applyWithBlock { pointer in
                guard failure == nil else { return }
                guard commands.count < GlyphContour.maximumCommands else {
                    failure = .limitExceeded; return
                }
                let e = pointer.pointee
                func p(_ i: Int) -> OutlinePoint { .init(x: Double(e.points[i].x), y: Double(e.points[i].y)) }
                switch e.type {
                case .moveToPoint: commands.append(.move(p(0)))
                case .addLineToPoint: commands.append(.line(p(0)))
                case .addQuadCurveToPoint: commands.append(.quad(control: p(0), end: p(1)))
                case .addCurveToPoint: commands.append(.cubic(control1: p(0), control2: p(1), end: p(2)))
                case .closeSubpath: commands.append(.close)
                @unknown default: failure = .unsupportedOutline
                }
            }
            if let failure { throw failure }
            if face.instance == nil, let starts = face.raw.sfnt.impliedContourStarts(glyph: id) {
                commands = restoringImpliedStarts(commands, starts: starts, scale: scale)
            }
            return try GlyphContour(commands)
        }
    }
}
#endif
