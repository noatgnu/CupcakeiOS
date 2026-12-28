import CupcakeModels
import SwiftData
import SwiftUI

struct NewSessionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<CachedProtocol> { $0.missingSince == nil }, sort: \CachedProtocol.createdAt, order: .reverse) private var allProtocols: [CachedProtocol]

    let onSave: (_ name: String, _ enabled: Bool, _ protocolClientIDs: [UUID], _ projectServerIDs: [Int64]) -> Void

    @State private var name = ""
    @State private var enabled = true
    @State private var selectedProtocolClientIDs: Set<UUID> = []
    @State private var selectedProjectIDs: Set<Int64> = []
    @State private var protocolSearchText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Session name", text: $name)
                        .accessibilityIdentifier("newSessionNameField")
                    Toggle("Public", isOn: $enabled)
                        .accessibilityIdentifier("newSessionEnabledToggle")
                }
                SessionProjectsSection(selectedProjectIDs: $selectedProjectIDs)
                Section("Protocols (optional)") {
                    SearchableSelectionList(
                        items: allProtocols,
                        searchPlaceholder: "Search protocols",
                        searchFieldIdentifier: "newSessionProtocolSearchField",
                        searchText: $protocolSearchText,
                        matches: { $0.protocolTitle.localizedCaseInsensitiveContains($1) },
                        isSelected: { selectedProtocolClientIDs.contains($0.clientID) },
                        rowIdentifier: { "newSessionProtocolRow_\($0.protocolTitle)" },
                        onSelect: { toggle($0.clientID) }
                    ) { protocolModel in
                        Text(protocolModel.protocolTitle)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New Session")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onSave(name, enabled, Array(selectedProtocolClientIDs), selectedProjectIDs.sorted())
                        dismiss()
                    }
                    .disabled(name.isEmpty)
                    .accessibilityIdentifier("createSessionButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 400)
        #endif
    }

    private func toggle(_ clientID: UUID) {
        if selectedProtocolClientIDs.contains(clientID) {
            selectedProtocolClientIDs.remove(clientID)
        } else {
            selectedProtocolClientIDs.insert(clientID)
        }
    }
}

struct SessionProjectsSection: View {
    @Query(filter: #Predicate<CachedProject> { $0.missingSince == nil }, sort: \CachedProject.projectName) private var projects: [CachedProject]
    @Binding var selectedProjectIDs: Set<Int64>

    var body: some View {
        Section("Projects") {
            let availableProjects = projects.filter { $0.serverID != nil }
            if availableProjects.isEmpty {
                Text("No synced projects available")
                    .foregroundStyle(.secondary)
            }
            ForEach(availableProjects) { project in
                if let serverID = project.serverID {
                    Toggle(project.projectName, isOn: Binding(
                        get: { selectedProjectIDs.contains(serverID) },
                        set: { selected in
                            if selected {
                                selectedProjectIDs.insert(serverID)
                            } else {
                                selectedProjectIDs.remove(serverID)
                            }
                        }
                    ))
                }
            }
        }
    }
}
