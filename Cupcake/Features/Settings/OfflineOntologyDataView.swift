import CupcakeNetworking
import CupcakeOntology
import SwiftUI

struct OfflineOntologyDataView: View {
    @Environment(ReferenceDataPreload.self) private var preload

    @State private var manifest: OntologyManifest?
    @State private var importStates: [String: OntologyImportStateSnapshot] = [:]
    @State private var errorMessage: String?
    @State private var isShowingError = false
    @State private var isLoadingManifest = false

    private var allTablesImported: Bool {
        guard let manifest, !manifest.tables.isEmpty else { return true }
        return manifest.tables.allSatisfy { importState(for: $0.name)?.importedAt != nil }
    }

    private func byteCountText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        List {
            DeviceDownloadsLinkSection()
            if preload.isRunning {
                if manifest == nil || preload.currentTable == nil {
                    ReferenceDataPreloadProgressView(preload: preload)
                } else if preload.totalTables > 1 {
                    ReferenceDataPreloadProgressView(preload: preload, presentation: .overall)
                }
            }
            if let manifest {
                ForEach(manifest.tables, id: \.name) { table in
                    row(for: table)
                }
            } else if isLoadingManifest {
                ProgressView("Loading available ontology data…")
            }
        }
        .accessibilityIdentifier("offlineOntologyDataList")
        .navigationTitle("Offline Ontology Data")
        .task { await loadManifest() }
        .refreshable { await loadManifest() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Import All") {
                    guard let manifest else { return }
                    let pending = manifest.tables.filter { importState(for: $0.name)?.importedAt == nil }
                    Task { await runImport(pending) }
                }
                .accessibilityIdentifier("importAllOntologyButton")
                .disabled(manifest == nil || preload.isRunning || allTablesImported)
            }
        }
        .alert("Couldn't import", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func importState(for name: String) -> OntologyImportStateSnapshot? {
        preload.importedStates[name] ?? importStates[name]
    }

    private func row(for table: OntologyManifestTable) -> some View {
        let typeKey = table.name
        let state = importState(for: typeKey)
        let isImporting = preload.currentTable?.name == typeKey

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(OntologyRegistry.displayNames[typeKey] ?? typeKey)
                Spacer()
                Button(state?.importedAt == nil ? "Import" : "Re-import") {
                    Task { await runImport([table]) }
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("importOntologyButton_\(typeKey)")
                .disabled(preload.isRunning)
            }
            Text("\(table.rowCount.formatted()) rows · \(byteCountText(table.compressedBytes))")
                .font(.caption)
                .foregroundStyle(.secondary)
            if isImporting {
                ReferenceDataPreloadProgressView(preload: preload, presentation: .table)
            } else if let importedAt = state?.importedAt {
                Text("Imported \(importedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
    }

    private func loadManifest() async {
        isLoadingManifest = true
        defer { isLoadingManifest = false }
        do {
            manifest = try await preload.service.fetchManifest()
            await reloadImportStates()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func reloadImportStates() async {
        guard let manifest else { return }
        do {
            for table in manifest.tables {
                importStates[table.name] = try await preload.service.importState(typeKey: table.name)
            }
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func runImport(_ tables: [OntologyManifestTable]) async {
        do {
            let failed = try await preload.run(tables: tables)
            if !failed.isEmpty {
                errorMessage = "Couldn't import: \(failed.joined(separator: ", "))"
                isShowingError = true
            }
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }
}
