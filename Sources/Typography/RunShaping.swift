// SPDX-License-Identifier: Apache-2.0
// Shaping a run with a stated language and explicit OpenType features on an exact face,
// and the face's own list of layout features to choose them from.
import Foundation
import TypographyOpenTypeCore

/// What the exact face lists in its layout tables. Tags are sorted and unique, for any
/// script and language; a listed feature may still have no effect on a given text.
public struct FontLayoutFeatures: Hashable, Sendable {
    /// Substitution features (`GSUB`).
    public let substitution: [String]
    /// Positioning features (`GPOS`).
    public let positioning: [String]
    /// The face has a legacy `kern` table. It is used only where `GPOS` has no `kern`.
    public let hasKernTable: Bool
    /// The tags `OutlineFace.shape(_:script:language:features:)` accepts for this face. Any
    /// other tag is refused, so a caller can leave it out and report it as unavailable.
    public let requestable: [String]
}

/// Typed outcomes of `OutlineFace.shape(_:script:language:features:)`. Nothing is
/// ignored, substituted or taken from another face.
public enum RunShapingError: Error, Hashable, Sendable {
    /// Not four printable ASCII bytes, a tag given twice, or a value other than 0 or 1.
    case invalidFeature(String)
    /// The face does not list these tags, or they cannot be set alike on both backends.
    case unsupportedFeatures([String])
    /// Not a language this engine applies alike on both backends, or one that contradicts
    /// the script (a CJK script already names its language).
    case unsupportedLanguage(String)
    /// The run itself: a scalar outside the script, a missing glyph, a backend failure.
    case shaping(TextMeasurementError)
}

extension OutlineFace {
    /// Features the exact face lists, and which of them a run may set.
    public var layoutFeatures: FontLayoutFeatures {
        let raw = selected.face.raw
        return FontLayoutFeatures(substitution: raw.substitution.features.sorted(), positioning: raw.positioning.features.sorted(),
                                  hasKernTable: raw.hasKernTable,
                                  requestable: StaticFeaturePolicy.requestable(raw, inRun: true).sorted())
    }

    /// Shape one run of `text` in this exact face, in a stated language and with explicit
    /// features, and report positions in font units.
    ///
    /// - Parameters:
    ///   - language: A BCP 47 language, optionally with a region: `en`, `de`, `el`, `pt-BR`. It
    ///     selects the face's localized forms (`locl`); the region has no effect. Nil keeps
    ///     the script's own language, as `shape(_:script:)` does.
    ///   - features: Settings for the whole run, 0 = off and 1 = on. They take precedence
    ///     over those of the `FaceRequest` the face came from. A tag must be among
    ///     `layoutFeatures.requestable`; everything else stays at the backend's defaults.
    ///     `mark` and `mkmk` at 0 leave the marks where they stand without attachment.
    public func shape(_ text: String, script: TextScript, language: String?,
                      features: [FontFeatureSetting] = []) throws(RunShapingError) -> ShapedGlyphRun {
        var options = RunShapingOptions(commonForm: true), seen = Set<String>()
        for feature in features {
            guard let tag = try? OpenTypeRequestTag(feature.tag), (0...1).contains(feature.value),
                  seen.insert(feature.tag).inserted else { throw .invalidFeature(feature.tag) }
            options.features.append(.init(tag: tag, value: UInt32(feature.value)))
        }
        if let language {
            guard let known = ShapingLanguage(language), known.agrees(with: script.internalScript) else {
                throw .unsupportedLanguage(language)
            }
            options.language = known
        }
        let refused = StaticFeaturePolicy.unsupported(options.features, face: selected.face.raw, inRun: true)
        guard refused.isEmpty else { throw .unsupportedFeatures(refused) }
        do {
            return try fontUnitRun(try selected.shape(text, script: script.internalScript, run: options), script: script)
        } catch StaticTextError.unsupportedScalar(let s) {
            throw .shaping(.unsupportedScalar(s))
        } catch StaticTextError.missingGlyph(let s) {
            throw .shaping(.missingGlyph(s))
        } catch StaticTextError.unsupportedParameters {
            throw .shaping(.unsupportedRequest)
        } catch {
            throw .shaping(.backendFailure)
        }
    }
}

