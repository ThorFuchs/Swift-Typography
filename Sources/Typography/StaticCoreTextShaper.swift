// SPDX-License-Identifier: Apache-2.0
// CT-T01C: extracted byte-bound CoreText shaping pattern from
// Swift-Math-Engine@47fdc46db1fa1d6e52382c0d00e4e15fa4801d01,
// Sources/SwiftMathAppleFonts/OpenTypeStyledTextShaper.swift and OpenTypeNativeFace.swift.
// All native handles remain within this synchronous call; no name-based registration.
#if canImport(CoreText) && canImport(CoreGraphics)
import Foundation
import CoreText
import CoreGraphics
import TypographyOpenTypeCore

extension StaticTextShaper {
    /// CT-T01K: default ignorables (ZWJ, variation selectors, tags) as HarfBuzz treats them.
    /// HarfBuzz hides one that no lookup consumes and skips it while matching a ligature;
    /// CoreText draws a mapped one as its own glyph (Twemoji's U+FE0F advances 512 units),
    /// matches ligatures strictly, and takes an unmapped one from a fallback font. So an
    /// unmapped ignorable is never passed to CoreText, and where CoreText leaves a mapped
    /// one unconsumed the run is shaped once more without it. Clusters are mapped back
    /// to UTF-16 offsets of the caller's text.
    static func shapeCoreText(_ text: String, face: VerifiedStaticFace, size: Double,
                              script: StaticTextScript, language: ShapingLanguage? = nil,
                              features: [RequestedFeature] = [], commonForm: Bool = false) throws -> ([RawPositionedTextGlyph], Double) {
        var kept: [(scalar: Unicode.Scalar, offset: Int)] = []
        var offset = 0
        for scalar in text.unicodeScalars {
            let mapped = (try? face.raw.glyph(for: scalar.value)) != nil
            if mapped || !StaticTextScript.isDefaultIgnorable(scalar.value) { kept.append((scalar, offset)) }
            offset += scalar.value > 0xFFFF ? 2 : 1
        }
        if commonForm { kept = CommonRunForm.composing(kept) { (try? face.raw.glyph(for: $0.value)) != nil } }
        for attempt in 0..<2 {
            var shaped = ""
            shaped.unicodeScalars.append(contentsOf: kept.map(\.scalar))
            // UTF-16 offset in `shaped` → index into `kept`.
            var position: [Int: Int] = [:], cursor = 0
            for (i, item) in kept.enumerated() {
                position[cursor] = i
                cursor += item.scalar.value > 0xFFFF ? 2 : 1
            }
            let (raw, width) = try shapeCoreTextOnce(shaped, face: face, size: size, script: script, language: language, features: features)
            let glyphs = !commonForm ? raw : try inCommonForm(raw, face: face, size: size, features: features) {
                try shapeCoreTextOnce(shaped, face: face, size: size, script: script, language: language, features: $0).0
            }
            let unconsumed = Set(glyphs.compactMap { glyph -> Int? in
                guard let i = position[glyph.cluster], StaticTextScript.isDefaultIgnorable(kept[i].scalar.value) else { return nil }
                return i
            })
            if !unconsumed.isEmpty {
                guard attempt == 0 else { throw StaticTextError.invalidShapedRun }
                kept = kept.enumerated().filter { !unconsumed.contains($0.offset) }.map(\.element)
                continue
            }
            return (try glyphs.map { glyph in
                guard let i = position[glyph.cluster] else { throw StaticTextError.invalidShapedRun }
                return RawPositionedTextGlyph(id: glyph.id, cluster: kept[i].offset, x: glyph.x, y: glyph.y,
                                              advanceX: glyph.advanceX, advanceY: glyph.advanceY)
            }, width)
        }
        throw StaticTextError.invalidShapedRun
    }

