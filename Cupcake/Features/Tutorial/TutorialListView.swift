import SwiftUI

struct TutorialListView: View {
    @Environment(AppSession.self) private var appSession
    let onStartedTutorial: () -> Void

    @State private var isStarting = false
    @State private var isShowingResetConfirm = false
    @State private var errorMessage: String?

    private var engine: TutorialEngine {
        appSession.tutorialEngine
    }

    private func statusLabel(for tutorial: TutorialDefinition) -> String {
        if engine.isCompleted(tutorial.id) {
            return "Completed"
        }
        if engine.savedStepIndex(for: tutorial.id) != nil {
            return "In progress"
        }
        return "Not started"
    }

    private func actionLabel(for tutorial: TutorialDefinition) -> String {
        if !engine.isCompleted(tutorial.id), engine.savedStepIndex(for: tutorial.id) != nil {
            return "Resume"
        }
        return "Start"
    }

    var body: some View {
        List {
            Section {
                ForEach(engine.tutorials) { tutorial in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tutorial.title)
                                .font(.headline)
                            Text(tutorial.summary)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                Text(statusLabel(for: tutorial))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(engine.isCompleted(tutorial.id) ? .green : .secondary)
                                    .accessibilityIdentifier("tutorialStatus_\(tutorial.id)")
                                Text("\(tutorial.estimatedMinutes) min")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button(actionLabel(for: tutorial)) {
                            startTutorial(tutorial.id)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isStarting)
                        .accessibilityIdentifier("tutorialStartButton_\(tutorial.id)")
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("tutorialRow_\(tutorial.id)")
                }
            } header: {
                Text("Guided Tutorials")
            } footer: {
                Text("Tutorials run in a separate practice notebook using sample data. Nothing you do in a tutorial affects your own notebooks or server.")
            }

            Section {
                Button("Reset Tutorial", role: .destructive) {
                    isShowingResetConfirm = true
                }
                .disabled(isStarting)
                .accessibilityIdentifier("resetTutorialListButton")
            }
        }
        .navigationTitle("Tutorials")
        .alert("Reset the tutorial?", isPresented: $isShowingResetConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                resetTutorial()
            }
            .accessibilityIdentifier("confirmResetTutorialListButton")
        } message: {
            Text("This deletes everything you changed in the tutorial notebook and clears tutorial progress. Your own data is not affected.")
        }
        .alert(
            "Tutorial Error",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func startTutorial(_ tutorialID: String) {
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                try await engine.startOrResume(tutorialID: tutorialID, appSession: appSession)
                onStartedTutorial()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func resetTutorial() {
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                try await engine.resetAll(appSession: appSession)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct HelpSettingsView: View {
    let helpManualURL: URL
    let onStartedTutorial: () -> Void
    @State private var isShowingTutorials = false

    var body: some View {
        Form {
            Section("Learning") {
                Button {
                    isShowingTutorials = true
                } label: {
                    Label("Tutorial", systemImage: "graduationcap")
                }
                .accessibilityIdentifier("settingsTutorialButton")
            }

            Section("Documentation") {
                Link(destination: helpManualURL) {
                    Label("Online Manual", systemImage: "book")
                }
                .accessibilityIdentifier("onlineManualLink")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Help")
        .navigationDestination(isPresented: $isShowingTutorials) {
            TutorialListView(onStartedTutorial: onStartedTutorial)
        }
    }
}
