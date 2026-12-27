// SPDX-License-Identifier: Apache-2.0
// Colour glyphs of COLR version 0 and 1 faces as a tree of paint operations: outlines to
// clip to, fills, transforms and blends. The renderer paints them; this file draws nothing.
import Foundation
import TypographyOpenTypeCore

/// A colour with the paint's own opacity. Multiply `alpha` with the alpha of a stated colour,
/// or with that of the text colour for `.foreground`.
public struct GlyphPaintColor: Hashable, Sendable {
    public let paint: GlyphLayerPaint
    public let alpha: Double
}

public struct GlyphGradientStop: Hashable, Sendable {
    /// Position on the gradient. Usually 0...1, but a face may store values outside it.
    public let offset: Double
    public let color: GlyphPaintColor
}

/// How a gradient continues beyond its first and last stop.
public enum GlyphGradientExtend: Hashable, Sendable { case pad, `repeat`, reflect }

/// Colour of an area, in the coordinates of its place in the tree. Interpolate stops in sRGB
/// with premultiplied alpha. A gradient has at least two stops.
public enum GlyphFill: Hashable, Sendable {
    case solid(GlyphPaintColor)
    /// Colour lines run at right angles to `start`–`end`.
    case linear(start: GlyphPoint, end: GlyphPoint, stops: [GlyphGradientStop], extend: GlyphGradientExtend)
    /// Between two circles, as in an HTML canvas.
    case radial(startCenter: GlyphPoint, startRadius: Double, endCenter: GlyphPoint, endRadius: Double,
                stops: [GlyphGradientStop], extend: GlyphGradientExtend)
    /// Angles in degrees, counter-clockwise from the positive x axis.
    case sweep(center: GlyphPoint, startAngle: Double, endAngle: Double,
               stops: [GlyphGradientStop], extend: GlyphGradientExtend)
}

/// `x' = xx·x + xy·y + dx`, `y' = yx·x + yy·y + dy`.
public struct GlyphTransform: Hashable, Sendable {
    public let xx: Double
    public let yx: Double
    public let xy: Double
    public let yy: Double
    public let dx: Double
    public let dy: Double
}

/// Porter–Duff operators and blend modes, as in W3C Compositing and Blending.
public enum GlyphBlendMode: Int, Hashable, Sendable, CaseIterable {
    case clear, source, destination, sourceOver, destinationOver, sourceIn, destinationIn
    case sourceOut, destinationOut, sourceAtop, destinationAtop, xor, plus
    case screen, overlay, darken, lighten, colorDodge, colorBurn, hardLight, softLight
    case difference, exclusion, multiply, hue, saturation, color, luminosity
}

/// One operation. Font units, y-up.
public indirect enum GlyphPaintNode: Hashable, Sendable {
    /// Children over each other, the bottom one first.
    case layers([GlyphPaintNode])
    /// Fills everything the enclosing clips leave open.
    case fill(GlyphFill)
    /// Limits the child to the inside of `outline` (nonzero winding).
    case clip(GlyphOutline, GlyphPaintNode)
    /// Limits the child to a box.
    case clipBox(GlyphBounds, GlyphPaintNode)
    /// Applies to the child with its outlines and gradients.
    case transform(GlyphTransform, GlyphPaintNode)
    /// Paint `backdrop` and `source` each on an empty layer, blend `source` onto `backdrop`,
    /// then put the result over what is already there.
    case composite(source: GlyphPaintNode, mode: GlyphBlendMode, backdrop: GlyphPaintNode)
}

/// A glyph as paint operations.
public struct GlyphPainting: Hashable, Sendable {
    public let glyphID: UInt16
    /// Advance of the glyph itself; the outlines' own advances are not used.
    public let advance: Double
    /// Draw nothing outside this box. Nil when the face states none.
    public let clipBox: GlyphBounds?
    /// Nil for a glyph without ink.
    public let root: GlyphPaintNode?
    /// False when the face records no colours for this glyph (a space, a plain digit). It
    /// then is its ordinary outline in the foreground colour, or nil when it has no ink.
    public let hasColorRecord: Bool
}