    /// The run as HarfBuzz reports it. `shape` shapes the same text again with other features.
    private static func inCommonForm(_ raw: [RawPositionedTextGlyph], face: VerifiedStaticFace, size: Double, features: [RequestedFeature],
                                     shape: ([RequestedFeature]) throws -> [RawPositionedTextGlyph]) throws -> [RawPositionedTextGlyph] {
        let isMark: (UInt16) -> Bool = { face.raw.sfnt.isMarkGlyph($0) }
        var glyphs = CommonRunForm.attachingMarks(raw, isMark: isMark)
        func value(_ tag: String) -> UInt32? { features.first { $0.tag.rawValue == tag }?.value }
        if face.raw.positioning.features.contains("mark") {
            // The same text with neither feature, and with `mkmk` alone switched off. A mark
            // that does not move between two of them owes its place to no feature that differs.
            // Nil for supplied bytes whose features cannot be emptied; marks then stay put.
            let others = features.filter { !StaticFeaturePolicy.markPositioning.contains($0.tag.rawValue) }
            var known: [String: [RawPositionedTextGlyph]] = [:]
            func run(_ off: String...) throws -> [RawPositionedTextGlyph]? {
                let key = off.joined(separator: " ")
                if let run = known[key] { return run }
                guard let table = try? face.raw.sfnt.table("GPOS"), off.isEmpty || (try? OpenTypeLayoutDirectory.emptying(Set(off), in: table)) != nil
                else { return nil }
                let run = try shape(others + off.map { .init(tag: try OpenTypeRequestTag($0), value: 0) })
                guard run.map(\.id) == raw.map(\.id) else { throw StaticTextError.invalidShapedRun }
                known[key] = run
                return run
            }
            func differ(_ a: RawPositionedTextGlyph, _ b: RawPositionedTextGlyph) -> Bool { abs(a.x - b.x) > 1e-3 || abs(a.y - b.y) > 1e-3 }
            let hasStacking = face.raw.positioning.features.contains("mkmk"), stacks = hasStacking && value("mkmk") != 0
            glyphs = try CommonRunForm.withoutEstimatedMarks(glyphs, isMark: isMark) { i in
                guard value("mark") != 0 else { return false }
                guard let none = hasStacking ? try run("mark", "mkmk") : try run("mark") else { return true }
                return differ(raw[i], none[i])
            } stacked: { i in
                guard stacks, let both = try run(), let without = try run("mkmk") else { return nil }
                return differ(both[i], without[i]) ? (both[i].x - both[i - 1].x, both[i].y - both[i - 1].y) : nil
            }
        }
        if face.instance == nil, face.raw.hasKernTable, !face.raw.positioning.features.contains("kern"), value("kern") != 0 {
            glyphs = CommonRunForm.sharingLegacyKerning(glyphs, unit: size / Double(face.identity.unitsPerEm), isMark: isMark) {
                (try? face.raw.advance(for: $0)).map { Double($0) }
            }
        }
        return glyphs
    }

