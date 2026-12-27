// SPDX-License-Identifier: Apache-2.0
// Availability is a property of one concrete Swift-Fonts projection, not of the catalogue
// revision string: `R1-VENDOR-R0` names three projections with different availability
// (Swift-Typography#22, Swift-Fonts#8). Two kinds of evidence, kept apart:
//
// * Controlled fixtures: the bundled projection with synthetic families and forced
//   states added in memory. They pin the typed outcomes (unknown, catalogOnly,
//   sourceOnly, wrong kind, unsupported cut, axis or feature, missing glyph, exact face) independently of category work
//   in Swift-Fonts.
// * The real bundled projection, identified by its file digest. Each qualified digest
//   has its expected counts and the state of `blackletter.fraktur`. An unqualified
//   digest fails with the observed values, so moving the Swift-Fonts pin is a deliberate
//   test update, never a silent acceptance of whichever state appears.
import Foundation
import Fonts
import Testing
@testable import Typography
import TypographyDigest

/// A qualified Swift-Fonts projection: what the bundled `catalog-projection.json` must say.
struct QualifiedProjection: Sendable {
    let fontsCommit: String
    let catalogCommit: String
    let runtime: Int, sourceOnly: Int, catalogOnly: Int
    /// `blackletter.fraktur` / `unifrakturmaguntia`.
    let fraktur: ProviderAvailability

    enum ProviderAvailability: String, Sendable { case catalogOnly, sourceOnly, runtime }

    /// Keyed by SHA-256 of the projection file.
    static let known: [String: QualifiedProjection] = [
        "8a283a5cacb792c87a6ac0e07ec8b846ef0678f286424d382a864bc24de5218e": .init(
            fontsCommit: "3c2d246cff87caad35979d9c962cec0496116b85", catalogCommit: "1596d6f5b09612328fab4e9645de18bae17cd426",
            runtime: 5, sourceOnly: 67, catalogOnly: 77, fraktur: .catalogOnly),
        "634f1e04db45eac4b12d768d0cd7380625af1c5faa1724256e572ca716ffb3b9": .init(
            fontsCommit: "53f29aef6d76ce77dd9ea4858748b699fa61bdfc", catalogCommit: "a4f741a3428c8ba9ad45f51a83100c1390039a62",
            runtime: 5, sourceOnly: 125, catalogOnly: 19, fraktur: .sourceOnly),
        "a91a6bb8cf885a91a40fe1465267e69d666992e4997af8bdb44356af5ae6df4c": .init(
            fontsCommit: "8411d3c42b4a4a24a0cdb879efcce0281dc8e20c", catalogCommit: "49a17f4f2601bcc36b8e88850b3eb9649c833251",
            runtime: 5, sourceOnly: 129, catalogOnly: 15, fraktur: .sourceOnly),
        "5b64fd5465b85d47c2046b713bfdb7d806b23342e62c68816ddedc657178526f": .init(
            fontsCommit: "524e89dc14990dab36fdbbdd21be5c760cb1e19c", catalogCommit: "502e6b892fd2afaea87742686637dc2489fe58fd",
            runtime: 5, sourceOnly: 137, catalogOnly: 7, fraktur: .sourceOnly),   // W22 main
        "bfa5e81dd56a8c0ed726f9a96486b3719efc4ca47f372d8cd1092b13dca38a37": .init(
            fontsCommit: "9bebde2fd1b1f3067997d1c55a6e8a11aeac997b", catalogCommit: "6d96a3b469caa506ffcbc41188710e6172b652b0",
            runtime: 5, sourceOnly: 137, catalogOnly: 7, fraktur: .sourceOnly),   // W23 (Swift-Fonts#25); same file on Fonts main 4173189
        "dd2c919ab9b6967bb665dd0359599683c3c61eabae7122a10c3fec8efac105ea": .init(
            fontsCommit: "eeec3d3bfc1b04a1316119268e320b91f231d8f6", catalogCommit: "3576d12a36bf21f71c040cc76f0ff9fbe98ce2c5",
            runtime: 5, sourceOnly: 144, catalogOnly: 0, fraktur: .sourceOnly),   // W24 (Swift-Fonts#26): no catalogOnly row left
        "490697f53ec929dd9f67d587ad8a0434ddc4affbcbaa5660795a57a2e398a506": .init(
            fontsCommit: "41f54acca8f43d5450592c1c0df9467772e0c4cf", catalogCommit: "2c59b951a2b29870a573bd828e5ab6e9f0383f6d",
            runtime: 6, sourceOnly: 136, catalogOnly: 7, fraktur: .sourceOnly),   // Swift-Fonts#28 candidate: + ibm-plex-sans (variable)
        "181423c7017f39a31059382dd32cbc556df5015003e49b23c37de822bddbb61a": .init(
            fontsCommit: "8ea76fee2a35e813ea393f502d5bd26d7b844f6b", catalogCommit: "f86cb1d72c50ec07afeefc8bcd18e99eac291957",
            runtime: 142, sourceOnly: 7, catalogOnly: 0, fraktur: .runtime),       // Swift-Fonts#29 candidate: 5 core + 137 in packs
        "cbd77a7f8b2b20ea0143e636156ca67c2734bcae440dc1471081784a81f0242a": .init(
            fontsCommit: "b6f6d64e9667468b60346bb034009336c33412d9", catalogCommit: "b129f74a8e6085cc4c61d678653e1c6ddad8aee3",
            runtime: 146, sourceOnly: 3, catalogOnly: 0, fraktur: .runtime),       // Swift-Fonts#29: + 4 families with named faces
        "96afd051a9f8e8ee36d6f9c3e03b53c51a4b343be73d4150f17d2286de3c39be": .init(
            fontsCommit: "417bc6f03e1ef8bca4e742dbf584a0148a35e2fe", catalogCommit: "2631dc216c8e21182fac8f427bc725b940acaa2a",
            runtime: 146, sourceOnly: 3, catalogOnly: 0, fraktur: .runtime),       // Swift-Fonts#33: sans.rounded Quicksand → Comfortaa (Q01)
        "9520ae0a921d1f8b4960e835e4ddc8ff02df7b314a9fbe8b472417c5ac076a4b": .init(
            fontsCommit: "f6c49b36df0766a7ce422ee5f53457a2b93e7f0c", catalogCommit: "268bd86c85468aa5d486d532ecd69ec2abe38797",
            runtime: 145, sourceOnly: 3, catalogOnly: 0, fraktur: .runtime),       // Swift-Fonts 0.4.0: Noto Color Emoji for Twemoji, no OpenMoji (Q25)
    ]

