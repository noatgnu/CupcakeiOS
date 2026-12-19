import CupcakeModels
import SwiftUI

struct TutorialSimulatedLabel: Identifiable, Hashable {
    let barcode: String
    let detail: String

    var id: String { barcode }

    static let unlinkedBarcode = "CUP-NEW-0001"

    static func labels(for reagents: [CachedStoredReagent]) -> [TutorialSimulatedLabel] {
        let linked = reagents.compactMap { reagent -> TutorialSimulatedLabel? in
            guard let barcode = reagent.barcode, !barcode.isEmpty else { return nil }
            return TutorialSimulatedLabel(barcode: barcode, detail: "Label on \(reagent.reagentName ?? "a stored reagent")")
        }
        .sorted { $0.barcode < $1.barcode }
        let hasUnlinked = linked.contains { $0.barcode.caseInsensitiveCompare(unlinkedBarcode) == .orderedSame }
        return hasUnlinked ? linked : linked + [TutorialSimulatedLabel(barcode: unlinkedBarcode, detail: "Label on a new bottle, not linked to a reagent yet")]
    }
}

struct TutorialSimulatedScannerSheet: View {
    let labels: [TutorialSimulatedLabel]
    let onScan: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("The tutorial doesn't use the camera. Choose a label to scan it.")
                        .foregroundStyle(.secondary)
                }
                Section("Labels") {
                    ForEach(labels) { label in
                        Button {
                            onScan(label.barcode)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(label.barcode, systemImage: "barcode")
                                Text(label.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("tutorialSimulatedLabel_\(label.barcode)")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Simulated Scanner")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 320)
        #endif
    }
}
