// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import Typography
#if canImport(AppKit)
import AppKit

/// The native specimen for the selected face and study, or the reason it cannot be drawn.
struct SpecimenSection: View {
    let selector: String
    let slope: FontSlope
    let selection: GallerySelection

    var body: some View {
        let result = Self.render(selector: selector, slope: slope, selection: selection)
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

    static func render(selector: String, slope: FontSlope, selection: GallerySelection) -> Result<Specimen, any Error> {
        Result {
            let resolver = try FaceResolver.bundled()
            let face = try GalleryFace.resolve(selector: selector, slope: slope, resolver: resolver)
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

/// Font first: choose a family from the working catalogue, then an exact face and a projection.
/// The specimen is drawn natively by the shared TypographyDiagrams adapter; the request is the
/// one the Diagram Gallery submits for the same cell.
public struct GalleryView: View {
    @State private var families: [GalleryCatalogue.Family] = []
    @State private var selection = GallerySelection()
    @State private var importing = false
    @State private var importFailed = false
    @State private var slope: FontSlope = .upright

    public init() {}

    public var body: some View {
        NavigationSplitView {
            List(families, selection: $selection.familyID) { family in
                VStack(alignment: .leading) {
                    Text(family.family)
                    Text(family.category).font(.caption).foregroundStyle(.secondary)
                }
                .tag(family.id)
            }
            .navigationTitle("Typography Gallery")
            .toolbar {
                Button("Open Catalogue", systemImage: "folder") { importing = true }
            }
        } detail: {
            if let family = families.first(where: { $0.id == selection.familyID }) {
                Form {
                    Section("Catalogue") {
                        LabeledContent("Selector", value: family.selector)
                        LabeledContent("Design", value: family.designStatus)
                        LabeledContent("Source", value: family.sourceCustody.status)
                        LabeledContent("Runtime", value: family.runtime.status)
                        LabeledContent("Qualification", value: family.qualification.status)
                    }
                    Section("Specimen request") {
                        Picker("Profile", selection: $selection.study) {
                            ForEach(GallerySelection.Study.allCases, id: \.self) { study in
                                Text(study.title).tag(study)
                            }
                        }
                        Picker("Face", selection: $slope) {
                            Text("Upright").tag(FontSlope.upright)
                            Text("Italic").tag(FontSlope.italic)
                        }
                    }
                    SpecimenSection(selector: family.selector, slope: slope, selection: selection)
                }
                .formStyle(.grouped)
                .navigationTitle(family.family)
            } else if families.isEmpty {
                ContentUnavailableView {
                    Label("Open a font catalogue", systemImage: "textformat")
                } description: {
                    Text("Select the working catalogue from Swift-Fonts.")
                } actions: {
                    Button("Choose FontCatalog-R1.json") { importing = true }
                }
            } else {
                ContentUnavailableView("Select a family", systemImage: "textformat")
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let catalogue = try GalleryCatalogue.read(Data(contentsOf: url))
                families = catalogue.entries
                selection.familyID = families.first?.id
            } catch {
                importFailed = true
            }
        }
        .alert("Could not read the Swift-Fonts catalogue", isPresented: $importFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose a schema version 1 catalogue with unique family IDs and selectors.")
        }
    }
}

/// The native specimen for the selected face and study, or the reason it cannot be drawn.
struct SpecimenSection: View {
    let selector: String
    let slope: FontSlope
    let selection: GallerySelection

    var body: some View {
        let result = Self.render(selector: selector, slope: slope, selection: selection)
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

    static func render(selector: String, slope: FontSlope, selection: GallerySelection) -> Result<Specimen, any Error> {
        Result {
            let resolver = try FaceResolver.bundled()
            let face = try GalleryFace.resolve(selector: selector, slope: slope, resolver: resolver)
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
