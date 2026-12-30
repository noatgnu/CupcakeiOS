import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct JobDetailsEditSheet: View {
    let jobServerID: Int64

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    @State private var original: UpdateInstrumentJobDetailsRequest?
    @State private var canEdit = false
    @State private var jobName = ""
    @State private var sampleNumberText = ""
    @State private var searchEngine = ""
    @State private var searchEngineVersion = ""
    @State private var method = ""
    @State private var location = ""
    @State private var suggestions = JobAutocompleteFields()
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var sampleNumber: Int? {
        Int(sampleNumberText.trimmingCharacters(in: .whitespaces)).flatMap { $0 >= 1 ? $0 : nil }
    }

    private var draft: UpdateInstrumentJobDetailsRequest? {
        let name = jobName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let sampleNumber else { return nil }
        return UpdateInstrumentJobDetailsRequest(
            jobName: name,
            sampleNumber: sampleNumber,
            searchEngine: Self.optional(searchEngine),
            searchEngineVersion: Self.optional(searchEngineVersion),
            method: Self.optional(method),
            location: Self.optional(location)
        )
    }

    private var canSave: Bool {
        guard canEdit, !isSaving, let draft else { return false }
        return draft != original
    }

    private var versionSuggestions: [String] {
        suggestions.versions(for: searchEngine)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("jobDetailsError")
                }
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("jobDetailsLoading")
                } else {
                    Section {
                        LabeledContent("Job Name") {
                            TextField("Job Name", text: $jobName, prompt: Text("Required"))
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("jobDetailsNameField")
                        }
                        LabeledContent("Number of Samples") {
                            TextField("Number of Samples", text: $sampleNumberText)
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .accessibilityIdentifier("jobDetailsSampleNumberField")
                        }
                    }
                    Section {
                        suggestedField(
                            "Search Engine",
                            text: $searchEngine,
                            options: suggestions.searchEngineNames,
                            fieldID: "jobDetailsSearchEngineField",
                            menuID: "jobDetailsSearchEngineSuggestions"
                        )
                        suggestedField(
                            "Version",
                            text: $searchEngineVersion,
                            options: versionSuggestions,
                            fieldID: "jobDetailsSearchEngineVersionField",
                            menuID: "jobDetailsSearchEngineVersionSuggestions"
                        )
                    }
                    Section {
                        LabeledContent("Method") {
                            TextField("Method", text: $method, prompt: Text("Optional"))
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("jobDetailsMethodField")
                        }
                        LabeledContent("Location") {
                            TextField("Location", text: $location, prompt: Text("Optional"))
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("jobDetailsLocationField")
                        }
                    } footer: {
                        if !canEdit {
                            Text("You can't edit this job.")
                                .accessibilityIdentifier("jobDetailsReadOnlyNote")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(!canEdit && !isLoading)
            .navigationTitle("Job Details")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(canEdit ? "Cancel" : "Done") { dismiss() }
                        .accessibilityIdentifier("cancelJobDetailsButton")
                }
                if canEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        if isSaving {
                            ProgressView()
                        } else {
                            Button("Save") { Task { await save() } }
                                .disabled(!canSave)
                                .accessibilityIdentifier("confirmJobDetailsButton")
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
        .task { await load() }
    }

    @ViewBuilder
    private func suggestedField(_ title: String, text: Binding<String>, options: [String], fieldID: String, menuID: String) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, text: text, prompt: Text("Optional"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier(fieldID)
                if !options.isEmpty {
                    Menu {
                        ForEach(options, id: \.self) { option in
                            Button(option) { text.wrappedValue = option }
                        }
                    } label: {
                        Label("Suggestions", systemImage: "chevron.down.circle")
                            .labelStyle(.iconOnly)
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Values from your earlier jobs")
                    .accessibilityIdentifier(menuID)
                }
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        let sync = appSession.makeSyncServices().instrumentJobSync
        do {
            let details = try await sync.fetchJobDetails(serverID: jobServerID)
            jobName = details.jobName ?? ""
            sampleNumberText = details.sampleNumber.map(String.init) ?? ""
            searchEngine = details.searchEngine ?? ""
            searchEngineVersion = details.searchEngineVersion ?? ""
            method = details.method ?? ""
            location = details.location ?? ""
            canEdit = details.canEdit
            original = draft
        } catch {
            errorMessage = error.userFacingMessage
            return
        }
        if canEdit, let fields = try? await sync.jobAutocompleteFields() {
            suggestions = fields
        }
    }

    private func save() async {
        guard let draft else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await appSession.makeSyncServices().instrumentJobSync.updateJobDetails(jobServerID: jobServerID, details: draft)
            dismiss()
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private static func optional(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
