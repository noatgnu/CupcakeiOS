import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct TableTemplateDetailView: View {
    @Environment(AppSession.self) private var appSession

    let template: MetadataTableTemplateDTO
    let onSaved: (MetadataTableTemplateDTO) -> Void
    var onColumnCountChanged: (Int) -> Void = { _ in }

    @State private var columns: [MetadataColumnDTO]
    @State private var isLoadingColumns = false
    @State private var editingTemplateSnapshot: MetadataTableTemplateDTO?
    @State private var isShowingReorderBySchema = false
    @State private var isShowingCreateTable = false
    @State private var createdTable: MetadataTableDTO?

    init(template: MetadataTableTemplateDTO, onSaved: @escaping (MetadataTableTemplateDTO) -> Void, onColumnCountChanged: @escaping (Int) -> Void = { _ in }) {
        self.template = template
        self.onSaved = onSaved
        self.onColumnCountChanged = onColumnCountChanged
        _columns = State(initialValue: template.userColumns ?? [])
    }

    var body: some View {
        List {
            Section("Details") {
                LabeledContent("Name", value: template.name)
                if let description = template.description, !description.isEmpty {
                    LabeledContent("Description", value: description)
                }
                LabeledContent("Visibility", value: template.visibility.capitalized)
            }
            if !template.schemaNames.isEmpty {
                Section("Created From") {
                    ForEach(template.schemaNames, id: \.self) { schemaName in
                        Text(schemaName)
                    }
                }
            }
            Section("Columns (\(columns.count))") {
                if isLoadingColumns {
                    ProgressView()
                } else if columns.isEmpty {
                    Text("No columns yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(columns) { column in
                        HStack(spacing: 4) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(column.displayName ?? column.name)
                                    if column.staffOnly {
                                        Image(systemName: "lock.shield")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Text(column.type)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .accessibilityIdentifier("templateColumnPreviewRow_\(column.name)")
                    }
                }
            }
        }
        .navigationTitle(template.name)
        .toolbar {
            ToolbarItem {
                Button {
                    isShowingCreateTable = true
                } label: {
                    Label("New Table from Template…", systemImage: "tablecells.badge.ellipsis")
                }
                .labelStyle(.iconOnly)
                .help("New Table from Template")
                .accessibilityIdentifier("createTableFromTemplateButton")
            }
            ToolbarItem {
                Button {
                    editingTemplateSnapshot = template
                } label: {
                    Label("Edit…", systemImage: "pencil")
                }
                .labelStyle(.iconOnly)
                .accessibilityIdentifier("editTableTemplateButton")
            }
            ToolbarItem {
                Button {
                    isShowingReorderBySchema = true
                } label: {
                    Label("Reorder by Schema…", systemImage: "arrow.up.arrow.down")
                }
                .labelStyle(.iconOnly)
                .help("Reorder by Schema")
                .accessibilityIdentifier("reorderTemplateBySchemaButton")
            }
        }
        .sheet(isPresented: $isShowingCreateTable) {
            CreateTableFromTemplateSheet(template: template) { table in
                createdTable = table
            }
        }
        .alert(
            "Table Created",
            isPresented: Binding(get: { createdTable != nil }, set: { if !$0 { createdTable = nil } })
        ) {
            Button("OK") { createdTable = nil }
                .accessibilityIdentifier("dismissTableCreatedAlertButton")
        } message: {
            Text("“\(createdTable?.name ?? "")” was created with this template's columns. Open it from Metadata Tables.")
        }
        .sheet(isPresented: $isShowingReorderBySchema) {
            ReorderBySchemaSheet(target: .template(template.id)) {
                await reloadColumns()
            }
        }
        .task(id: template.id) {
            isLoadingColumns = columns.isEmpty
            await reloadColumns()
            isLoadingColumns = false
        }
        .sheet(item: $editingTemplateSnapshot, onDismiss: {
            Task { await reloadColumns() }
        }) { snapshot in
            TableTemplateEditSheet(template: snapshot, onSaved: onSaved, onColumnCountChanged: onColumnCountChanged)
        }
    }

    private func reloadColumns() async {
        do {
            let services = appSession.makeSyncServices()
            let detail = try await services.metadataTableTemplateSync.fetchDetail(templateServerID: template.id)
            columns = detail.userColumns ?? []
            onColumnCountChanged(columns.count)
        } catch {
        }
    }
}