    static var bundledProjectionURL: URL { FontLibrary.directory.appendingPathComponent("catalog-projection.json") }

    static func digest(of data: Data) -> String { Digest.hex(Digest.sha256(data)) }
}

/// The bundled projection plus controlled rows, decoded by the real `FontCatalog`.
enum ProjectionFixture {
    /// - Parameter states: family ID → forced state (`catalogOnly` or `sourceOnly`).
    static func catalog(forcing states: [String: String] = [:]) throws -> FontCatalog {
        let data = try Data(contentsOf: QualifiedProjection.bundledProjectionURL)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var families = try #require(object["families"] as? [[String: Any]])
        for index in families.indices {
            guard let id = families[index]["familyID"] as? String, let state = states[id] else { continue }
            families[index]["state"] = state
            families[index].removeValue(forKey: "runtime")
        }
        func synthetic(_ id: String, _ selector: String, _ state: String) -> [String: Any] {
            ["familyID": id, "selector": selector, "displayName": id, "category": "fixture",
             "resourceKind": "text", "designStatus": "FIXTURE", "state": state]
        }
        families.append(synthetic("fixture-catalog-only", "fixture.catalog-only", "catalogOnly"))
        families.append(synthetic("fixture-source-only", "fixture.source-only", "sourceOnly"))
        object["families"] = families
        return try FontCatalog(projection: JSONSerialization.data(withJSONObject: object), root: FontLibrary.directory)
    }
}

