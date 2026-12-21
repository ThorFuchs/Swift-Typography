// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import Foundation
import SwiftUI
import Typography
#if canImport(AppKit)
import AppKit
#endif

/// Font first: choose a family from the bundled Swift-Fonts projection, then an exact face and
/// a projection. The specimen is drawn natively by the shared TypographyDiagrams adapter; the
/// request is the one the Diagram Gallery submits for the same cell.
public struct GalleryView: View {
    @State private var inventory: Result<GalleryInventory, any Error> = Result { try GalleryInventory.bundled() }
    @State private var selection = GallerySelection()
    @State private var search = ""
    @State private var category = ""

    public init() {}

    public var body: some View {
        switch inventory {
        case .failure(let error):
            ContentUnavailableView("Swift-Fonts catalogue unavailable", systemImage: "exclamationmark.triangle",
                                   description: Text(String(describing: error)))
        case .success(let inventory):
            browser(inventory)
        }
    }

    private func browser(_ inventory: GalleryInventory) -> some View {
        let shown = inventory.search(search, category: category.isEmpty ? nil : category)
        return NavigationSplitView {
            List(shown, selection: Binding(
                get: { selection.familyID },
                set: { id in
                    if let family = inventory.families.first(where: { $0.id == id }) { selection.select(family: family) }
                })) { family in
                VStack(alignment: .leading) {
                    Text(family.displayName)
                    Text("\(family.category) · \(family.availability.title)")
                        .font(.caption)
                        .foregroundStyle(family.availability.isDrawable ? Color.secondary : Color.orange)
                }
                .tag(Optional(family.id))
            }
            .searchable(text: $search, prompt: "Family, selector or category")
            .navigationTitle("Typography Gallery")
            .toolbar {
                Picker("Category", selection: $category) {
                    Text("All categories").tag("")
                    ForEach(inventory.categories, id: \.self) { Text($0).tag($0) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text("\(shown.count) of \(inventory.families.count) · \(inventory.catalogRevision) · \(inventory.linkedPacks.count) packs linked")
                    .font(.caption).foregroundStyle(.secondary).padding(6)
            }
        } detail: {
            if let family = inventory.families.first(where: { $0.id == selection.familyID }) {
                FamilyDetail(family: family, selection: $selection)
            } else {
                ContentUnavailableView("Select a family", systemImage: "textformat")
            }
        }
    }
}

/// Catalogue facts, the face and profile pickers, and the specimen.
struct FamilyDetail: View {
    let family: GalleryFamily
    @Binding var selection: GallerySelection

    var body: some View {
        Form {
            Section("Catalogue") {
                LabeledContent("Family ID", value: family.id)
                LabeledContent("Selector", value: family.selector)
                LabeledContent("Category", value: family.category)
                LabeledContent("Resource kind", value: family.resourceKind.rawValue)
                LabeledContent("Design", value: family.designStatus)
                LabeledContent("State", value: family.availability.title)
            }
            Section("Specimen request") {
                Picker("Profile", selection: $selection.study) {
                    ForEach(GallerySelection.Study.allCases, id: \.self) { study in
                        Text(study.title).tag(study)
                    }
                }
                if !family.faces.isEmpty {
                    Picker("Face", selection: Binding(
                        get: { selection.faceName ?? "" },
                        set: { name in
                            selection.faceName = name
                            selection.weight = family.faces.first { $0.name == name }?.weight ?? selection.weight
                        })) {
                        ForEach(family.faces) { face in
                            Text(Self.label(face)).tag(face.name)
                        }
                    }
                    if family.needsNamedFace {
                        Text("Several faces share a weight and slope; each is selected by name.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if family.faces.first(where: { $0.name == selection.faceName })?.isVariable == true {
                        Text("Variable face: drawn at its default instance. The shared specimen request cannot name an instance yet.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            SpecimenSection(family: family, selection: selection)
        }
        .formStyle(.grouped)
        .navigationTitle(family.displayName)
    }

    static func label(_ face: GalleryFaceOption) -> String {
        var parts = [face.name, "\(face.weight)", face.slope.rawValue]
        if let range = face.weightRange { parts.append("wght \(Int(range.lowerBound))–\(Int(range.upperBound))") }
        return parts.joined(separator: " · ")
    }
}

/// The native specimen for the selected face and study, or the typed reason it cannot be drawn.
struct SpecimenSection: View {
    let family: GalleryFamily
    let selection: GallerySelection

    var body: some View {
        let result = Self.render(family: family, selection: selection)
        Section("Specimen") {
            switch result {
            case .success(let specimen):
                LabeledContent("Face", value: specimen.face.title)
                LabeledContent("Identity", value: "\(specimen.face.faceID) · \(specimen.face.sha256.prefix(12))…")
                #if canImport(AppKit)
                if let image = NSImage(data: specimen.pdf) {
                    Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 520)
                }
                #endif
                DisclosureGroup("Request") {
                    Text(specimen.request).font(.caption.monospaced()).textSelection(.enabled)
                }
            case .failure(let error):
                Text("Not drawn: \(String(describing: error))").foregroundStyle(.secondary)
            }
        }
    }

    struct Specimen { let face: GalleryFace; let request: String; let pdf: Data }

    static func render(family: GalleryFamily, selection: GallerySelection) -> Result<Specimen, any Error> {
        Result {
            let resolver = try FaceResolver.bundled()
            let face = try GalleryFace.resolve(selection, in: family, resolver: resolver)
            let request = try selection.request(for: face)
            #if canImport(CoreGraphics) && canImport(CoreText)
            let pdf = try GallerySpecimenRenderer(resolver: resolver).artwork(request).pdf
            #else
            let pdf = Data()
            #endif
            return Specimen(face: face, request: request, pdf: pdf)
        }
    }
}
#endif
