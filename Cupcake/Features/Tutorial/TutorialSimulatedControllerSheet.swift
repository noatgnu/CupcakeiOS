import CupcakeTranscription
import SwiftUI

struct TutorialSimulatedControllerSheet: View {
    let hasPendingConfirmation: Bool
    let isFocusMode: Bool
    let onTrigger: (BenchCommandTrigger) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(BenchInputKeys.largerTapTargets) private var largerTapTargets = false

    private var buttonHeight: CGFloat {
        AccessibleTapTargetMetrics.minimumDimension(largerTargets: largerTapTargets)
    }

    private struct SimulatedAction: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let systemImage: String
        let trigger: BenchCommandTrigger
    }

    private var actions: [SimulatedAction] {
        var list: [SimulatedAction] = [
            SimulatedAction(id: "nextStep", title: "Next Step (F15 / Page Down)", subtitle: "Advance to the next protocol step", systemImage: "chevron.right.circle", trigger: .nextStep),
            SimulatedAction(id: "previousStep", title: "Previous Step (F13 / Page Up)", subtitle: "Return to the previous step", systemImage: "chevron.left.circle", trigger: .previousStep),
            SimulatedAction(id: "toggleStepComplete", title: "Check Off Step (F21)", subtitle: "Mark the current step done or not done", systemImage: "checkmark.circle", trigger: .toggleStepComplete),
            SimulatedAction(id: "markReagentDone", title: "Mark Next Reagent Done (F22)", subtitle: "Check off the next reagent on this step", systemImage: "flask.fill", trigger: .markReagentDone),
            SimulatedAction(id: "toggleTimer", title: "Start / Pause Timer (F16 / T)", subtitle: "Toggle the timer for the current step", systemImage: "timer", trigger: .toggleTimer),
            SimulatedAction(id: "toggleFocusMode", title: isFocusMode ? "Exit Focus Mode (F23)" : "Enter Focus Mode (F23)", subtitle: "Switch between full Bench Mode and Focus Mode", systemImage: "viewfinder", trigger: .toggleFocusMode),
            SimulatedAction(id: "takePhoto", title: "Simulate Photo Capture", subtitle: "Attach a sample bench photo without a camera", systemImage: "camera", trigger: .takePhoto),
        ]
        if hasPendingConfirmation {
            list.insert(
                SimulatedAction(id: "confirm", title: "Confirm Pending Action (F17 / C)", subtitle: "Approve the active confirmation banner", systemImage: "checkmark.seal", trigger: .confirm),
                at: 0
            )
            list.insert(
                SimulatedAction(id: "cancel", title: "Cancel Pending Action (F18 / Esc)", subtitle: "Dismiss the active confirmation banner", systemImage: "xmark.circle", trigger: .cancel),
                at: 1
            )
        }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("The tutorial simulates external controllers and camera capture without requiring physical hardware. Choose an input to send it to Bench Mode.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section("Simulated Controller Inputs") {
                    ForEach(actions) { item in
                        Button {
                            onTrigger(item.trigger)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.systemImage)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.body.weight(.medium))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(item.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: buttonHeight, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("tutorialSimulatedController_\(item.id)")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Simulated Controller")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("closeSimulatedControllerButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}
