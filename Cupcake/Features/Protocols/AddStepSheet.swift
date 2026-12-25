import CupcakeModels
import SwiftUI

struct AddStepSheet: View {
    @Environment(\.dismiss) private var dismiss

    let navigationTitle: String
    let stepReagents: [(stepReagent: CachedStepReagent, reagent: CachedReagent)]
    let onAttachNewReagent: ((_ draftHTML: String, _ draftDurationSeconds: Int?) -> Void)?
    let onSave: (_ descriptionHTML: String, _ durationSeconds: Int?) -> Void

    @State private var description: String
    @State private var duration: DurationFieldValues

    init(
        navigationTitle: String = "New Step",
        initialDescriptionHTML: String = "",
        initialDurationSeconds: Int? = nil,
        stepReagents: [(stepReagent: CachedStepReagent, reagent: CachedReagent)] = [],
        onAttachNewReagent: ((_ draftHTML: String, _ draftDurationSeconds: Int?) -> Void)? = nil,
        onSave: @escaping (_ descriptionHTML: String, _ durationSeconds: Int?) -> Void
    ) {
        self.navigationTitle = navigationTitle
        self.stepReagents = stepReagents
        self.onAttachNewReagent = onAttachNewReagent
        self.onSave = onSave
        _description = State(initialValue: initialDescriptionHTML)
        _duration = State(initialValue: DurationFieldValues(totalSeconds: initialDurationSeconds))
    }

    private var trimmedDurationSeconds: Int? {
        duration.totalSeconds
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("What's this step?") {
                    StepRichTextEditor(
                        html: $description,
                        stepReagents: stepReagents,
                        onAttachNewReagent: onAttachNewReagent.map { callback in
                            { callback(description, trimmedDurationSeconds) }
                        }
                    )
                }
                Section {
                    DurationInputFields(values: $duration, minutesIdentifier: "stepDurationField")
                } header: {
                    Text("Duration")
                } footer: {
                    Text("Optional. Values roll over, so 90 minutes is saved as 1h 30m.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(navigationTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(description, trimmedDurationSeconds)
                        dismiss()
                    }
                    .disabled(description.isEmpty || !duration.isValid)
                    .accessibilityIdentifier("addStepSaveButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 420)
        #endif
    }
}
