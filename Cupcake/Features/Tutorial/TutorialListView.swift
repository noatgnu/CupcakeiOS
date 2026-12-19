import SwiftUI

struct TutorialListView: View {
    @Environment(AppSession.self) private var appSession
    let onStartedTutorial: () -> Void

    @State private var isStarting = false
    @State private var isShowingResetConfirm = false
    @State private var errorMessage: String?
    @State private var searchText = ""
    @State private var statusFilter: TutorialStatus?

    private var engine: TutorialEngine {
        appSession.tutorialEngine
    }

    private func status(of tutorial: TutorialDefinition) -> TutorialStatus {
        if engine.isCompleted(tutorial.id) {
            return .completed
        }
        if engine.savedStepIndex(for: tutorial.id) != nil {
            return .inProgress
        }
        return .notStarted
    }

    private func actionLabel(for tutorial: TutorialDefinition) -> String {
        status(of: tutorial) == .inProgress ? "Resume" : "Start"
    }

    private var visibleGroups: [TutorialTopicGroup] {
        TutorialTopicGroup.grouping(engine.tutorials.filter { tutorial in
            tutorial.matches(search: searchText) && (statusFilter == nil || status(of: tutorial) == statusFilter)
        })
    }

    var body: some View {
        List {
            Section {
                Text("Tutorials run in a separate practice notebook using sample data. Nothing you do in a tutorial affects your own notebooks or server.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("Show", selection: $statusFilter) {
                    Text("All").tag(TutorialStatus?.none)
                    ForEach(TutorialStatus.allCases) { status in
                        Text(status.label).tag(TutorialStatus?.some(status))
                    }
                }
                .accessibilityIdentifier("tutorialStatusFilter")
            }

            if visibleGroups.isEmpty {
                Section {
                    Text(statusFilter == nil ? "No tutorials match your search." : "No \(statusFilter?.label.lowercased() ?? "") tutorials match.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("tutorialNoMatches")
                }
            }

            ForEach(visibleGroups) { group in
                Section(group.topic) {
                    ForEach(group.tutorials) { tutorial in
                        row(for: tutorial)
                    }
                }
            }

            Section {
                Button("Reset Tutorial", role: .destructive) {
                    isShowingResetConfirm = true
                }
                .disabled(isStarting)
                .accessibilityIdentifier("resetTutorialListButton")
            }
        }
        .searchable(text: $searchText, prompt: "Search tutorials")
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

    private func row(for tutorial: TutorialDefinition) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tutorial.title)
                    .font(.headline)
                Text(tutorial.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(status(of: tutorial).label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(status(of: tutorial) == .completed ? .green : .secondary)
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

            Section("Acknowledgements") {
                NavigationLink {
                    OpenSourceLicensesView()
                } label: {
                    Label("Open Source Licenses", systemImage: "doc.text")
                }
                .accessibilityIdentifier("openSourceLicensesButton")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Help")
        .navigationDestination(isPresented: $isShowingTutorials) {
            TutorialListView(onStartedTutorial: onStartedTutorial)
        }
    }
}