extension OutlineFace {
    /// Paint operations of the nominal glyph for `scalar`. Shape a sequence (ZWJ, flag, skin
    /// tone) first and pass its glyph ID instead.
    public func painting(for scalar: Unicode.Scalar) throws(ColorGlyphError) -> GlyphPainting {
        guard let id = glyphID(for: scalar) else { throw .geometry(.unmappedScalar(scalar.value)) }
        return try painting(glyph: id)
    }

    /// Paint operations of one glyph ID.
    public func painting(glyph id: UInt16) throws(ColorGlyphError) -> GlyphPainting {
        try paintings(glyphs: [id])[0]
    }

    /// Paint operations of up to 1024 glyph IDs from one backend face (order kept, duplicates
    /// allowed), with colours from the face's first palette. Reads COLR version 0 and 1. A
    /// variable colour table is read at the default location and refused at any other.
    public func paintings(glyphs ids: [UInt16]) throws(ColorGlyphError) -> [GlyphPainting] {
        let face = selected.face, sfnt = face.raw.sfnt
        let tables = Set(sfnt.tables.filter { $0.length > 0 }.map(\.tag))
        guard tables.contains("COLR") else {
            throw .unsupportedFormat(formats: ["CBDT", "sbix", "SVG "].filter(tables.contains).map { $0.trimmingCharacters(in: .whitespaces) })
        }
        let table: OpenTypeColorPaints
        do {
            table = try OpenTypeColorPaints(colr: sfnt.table("COLR"), cpal: sfnt.table("CPAL"), glyphCount: sfnt.glyphCount)
        } catch OpenTypeDecodeFailure.unsupported(let format) {
            throw .unsupportedFormat(formats: [format])
        } catch { throw .malformedColorTables }
        if table.isVariable, face.instance != nil { throw .unsupportedFormat(formats: ["COLR v1 variations"]) }

        guard ids.count <= 1024 else { throw .geometry(.backendFailure) }
        for id in ids where id == 0 || Int(id) >= sfnt.glyphCount { throw .geometry(.invalidGlyphID(id)) }
        var paints: [UInt16: OpenTypePaint] = [:], boxes: [UInt16: OpenTypeColorPaints.Box] = [:], needed = Set<UInt16>()
        do {
            for id in Set(ids) {
                needed.insert(id)  // its advance, and its outline when it has no record
                if let paint = try table.paint(of: id) {
                    paints[id] = paint
                    boxes[id] = try table.clipBox(of: id)
                } else if let layers = try table.versionZero.layers(of: id) {
                    paints[id] = .layers(layers.map { .glyph($0.glyph, .solid(.init(entry: $0.color, alpha: 1))) })
                }
                paints[id]?.collectGlyphs(into: &needed)
            }
        } catch { throw .malformedColorTables }
        // Glyph 0 is no outline of its own, but a paint graph may clip to it.
        var outlines: [UInt16: GlyphOutline] = [:]
        do {
            for o in try contours(glyphs: needed.sorted(), limit: 2_000_000, exact: true) { outlines[o.glyphID] = o }
        } catch { throw .geometry(error) }

        var built: [UInt16: GlyphPainting] = [:]
        for id in ids where built[id] == nil {
            guard let own = outlines[id] else { throw .geometry(.backendFailure) }
            let root = paints[id].map { GlyphPaintNode($0, outlines) }
                ?? (own.path.isEmpty ? nil : .clip(own, .fill(.solid(.init(paint: .foreground, alpha: 1)))))
            built[id] = GlyphPainting(glyphID: id, advance: own.advance, clipBox: boxes[id].map(GlyphBounds.init), root: root,
                                      hasColorRecord: paints[id] != nil)
        }
        return ids.compactMap { built[$0] }
    }
}

private extension OpenTypePaint {
    func collectGlyphs(into ids: inout Set<UInt16>) {
        switch self {
        case .layers(let children): for c in children { c.collectGlyphs(into: &ids) }
        case .glyph(let id, let child):
            ids.insert(id)
            child.collectGlyphs(into: &ids)
        case .transform(_, let child), .clipBox(_, let child): child.collectGlyphs(into: &ids)
        case .composite(let source, _, let backdrop):
            source.collectGlyphs(into: &ids)
            backdrop.collectGlyphs(into: &ids)
        case .solid, .linear, .radial, .sweep: break
        }
    }
}

