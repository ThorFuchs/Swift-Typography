// SPDX-License-Identifier: Apache-2.0
// Font-first specimens: pick an exact face, then a projection. The request is the same
// `SpecimenRequest` JSON the Diagram Gallery submits for the same cell (Swift-Typography-Graphics
// Examples/Galleries); changing the face changes only `data.font`.
import DiagramKit
import Fonts
import Foundation
import Typography
import TypographyDiagrams
import TypographyGraphics

/// One exact, runtime-admitted face, as a specimen request names it.
public struct GalleryFace: Hashable, Sendable {
    /// Swift-Fonts selector, for example `sans.source`.
    public let selector: String
    public let faceID: String
    public let sha256: String
    public let faceIndex: Int
    public let title: String

    /// The face Typography resolves for a selector at a weight and true slope. Never a substitute:
    /// an unknown, catalogue-only or source-only family, or a missing style, is an error.
    /// `face` names one exact face (`FaceRequest.face`); `resourceKind` must be the family's own.
    public static func resolve(selector: String, weight: Int = 400, slope: FontSlope = .upright, face name: String? = nil,
                               resourceKind: FontResourceKind = .text, resolver: FaceResolver) throws -> GalleryFace {
        let face = try resolver.outlineFace(FaceRequest(.selector(selector), weight: weight, slope: slope, size: 12,
                                                        resourceKind: resourceKind, face: name))
        return GalleryFace(selector: selector, faceID: face.face.faceID, sha256: face.face.sha256,
                           faceIndex: Int(face.face.faceIndex),
                           title: [face.familyName, face.styleName].compactMap { $0 }.joined(separator: " "))
    }

    /// The face the selection names in `family`: exactly its named face (default instance).
    public static func resolve(_ selection: GallerySelection, in family: GalleryFamily,
                               resolver: FaceResolver) throws -> GalleryFace {
        let option = family.faces.first { $0.name == selection.faceName }
        return try resolve(selector: family.selector, weight: option?.weight ?? selection.weight,
                           slope: option?.slope ?? .upright, face: option?.name,
                           resourceKind: family.resourceKind, resolver: resolver)
    }
}

extension GallerySelection.Study {
    /// Profile properties and inspected scalars. They belong to the study, not to the face.
    var properties: [String: Any] {
        switch self {
        case .anatomy: ["emSize": 320, "showCodepoints": true]
        case .grid: ["emSize": 72, "showCodepoints": true, "columns": 4]
        }
    }
    var scalars: [String] {
        switch self {
        case .anatomy: ["U+0067"]
        case .grid: ["U+0041", "U+0067", "U+00E4", "U+03B1", "U+0030", "U+004F", "U+0031", "U+006C"]
        }
    }
}

extension GallerySelection {
    /// The strict specimen request for `face` in the selected study, as JSON.
    public func request(for face: GalleryFace) throws -> String {
        var data: [String: Any] = ["font": ["ref": face.selector, "sha256": face.sha256, "faceIndex": face.faceIndex]]
        switch study {
        case .anatomy: data["glyph"] = study.scalars[0]
        case .grid: data["scalars"] = study.scalars
        }
        let object: [String: Any] = ["profile": study.rawValue, "data": data, "properties": study.properties]
        let bytes = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// Draws specimens with the shared TypographyDiagrams adapter and the native provider.
public struct GallerySpecimenRenderer: Sendable {
    public static let providerVersion = "swift-typography.0.2.native"
    public let options: TypographyDiagramOptions

    public init(resolver: FaceResolver) {
        options = TypographyDiagramOptions(provider: NativeFontProvider(resolver: resolver), providerVersion: Self.providerVersion)
    }

    /// The SVG drawing (every platform).
    public func drawing(_ source: String) throws -> TypographyDrawing {
        try TypographyDiagramEngine.drawing(for: DiagramRequest(language: .typography, source: source), options: options)
    }

    #if canImport(CoreGraphics) && canImport(CoreText)
    /// The artwork with PDF (Apple platforms).
    public func artwork(_ source: String) throws -> DiagramArtwork {
        try TypographyDiagramEngine.artwork(for: DiagramRequest(language: .typography, source: source), options: options).get()
    }
    #endif
}
