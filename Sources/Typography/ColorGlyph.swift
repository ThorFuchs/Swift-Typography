// SPDX-License-Identifier: Apache-2.0
// Colour glyphs of COLR version 0 faces as plain layers: which outline, in which colour,
// in which order. The renderer paints them; this file draws nothing.
import Foundation
import TypographyOpenTypeCore

/// An sRGB colour with straight (not premultiplied) alpha, as `CPAL` stores it.
public struct GlyphColor: Hashable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8
    public let alpha: UInt8
    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }
}

public enum GlyphLayerPaint: Hashable, Sendable {
    case color(GlyphColor)
    /// The colour of the surrounding text (palette index 0xFFFF).
    case foreground
}

/// One layer: fill `outline` (nonzero winding) with `paint`.
public struct ColorGlyphLayer: Hashable, Sendable {
    /// Glyph ID, contours and bounds of the layer. Layers share the colour glyph's origin.
    public let outline: GlyphOutline
    public let paint: GlyphLayerPaint
}

/// A glyph as layers in drawing order, the bottom layer first. Font units, y-up.
public struct ColorGlyph: Hashable, Sendable {
    public let glyphID: UInt16
    /// Advance of the glyph itself; the layers' own advances are not used.
    public let advance: Double
    /// Ink bounds of all layers together; nil without ink.
    public let bounds: GlyphBounds?
    public let layers: [ColorGlyphLayer]
    /// False when the face records no colours for this glyph (a space, a plain digit). It
    /// then has one foreground layer, its ordinary outline, or none when it has no ink.
    public let hasColorRecord: Bool
}

public enum ColorGlyphError: Error, Hashable, Sendable {
    /// No COLR version 0 layers. `formats` lists the colour formats the face has instead
    /// (`COLR v1`, `CBDT`, `sbix`, `SVG`); empty for a monochrome face.
    case unsupportedFormat(formats: [String])
    /// Damaged COLR or CPAL data: a layer, glyph or palette entry outside its table.
    case malformedColorTables
    /// Glyph lookup or a layer's outline.
    case geometry(GlyphGeometryError)
}

extension OutlineFace {
    /// Colour layers of the nominal glyph for `scalar`. Shape a sequence (ZWJ, flag, skin
    /// tone) first and pass its glyph ID instead.
    public func colorGlyph(for scalar: Unicode.Scalar) throws(ColorGlyphError) -> ColorGlyph {
        guard let id = glyphID(for: scalar) else { throw .geometry(.unmappedScalar(scalar.value)) }
        return try colorGlyph(glyph: id)
    }

    /// Colour layers of one glyph ID.
    public func colorGlyph(glyph id: UInt16) throws(ColorGlyphError) -> ColorGlyph {
        try colorGlyphs(glyphs: [id])[0]
    }

    /// Colour layers of up to 1024 glyph IDs from one backend face (order kept, duplicates
    /// allowed), with colours from the face's first palette.
    public func colorGlyphs(glyphs ids: [UInt16]) throws(ColorGlyphError) -> [ColorGlyph] {
        let face = selected.face, sfnt = face.raw.sfnt
        let tables = Set(sfnt.tables.filter { $0.length > 0 }.map(\.tag))
        var other = ["CBDT", "sbix", "SVG "].filter(tables.contains).map { $0.trimmingCharacters(in: .whitespaces) }
        guard tables.contains("COLR") else { throw .unsupportedFormat(formats: other) }
        let table: OpenTypeColorLayers
        do {
            table = try OpenTypeColorLayers(colr: sfnt.table("COLR"), cpal: sfnt.table("CPAL"), glyphCount: sfnt.glyphCount)
        } catch OpenTypeDecodeFailure.unsupported(_) {
            other.insert("COLR v1", at: 0)
            throw .unsupportedFormat(formats: other)
        } catch { throw .malformedColorTables }

        guard ids.count <= 1024 else { throw .geometry(.backendFailure) }
        for id in ids where id == 0 || Int(id) >= sfnt.glyphCount { throw .geometry(.invalidGlyphID(id)) }
        var records: [UInt16: [OpenTypeColorLayers.Layer]] = [:], needed = Set<UInt16>()
        for id in Set(ids) {
            do {
                if let layers = try table.layers(of: id) {
                    records[id] = layers
                    needed.formUnion(layers.map(\.glyph))
                }
            } catch { throw .malformedColorTables }
            needed.insert(id)  // its advance, and its outline when it has no record
        }
        let list = needed.sorted()
        var outlines: [UInt16: GlyphOutline] = [:]
        do {
            for o in try contours(glyphs: list, limit: 2_000_000, exact: true) { outlines[o.glyphID] = o }
        } catch { throw .geometry(error) }

        var built: [UInt16: ColorGlyph] = [:]
        for id in ids where built[id] == nil {
            guard let own = outlines[id] else { throw .geometry(.backendFailure) }
            var layers: [ColorGlyphLayer] = []
            if let record = records[id] {
                for layer in record {
                    guard let outline = outlines[layer.glyph] else { throw .geometry(.backendFailure) }
                    let paint = layer.color.map {
                        GlyphLayerPaint.color(GlyphColor(red: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha))
                    }
                    layers.append(ColorGlyphLayer(outline: outline, paint: paint ?? .foreground))
                }
            } else if !own.path.isEmpty {
                layers.append(ColorGlyphLayer(outline: own, paint: .foreground))
            }
            let boxes = layers.compactMap(\.outline.bounds)
            let bounds = boxes.dropFirst().reduce(boxes.first) { a, b in
                a.map { GlyphBounds(minX: min($0.minX, b.minX), minY: min($0.minY, b.minY),
                                    maxX: max($0.maxX, b.maxX), maxY: max($0.maxY, b.maxY)) }
            }
            built[id] = ColorGlyph(glyphID: id, advance: own.advance, bounds: bounds, layers: layers, hasColorRecord: records[id] != nil)
        }
        return ids.compactMap { built[$0] }
    }
}
