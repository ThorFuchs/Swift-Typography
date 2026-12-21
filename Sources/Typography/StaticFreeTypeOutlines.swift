// SPDX-License-Identifier: Apache-2.0
// Adapted from Swift-Math-Engine FreeTypeOutlineFont.swift: closure lifetime,
// FT_Outline_Decompose and contour closure; preserve native quadratic curves.
#if os(Linux)
import CTypographyFreeType

extension StaticGlyphOutliner {
    static func freeTypeOutlines(_ run: StaticShapedRun, face: VerifiedStaticFace) throws -> [PositionedGlyphContour] {
        try withFreeTypeContourLoader(face, size: run.sizePoints) { try collect(run, load: $0) }
    }

    /// CT-T01J: advance of a glyph at the face's named instance, in font units. FreeType's
    /// unscaled load applies gvar/HVAR exactly as the fontTools instancer does (checked on
    /// IBM Plex Sans 3.201 at wght 700: outlines and advances identical).
    static func freeTypeInstanceAdvances(_ face: VerifiedStaticFace, glyphs: [UInt16]) throws -> [UInt16: Double] {
        try withVerifiedFreeTypeFace(face) { ft, _ in
            var result: [UInt16: Double] = [:]
            for id in Set(glyphs) {
                let flags = FT_Int32(FT_LOAD_NO_SCALE | FT_LOAD_NO_HINTING | FT_LOAD_NO_BITMAP)
                guard FT_Load_Glyph(ft, FT_UInt(id), flags) == 0, let slot = ft.pointee.glyph else {
                    throw StaticOutlineError.unsupportedOutline
                }
                result[id] = Double(slot.pointee.advance.x)
            }
            return result
        }
    }

    /// Unscaled, unhinted FreeType outlines multiplied once by `size / unitsPerEm`, with
    /// implied TrueType on-curve points at their exact midpoints.
    static func withFreeTypeContourLoader<T>(_ face: VerifiedStaticFace, size: Double,
                                             _ body: ((UInt16) throws -> GlyphContour) throws -> T) throws -> T {
        try withVerifiedFreeTypeFace(face) { ft, _ in
            try body { id in
                let flags = FT_Int32(FT_LOAD_NO_SCALE | FT_LOAD_NO_HINTING | FT_LOAD_NO_BITMAP)
                guard FT_Load_Glyph(ft, FT_UInt(id), flags) == 0,
                      let slot = ft.pointee.glyph, slot.pointee.format == FT_GLYPH_FORMAT_OUTLINE else {
                    throw StaticOutlineError.unsupportedOutline
                }
                var outline = slot.pointee.outline
                guard outline.flags & FT_Int32(FT_OUTLINE_EVEN_ODD_FILL) == 0 else { throw StaticOutlineError.unsupportedOutline }
                if outline.n_points == 0 && outline.n_contours == 0 { return try GlyphContour([]) }
                // FT_Outline_Decompose computes the implied on-curve point between two
                // TrueType off-curve points as (a + b) / 2 in integer FT_Pos, which truncates
                // half units of an unscaled outline (104.5 → 104). Scaling by 64 first (exact:
                // FT_MulFix by 0x400000) keeps those midpoints exact; the collector divides back.
                var exact = FT_Matrix(xx: 0x40_0000, xy: 0, yx: 0, yy: 0x40_0000)
                FT_Outline_Transform(&outline, &exact)
                let collector = FTContourCollector(scale: size / Double(face.identity.unitsPerEm) / 64)
                var callbacks = FT_Outline_Funcs(move_to: contourMove, line_to: contourLine,
                    conic_to: contourConic, cubic_to: contourCubic, shift: 0, delta: 0)
                guard FT_Outline_Decompose(&outline, &callbacks, Unmanaged.passUnretained(collector).toOpaque()) == 0,
                      collector.finish() == 0 else {
                    throw collector.exceededLimit ? StaticOutlineError.limitExceeded : StaticOutlineError.invalidContour
                }
                return try GlyphContour(collector.commands)
            }
        }
    }
}

private final class FTContourCollector {
    let scale: Double
    var commands: [GlyphContourCommand] = []
    var open = false
    var exceededLimit = false
    init(scale: Double) { self.scale = scale }
    func point(_ p: UnsafePointer<FT_Vector>) -> OutlinePoint {
        .init(x: Double(p.pointee.x) * scale, y: Double(p.pointee.y) * scale)
    }
    func append(_ command: GlyphContourCommand) -> Int32 {
        guard commands.count < GlyphContour.maximumCommands else { exceededLimit = true; return 1 }
        commands.append(command)
        return 0
    }
    func finish() -> Int32 {
        guard open else { return 0 }
        open = false
        return append(.close)
    }
}
private func contourMove(_ p: UnsafePointer<FT_Vector>?, _ context: UnsafeMutableRawPointer?) -> Int32 {
    guard let p, let context else { return 1 }
    let c = Unmanaged<FTContourCollector>.fromOpaque(context).takeUnretainedValue()
    guard c.finish() == 0 else { return 1 }
    c.open = true
    return c.append(.move(c.point(p)))
}
private func contourLine(_ p: UnsafePointer<FT_Vector>?, _ context: UnsafeMutableRawPointer?) -> Int32 {
    guard let p, let context else { return 1 }
    let c = Unmanaged<FTContourCollector>.fromOpaque(context).takeUnretainedValue()
    return c.append(.line(c.point(p)))
}
private func contourConic(_ a: UnsafePointer<FT_Vector>?, _ b: UnsafePointer<FT_Vector>?, _ context: UnsafeMutableRawPointer?) -> Int32 {
    guard let a, let b, let context else { return 1 }
    let c = Unmanaged<FTContourCollector>.fromOpaque(context).takeUnretainedValue()
    return c.append(.quad(control: c.point(a), end: c.point(b)))
}
private func contourCubic(_ a: UnsafePointer<FT_Vector>?, _ b: UnsafePointer<FT_Vector>?, _ e: UnsafePointer<FT_Vector>?, _ context: UnsafeMutableRawPointer?) -> Int32 {
    guard let a, let b, let e, let context else { return 1 }
    let c = Unmanaged<FTContourCollector>.fromOpaque(context).takeUnretainedValue()
    return c.append(.cubic(control1: c.point(a), control2: c.point(b), end: c.point(e)))
}
#endif