/// A language both backends resolve to the same OpenType language system. HarfBuzz maps
/// BCP 47 itself; for CoreText the table decides whether the face has forms for the
/// language at all, because CoreText applies polytonic Greek forms to every Greek tag.
struct ShapingLanguage: Hashable, Sendable {
    /// What the backend receives: the language without a region.
    let tag: String
    /// OpenType LangSys tag, as `hb_ot_tags_from_script_and_language` reports it.
    let openTypeTag: String

    init?(_ bcp47: String) {
        let lowered = bcp47.lowercased()
        if let cjk = Self.cjk[lowered] { tag = cjk.tag; openTypeTag = cjk.openType; return }
        let parts = lowered.split(separator: "-", omittingEmptySubsequences: false)
        guard let primary = parts.first.map(String.init), let openType = Self.table[primary], parts.count <= 2 else { return nil }
        if parts.count == 2 {
            let region = parts[1].utf8
            guard region.count == 2 && region.allSatisfy({ (97...122).contains($0) }) ||
                  region.count == 3 && region.allSatisfy({ (48...57).contains($0) }) else { return nil }
        }
        tag = primary
        openTypeTag = openType
    }

    /// A CJK script accepts only its own language; other scripts accept any but CJK,
    /// and an automatic run accepts all.
    func agrees(with script: StaticTextScript) -> Bool {
        switch script {
        case .cjk(let language): tag == language.rawValue
        case .automatic: true
        case .latin, .greek, .emoji: !Self.cjk.values.contains { $0.tag == tag }
        }
    }

    /// The face records this language system for a script the run can use.
    func selectsForms(in raw: StaticTextFontData, script: StaticTextScript) -> Bool {
        let scripts: Set<String> = switch script {
        case .latin: ["latn", "DFLT"]
        case .greek: ["grek", "DFLT"]
        case .cjk: ["hani", "kana", "hang", "bopo", "latn", "DFLT"]
        case .emoji: ["DFLT"]
        case .automatic: Set(raw.substitution.languageSystems.keys).union(raw.positioning.languageSystems.keys)
        }
        return [raw.substitution, raw.positioning].contains { table in
            scripts.contains { table.languageSystems[$0]?.contains(openTypeTag) ?? false }
        }
    }

    static let cjk: [String: (tag: String, openType: String)] = [
        "ja": ("ja", "JAN "), "ko": ("ko", "KOR "), "zh-hans": ("zh-Hans", "ZHS "), "zh-hant": ("zh-Hant", "ZHT "),
    ]

    /// Languages written in Latin or Greek letters.
    static let table: [String: String] = [
        "af": "AFK ", "az": "AZE ", "br": "BRE ", "bs": "BOS ", "ca": "CAT ", "crh": "CRT ", "cs": "CSY ", "cy": "WEL ",
        "da": "DAN ", "de": "DEU ", "el": "ELL ", "en": "ENG ", "eo": "NTO ", "es": "ESP ", "et": "ETI ", "eu": "EUQ ",
        "fi": "FIN ", "fo": "FOS ", "fr": "FRA ", "fy": "FRI ", "ga": "IRI ", "gl": "GAL ", "hr": "HRV ", "hu": "HUN ",
        "id": "IND ", "is": "ISL ", "it": "ITA ", "la": "LAT ", "lb": "LTZ ", "lt": "LTH ", "lv": "LVI ", "mt": "MTS ",
        "nl": "NLD ", "nn": "NYN ", "nb": "NOR ", "pl": "PLK ", "pt": "PTG ", "ro": "ROM ", "sk": "SKY ", "sl": "SLV ",
        "sq": "SQI ", "sv": "SVE ", "tr": "TRK ", "vi": "VIT ",
    ]
}