    private static func shapeCoreTextOnce(_ text: String, face: VerifiedStaticFace, size: Double,
                                          script: StaticTextScript, language: ShapingLanguage?,
                                          features: [RequestedFeature]) throws -> ([RawPositionedTextGlyph], Double) {
        // CoreText positions marks whatever `mark` and `mkmk` are set to, so switching them
        // off shapes with a copy of the verified file whose GPOS holds those two features
        // empty. It serves this run's shaping only; outlines come from the file itself.
        let positioning = features.filter { StaticFeaturePolicy.markPositioning.contains($0.tag.rawValue) }
        let emptied = Set(positioning.filter { $0.value == 0 }.map(\.tag.rawValue))
        let base = try verifiedCoreTextFont(face, size: size, emptying: emptied)
        let settings = features.filter { !StaticFeaturePolicy.markPositioning.contains($0.tag.rawValue) }
        // Explicit OpenType feature settings on a copy of the verified font; the run
        // check below then requires exactly this font.
        let font = settings.isEmpty ? base : CTFontCreateCopyWithAttributes(base, size, nil,
            CTFontDescriptorCreateWithAttributes([kCTFontFeatureSettingsAttribute: settings.map {
                [kCTFontOpenTypeFeatureTag: $0.tag.rawValue, kCTFontOpenTypeFeatureValue: Int($0.value)] as CFDictionary
            }] as CFDictionary))
        // A named instance may report its own PostScript name (verifiedCoreTextFont checked it).
        guard coreTextNameMatches(font, face) else { throw StaticTextError.substitutedFace }
        var attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        // CT-T01G: CoreText resolves every Greek language input we tried (`el`, `el-GR`, `ell`,
        // `grc`) to a language system that applies Source Sans 3's polytonic-only `locl`
        // (grek/PGR: etatonos → uni1F75), and a `locl` = 0 feature setting does not stop it.
        // With no language attribute CoreText uses the script's default language system,
        // which is what HarfBuzz selects for `el` (no ELL system in the font). Modern Greek
        // therefore passes no language; Latin keeps `en`. Observed on Xcode 27.2 CI.
        // CT-T01K: CJK runs pass their language, which selects the face's regional forms.
        if let language, language.selectsForms(in: face.raw, script: script) {
            attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language.tag
        } else if script == .latin, let language = script.language {
            attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language
        } else if case .cjk(let language) = script {
            attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language.rawValue
        }
        // CT-T01H: CoreText ignores an OpenType `kern` = 0 feature setting (Source Sans 3
        // A/V kept its full GPOS pair value of -14 units on Xcode 27.2 CI). A kern attribute
        // of 0 is CoreText's documented switch for "no kerning at all", so kern=0 uses it.
        if features.contains(where: { $0.tag.rawValue == "kern" && $0.value == 0 }) {
            attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = 0.0 as CGFloat
        }
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)
        let runs = CTLineGetGlyphRuns(line) as NSArray
        var result: [RawPositionedTextGlyph] = []
        let deletedGlyph = CGGlyph(0xFFFF)
        var penX = 0.0, gridX = 0.0  // unrounded and grid pen positions (instances only)
        for item in runs {
            guard CFGetTypeID(item as CFTypeRef) == CTRunGetTypeID() else { throw StaticTextError.invalidShapedRun }
            let run = item as! CTRun
            let attrs = CTRunGetAttributes(run) as NSDictionary
            guard let raw = attrs[kCTFontAttributeName], CFGetTypeID(raw as CFTypeRef) == CTFontGetTypeID() else {
                throw StaticTextError.substitutedFace
            }
            let actual = raw as! CTFont
            guard CFEqual(actual, font), CTFontGetSize(actual) == size,
                  CTRunGetTextMatrix(run).isIdentity, !CTRunGetStatus(run).contains(.rightToLeft) else { throw StaticTextError.substitutedFace }
            let count = CTRunGetGlyphCount(run)
            guard count > 0, count <= 1024 - result.count else { throw StaticTextError.invalidShapedRun }
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var advances = [CGSize](repeating: .zero, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            CTRunGetAdvances(run, CFRange(location: 0, length: 0), &advances)
            CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indices)
            if face.instance != nil {
                // CT-T01J: away from the masters CoreText reports unrounded variation deltas
                // (Plex SemiBold `e`: 558.165 units). The OpenType model, the instancer and
                // HarfBuzz round per glyph: the HVAR-varied advance, and separately each
                // GPOS adjustment. Restore that font-unit grid: nominal advance from the
                // font, layout adjustment as the remainder, each rounded on its own.
                var nominal = [CGSize](repeating: .zero, count: count)
                CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &nominal, count)
                let toUnits = Double(face.identity.unitsPerEm) / size, toPoints = size / Double(face.identity.unitsPerEm)
                for i in 0..<count where glyphs[i] != deletedGlyph {
                    let base = (Double(nominal[i].width) * toUnits).rounded()
                    let varied = (Double(advances[i].width) - Double(nominal[i].width)) * toUnits
                    let adjust = face.instance?.isExplicit == true ? CommonRunForm.adjustment(varied) : varied.rounded()
                    let offset = ((Double(positions[i].x) - penX) * toUnits).rounded()
                    let advance = (base + adjust) * toPoints
                    result.append(.init(id: glyphs[i], cluster: indices[i], x: gridX + offset * toPoints,
                        y: (Double(positions[i].y) * toUnits).rounded() * toPoints, advanceX: advance, advanceY: 0))
                    penX += Double(advances[i].width)
                    gridX += advance
                }
                continue
            }
            // CT-T01K: CoreText keeps a deleted default ignorable (an unconsumed ZWJ or
            // variation selector) as glyph 0xFFFF with no advance; HarfBuzz removes it.
            for i in 0..<count where glyphs[i] != deletedGlyph {
                result.append(.init(id: glyphs[i], cluster: indices[i], x: Double(positions[i].x),
                    y: Double(positions[i].y), advanceX: Double(advances[i].width), advanceY: Double(advances[i].height)))
            }
        }
        return (result, face.instance != nil ? gridX : CTLineGetTypographicBounds(line, nil, nil, nil))
    }
}

