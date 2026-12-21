// SPDX-License-Identifier: Apache-2.0
// Candidate only (CT-T01K): the same 38 files opened from bytes the client already holds,
// with no catalogue and no projection. Every answer must equal the catalogue path's, and
// missing, altered, truncated or swapped bytes must fail with a typed reason.
#if TYPOGRAPHY_SUPPLIED_FACES
import Foundation
import Typography

@MainActor
func checkSuppliedFaces(_ samples: [Sample], against local: FaceResolver) throws -> Int {
    var faces = 0
    for sample in samples {
        let bytes = try Data(contentsOf: fontsRoot.appendingPathComponent(sample.path))
        let own = try OutlineFace(bytes: bytes, identity: .init(sha256: sample.sha, postScriptName: sample.postScriptName))
        let reference = try local.outlineFace(.familyID(sample.id), sha256: sample.sha,
                                              resourceKind: sample.math ? .math : .text)
        guard own.metrics == reference.metrics, own.face.sha256 == sample.sha, own.face.faceIndex == 0,
              own.face.postScriptName == reference.face.postScriptName,
              sample.cmap.allSatisfy({ Unicode.Scalar($0[0]).map(own.glyphID) == Unicode.Scalar($0[0]).map(reference.glyphID) })
        else { fail("supplied \(sample.name) differs from the catalogue face") }
        for start in stride(from: 1, to: sample.widths.count, by: 1024) {
            let ids = (start..<min(start + 1024, sample.widths.count)).map { UInt16($0) }
            guard try own.outlines(glyphs: ids) == reference.outlines(glyphs: ids) else {
                fail("supplied \(sample.name) outlines differ from \(start)")
            }
        }
        if !sample.math, (try? own.shape("AVATAR", script: .latin)) != (try? reference.shape("AVATAR", script: .latin)) {
            fail("supplied \(sample.name) shaping differs")
        }
        faces += 1
    }

    // Failures a consumer must see as such: nothing is substituted.
    func refusal(_ bytes: Data, _ identity: SuppliedFaceIdentity) -> SuppliedFaceError? {
        do { _ = try OutlineFace(bytes: bytes, identity: identity); return nil } catch { return error }
    }
    guard let main = samples.first(where: { $0.name == "KaTeX_Main-Regular" }),
          let italic = samples.first(where: { $0.name == "KaTeX_Math-Italic" }) else { fail("KaTeX samples") }
    let bytes = try Data(contentsOf: fontsRoot.appendingPathComponent(main.path))
    let other = try Data(contentsOf: fontsRoot.appendingPathComponent(italic.path))
    var altered = bytes
    altered[altered.startIndex + 100] ^= 0x01
    var outcomes: [(String, SuppliedFaceError?, (SuppliedFaceError?) -> Bool)] = [
        ("missing", refusal(Data(), .init(sha256: main.sha)), { $0 == .emptyBytes }),
        ("swapped", refusal(other, .init(sha256: main.sha)), { $0 == .hashMismatch(expected: main.sha, actual: italic.sha) }),
        ("index", refusal(bytes, .init(sha256: main.sha, faceIndex: 1)), { $0 == .faceIndexOutOfRange(faceIndex: 1, faceCount: 1) }),
        ("name", refusal(bytes, .init(sha256: main.sha, postScriptName: italic.postScriptName)),
         { $0 == .postScriptNameMismatch(expected: italic.postScriptName, actual: main.postScriptName) }),
    ]
    outcomes.append(("altered", refusal(altered, .init(sha256: main.sha)), {
        if case .hashMismatch(main.sha, let actual) = $0 { actual != main.sha } else { false }
    }))
    for (name, error, expected) in outcomes where !expected(error) {
        fail("supplied refusal \(name): \(String(describing: error))")
    }
    print("supplied faces", faces, "equal to catalogue faces; refusals", outcomes.count)
    return faces
}
#endif
