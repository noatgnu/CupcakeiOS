import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct AddStepVariationSheet: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    let stepServerID: Int64
    let sessionServerID: Int64

    @State private var description = ""
    @State private var duration = DurationFieldValues()
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isShowingError = false

    private var durationSeconds: Int? {
        duration.resolvedSeconds
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Variation") {
                    TextField("Description", text: $description, axis: .vertical)
                        .accessibilityIdentifier("variationDescriptionField")
                }
                Section("Duration") {
                    DurationInputFields(values: $duration, minutesIdentifier: "variationDurationField")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add Variation")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(description.isEmpty || durationSeconds == nil || isSaving)
                    .accessibilityIdentifier("saveVariationButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 260)
        #endif
        .alert("Couldn't add variation", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func save() async {
        guard let durationSeconds else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await appSession.makeSyncServices().stepVariationSync.create(
                stepServerID: stepServerID,
                sessionServerID: sessionServerID,
                variationDescription: description,
                variationDuration: durationSeconds
            )
            dismiss()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }
}
