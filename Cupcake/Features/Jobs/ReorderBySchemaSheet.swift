import CupcakeNetworking
import CupcakeSync
import SwiftUI

enum ReorderBySchemaTarget: Identifiable, Hashable {
    case table(Int64)
    case template(Int64)

    var id: String {
        switch self {
        case .table(let id): return "table-\(id)"
        case .template(let id): return "template-\(id)"
        }
    }
}

struct ReorderBySchemaSheet: View {
    let target: ReorderBySchemaTarget
    let onReordered: () async -> Void

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @State private var schemas: [ServerSchemaDTO] = []
    @State private var selected: Set<Int64> = []
    @State private var isLoading = true
    @State private var isReordering = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Columns move into the order the chosen SDRF schemas define. Columns no schema mentions keep their order at the end.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("reorderBySchemaError")
                }
                Section("Schemas") {
                    if isLoading {
                        ProgressView()
                    }
                    ForEach(schemas) { schema in
                        Toggle(schema.title, isOn: Binding(
                            get: { selected.contains(schema.id) },
                            set: { isOn in
                                if isOn { selected.insert(schema.id) } else { selected.remove(schema.id) }
                            }
                        ))
                        .accessibilityIdentifier("reorderSchema_\(schema.name)")
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isReordering)
            .navigationTitle("Reorder by Schema")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await reorder() }
                    } label: {
                        if isReordering {
                            ProgressView()
                        } else {
                            Text("Reorder")
                        }
                    }
                    .disabled(selected.isEmpty || isReordering)
                    .accessibilityIdentifier("confirmReorderBySchemaButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
        .task { await load() }
    }

    private func load() async {
        defer { isLoading = false }
        do {
            schemas = try await appSession.makeSyncServices().metadataToolsSync.serverSchemas()
                .sorted { ($0.usableAlone == true ? 0 : 1, $0.title) < ($1.usableAlone == true ? 0 : 1, $1.title) }
            if let proteomics = schemas.first(where: { $0.name == "ms-proteomics" }) {
                selected = [proteomics.id]
            }
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func reorder() async {
        isReordering = true
        defer { isReordering = false }
        let service = appSession.makeSyncServices().metadataToolsSync
        let ids = schemas.map(\.id).filter { selected.contains($0) }
        do {
            switch target {
            case .table(let id): try await service.reorderTableColumns(tableServerID: id, schemaIDs: ids)
            case .template(let id): try await service.reorderTemplateColumns(templateServerID: id, schemaIDs: ids)
            }
            await onReordered()
            dismiss()
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}
