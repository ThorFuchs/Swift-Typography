// SPDX-License-Identifier: Apache-2.0
// Rhoe-Graphics TextLayout.swift:292–309 and TextExport.swift:24–48 inform the
// empty-ink check and M/L/Q/C/Z extraction; keep local y-up point geometry.
#if canImport(CoreText) && canImport(CoreGraphics)
import CoreText
import CoreGraphics

extension StaticGlyphOutliner {
    static func coreTextOutlines(_ run: StaticShapedRun, face: VerifiedStaticFace) throws -> [PositionedGlyphContour] {
        let font = try verifiedCoreTextFont(face, size: run.sizePoints)
        return try collect(run) { id in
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
            return try GlyphContour(commands)
        }
    }
}
#endif