private extension GlyphBounds {
    init(_ box: OpenTypeColorPaints.Box) { self.init(minX: box.xMin, minY: box.yMin, maxX: box.xMax, maxY: box.yMax) }
}

private extension GlyphPaintNode {
    /// `outlines` holds every glyph the paint names.
    init(_ paint: OpenTypePaint, _ outlines: [UInt16: GlyphOutline]) {
        switch paint {
        case .layers(let children): self = .layers(children.map { GlyphPaintNode($0, outlines) })
        case .glyph(let id, let child): self = outlines[id].map { .clip($0, GlyphPaintNode(child, outlines)) } ?? .layers([])
        case .clipBox(let box, let child): self = .clipBox(GlyphBounds(box), GlyphPaintNode(child, outlines))
        case .transform(let m, let child):
            self = .transform(GlyphTransform(xx: m.xx, yx: m.yx, xy: m.xy, yy: m.yy, dx: m.dx, dy: m.dy), GlyphPaintNode(child, outlines))
        case .composite(let source, let mode, let backdrop):
            self = .composite(source: GlyphPaintNode(source, outlines), mode: GlyphBlendMode(rawValue: mode) ?? .sourceOver,
                              backdrop: GlyphPaintNode(backdrop, outlines))
        case .solid(let color): self = .fill(.solid(GlyphPaintColor(color)))
        // One stop is one colour everywhere; drawing libraries refuse such a gradient.
        case .linear(_, _, _, _, _, _, let stops, _) where stops.count < 2,
             .radial(_, _, _, _, _, _, let stops, _) where stops.count < 2,
             .sweep(_, _, _, _, let stops, _) where stops.count < 2:
            self = stops.first.map { .fill(.solid(GlyphPaintColor($0.color))) } ?? .layers([])
        case .linear(let x0, let y0, let x1, let y1, let x2, let y2, let stops, let extend):
            // The stored gradient is slanted along p0–p2. Its equivalent at right angles ends at
            // the projection of p1 onto the normal of p0–p2. Without a direction nothing is drawn.
            let nx = y2 - y0, ny = x0 - x2, length = nx * nx + ny * ny
            let along = (x1 - x0) * nx + (y1 - y0) * ny
            guard length > 0, along != 0 else { self = .layers([]); return }
            self = .fill(.linear(start: GlyphPoint(x: x0, y: y0), end: GlyphPoint(x: x0 + nx * along / length, y: y0 + ny * along / length),
                                 stops: stops.map(GlyphGradientStop.init), extend: GlyphGradientExtend(extend)))
        case .radial(let x0, let y0, let r0, let x1, let y1, let r1, let stops, let extend):
            self = .fill(.radial(startCenter: GlyphPoint(x: x0, y: y0), startRadius: r0, endCenter: GlyphPoint(x: x1, y: y1), endRadius: r1,
                                 stops: stops.map(GlyphGradientStop.init), extend: GlyphGradientExtend(extend)))
        case .sweep(let x, let y, let start, let end, let stops, let extend):
            self = .fill(.sweep(center: GlyphPoint(x: x, y: y), startAngle: start, endAngle: end,
                                stops: stops.map(GlyphGradientStop.init), extend: GlyphGradientExtend(extend)))
        }
    }
}

private extension GlyphPaintColor {
    init(_ color: OpenTypePaint.Color) {
        self.init(paint: color.entry.map { .color(GlyphColor(red: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha)) } ?? .foreground,
                  alpha: color.alpha)
    }
}

private extension GlyphGradientStop {
    init(_ stop: OpenTypePaint.Stop) { self.init(offset: stop.offset, color: GlyphPaintColor(stop.color)) }
}

private extension GlyphGradientExtend {
    init(_ extend: OpenTypePaint.Extend) {
        switch extend {
        case .pad: self = .pad
        case .repeat: self = .repeat
        case .reflect: self = .reflect
        }
    }
}
