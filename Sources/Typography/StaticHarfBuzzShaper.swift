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
import TypographyOpenTypeCore

extension ShapingRunScript {
    var harfBuzz: hb_script_t {
        switch self {
        case .common: HB_SCRIPT_COMMON
        case .latin: HB_SCRIPT_LATIN
        case .greek: HB_SCRIPT_GREEK
        case .han: HB_SCRIPT_HAN
        case .hiragana: HB_SCRIPT_HIRAGANA
        case .katakana: HB_SCRIPT_KATAKANA
        case .hangul: HB_SCRIPT_HANGUL
        case .bopomofo: HB_SCRIPT_BOPOMOFO
        }
    }
}

extension StaticTextShaper {
    static func shapeHarfBuzz(_ text: String, face: VerifiedStaticFace, size: Double,
                              script: StaticTextScript, language: ShapingLanguage? = nil,
                              features: [RequestedFeature] = [], anyDirection: Bool = false) throws -> ([RawPositionedTextGlyph], Double) {
        let expected = face.identity
        return try withVerifiedFreeTypeFace(face) { ft, bytes in
            // Cross-check the raw scalar map against the actual FT face.
            for scalar in text.unicodeScalars {
                let actual = FT_Get_Char_Index(ft, FT_ULong(scalar.value))
                let expectedGlyph: UInt32
                do { expectedGlyph = UInt32(try face.raw.glyph(for: scalar.value)) }
                catch OpenTypeDecodeFailure.missing(_) where StaticTextScript.isDefaultIgnorable(scalar.value) { expectedGlyph = 0 }
                guard actual == expectedGlyph else { throw StaticTextError.substitutedFace }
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
            // CT-T01J: every axis of a named instance is set explicitly (HVAR/gvar/GPOS deltas).
            if let instance = face.instance {
                var variations = instance.coordinates.map {
                    hb_variation_t(tag: $0.tag.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }, value: Float($0.value))
                }
                variations.withUnsafeMutableBufferPointer { hb_font_set_variations(font, $0.baseAddress, UInt32($0.count)) }
            }
            // CT-T01K: one HarfBuzz buffer per script run (see ShapingRunScript), each with the
            // whole text as context. Clusters stay UTF-16 offsets into the whole text.
            let units = Array(text.utf16)
            // Explicit features were checked against the face and StaticFeaturePolicy;
            // each applies to the whole run. Everything else stays at HarfBuzz defaults.
            var settings = features.map { feature -> hb_feature_t in
                let tag = feature.tag.rawValue.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                return hb_feature_t(tag: tag, value: feature.value, start: 0, end: UInt32.max)
            }
            let scale = size / Double(expected.unitsPerEm)
            var x = 0.0, y = 0.0, result: [RawPositionedTextGlyph] = []
            // An automatic run is one buffer whose script HarfBuzz guesses from the text.
            let runs = script == .automatic ? [(start: 0, length: units.count, script: ShapingRunScript.common)]
                : ShapingRunScript.runs(text, default: script.defaultRunScript)
            for run in runs {
                guard let buffer = hb_buffer_create() else { throw StaticTextError.backendUnavailable }
                defer { hb_buffer_destroy(buffer) }
                units.withUnsafeBufferPointer {
                    hb_buffer_add_utf16(buffer, $0.baseAddress, Int32($0.count), UInt32(run.start), Int32(run.length))
                }
                if script == .automatic {
                    hb_buffer_guess_segment_properties(buffer)
                    guard anyDirection || hb_buffer_get_direction(buffer) == HB_DIRECTION_LTR else { throw StaticTextError.unsupportedParameters }
                } else {
                    hb_buffer_set_direction(buffer, HB_DIRECTION_LTR)
                    hb_buffer_set_script(buffer, run.script.harfBuzz)
                }
                if let language = language?.tag ?? script.language {
                    language.withCString { hb_buffer_set_language(buffer, hb_language_from_string($0, -1)) }
                }
                hb_buffer_set_cluster_level(buffer, HB_BUFFER_CLUSTER_LEVEL_MONOTONE_GRAPHEMES)
                // Default ignorables that no lookup consumed leave no glyph (as in CoreText).
                hb_buffer_set_flags(buffer, HB_BUFFER_FLAG_REMOVE_DEFAULT_IGNORABLES)
                settings.withUnsafeMutableBufferPointer { hb_shape(font, buffer, $0.baseAddress, UInt32($0.count)) }
                var infoCount: UInt32 = 0, positionCount: UInt32 = 0
                guard let infos = hb_buffer_get_glyph_infos(buffer, &infoCount),
                      let positions = hb_buffer_get_glyph_positions(buffer, &positionCount),
                      infoCount == positionCount, Int(infoCount) <= 1024 - result.count else { throw StaticTextError.invalidShapedRun }
                for i in 0..<Int(infoCount) {
                    let id = infos[i].codepoint
                    guard id > 0, id < UInt32(expected.glyphCount), id <= UInt32(UInt16.max) else { throw StaticTextError.invalidShapedRun }
                    let p = positions[i]
                    let ax = Double(p.x_advance) * scale, ay = Double(p.y_advance) * scale
                    result.append(.init(id: UInt16(id), cluster: Int(infos[i].cluster), x: x + Double(p.x_offset) * scale,
                                        y: y + Double(p.y_offset) * scale, advanceX: ax, advanceY: ay))
                    x += ax; y += ay
                }
            }
            guard !result.isEmpty else { throw StaticTextError.invalidShapedRun }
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
        // CT-T01K: FreeType calls a face with colour bitmap strikes (sbix, CBDT) not scalable
        // and may report unitsPerEm 0 for it (Fluent Emoji Flat). Such a face is used for its
        // cmap and metrics only (HarfBuzz checks unitsPerEm); outlines of colour glyphs are refused.
        let bitmapStrikes = face.raw.sfnt.tables.contains { $0.tag == "sbix" || $0.tag == "CBDT" }
        guard let name = FT_Get_Postscript_Name(ft), String(cString: name) == expected.postScriptName,
              Int(ft.pointee.num_glyphs) == expected.glyphCount,
              Int(ft.pointee.units_per_EM) == expected.unitsPerEm || (bitmapStrikes && ft.pointee.units_per_EM == 0),
              ft.pointee.face_flags & FT_Long(FT_FACE_FLAG_SCALABLE) != 0 || bitmapStrikes,
              (ft.pointee.face_flags & FT_Long(FT_FACE_FLAG_MULTIPLE_MASTERS) != 0) == (face.raw.variations != nil),
              FT_Select_Charmap(ft, FT_ENCODING_UNICODE) == 0 else { throw StaticTextError.invalidIdentity }
        if let variations = face.raw.variations {
            // CT-T01J: a variable face is only ever used at an explicit named instance.
            guard let instance = face.instance, instance.coordinates.count == variations.axes.count
            else { throw StaticTextError.unsupportedParameters }
            var mm: UnsafeMutablePointer<FT_MM_Var>?
            guard FT_Get_MM_Var(ft, &mm) == 0, let mm else { throw StaticTextError.invalidIdentity }
            defer { FT_Done_MM_Var(library, mm) }
            guard Int(mm.pointee.num_axis) == variations.axes.count,
                  (0..<variations.axes.count).allSatisfy({ i in
                      let tag = mm.pointee.axis[i].tag
                      return tag == variations.axes[i].tag.utf8.reduce(FT_ULong(0)) { ($0 << 8) | FT_ULong($1) }
                  }) else { throw StaticTextError.invalidIdentity }
            var coordinates = instance.coordinates.map { FT_Fixed(($0.value * 65536).rounded()) }
            guard FT_Set_Var_Design_Coordinates(ft, FT_UInt(coordinates.count), &coordinates) == 0
            else { throw StaticTextError.backendUnavailable }
        }
        return try body(ft, bytes)
    }
}
#endif