private enum CoreTextTag {
    static func tagNumber(_ tag: String) -> UInt32 { tag.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) } }
}

private extension Double {
    /// `fvar` coordinates are 16.16 numbers and CoreText may report single precision, so an
    /// arbitrary request comes back rounded; 2⁻¹⁴ covers both up to an axis value of 1000.
    func isEqual(to other: Double, within tolerance: Double) -> Bool { abs(self - other) <= tolerance }
}

/// The PostScript name CoreText reports for a verified face. A named instance may report its
/// own name (fvar postScriptNameID). An instance without one (Inter, Oswald, Roboto Slab and
/// others set 0xFFFF) gets a name CoreText derives itself, which no table states; there the
/// name is not evidence, nor is it for a location given by coordinates. Identity then rests
/// on the checks that follow it in `verifiedCoreTextFont`: glyph count, unitsPerEm, every applied axis coordinate and the
/// outline, cmap, hmtx and layout table bytes.
func coreTextNameMatches(_ font: CTFont, _ face: VerifiedStaticFace) -> Bool {
    if let instance = face.instance, instance.postScriptName == nil || instance.isExplicit { return true }
    let names = [face.identity.postScriptName, face.instance?.postScriptName].compactMap { $0 }
    return names.contains(CTFontCopyPostScriptName(font) as String)
}

/// The descriptors of every font file loaded so far, for the life of the process.
///
/// A font at the default location of a variable file doesn't keep that file's data alive. Once the
/// descriptors are gone, such a font reads freed memory: it takes Helvetica, loses its kerning or
/// has no widths, also on a single thread, and can crash. Each file is held once.
private final class LoadedFontFiles: @unchecked Sendable {
    static let shared = LoadedFontFiles()
    private let lock = NSLock()
    private var files: [String: [CTFontDescriptor]] = [:]

    func descriptors(of bytes: Data, key: String) -> [CTFontDescriptor] {
        lock.withLock {
            if let known = files[key] { return known }
            let loaded = (CTFontManagerCreateFontDescriptorsFromData(bytes as CFData) as? [CTFontDescriptor]) ?? []
            if !loaded.isEmpty { files[key] = loaded }
            return loaded
        }
    }
}

