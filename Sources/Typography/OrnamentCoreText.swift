// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreText) && canImport(CoreGraphics)
import Foundation
import CoreFoundation
import CoreText
import CoreGraphics

extension ResolvedOrnament {
    /// An explicitly bound single-glyph CoreText line. Never accepts substituted fonts.
    /// No process-global registration is needed; load only the catalog's own font URL.
    public func coreTextLine(size: CGFloat) throws -> CTLine {
        guard size.isFinite, size > 0 else { throw OrnamentError.invalidSize }
        guard let provider = CGDataProvider(url: fontURL as CFURL),
              let graphicsFont = CGFont(provider) else {
            throw OrnamentError.fontLoadFailed(reference.id)
        }
        let font = CTFontCreateWithGraphicsFont(graphicsFont, size, nil, nil)
        guard CTFontCopyPostScriptName(font) as String == postScriptName else {
            throw OrnamentError.fontLoadFailed(reference.id)
        }
        let attributed = NSAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        )
        let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
        // CoreText guarantees every element returned by CTLineGetGlyphRuns is a CTRun.
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        guard runs.count == 1, CTRunGetGlyphCount(runs[0]) == 1 else {
            throw OrnamentError.unexpectedGlyph(reference.id)
        }
        let run = runs[0]
        let attributes = CTRunGetAttributes(run) as NSDictionary
        guard let value = attributes[kCTFontAttributeName as String],
              CFGetTypeID(value as CFTypeRef) == CTFontGetTypeID() else {
            throw OrnamentError.unexpectedGlyph(reference.id)
        }
        let runFont = value as! CTFont
        guard CTFontCopyPostScriptName(runFont) as String == postScriptName else {
            throw OrnamentError.unexpectedGlyph(reference.id)
        }
        var glyph: CGGlyph = 0
        CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &glyph)
        guard glyph != 0 else { throw OrnamentError.unexpectedGlyph(reference.id) }
        return line
    }
}
#endif
