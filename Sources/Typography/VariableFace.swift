// SPDX-License-Identifier: Apache-2.0
// Axes and named instances of an exact variable face, and the face at any coordinates
// its axes allow. Out-of-range values are errors; nothing is clamped or rounded away.
import Foundation
import TypographyOpenTypeCore

/// One axis of a variable face, as its `fvar` table declares it.
public struct FontVariationAxis: Hashable, Sendable {
    /// Four-byte tag, case-sensitive: `wght`, `wdth`, `opsz`, `XROT`.
    public let tag: String
    /// Name from the face's own `name` table, for example `Weight`.
    public let name: String?
    public let minimum: Double
    public let defaultValue: Double
    public let maximum: Double
    /// The face asks user interfaces not to offer this axis.
    public let isHidden: Bool
}

/// One named instance of a variable face, as its `fvar` table lists it.
public struct FontNamedInstance: Hashable, Sendable {
    /// Position in `fvar`, from 0.
    public let index: Int
    /// Style name, for example `SemiBold`.
    public let name: String?
    public let postScriptName: String?
    /// A value for every axis, in axis order.
    public let coordinates: [FontAxisValue]
}

/// Why a face could not be set to the requested coordinates.
public enum FontVariationError: Error, Hashable, Sendable {
    /// A static face has no axes.
    case staticFace(faceID: String)
    case unknownAxis(tag: String)
    case duplicateAxis(tag: String)
    /// Outside the axis range, or not a finite number. Never clamped.
    case coordinateOutOfRange(tag: String, value: Double, minimum: Double, maximum: Double)
    /// `fvar` has no instance at this index.
    case unknownInstance(index: Int, count: Int)
    /// The face varies these line metrics (`MVAR` tags), which are not applied yet.
    case unsupportedMetricVariation(tags: [String])
}

extension OutlineFace {
    /// Axes in `fvar` order; empty for a static face.
    public var variationAxes: [FontVariationAxis] {
        (selected.face.raw.variations?.axes ?? []).map {
            FontVariationAxis(tag: $0.tag, name: $0.name, minimum: $0.minimum, defaultValue: $0.defaultValue,
                              maximum: $0.maximum, isHidden: $0.isHidden)
        }
    }

    /// Every named instance in `fvar` order; empty for a static face.
    public var namedInstances: [FontNamedInstance] {
        guard let variations = selected.face.raw.variations else { return [] }
        return variations.instances.enumerated().map { i, instance in
            FontNamedInstance(index: i, name: instance.subfamilyName, postScriptName: instance.postScriptName,
                              coordinates: zip(variations.axes, instance.coordinates).map { FontAxisValue($0.tag, $1) })
        }
    }

    /// The same exact face at `coordinates`. An axis that is not named takes its default,
    /// whatever location this face is at. Outlines, advances, shaping and
    /// `face.variation` of the result are those of the new location.
    public func at(_ coordinates: [FontAxisValue]) throws(FontVariationError) -> OutlineFace {
        guard let variations = selected.face.raw.variations else { throw .staticFace(faceID: face.faceID) }
        var values: [String: Double] = [:]
        for c in coordinates {
            guard let axis = variations.axes.first(where: { $0.tag == c.tag }) else { throw .unknownAxis(tag: c.tag) }
            guard values[c.tag] == nil else { throw .duplicateAxis(tag: c.tag) }
            guard c.value.isFinite, axis.minimum <= c.value, c.value <= axis.maximum else {
                throw .coordinateOutOfRange(tag: c.tag, value: c.value, minimum: axis.minimum, maximum: axis.maximum)
            }
            values[c.tag] = c.value
        }
        let location = variations.axes.map { VariationInstance.Coordinate(tag: $0.tag, value: values[$0.tag] ?? $0.defaultValue) }
        let named = variations.instances.first { $0.coordinates == location.map(\.value) }
        // As for a style request: the instance's `wght`, or the face's own weight without that axis.
        let weight = location.first { $0.tag == "wght" }.map { min(max(Int($0.value.rounded()), 1), 1000) }
            ?? selected.identity.weight
        let instance = VariationInstance(coordinates: location, postScriptName: named?.postScriptName, weight: weight, isExplicit: true)
        if !instance.isDefault(of: variations.axes) {
            let varied = variations.variedMetricTags.intersection(["hasc", "hdsc", "hlgp"])
            guard varied.isEmpty else { throw .unsupportedMetricVariation(tags: varied.sorted()) }
        }
        let old = selected.parameters
        // Cannot fail: the size comes from valid parameters and the weight is within 1…1000.
        let parameters = try! TextRunParameters(weight: weight, slope: old.slope, size: old.sizePoints, unit: .point,
                                                features: old.features)
        return OutlineFace(selected.with(parameters, face: selected.face.applying(instance)))
    }

    /// The same exact face at one of its `namedInstances`.
    public func at(namedInstance index: Int) throws(FontVariationError) -> OutlineFace {
        guard selected.face.raw.variations != nil else { throw .staticFace(faceID: face.faceID) }
        let instances = namedInstances
        guard instances.indices.contains(index) else { throw .unknownInstance(index: index, count: instances.count) }
        return try at(instances[index].coordinates)
    }
}
