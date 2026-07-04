import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import SwiftData
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum PlatformClipboard {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

struct StoredReagentAccessSheet: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CachedLabGroup.name) private var labGroups: [CachedLabGroup]

    let storedReagent: CachedStoredReagent

    @State private var shareable: Bool
    @State private var accessAll: Bool
    @State private var selectedLabGroups: Set<Int64>
    @State private var selectedUsers: Set<Int64>
    @State private var userSearchQuery = ""
    @State private var searchedUsers: [UserDTO] = []
    @State private var isSearchingUsers = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isShowingError = false

    init(storedReagent: CachedStoredReagent) {
        self.storedReagent = storedReagent
        _shareable = State(initialValue: storedReagent.shareable)
        _accessAll = State(initialValue: storedReagent.accessAll)
        _selectedLabGroups = State(initialValue: Set(storedReagent.accessLabGroups))
        _selectedUsers = State(initialValue: Set(storedReagent.accessUsers))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Visibility") {
                    Toggle("Shareable", isOn: $shareable)
                        .accessibilityIdentifier("reagentAccessShareableToggle")
                    Toggle("Allow everyone to access", isOn: $accessAll)
                        .accessibilityIdentifier("reagentAccessAllToggle")
                        .disabled(!shareable)
                }

                if shareable && !accessAll {
                    Section("Lab Groups") {
                        if labGroups.isEmpty {
                            Text("No lab groups cached yet.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(labGroups, id: \.serverID) { group in
                                Button {
                                    if selectedLabGroups.contains(group.serverID) {
                                        selectedLabGroups.remove(group.serverID)
                                    } else {
                                        selectedLabGroups.insert(group.serverID)
                                    }
                                } label: {
                                    HStack {
                                        Text(group.name)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if selectedLabGroups.contains(group.serverID) {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Section("Specific Users") {
                        HStack {
                            TextField("Search users by username", text: $userSearchQuery)
                                .accessibilityIdentifier("reagentAccessUserSearchField")
                            Button("Search") {
                                Task { await performUserSearch() }
                            }
                            .disabled(userSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearchingUsers)
                        }

                        if !selectedUsers.isEmpty {
                            Text("Selected user IDs: \(selectedUsers.sorted().map(String.init).joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        ForEach(searchedUsers, id: \.id) { user in
                            Button {
                                if selectedUsers.contains(user.id) {
                                    selectedUsers.remove(user.id)
                                } else {
                                    selectedUsers.insert(user.id)
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(user.username)
                                            .foregroundStyle(.primary)
                                        let fullName = [user.firstName, user.lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                                        if !fullName.isEmpty {
                                            Text(fullName)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    if selectedUsers.contains(user.id) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Manage Access")
            .onChange(of: shareable) { _, newValue in
                if !newValue {
                    accessAll = false
                    selectedLabGroups.removeAll()
                    selectedUsers.removeAll()
                }
            }
            .onChange(of: accessAll) { _, newValue in
                if newValue {
                    selectedLabGroups.removeAll()
                    selectedUsers.removeAll()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                    .accessibilityIdentifier("saveReagentAccessButton")
                }
            }
            .alert("Couldn't update access", isPresented: $isShowingError) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }

    private func performUserSearch() async {
        let query = userSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, appSession.isAuthenticated else { return }
        isSearchingUsers = true
        defer { isSearchingUsers = false }
        searchedUsers = (try? await appSession.makeSyncServices().userProfileSync.searchUsers(query: query)) ?? []
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        storedReagent.shareable = shareable
        storedReagent.accessAll = shareable ? accessAll : false
        storedReagent.accessLabGroups = (shareable && !accessAll) ? selectedLabGroups.sorted() : []
        storedReagent.accessUsers = (shareable && !accessAll) ? selectedUsers.sorted() : []
        storedReagent.updatedAt = Date()
        try? modelContext.save()

        guard appSession.isAuthenticated else {
            dismiss()
            return
        }

        let clientID = storedReagent.clientID
        let services = appSession.makeSyncServices()
        if appSession.isForceOffline || storedReagent.serverID == nil {
            try? await services.outboxSync.enqueueUpdateStoredReagent(clientID: clientID)
            dismiss()
            return
        }

        do {
            try await services.inventorySync.syncLocallyUpdatedStoredReagent(clientID: clientID)
            dismiss()
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueUpdateStoredReagent(clientID: clientID)
                dismiss()
            } else {
                errorMessage = error.userFacingMessage
                isShowingError = true
            }
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }
}

struct StorageAccessSheet: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CachedLabGroup.name) private var labGroups: [CachedLabGroup]

    let storageObject: CachedStorageObject

    @State private var selectedLabGroups: Set<Int64>
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isShowingError = false

    init(storageObject: CachedStorageObject) {
        self.storageObject = storageObject
        _selectedLabGroups = State(initialValue: Set(storageObject.accessLabGroups))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Lab Groups with Access") {
                    if labGroups.isEmpty {
                        Text("No lab groups cached yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(labGroups, id: \.serverID) { group in
                            Button {
                                if selectedLabGroups.contains(group.serverID) {
                                    selectedLabGroups.remove(group.serverID)
                                } else {
                                    selectedLabGroups.insert(group.serverID)
                                }
                            } label: {
                                HStack {
                                    Text(group.name)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if selectedLabGroups.contains(group.serverID) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Storage Access")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                    .accessibilityIdentifier("saveStorageAccessButton")
                }
            }
            .alert("Couldn't update storage access", isPresented: $isShowingError) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 400)
        #endif
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        let ids = selectedLabGroups.sorted()
        storageObject.accessLabGroups = ids
        try? modelContext.save()

        guard appSession.isAuthenticated else {
            dismiss()
            return
        }

        let serverID = storageObject.serverID
        let services = appSession.makeSyncServices()
        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueUpdateStorageObjectAccess(serverID: serverID)
            dismiss()
            return
        }

        do {
            try await services.inventorySync.updateStorageObjectAccess(
                serverID: serverID,
                accessLabGroups: ids
            )
            dismiss()
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueUpdateStorageObjectAccess(serverID: serverID)
                dismiss()
            } else {
                errorMessage = error.userFacingMessage
                isShowingError = true
            }
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }
}
