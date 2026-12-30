import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import SwiftData
import SwiftUI

struct CreateTableFromTemplateSheet: View {
    let onCreated: (MetadataTableDTO) -> Void

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CachedLabGroup.name) private var labGroups: [CachedLabGroup]
    @Query(sort: \CachedMetadataTableTemplate.name) private var templates: [CachedMetadataTableTemplate]

    @State private var templateServerID: Int64?
    private let isTemplateFixed: Bool
    private let fixedTemplateName: String?

    init(template: MetadataTableTemplateDTO? = nil, onCreated: @escaping (MetadataTableDTO) -> Void) {
        self.onCreated = onCreated
        isTemplateFixed = template != nil
        fixedTemplateName = template?.name
        _templateServerID = State(initialValue: template?.id)
    }

    @State private var name = ""
    @State private var tableDescription = ""
    @State private var sampleCountText = "1"
    @State private var labGroupServerID: Int64?
    @State private var isCreating = false
    @State private var errorMessage: String?

    private var sampleCount: Int? {
        Int(sampleCountText.trimmingCharacters(in: .whitespaces)).flatMap { $0 >= 1 ? $0 : nil }
    }

    private var canCreate: Bool {
        templateServerID != nil && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && sampleCount != nil && !isCreating
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("createTableFromTemplateError")
                }
                Section {
                    if isTemplateFixed {
                        LabeledContent("Template", value: fixedTemplateName ?? "")
                    } else {
                        Picker("Template", selection: $templateServerID) {
                            Text("Choose…").tag(Int64?.none)
                            ForEach(templates) { template in
                                Text(template.name).tag(Optional(template.serverID))
                            }
                        }
                        .accessibilityIdentifier("createTableTemplatePicker")
                    }
                    LabeledContent("Table Name") {
                        TextField("Table Name", text: $name, prompt: Text("Required"))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("createTableNameField")
                    }
                    TextField("Description (optional)", text: $tableDescription, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityIdentifier("createTableDescriptionField")
                    LabeledContent("Number of Samples") {
                        TextField("Number of Samples", text: $sampleCountText)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                            .accessibilityIdentifier("createTableSampleCountField")
                    }
                    Picker("Lab Group", selection: $labGroupServerID) {
                        Text("None").tag(Int64?.none)
                        ForEach(labGroups) { labGroup in
                            Text(labGroup.name).tag(Optional(labGroup.serverID))
                        }
                    }
                    .accessibilityIdentifier("createTableLabGroupPicker")
                } footer: {
                    Text("The new table starts with the template's columns.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New Table from Template")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("cancelCreateTableButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button("Create") { Task { await create() } }
                            .disabled(!canCreate)
                            .accessibilityIdentifier("confirmCreateTableButton")
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 360)
        #endif
    }

    private func create() async {
        guard let sampleCount, let templateServerID else { return }
        isCreating = true
        defer { isCreating = false }
        do {
            let table = try await appSession.makeSyncServices().metadataTableTemplateSync.createTable(
                fromTemplate: templateServerID,
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                description: tableDescription.trimmingCharacters(in: .whitespacesAndNewlines),
                sampleCount: sampleCount,
                labGroupServerID: labGroupServerID
            )
            onCreated(table)
            dismiss()
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}
