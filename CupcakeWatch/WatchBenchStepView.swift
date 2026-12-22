import CupcakeWatchShared
import SwiftUI
import WatchKit

struct WatchBenchStepView: View {
    let store: WatchBenchStore
    let sessionClientID: UUID

    @State private var isShowingVoiceMemo = false
    @State private var isShowingQuickNote = false
    @State private var isShowingReagents = false
    @State private var isShowingNotesInfo = false
    @State private var isShowingBLESensor = false
    @State private var bleController = WatchBLEController()
    @State private var didApplyPreviewSheet = false

    private var session: WatchBenchSession? {
        store.session(for: sessionClientID)
    }

    private var activeIndex: Int {
        guard let session, !session.steps.isEmpty else { return 0 }
        return min(max(0, session.activeStepIndex), session.steps.count - 1)
    }

    private var currentStep: WatchBenchStep? {
        guard let session, session.steps.indices.contains(activeIndex) else { return nil }
        return session.steps[activeIndex]
    }

    var body: some View {
        Group {
            if let session, let step = currentStep {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(step.sectionTitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("Step \(step.stepNumber) of \(session.steps.count)")
                                    .font(.headline)
                            }
                            Spacer()
                        }

                        if step.hasPresetTimer {
                            WatchStepTimerCard(
                                step: step,
                                onToggle: { store.toggleTimer(sessionID: sessionClientID, step: step) },
                                onReset: { store.resetTimer(sessionID: sessionClientID, step: step) }
                            )
                        }

                        if bleController.connectionState.isConnected {
                            WatchLiveBLEBanner(
                                bleController: bleController,
                                onLog: {
                                    let note = BenchBLESessionFormatter.formatSnapshotNote(readings: bleController.latestReadings)
                                    guard !note.isEmpty else { return }
                                    store.logNote(sessionID: sessionClientID, stepID: step.stepClientID, text: note, isVariation: false)
                                    WatchTimerNotifier.playHaptic(.success)
                                },
                                onOpenSheet: { isShowingBLESensor = true }
                            )
                        }

                        Text(step.plainInstructions.isEmpty ? "No instructions." : step.plainInstructions)
                            .font(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))

                        HStack(spacing: 8) {
                            Button {
                                store.setActiveStep(sessionID: sessionClientID, index: activeIndex - 1)
                                WatchTimerNotifier.playHaptic(.directionDown)
                            } label: {
                                Image(systemName: "chevron.left")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Previous step")
                            .disabled(activeIndex <= 0)

                            Button {
                                store.setActiveStep(sessionID: sessionClientID, index: activeIndex + 1)
                                WatchTimerNotifier.playHaptic(.directionUp)
                            } label: {
                                Image(systemName: "chevron.right")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Next step")
                            .disabled(activeIndex >= session.steps.count - 1)
                        }

                        VStack(spacing: 6) {
                            Button {
                                isShowingVoiceMemo = true
                            } label: {
                                Label("Voice Memo", systemImage: "mic.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                isShowingQuickNote = true
                            } label: {
                                Label("Quick Note", systemImage: "note.text.badge.plus")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            if !step.reagents.isEmpty {
                                Button {
                                    isShowingReagents = true
                                } label: {
                                    Label("Reagents (\(step.reagents.count))", systemImage: "flask")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }

                            Button {
                                isShowingBLESensor = true
                            } label: {
                                Label(
                                    bleController.connectionState.isConnected ? "BLE Connected" : "BLE Sensor",
                                    systemImage: "dot.radiowaves.left.and.right"
                                )
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(bleController.connectionState.isConnected ? .green : nil)

                            Button {
                                isShowingNotesInfo = true
                            } label: {
                                Label("Notes & Info", systemImage: "list.bullet.rectangle")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal, 4)
                }
                .navigationTitle(session.name)
                .sheet(isPresented: $isShowingVoiceMemo) {
                    WatchVoiceMemoSheet(
                        store: store,
                        sessionClientID: sessionClientID,
                        stepClientID: step.stepClientID
                    )
                }
                .sheet(isPresented: $isShowingQuickNote) {
                    WatchQuickNoteSheet(
                        presets: store.snapshot?.quickNotePresets ?? WatchBenchWireKeys.defaultQuickNotePresets,
                        onSave: { text, isVariation in
                            store.logNote(sessionID: sessionClientID, stepID: step.stepClientID, text: text, isVariation: isVariation)
                            isShowingQuickNote = false
                        }
                    )
                }
                .sheet(isPresented: $isShowingReagents) {
                    WatchReagentsSheet(
                        reagents: step.reagents,
                        onConfirmDeduct: { reagent in
                            store.deductReagent(sessionID: sessionClientID, stepID: step.stepClientID, reagent: reagent)
                        }
                    )
                }
                .sheet(isPresented: $isShowingNotesInfo) {
                    WatchNotesInfoSheet(
                        notes: step.recentNotes,
                        metadata: session.metadataSummary
                    )
                }
                .sheet(isPresented: $isShowingBLESensor) {
                    WatchBLESensorSheet(
                        bleController: bleController,
                        stepNumber: step.stepNumber,
                        onLogNote: { note in
                            store.logNote(sessionID: sessionClientID, stepID: step.stepClientID, text: note, isVariation: false)
                        }
                    )
                }
                .onAppear {
                    guard !didApplyPreviewSheet else { return }
                    didApplyPreviewSheet = true
                    let env = ProcessInfo.processInfo.environment
                    guard env["CUPCAKE_WATCH_PREVIEW_SNAPSHOT"] == "1" else { return }
                    switch env["CUPCAKE_WATCH_PREVIEW_SCREEN"] {
                    case "reagents":
                        isShowingReagents = true
                    case "voice_memo":
                        isShowingVoiceMemo = true
                    case "quick_note":
                        isShowingQuickNote = true
                    case "notes_info":
                        isShowingNotesInfo = true
                    case "ble":
                        bleController.simulateGenericPHMeter()
                        isShowingBLESensor = true
                    default:
                        break
                    }
                }
            } else {
                Text("Session unavailable")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct WatchStepTimerCard: View {
    let step: WatchBenchStep
    let onToggle: () -> Void
    let onReset: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let nowMs = Int64(context.date.timeIntervalSince1970 * 1000)
            let remaining = step.timer?.remainingSeconds(at: nowMs) ?? (step.presetDurationSeconds ?? 0)
            let isRunning = step.timer?.started == true
            VStack(spacing: 6) {
                Text(formatDuration(remaining))
                    .font(.title2.monospacedDigit().weight(.bold))
                    .foregroundStyle(isRunning ? Color.green : Color.primary)
                    .accessibilityLabel(isRunning ? "Timer running" : "Timer paused")
                    .accessibilityValue(formatDuration(remaining))
                Text(isRunning ? "Running" : "Paused")
                    .font(.caption2)
                    .foregroundStyle(isRunning ? Color.green : Color.secondary)
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Button(isRunning ? "Pause" : "Start") {
                            onToggle()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isRunning ? .orange : .green)
                        .handGestureShortcut(.primaryAction)

                        Button {
                            onReset()
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Reset timer")
                    }
                    VStack(spacing: 6) {
                        Button(isRunning ? "Pause" : "Start") {
                            onToggle()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isRunning ? .orange : .green)
                        .handGestureShortcut(.primaryAction)

                        Button {
                            onReset()
                        } label: {
                            Label("Reset", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Reset timer")
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func formatDuration(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hrs = clamped / 3600
        let mins = (clamped % 3600) / 60
        let secs = clamped % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

private struct WatchVoiceMemoSheet: View {
    let store: WatchBenchStore
    let sessionClientID: UUID
    let stepClientID: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var recorder = WatchAudioRecorder()
    @State private var activeActionID = UUID()

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Text(recorder.isRecording ? "Recording Offline" : "Offline Voice Memo")
                    .font(.headline)

                Text(String(format: "%02d:%02d", Int(recorder.elapsedSeconds) / 60, Int(recorder.elapsedSeconds) % 60))
                    .font(.title2.monospacedDigit())
                    .foregroundStyle(recorder.isRecording ? .red : .secondary)

                if let err = recorder.lastError {
                    Text(err)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                if recorder.isRecording {
                    Button("Stop & Queue") {
                        if let recorded = recorder.stopRecording() {
                            store.queueAudioNote(
                                sessionID: sessionClientID,
                                stepID: stepClientID,
                                actionID: activeActionID,
                                fileURL: recorded.url,
                                durationSeconds: recorded.durationSeconds
                            )
                        }
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                } else {
                    Button("Start Recording") {
                        let id = UUID()
                        activeActionID = id
                        recorder.startRecording(actionID: id)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Text("Saves locally and auto-transcribes on iPhone upon reconnect.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 6)
        }
        .onDisappear {
            if recorder.isRecording {
                recorder.cancelRecording()
            }
        }
    }
}

private struct WatchQuickNoteSheet: View {
    let presets: [String]
    let onSave: (String, Bool) -> Void

    @State private var customText = ""
    @State private var isVariation = false
    @State private var pendingVariationText: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Mark as Variation", isOn: $isVariation)
                    .font(.caption)

                TextField("Dictate or scribble…", text: $customText)

                if !customText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(isVariation ? "Review Variation" : "Save Note") {
                        submit(customText)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Divider()
                Text("Quick Presets")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                ForEach(presets, id: \.self) { preset in
                    Button(preset) {
                        submit(preset)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .confirmationDialog(
            "Log Protocol Variation?",
            isPresented: Binding(
                get: { pendingVariationText != nil },
                set: { if !$0 { pendingVariationText = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Confirm Variation") {
                if let text = pendingVariationText {
                    pendingVariationText = nil
                    onSave(text, true)
                }
            }
            Button("Cancel", role: .cancel) {
                pendingVariationText = nil
            }
        } message: {
            Text(pendingVariationText ?? "")
        }
    }

    private func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isVariation {
            pendingVariationText = trimmed
        } else {
            onSave(trimmed, false)
        }
    }
}

private struct WatchReagentsSheet: View {
    let reagents: [WatchBenchStepReagent]
    let onConfirmDeduct: (WatchBenchStepReagent) -> Void

    @State private var confirmTarget: WatchBenchStepReagent?

    var body: some View {
        List {
            ForEach(reagents) { reagent in
                VStack(alignment: .leading, spacing: 4) {
                    Text(reagent.reagentName)
                        .font(.headline)
                    Text("Need: \(reagent.requiredQuantity.formatted()) \(reagent.unit)")
                        .font(.caption)
                    if let stock = reagent.storedReagentCurrentQuantity {
                        Text("Stock: \(stock.formatted()) \(reagent.storedReagentUnit ?? reagent.unit)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let crumb = reagent.locationBreadcrumb {
                        Text(crumb)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if reagent.linkedStoredReagentClientID != nil {
                        Button("Reserve \(reagent.requiredQuantity.formatted()) \(reagent.unit)") {
                            confirmTarget = reagent
                        }
                        .buttonStyle(.borderedProminent)
                        .font(.caption)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .navigationTitle("Reagents")
        .confirmationDialog(
            "Confirm Stock Reservation",
            isPresented: Binding(
                get: { confirmTarget != nil },
                set: { if !$0 { confirmTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Confirm Reserve") {
                if let target = confirmTarget {
                    confirmTarget = nil
                    onConfirmDeduct(target)
                }
            }
            Button("Cancel", role: .cancel) {
                confirmTarget = nil
            }
        } message: {
            if let target = confirmTarget {
                Text("Reserve \(target.requiredQuantity.formatted()) \(target.unit) of \(target.reagentName)?")
            }
        }
    }
}

private struct WatchNotesInfoSheet: View {
    let notes: [WatchBenchNote]
    let metadata: [WatchBenchMetadataItem]

    var body: some View {
        List {
            Section("Recent Notes") {
                if notes.isEmpty {
                    Text("No notes yet")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(notes) { note in
                        Text(note.text)
                            .font(.caption)
                    }
                }
            }
            if !metadata.isEmpty {
                Section("Metadata") {
                    ForEach(metadata) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(item.value)
                                .font(.caption)
                        }
                    }
                }
            }
        }
        .navigationTitle("Notes & Info")
    }
}
