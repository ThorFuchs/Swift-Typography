// SPDX-License-Identifier: Apache-2.0
// CT-T01C: extracted HarfBuzz/FreeType verified-memory-face shaping pattern from
// Swift-Math-Engine@47fdc46db1fa1d6e52382c0d00e4e15fa4801d01,
// Sources/SwiftMathFreeType/HarfBuzzTextFace.swift and FreeTypeOutlineFont.swift.
// FT and HB own the same verified bytes for this synchronous request. Neither
// handles nor unchecked borrowed pointers escape. Outline rendering is a later slice.
#if os(Linux)
import Foundation
import CTypographyHarfBuzz
import CTypographyFreeType

extension StaticTextShaper {
    static func shapeHarfBuzz(_ text: String, face: VerifiedStaticFace, size: Double,
                              script: StaticTextScript, features: [RequestedFeature] = []) throws -> ([RawPositionedTextGlyph], Double) {
        let expected = face.identity
        return try withVerifiedFreeTypeFace(face) { ft, bytes in
            // Cross-check the raw scalar map against the actual FT face.
            for scalar in text.unicodeScalars {
                let actual = FT_Get_Char_Index(ft, FT_ULong(scalar.value))
                guard actual == UInt32(try face.raw.glyph(for: scalar.value)) else { throw StaticTextError.substitutedFace }
            }
            guard let blob = hb_blob_create(bytes.baseAddress?.assumingMemoryBound(to: CChar.self),
                                            UInt32(bytes.count), HB_MEMORY_MODE_DUPLICATE, nil, nil) else {
                throw StaticTextError.backendUnavailable
            }
            defer { hb_blob_destroy(blob) }
            guard let hbFace = hb_face_create(blob, expected.faceIndex) else { throw StaticTextError.invalidIdentity }
            defer { hb_face_destroy(hbFace) }
            guard Int(hb_face_get_upem(hbFace)) == expected.unitsPerEm,
                  Int(hb_face_get_glyph_count(hbFace)) == expected.glyphCount,
                  let font = hb_font_create(hbFace) else { throw StaticTextError.invalidIdentity }
            defer { hb_font_destroy(font) }
            hb_ot_font_set_funcs(font)
            hb_font_set_scale(font, Int32(expected.unitsPerEm), Int32(expected.unitsPerEm))
            guard let buffer = hb_buffer_create() else { throw StaticTextError.backendUnavailable }
            defer { hb_buffer_destroy(buffer) }
            let units = Array(text.utf16)
            units.withUnsafeBufferPointer {
                hb_buffer_add_utf16(buffer, $0.baseAddress, Int32($0.count), 0, Int32($0.count))
            }
            hb_buffer_set_direction(buffer, HB_DIRECTION_LTR)
            hb_buffer_set_script(buffer, script == .latin ? HB_SCRIPT_LATIN : HB_SCRIPT_GREEK)
            script.language.withCString { hb_buffer_set_language(buffer, hb_language_from_string($0, -1)) }
            hb_buffer_set_cluster_level(buffer, HB_BUFFER_CLUSTER_LEVEL_MONOTONE_GRAPHEMES)
            // Explicit features were checked against the face and StaticFeaturePolicy;
            // each applies to the whole run. Everything else stays at HarfBuzz defaults.
            var settings = features.map { feature -> hb_feature_t in
                let tag = feature.tag.rawValue.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                return hb_feature_t(tag: tag, value: feature.value, start: 0, end: UInt32.max)
            }
            settings.withUnsafeMutableBufferPointer { hb_shape(font, buffer, $0.baseAddress, UInt32($0.count)) }
            var infoCount: UInt32 = 0, positionCount: UInt32 = 0
            guard let infos = hb_buffer_get_glyph_infos(buffer, &infoCount),
                  let positions = hb_buffer_get_glyph_positions(buffer, &positionCount),
                  infoCount == positionCount, infoCount > 0, infoCount <= 1024 else { throw StaticTextError.invalidShapedRun }
            let scale = size / Double(expected.unitsPerEm)
            var x = 0.0, y = 0.0, result: [RawPositionedTextGlyph] = []
            for i in 0..<Int(infoCount) {
                let id = infos[i].codepoint
                guard id > 0, id < UInt32(expected.glyphCount), id <= UInt32(UInt16.max) else { throw StaticTextError.invalidShapedRun }
                let p = positions[i]
                let ax = Double(p.x_advance) * scale, ay = Double(p.y_advance) * scale
                result.append(.init(id: UInt16(id), cluster: Int(infos[i].cluster), x: x + Double(p.x_offset) * scale,
                                    y: y + Double(p.y_offset) * scale, advanceX: ax, advanceY: ay))
                x += ax; y += ay
            }
            return (result, x)
        }
    }
}

/// All FreeType handles are scoped to this synchronous closure. The face is
/// disposed before Data's borrowed bytes cease to be valid.
func withVerifiedFreeTypeFace<T>(_ face: VerifiedStaticFace,
                                 _ body: (FT_Face, UnsafeRawBufferPointer) throws -> T) throws -> T {
    let expected = face.identity
    return try face.bytes.withUnsafeBytes { bytes in
        var library: FT_Library?
        guard FT_Init_FreeType(&library) == 0, let library else { throw StaticTextError.backendUnavailable }
        defer { FT_Done_FreeType(library) }
        var ft: FT_Face?
        guard let pointer = bytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
              FT_New_Memory_Face(library, pointer, FT_Long(bytes.count), FT_Long(expected.faceIndex), &ft) == 0,
              let ft else { throw StaticTextError.invalidIdentity }
        defer { FT_Done_Face(ft) }
        guard let name = FT_Get_Postscript_Name(ft), String(cString: name) == expected.postScriptName,
              Int(ft.pointee.num_glyphs) == expected.glyphCount,
              Int(ft.pointee.units_per_EM) == expected.unitsPerEm,
              ft.pointee.face_flags & FT_Long(FT_FACE_FLAG_SCALABLE) != 0,
              ft.pointee.face_flags & FT_Long(FT_FACE_FLAG_MULTIPLE_MASTERS) == 0,
              FT_Select_Charmap(ft, FT_ENCODING_UNICODE) == 0 else { throw StaticTextError.invalidIdentity }
        return try body(ft, bytes)
    }
}
#endif
