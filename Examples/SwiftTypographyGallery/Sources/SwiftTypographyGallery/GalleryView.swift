// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// The first scaffold only browses catalogue metadata. Wire the selected study
/// to the shared adapter from Swift-Typography-Graphics in the next session.
public struct GalleryView: View {
    @State private var families: [GalleryCatalogue.Family] = []
    @State private var selection = GallerySelection()
    @State private var importing = false
    @State private var importFailed = false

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
                        Text(selection.study.rawValue).font(.body.monospaced()).textSelection(.enabled)
                        Text("Catalogue preview only. Rendering is not connected yet.").foregroundStyle(.secondary)
                    }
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
#endif