@Suite struct CatalogAvailabilityTests {
    func publicFailure(_ resolver: FaceResolver, _ query: FontQuery, weight: Int = 400, slope: FontSlope = .upright,
                       kind: FontResourceKind = .text, features: [FontFeatureSetting] = []) -> FaceSelectionError? {
        guard let request = try? FaceRequest(query, weight: weight, slope: slope, size: 12, resourceKind: kind,
                                             features: features) else {
            Issue.record("invalid request"); return nil
        }
        do { _ = try resolver.resolve(request); return nil } catch { return error }
    }

    func selectionFailure(_ catalog: FontCatalog, _ query: FaceQuery) throws -> FaceSelectionFailure? {
        let request = StaticFaceRequest(query, parameters: try TextRunParameters(weight: 400, slope: .upright, size: 12,
                                                                               unit: .point, axes: [], features: []))
        do { _ = try StaticFaceSelector.select(request, from: FontCatalogFaceProvider(catalog: catalog)); return nil }
        catch let error as FaceSelectionFailure { return error }
    }

    /// Every typed outcome, by selector and by family ID, on controlled rows.
    @Test func controlledFixtureKeepsEveryOutcomeDistinct() throws {
        let catalog = try ProjectionFixture.catalog()
        let resolver = FaceResolver(catalog: catalog)
        #expect(resolver.projection.catalogCommit == catalog.catalogCommit)
        #expect(publicFailure(resolver, .selector("fixture.nope")) == .unknown(.selector("fixture.nope")))
        #expect(publicFailure(resolver, .familyID("fixture.catalog-only")) == .unknown(.familyID("fixture.catalog-only")),
                "a selector is never read as a family ID")
        for query in [FontQuery.selector("fixture.catalog-only"), .familyID("fixture-catalog-only")] {
            #expect(publicFailure(resolver, query) == .catalogOnly(familyID: "fixture-catalog-only"))
        }
        for query in [FontQuery.selector("fixture.source-only"), .familyID("fixture-source-only")] {
            #expect(publicFailure(resolver, query) == .sourceOnly(familyID: "fixture-source-only"))
        }
        #expect(publicFailure(resolver, .familyID("ornaments.classic")) ==
                .unsupportedResourceKind(familyID: "ornaments.classic", requested: .text, actual: .unicodeOrnament))
        #expect(publicFailure(resolver, .selector("sans.source"), weight: 500, slope: .italic) ==
                .unavailableStyle(familyID: "source-sans-3", weight: 500, slope: .italic))
        // An unsupported feature on the exact face, and a scalar the face lacks: typed, no other face.
        #expect(publicFailure(resolver, .selector("mono.default"), features: [FontFeatureSetting("tnum")]) ==
                .unsupportedFeatures(faceID: "cascadia-mono/regular", tags: ["tnum"]))
        #expect(throws: TextMeasurementError.missingGlyph(0x0378)) {
            try resolver.measure("\u{0378}", script: .greek, with: FaceRequest(.selector("sans.source"), size: 12))
        }
        // Axes are not expressible publicly; on the internal path a static face refuses them.
        let axisRequest = StaticFaceRequest(.selector("sans.source"), parameters: try TextRunParameters(
            weight: 400, slope: .upright, size: 12, unit: .point,
            axes: [RequestedAxis(tag: try OpenTypeRequestTag("wght"), value: 400)], features: []))
        #expect(throws: FaceSelectionFailure.unsupportedAxes(faceID: "source-sans-3/regular", tags: ["wght"])) {
            try StaticFaceSelector.select(axisRequest, from: FontCatalogFaceProvider(catalog: catalog))
        }
        // Source-only and catalogue-only rows never carry faces or paths.
        for id in ["fixture-catalog-only", "fixture-source-only"] {
            switch catalog.lookup(.familyID(FontFamilyID(id))) {
            case .runtime: Issue.record("\(id) has runtime faces")
            default: break
            }
            #expect(!catalog.runtimeFamilies.contains { $0.entry.familyID.rawValue == id })
        }
        let exact = try resolver.resolve(FaceRequest(.selector("sans.source"), size: 12))
        #expect(exact.faceID == "source-sans-3/regular")
        #expect(exact.sha256 == "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6" && exact.faceIndex == 0)
    }

    /// The fraktur case in both states, independent of the bundled revision: the two
    /// states stay distinct failures and neither falls back to another face.
    @Test(arguments: ["catalogOnly", "sourceOnly"])
    func frakturIsATypedFailureInEitherState(_ state: String) throws {
        let catalog = try ProjectionFixture.catalog(forcing: ["unifrakturmaguntia": state])
        let resolver = FaceResolver(catalog: catalog)
        let expected: FaceSelectionError = state == "catalogOnly"
            ? .catalogOnly(familyID: "unifrakturmaguntia") : .sourceOnly(familyID: "unifrakturmaguntia")
        #expect(publicFailure(resolver, .selector("blackletter.fraktur")) == expected)
        #expect(publicFailure(resolver, .familyID("unifrakturmaguntia")) == expected)
        let internalState: ProviderFamilyState = state == "catalogOnly" ? .catalogOnly : .sourceOnly
        for query in [FaceQuery.selector("blackletter.fraktur"), .familyID("unifrakturmaguntia")] {
            #expect(try selectionFailure(catalog, query) == .unavailable(familyID: "unifrakturmaguntia", state: internalState))
        }
    }

    /// The real bundled projection, identified by digest; one expectation per revision.
    @Test func bundledProjectionIsAQualifiedRevision() throws {
        let data = try Data(contentsOf: QualifiedProjection.bundledProjectionURL)
        let digest = QualifiedProjection.digest(of: data)
        let catalog = try FontCatalog.bundled()
        var counts: [String: Int] = [:]
        for entry in catalog.entries {
            switch catalog.lookup(.familyID(entry.familyID)) {
            case .runtime: counts["runtime", default: 0] += 1
            case .sourceOnly: counts["sourceOnly", default: 0] += 1
            case .catalogOnly: counts["catalogOnly", default: 0] += 1
            // The tests link AllFontPacks, so no packed family may be unlinked here.
            case .packNotLinked: Issue.record("\(entry.familyID) is packed but its pack is not linked")
            case .unknown: Issue.record("\(entry.familyID) listed but unknown")
            }
        }
        let resolver = try FaceResolver.bundled()
        let observed = publicFailure(resolver, .selector("blackletter.fraktur"))
        guard let expected = QualifiedProjection.known[digest] else {
            Issue.record("""
                Unqualified Swift-Fonts projection \(digest) (catalogue \(catalog.catalogRevision) @ \(catalog.catalogCommit)): \
                \(counts), blackletter.fraktur → \(String(describing: observed)). Qualify it in QualifiedProjection.known.
                """)
            return
        }
        #expect(catalog.catalogRevision == "R1-VENDOR-R0")
        #expect(catalog.catalogCommit == expected.catalogCommit, "projection of Swift-Fonts \(expected.fontsCommit)")
        #expect(resolver.projection == FontProjectionIdentity(catalogRevision: "R1-VENDOR-R0", catalogCommit: expected.catalogCommit))
        #expect(counts["runtime", default: 0] == expected.runtime && counts["sourceOnly", default: 0] == expected.sourceOnly &&
                counts["catalogOnly", default: 0] == expected.catalogOnly, "\(counts)")
        let fraktur: FaceSelectionError? = switch expected.fraktur {
        case .catalogOnly: .catalogOnly(familyID: "unifrakturmaguntia")
        case .sourceOnly: .sourceOnly(familyID: "unifrakturmaguntia")
        case .runtime: nil
        }
        #expect(observed == fraktur)
        #expect(publicFailure(resolver, .familyID("unifrakturmaguntia")) == fraktur)
        // The original runtime identities stay in every qualified revision; a candidate adds,
        // never replaces (Swift-Fonts#28 adds ibm-plex-sans).
        let original = ["source-sans-3", "cascadia-mono", "ornaments.classic", "ornaments.historical", "ornaments.flourish"]
        let runtime = catalog.runtimeFamilies.map(\.entry.familyID.rawValue)
        #expect(Array(runtime.filter(original.contains)) == original && runtime.count == expected.runtime)
    }
}
