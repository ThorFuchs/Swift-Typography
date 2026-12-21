// SPDX-License-Identifier: Apache-2.0
// Math 1.0.1's own public contract for caller-supplied STIX bytes, recorded unchanged:
// Apple accepts the exact files and refuses missing, altered or swapped ones with a
// resource error; Linux refuses the whole mode before reading bytes.
import Foundation
import SwiftMathNative

private struct ContractMismatch: Error {
    let detail: String
}

/// `directory` holds the pinned files of the Math checkout.
func checkSuppliedFonts(in directory: URL) throws {
    func read(_ name: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent(name + ".otf"))
    }
    let math = try read("STIXTwoMath-Regular")
    var changed = math
    guard !changed.isEmpty else { throw ContractMismatch(detail: "Empty STIX fixture") }
    changed[changed.startIndex] ^= 1
    let text: [TextFace: Data] = try [
        .regular: read("STIXTwoText-Regular"), .italic: read("STIXTwoText-Italic"),
        .bold: read("STIXTwoText-Bold"), .boldItalic: read("STIXTwoText-BoldItalic")
    ]
    let mixed = #"x+\text{a}"#
    let cases: [(name: String, data: MathFontData, tex: String, valid: Bool)] = [
        ("pinned math", .init(math: math), "x", true),
        ("pinned math and text", .init(math: math, textFaces: text), mixed, true),
        ("absent math", .init(math: nil), "x", false),
        ("modified math", .init(math: changed), "x", false),
        ("different valid face", .init(math: try read("IBMPlexMath-Regular")), "x", false),
        ("absent text", .init(math: math), mixed, false)
    ]
    #if os(Linux)
    let supportsSupplied = false
    #else
    let supportsSupplied = true
    #endif
    var accepted = 0, rejected = 0
    for fallback: TextFallback in [.systemFonts, .disabled] {
        let baseline = FormulaRenderer(textFallback: fallback)
        for test in cases {
            let item = "\(test.name) / \(fallback)"
            let request = RenderRequest(tex: test.tex, output: .svg(.stixTwo))
            let control = try baseline.render(request)
            guard control.metrics != nil, !control.data.isEmpty else {
                throw ContractMismatch(detail: "Missing packaged control for " + item)
            }
            let renderer = FormulaRenderer(fontResources: .supplied(test.data), textFallback: fallback)
            let shouldPass = supportsSupplied && test.valid
            do {
                let result = try renderer.render(request)
                guard shouldPass, result.metrics == control.metrics, result.data == control.data else {
                    throw ContractMismatch(detail: "Unexpected supplied output for " + item)
                }
                accepted += 1
            } catch let error as FormulaFailure {
                guard !shouldPass, error.stage == .resources else {
                    throw ContractMismatch(detail: "\(item) failed at \(error.stage): \(error.message)")
                }
                // The Linux baseline rejects the entire mode before checking bytes.
                if !supportsSupplied && !error.message.contains("Supplied OpenType fonts are not yet supported") {
                    throw ContractMismatch(detail: "\(item) unexpected Linux error: \(error.message)")
                }
                rejected += 1
            }
        }
    }
    print("Supplied STIX", accepted, "matched packaged SVG and metrics,", rejected, "expected resource errors")
}
