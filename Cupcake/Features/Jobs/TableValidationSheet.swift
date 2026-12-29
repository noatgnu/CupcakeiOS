import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct TableValidationSheet: View {
    let tableServerID: Int64?
    let taskID: String?

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case setup
        case running(percent: Double, description: String)
        case finished(TableValidationReport)
        case failed(String)
    }

    @State private var phase: Phase = .setup
    @State private var schemas: [ValidationSchemaDTO] = []
    @State private var selected: Set<String> = ["ms-proteomics"]
    @State private var query = ""
    @State private var validateSdrfFormat = true
    @State private var includePools = true
    @State private var skipOntology = false
    @State private var isLoadingSchemas = false

    private var visibleSchemas: [ValidationSchemaDTO] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = trimmed.isEmpty ? schemas : schemas.filter {
            $0.name.lowercased().contains(trimmed) || $0.title.lowercased().contains(trimmed)
                || ($0.description ?? "").lowercased().contains(trimmed)
        }
        return filtered.sorted { lhs, rhs in
            let left = selected.contains(lhs.name)
            let right = selected.contains(rhs.name)
            return left != right ? left : lhs.title < rhs.title
        }
    }

    private var isSetup: Bool {
        if case .setup = phase { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Validate SDRF")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(isSetup ? "Cancel" : "Done") { dismiss() }
                            .accessibilityIdentifier("closeValidationButton")
                    }
                    if isSetup {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Validate") { Task { await validate() } }
                                .disabled(selected.isEmpty || tableServerID == nil)
                                .accessibilityIdentifier("runValidationButton")
                        }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 460)
        #endif
        .task {
            if let taskID {
                await follow(taskID: taskID)
            } else {
                await loadSchemas()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .setup:
            setupForm
        case .running(let percent, let description):
            VStack(spacing: 12) {
                ProgressView(value: min(max(percent / 100, 0), 1))
                    .accessibilityIdentifier("validationProgress")
                Text(description.isEmpty ? "Validating…" : description)
                    .foregroundStyle(.secondary)
                Text("You can close this. The report stays in Async Tasks.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        case .finished(let report):
            reportList(report)
        case .failed(let message):
            ContentUnavailableView {
                Label("Validation Failed", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            }
            .accessibilityIdentifier("validationFailedMessage")
        }
    }

    private var setupForm: some View {
        Form {
            Section {
                Text("The server checks the table against the SDRF schemas you pick: required columns, column names, value formats and, unless you skip it, ontology terms.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section("Options") {
                Toggle("Check SDRF format", isOn: $validateSdrfFormat)
                    .accessibilityIdentifier("validationSdrfFormatToggle")
                Toggle("Include sample pools", isOn: $includePools)
                    .accessibilityIdentifier("validationIncludePoolsToggle")
                Toggle("Skip ontology lookups (faster)", isOn: $skipOntology)
                    .accessibilityIdentifier("validationSkipOntologyToggle")
            }
            Section("Schemas (\(selected.count) selected)") {
                TextField("Search schemas", text: $query)
                    .accessibilityIdentifier("validationSchemaSearchField")
                if isLoadingSchemas {
                    ProgressView()
                }
                ForEach(visibleSchemas) { schema in
                    Button {
                        if selected.contains(schema.name) {
                            selected.remove(schema.name)
                        } else {
                            selected.insert(schema.name)
                        }
                    } label: {
                        HStack(alignment: .top) {
                            Image(systemName: selected.contains(schema.name) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.contains(schema.name) ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(schema.title)
                                if let description = schema.description, !description.isEmpty {
                                    Text(description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("validationSchema_\(schema.name)")
                    .accessibilityAddTraits(selected.contains(schema.name) ? .isSelected : [])
                }
            }
        }
        .formStyle(.grouped)
    }

    private func reportList(_ report: TableValidationReport) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Label(report.success ? "Passed" : "Needs attention", systemImage: report.success ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(report.success ? .green : .red)
                    Text("\(report.passedSchemas) of \(report.totalSchemas) schemas passed · \(report.errorCount) errors, \(report.warningCount) warnings")
                        .font(.callout)
                    if let tableName = report.tableName {
                        Text(tableName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("validationSummary")
            }
            if !report.generalErrors.isEmpty || !report.generalWarnings.isEmpty {
                Section("General") {
                    ForEach(report.generalErrors) { issueRow($0, isError: true) }
                    ForEach(report.generalWarnings) { issueRow($0, isError: false) }
                }
            }
            ForEach(report.schemas) { schema in
                Section {
                    if schema.errors.isEmpty && schema.warnings.isEmpty {
                        Label("No problems found", systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    }
                    ForEach(schema.errors) { issueRow($0, isError: true) }
                    ForEach(schema.warnings) { issueRow($0, isError: false) }
                } header: {
                    HStack {
                        Text(schema.schemaName)
                        Spacer()
                        Text(schema.success ? "Passed" : "\(schema.errors.count) errors")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("validationSchemaResult_\(schema.schemaName)")
                }
            }
            if tableServerID != nil {
                Section {
                    Button("Validate Again") { phase = .setup }
                        .accessibilityIdentifier("validateAgainButton")
                }
            }
        }
        .accessibilityIdentifier("validationReport")
    }

    private func issueRow(_ issue: ValidationIssue, isError: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isError ? "exclamationmark.circle" : "exclamationmark.triangle")
                .foregroundStyle(isError ? .red : .orange)
            VStack(alignment: .leading, spacing: 2) {
                if let location = issue.location {
                    Text(location).font(.subheadline.weight(.semibold))
                }
                if let value = issue.value {
                    Text("Value: \(value)").font(.caption).foregroundStyle(.secondary)
                }
                Text(issue.message)
                if let suggestion = issue.suggestion {
                    Text(suggestion).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func loadSchemas() async {
        isLoadingSchemas = true
        defer { isLoadingSchemas = false }
        do {
            schemas = try await appSession.makeSyncServices().metadataToolsSync.availableValidationSchemas()
            if !schemas.contains(where: { $0.name == "ms-proteomics" }) {
                selected = []
            }
        } catch {
            phase = .failed(error.userFacingMessage)
        }
    }

    private func validate() async {
        guard let tableServerID else { return }
        phase = .running(percent: 0, description: "")
        do {
            let taskID = try await appSession.makeSyncServices().metadataToolsSync.queueValidation(
                TableValidationRequest(
                    metadataTableId: tableServerID, schemaNames: selected.sorted(), skipOntology: skipOntology,
                    includePools: includePools, validateSdrfFormat: validateSdrfFormat
                )
            )
            await follow(taskID: taskID)
        } catch {
            phase = .failed(error.userFacingMessage)
        }
    }

    private func follow(taskID: String) async {
        let service = appSession.makeSyncServices().metadataToolsSync
        while !Task.isCancelled {
            do {
                let task = try await service.validationTask(id: taskID)
                if task.isFinished {
                    if task.status.uppercased() == "SUCCESS", let report = TableValidationReport(result: task.result) {
                        phase = .finished(report)
                    } else {
                        phase = .failed(task.errorMessage?.isEmpty == false ? task.errorMessage! : "The validation task did not finish.")
                    }
                    return
                }
                phase = .running(percent: task.progressPercentage ?? 0, description: task.progressDescription ?? "")
            } catch {
                phase = .failed(error.userFacingMessage)
                return
            }
            try? await Task.sleep(for: .seconds(1.5))
        }
    }
}