/// This exact-byte verification is shared by shaping and outline extraction.
/// The caller uses the returned font synchronously; it is never registered.
///
/// `emptying` names GPOS features to leave without lookups (`OpenTypeLayoutDirectory.emptying`);
/// the font then comes from a copy of the verified bytes that differs in exactly those
/// feature records, and is checked against that copy.
func verifiedCoreTextFont(_ face: VerifiedStaticFace, size: Double, emptying: Set<String> = []) throws -> CTFont {
    let expected = face.identity
    var bytes = face.bytes, emptiedPositioning: Data?
    if !emptying.isEmpty {
        guard let table = try OpenTypeLayoutDirectory.emptying(emptying, in: face.raw.sfnt.table("GPOS")),
              let copy = face.raw.sfnt.fileBytes(replacing: "GPOS", with: table, faceIndex: Int(expected.faceIndex))
        else { throw StaticTextError.unsupportedParameters }
        bytes = Data(copy); emptiedPositioning = Data(table)
    }
    // A collection yields one descriptor per face, in collection order; a single font one.
    let descriptors = LoadedFontFiles.shared.descriptors(of: bytes, key: ([expected.sha256] + emptying.sorted()).joined(separator: " "))
    guard Int(expected.faceIndex) < descriptors.count else { throw StaticTextError.invalidIdentity }
    let descriptor = descriptors[Int(expected.faceIndex)]
    if expected.faceIndex == 0, bytes.prefix(4) != Data("ttcf".utf8) {
        guard let provider = CGDataProvider(data: bytes as CFData), let graphics = CGFont(provider),
              graphics.postScriptName as String? == expected.postScriptName,
              graphics.unitsPerEm == expected.unitsPerEm, graphics.numberOfGlyphs == expected.glyphCount else {
            throw StaticTextError.invalidIdentity
        }
    }
    // CT-T01J: a variable face is only ever drawn at its explicit named instance; every
    // axis is set, and the font CoreText returns must report exactly those coordinates.
    guard (face.raw.variations == nil) == (face.instance == nil) else { throw StaticTextError.unsupportedParameters }
    let font: CTFont
    if let instance = face.instance {
        let variation = Dictionary(uniqueKeysWithValues: instance.coordinates.map {
            (NSNumber(value: CoreTextTag.tagNumber($0.tag)), NSNumber(value: instance.isExplicit ? CommonRunForm.coordinate($0.value) : $0.value))
        })
        // CoreText applies automatic optical sizing (opsz = point size) on top of an explicit
        // variation; pin it to the instance's own opsz, or switch it off, so the drawn
        // coordinates are exactly the instance's at every size.
        let opticalSize: Any = instance.value("opsz").map { NSNumber(value: instance.isExplicit ? CommonRunForm.coordinate($0) : $0) } ?? ("none" as NSString)
        let varied = CTFontDescriptorCreateCopyWithAttributes(descriptor,
            [kCTFontVariationAttribute: variation as NSDictionary,
             kCTFontOpticalSizeAttribute: opticalSize] as CFDictionary)
        font = CTFontCreateWithFontDescriptor(varied, size, nil)
    } else {
        font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }
    guard coreTextNameMatches(font, face),
          Int(CTFontGetGlyphCount(font)) == expected.glyphCount, Int(CTFontGetUnitsPerEm(font)) == expected.unitsPerEm,
          CTFontGetSize(font) == size, CTFontGetMatrix(font) == .identity else {
        throw StaticTextError.substitutedFace
    }
    let applied = (CTFontCopyVariation(font) as NSDictionary?) as? [NSNumber: NSNumber] ?? [:]
    if let instance = face.instance, let axes = face.raw.variations?.axes {
        for (axis, coordinate) in zip(axes, instance.coordinates) {
            guard (applied[NSNumber(value: CoreTextTag.tagNumber(axis.tag))]?.doubleValue ?? axis.defaultValue).isEqual(to: coordinate.value, within: instance.isExplicit ? 0x1p-14 : 0)
            else { throw StaticTextError.substitutedFace }
        }
    } else if !applied.isEmpty {
        throw StaticTextError.substitutedFace
    }
    // Verify actual outline, mapping, metrics and layout table bytes against
    // the hash-bound face, not only its potentially colliding PS name.
    let outlineTags = face.raw.sfnt.outlineFormat == "CFF" ? ["CFF "] : ["glyf", "loca"]
    for tag in outlineTags + ["cmap", "hmtx", "GSUB", "GPOS", "GDEF"] {
        guard let entry = face.raw.sfnt.tables.first(where: { $0.tag == tag }) else {
            if outlineTags.contains(tag) || tag == "cmap" || tag == "hmtx" { throw StaticTextError.invalidIdentity }
            continue
        }
        if entry.length == 0 { throw StaticTextError.invalidIdentity }
        let nativeTag = tag.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard let table = CTFontCopyTable(font, CTFontTableTag(nativeTag), CTFontTableOptions(rawValue: 0)),
              (table as Data) == (try tag == "GPOS" ? emptiedPositioning ?? Data(face.raw.sfnt.table(tag)) : Data(face.raw.sfnt.table(tag))) else {
            throw StaticTextError.substitutedFace
        }
    }
    return font
}
#endif
